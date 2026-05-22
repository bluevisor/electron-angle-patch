import AppKit
import Foundation

let userArguments: ArraySlice<String>
if let separatorIndex = CommandLine.arguments.lastIndex(of: "--") {
    userArguments = CommandLine.arguments[CommandLine.arguments.index(after: separatorIndex)...]
} else {
    userArguments = CommandLine.arguments.dropFirst()
}

let outputPath = userArguments.first ?? "AppIcon.icns"
let outputURL = URL(fileURLWithPath: outputPath)
let buildURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .appendingPathComponent(".build", isDirectory: true)
let iconsetURL = buildURL.appendingPathComponent("AppIcon.iconset", isDirectory: true)

try FileManager.default.createDirectory(
    at: outputURL.deletingLastPathComponent(),
    withIntermediateDirectories: true
)
try? FileManager.default.removeItem(at: iconsetURL)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let iconFiles: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png"),
]

for (pixels, name) in iconFiles {
    let image = drawIcon(size: CGFloat(pixels))
    try writePNG(image, to: iconsetURL.appendingPathComponent(name))
}

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", "-o", outputURL.path, iconsetURL.path]
try process.run()
process.waitUntilExit()

guard process.terminationStatus == 0 else {
    throw NSError(
        domain: "ElectronAnglePatch.IconRenderer",
        code: Int(process.terminationStatus),
        userInfo: [NSLocalizedDescriptionKey: "iconutil failed"]
    )
}

func drawIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()

    guard let context = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }

    context.saveGState()
    context.scaleBy(x: size / 1024, y: size / 1024)
    context.translateBy(x: 0, y: 1024)
    context.scaleBy(x: 1, y: -1)

    let bounds = CGRect(x: 0, y: 0, width: 1024, height: 1024)
    let roundedRect = CGPath(
        roundedRect: bounds.insetBy(dx: 12, dy: 12),
        cornerWidth: 210,
        cornerHeight: 210,
        transform: nil
    )

    context.addPath(roundedRect)
    context.clip()

    drawBackground(in: context)
    drawGlow(in: context)
    drawCapstone(in: context)
    drawEye(in: context)

    context.restoreGState()
    image.unlockFocus()
    return image
}

func drawBackground(in context: CGContext) {
    drawLinearGradient(
        in: context,
        colors: [
            color(0.10, 0.12, 0.18, 1),
            color(0.04, 0.05, 0.08, 1),
        ],
        start: CGPoint(x: 512, y: 0),
        end: CGPoint(x: 512, y: 1024)
    )
}

func drawGlow(in context: CGContext) {
    context.saveGState()
    let colors = [
        color(1.00, 0.78, 0.28, 0.34),
        color(1.00, 0.78, 0.28, 0.00),
    ] as CFArray
    let locations: [CGFloat] = [0, 1]
    let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: colors,
        locations: locations
    )!
    context.drawRadialGradient(
        gradient,
        startCenter: CGPoint(x: 512, y: 330),
        startRadius: 24,
        endCenter: CGPoint(x: 512, y: 330),
        endRadius: 390,
        options: []
    )
    context.restoreGState()
}

func drawCapstone(in context: CGContext) {
    let triangle = CGMutablePath()
    triangle.move(to: CGPoint(x: 512, y: 286))
    triangle.addLine(to: CGPoint(x: 252, y: 736))
    triangle.addLine(to: CGPoint(x: 772, y: 736))
    triangle.closeSubpath()

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: 16), blur: 22, color: color(0, 0, 0, 0.26))
    context.addPath(triangle)
    context.clip()
    drawLinearGradient(
        in: context,
        colors: [
            color(1.00, 0.78, 0.34, 1),
            color(0.70, 0.43, 0.13, 1),
        ],
        start: CGPoint(x: 512, y: 286),
        end: CGPoint(x: 512, y: 736)
    )
    context.restoreGState()

    context.addPath(triangle)
    context.setStrokeColor(color(1, 1, 1, 0.88))
    context.setLineWidth(24)
    context.setLineJoin(.round)
    context.strokePath()
}

func drawEye(in context: CGContext) {
    let rect = CGRect(x: 362, y: 475, width: 300, height: 144)
    let eye = eyePath(in: rect)

    context.addPath(eye)
    context.setFillColor(color(0.98, 0.95, 0.86, 1))
    context.fillPath()

    context.addPath(eye)
    context.setStrokeColor(color(0.18, 0.11, 0.05, 1))
    context.setLineWidth(10)
    context.strokePath()

    context.setFillColor(color(0.10, 0.39, 0.54, 1))
    context.fillEllipse(in: CGRect(x: 468, y: 503, width: 88, height: 88))

    context.setFillColor(color(0.05, 0.04, 0.04, 1))
    context.fillEllipse(in: CGRect(x: 491, y: 526, width: 42, height: 42))

    context.setFillColor(color(1, 1, 1, 0.86))
    context.fillEllipse(in: CGRect(x: 493, y: 517, width: 18, height: 18))
}

func eyePath(in rect: CGRect) -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: rect.minX, y: rect.midY))
    path.addCurve(
        to: CGPoint(x: rect.maxX, y: rect.midY),
        control1: CGPoint(x: rect.minX + rect.width * 0.26, y: rect.minY),
        control2: CGPoint(x: rect.minX + rect.width * 0.74, y: rect.minY)
    )
    path.addCurve(
        to: CGPoint(x: rect.minX, y: rect.midY),
        control1: CGPoint(x: rect.minX + rect.width * 0.74, y: rect.maxY),
        control2: CGPoint(x: rect.minX + rect.width * 0.26, y: rect.maxY)
    )
    path.closeSubpath()
    return path
}

func drawLinearGradient(in context: CGContext, colors: [CGColor], start: CGPoint, end: CGPoint) {
    let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: colors as CFArray,
        locations: nil
    )!
    context.drawLinearGradient(gradient, start: start, end: end, options: [])
}

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat) -> CGColor {
    CGColor(red: red, green: green, blue: blue, alpha: alpha)
}

func writePNG(_ image: NSImage, to url: URL) throws {
    guard
        let tiff = image.tiffRepresentation,
        let bitmap = NSBitmapImageRep(data: tiff),
        let png = bitmap.representation(using: .png, properties: [:])
    else {
        throw NSError(
            domain: "ElectronAnglePatch.IconRenderer",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Could not encode \(url.lastPathComponent)"]
        )
    }
    try png.write(to: url)
}
