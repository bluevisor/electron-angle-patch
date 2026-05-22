import AppKit
import SwiftUI

// MARK: - Menu bar icon (small, template-style)

struct MenuBarIcon: View {
    let filled: Bool

    var body: some View {
        Image(nsImage: MenuBarIconImage.make(filled: filled))
            .resizable()
            .frame(width: 18, height: 18)
            .accessibilityLabel("Electron Angle Patch")
    }
}

private enum MenuBarIconImage {
    static func make(filled: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size)
        image.lockFocus()

        NSColor.black.setStroke()
        NSColor.black.withAlphaComponent(filled ? 0.24 : 0).setFill()

        let triangle = NSBezierPath()
        triangle.move(to: NSPoint(x: 9, y: 16))
        triangle.line(to: NSPoint(x: 2.2, y: 2.4))
        triangle.line(to: NSPoint(x: 15.8, y: 2.4))
        triangle.close()
        triangle.lineWidth = 1.9
        triangle.lineJoinStyle = .round
        triangle.fill()
        triangle.stroke()

        let eyeRect = NSRect(x: 3.2, y: 5.6, width: 11.6, height: 5.6)
        let eye = NSBezierPath()
        eye.move(to: NSPoint(x: eyeRect.minX, y: eyeRect.midY))
        eye.curve(
            to: NSPoint(x: eyeRect.maxX, y: eyeRect.midY),
            controlPoint1: NSPoint(x: eyeRect.minX + eyeRect.width * 0.28, y: eyeRect.maxY),
            controlPoint2: NSPoint(x: eyeRect.minX + eyeRect.width * 0.72, y: eyeRect.maxY)
        )
        eye.curve(
            to: NSPoint(x: eyeRect.minX, y: eyeRect.midY),
            controlPoint1: NSPoint(x: eyeRect.minX + eyeRect.width * 0.72, y: eyeRect.minY),
            controlPoint2: NSPoint(x: eyeRect.minX + eyeRect.width * 0.28, y: eyeRect.minY)
        )
        eye.close()
        eye.lineWidth = 1.45
        eye.lineJoinStyle = .round
        eye.stroke()

        NSBezierPath(ovalIn: NSRect(x: 7.55, y: 7.0, width: 2.9, height: 2.9)).fill()

        image.unlockFocus()
        image.isTemplate = true
        return image
    }
}

// MARK: - App icon (rendered to NSImage for the About panel)

struct AppIconView: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 180, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.10, green: 0.12, blue: 0.18),
                            Color(red: 0.04, green: 0.05, blue: 0.08),
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                )

            PyramidGlow()

            Triangle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 1.0, green: 0.78, blue: 0.34),
                            Color(red: 0.70, green: 0.43, blue: 0.13),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .shadow(color: .black.opacity(0.24), radius: 18, y: 16)
                .frame(width: 520, height: 450)
                .offset(y: 16)

            Triangle()
                .strokeBorder(Color.white.opacity(0.88), lineWidth: 24)
                .frame(width: 520, height: 450)
                .offset(y: 16)

            EyeMark(
                fill: Color(red: 0.98, green: 0.95, blue: 0.86),
                stroke: Color(red: 0.18, green: 0.11, blue: 0.05),
                iris: Color(red: 0.10, green: 0.39, blue: 0.54),
                pupil: Color(red: 0.05, green: 0.04, blue: 0.04)
            )
            .frame(width: 300, height: 144)
            .offset(y: 108)
        }
        .frame(width: 1024, height: 1024)
    }
}

private struct PyramidGlow: View {
    var body: some View {
        Circle()
            .fill(
                RadialGradient(
                    colors: [
                        Color(red: 1.0, green: 0.78, blue: 0.28).opacity(0.32),
                        Color.clear,
                    ],
                    center: .center,
                    startRadius: 20,
                    endRadius: 360
                )
            )
            .frame(width: 720, height: 720)
            .offset(y: -150)
    }
}

// MARK: - Shared icon shapes

struct Triangle: InsettableShape {
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        var p = Path()
        p.move(to:    CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }

    func inset(by amount: CGFloat) -> Self {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

private struct EyeMark: View {
    let fill: Color
    let stroke: Color
    let iris: Color
    let pupil: Color

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                EyeOutline()
                    .fill(fill)
                EyeOutline()
                    .stroke(stroke, lineWidth: max(1, side * 0.09))
                Circle()
                    .fill(iris)
                    .frame(width: side * 0.62, height: side * 0.62)
                Circle()
                    .fill(pupil)
                    .frame(width: side * 0.32, height: side * 0.32)
                Circle()
                    .fill(Color.white.opacity(0.82))
                    .frame(width: side * 0.12, height: side * 0.12)
                    .offset(x: -side * 0.1, y: -side * 0.1)
            }
        }
    }
}

private struct EyeOutline: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.midY),
            control1: CGPoint(x: rect.minX + rect.width * 0.26, y: rect.minY),
            control2: CGPoint(x: rect.minX + rect.width * 0.74, y: rect.minY)
        )
        p.addCurve(
            to: CGPoint(x: rect.minX, y: rect.midY),
            control1: CGPoint(x: rect.minX + rect.width * 0.74, y: rect.maxY),
            control2: CGPoint(x: rect.minX + rect.width * 0.26, y: rect.maxY)
        )
        p.closeSubpath()
        return p
    }
}
