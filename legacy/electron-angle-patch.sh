#!/bin/bash
# electron-angle-patch.sh
# Detect Electron/Chromium apps on macOS and patch them to launch with --use-angle=gl.
# Subcommands: scan | patch | unpatch | status | monitor
#
# How it works:
#   For each .app, the main binary is left alone. A wrapper named "<name>-patch"
#   is dropped into Contents/MacOS, CFBundleExecutable is flipped to point at it,
#   the original executable name is stashed in :OriginalCFBundleExecutable so
#   unpatch can restore it, and the bundle is ad-hoc re-signed so macOS will
#   actually launch it. LaunchServices is then refreshed.
#
# Monitor mode polls every $INTERVAL seconds and re-applies whenever an
# auto-update has reverted CFBundleExecutable or removed the wrapper.

set -u

# ── config ────────────────────────────────────────────────────────────────────
INTERVAL="${EAP_INTERVAL:-30}"
STATE_DIR="${EAP_STATE_DIR:-$HOME/.local/state/electron-angle-patch}"
STATE_FILE="$STATE_DIR/patched.list"
LOG_FILE="$STATE_DIR/log"
SCAN_DIRS=(
    "/Applications"
    "$HOME/Applications"
)
ANGLE_FLAG="--use-angle=gl"

# ── helpers ───────────────────────────────────────────────────────────────────
mkdir -p "$STATE_DIR"

log()   { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" | tee -a "$LOG_FILE"; }
info()  { printf '\033[1;34m▸\033[0m %s\n' "$*"; }
ok()    { printf '\033[1;32m✓\033[0m %s\n' "$*"; }
warn()  { printf '\033[1;33m!\033[0m %s\n' "$*" >&2; }
fail()  { printf '\033[1;31m✗\033[0m %s\n' "$*" >&2; }

plist_get() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Contents/Info.plist" 2>/dev/null; }
plist_set() { /usr/libexec/PlistBuddy -c "Set :$2 $3" "$1/Contents/Info.plist" 2>/dev/null \
           || /usr/libexec/PlistBuddy -c "Add :$2 string $3" "$1/Contents/Info.plist" 2>/dev/null; }
plist_del() { /usr/libexec/PlistBuddy -c "Delete :$2" "$1/Contents/Info.plist" 2>/dev/null; }

# Is this bundle Electron/Chromium-based?
is_electron_app() {
    local app="$1"
    [[ -d "$app/Contents/Frameworks" ]] || return 1
    # Any of: Electron Framework, Chrome Framework, Chromium Framework
    compgen -G "$app/Contents/Frameworks/Electron Framework.framework" >/dev/null && return 0
    compgen -G "$app/Contents/Frameworks/"*"Chrome Framework.framework" >/dev/null && return 0
    compgen -G "$app/Contents/Frameworks/"*"Chromium Framework.framework" >/dev/null && return 0
    return 1
}

# Already patched? (CFBundleExecutable ends in -patch and wrapper exists)
is_patched() {
    local app="$1"
    local exec_name
    exec_name="$(plist_get "$app" CFBundleExecutable)"
    [[ "$exec_name" == *-patch ]] && [[ -x "$app/Contents/MacOS/$exec_name" ]]
}

# Derive wrapper name: last whitespace-delimited word of original exec + "-patch"
wrapper_name() {
    local original="$1"
    local last="${original##* }"   # "Google Chrome" → "Chrome"; "Codex" → "Codex"
    printf '%s-patch' "$last"
}

# ── patch / unpatch ───────────────────────────────────────────────────────────
patch_app() {
    local app="$1"
    local dry="${2:-}"

    if ! is_electron_app "$app"; then
        warn "Not an Electron/Chromium bundle: $app"
        return 1
    fi

    if is_patched "$app"; then
        ok "Already patched: $app"
        return 0
    fi

    local orig_exec
    orig_exec="$(plist_get "$app" CFBundleExecutable)"
    if [[ -z "$orig_exec" ]]; then
        fail "No CFBundleExecutable in $app"; return 1
    fi

    local wrapper
    wrapper="$(wrapper_name "$orig_exec")"
    local wrapper_path="$app/Contents/MacOS/$wrapper"

    if [[ -n "$dry" ]]; then
        info "DRY: would patch $app  (exec $orig_exec → $wrapper)"
        return 0
    fi

    info "Patching $app"

    cat > "$wrapper_path" <<EOF
#!/bin/bash
exec "\$(dirname "\$0")/$orig_exec" $ANGLE_FLAG "\$@"
EOF
    chmod +x "$wrapper_path" || { fail "chmod failed on $wrapper_path"; return 1; }

    # Stash the original exec name so unpatch can restore (idempotent — overwrite if present)
    plist_del "$app" OriginalCFBundleExecutable
    /usr/libexec/PlistBuddy -c "Add :OriginalCFBundleExecutable string $orig_exec" "$app/Contents/Info.plist" || true
    plist_set "$app" CFBundleExecutable "$wrapper"

    # Re-sign ad-hoc and clear quarantine so macOS will load the modified bundle
    if ! codesign --force --deep --sign - "$app" >/dev/null 2>&1; then
        warn "codesign failed for $app (continuing — may still launch)"
    fi
    xattr -cr "$app" 2>/dev/null

    /System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister -f "$app" >/dev/null 2>&1

    # Track in state
    grep -Fxq "$app" "$STATE_FILE" 2>/dev/null || echo "$app" >> "$STATE_FILE"

    ok "Patched $app  ($orig_exec → $wrapper)"
    log "PATCH $app"
}

unpatch_app() {
    local app="$1"
    if ! is_patched "$app"; then
        warn "Not patched: $app"
        return 0
    fi

    local current
    current="$(plist_get "$app" CFBundleExecutable)"
    local original
    original="$(plist_get "$app" OriginalCFBundleExecutable)"

    if [[ -z "$original" ]]; then
        fail "No OriginalCFBundleExecutable on $app — cannot safely unpatch"
        return 1
    fi

    info "Unpatching $app"

    plist_set "$app" CFBundleExecutable "$original"
    plist_del "$app" OriginalCFBundleExecutable
    rm -f "$app/Contents/MacOS/$current"

    codesign --force --deep --sign - "$app" >/dev/null 2>&1 || true
    xattr -cr "$app" 2>/dev/null
    /System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister -f "$app" >/dev/null 2>&1

    # Remove from state
    if [[ -f "$STATE_FILE" ]]; then
        grep -Fxv "$app" "$STATE_FILE" > "$STATE_FILE.tmp" || true
        mv "$STATE_FILE.tmp" "$STATE_FILE"
    fi

    ok "Unpatched $app"
    log "UNPATCH $app"
}

# ── discovery ─────────────────────────────────────────────────────────────────
discover_apps() {
    local dir
    for dir in "${SCAN_DIRS[@]}"; do
        [[ -d "$dir" ]] || continue
        # Top-level .apps only; Electron apps live there in practice.
        find "$dir" -maxdepth 2 -name '*.app' -type d 2>/dev/null
    done | sort -u
}

# ── subcommands ───────────────────────────────────────────────────────────────
cmd_scan() {
    local app
    while IFS= read -r app; do
        if is_electron_app "$app"; then
            local state="unpatched"
            is_patched "$app" && state="patched"
            printf '  [%-9s] %s\n' "$state" "$app"
        fi
    done < <(discover_apps)
}

cmd_status() {
    if [[ ! -s "$STATE_FILE" ]]; then
        info "No apps tracked. Run: $0 patch"
        return 0
    fi
    local app
    while IFS= read -r app; do
        [[ -z "$app" ]] && continue
        if [[ ! -d "$app" ]]; then
            warn "MISSING $app"
        elif is_patched "$app"; then
            ok "OK      $app"
        else
            warn "REVERTED $app"
        fi
    done < "$STATE_FILE"
}

cmd_patch() {
    local dry=""
    [[ "${1:-}" == "--dry-run" ]] && dry="1" && shift

    if [[ $# -gt 0 ]]; then
        # Patch specific apps
        local app
        for app in "$@"; do patch_app "$app" "$dry"; done
        return
    fi

    # Patch every discovered Electron app
    local app
    while IFS= read -r app; do
        is_electron_app "$app" || continue
        patch_app "$app" "$dry"
    done < <(discover_apps)
}

cmd_unpatch() {
    if [[ $# -gt 0 ]]; then
        local app
        for app in "$@"; do unpatch_app "$app"; done
        return
    fi
    [[ -f "$STATE_FILE" ]] || { info "Nothing tracked."; return 0; }
    local app
    while IFS= read -r app; do
        [[ -z "$app" ]] && continue
        [[ -d "$app" ]] && unpatch_app "$app"
    done < "$STATE_FILE"
}

cmd_monitor() {
    info "Monitor: re-applying patch every ${INTERVAL}s (Ctrl+C to stop)"
    log "MONITOR start interval=${INTERVAL}s"
    while true; do
        if [[ -s "$STATE_FILE" ]]; then
            local app
            while IFS= read -r app; do
                [[ -z "$app" ]] && continue
                [[ -d "$app" ]] || continue
                if ! is_patched "$app"; then
                    log "MONITOR re-patch needed: $app"
                    patch_app "$app"
                fi
            done < "$STATE_FILE"
        fi
        sleep "$INTERVAL"
    done
}

cmd_install_launchd() {
    local label="org.bluevisor.electron-angle-patch"
    local plist="$HOME/Library/LaunchAgents/${label}.plist"
    local script
    script="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"

    cat > "$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>${label}</string>
    <key>ProgramArguments</key>
    <array>
        <string>${script}</string>
        <string>monitor</string>
    </array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><true/>
    <key>EnvironmentVariables</key>
    <dict><key>EAP_INTERVAL</key><string>${INTERVAL}</string></dict>
    <key>StandardOutPath</key><string>${LOG_FILE}</string>
    <key>StandardErrorPath</key><string>${LOG_FILE}</string>
</dict>
</plist>
EOF
    launchctl unload "$plist" 2>/dev/null
    launchctl load "$plist"
    ok "LaunchAgent installed: $plist"
    info "Manage with: launchctl unload/load $plist"
}

usage() {
    cat <<EOF
usage: $0 <command> [args]

  scan                 List Electron/Chromium apps and their patch state
  patch [--dry-run] [app.app ...]
                       Patch all discovered apps, or just the given paths
  unpatch [app.app ...]
                       Restore originals (all tracked, or just given)
  status               Show patch state of every tracked app
  monitor              Poll and re-apply when updates revert the patch
                       (env: EAP_INTERVAL=${INTERVAL})
  install-launchd      Install LaunchAgent to run 'monitor' at login

State: $STATE_DIR
EOF
}

# ── main ──────────────────────────────────────────────────────────────────────
case "${1:-}" in
    scan)              shift; cmd_scan "$@" ;;
    patch)             shift; cmd_patch "$@" ;;
    unpatch)           shift; cmd_unpatch "$@" ;;
    status)            shift; cmd_status "$@" ;;
    monitor)           shift; cmd_monitor "$@" ;;
    install-launchd)   shift; cmd_install_launchd "$@" ;;
    -h|--help|help|"") usage ;;
    *) fail "Unknown command: $1"; usage; exit 2 ;;
esac
