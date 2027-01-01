#!/bin/zsh
set -euo pipefail

LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

register_bundle() {
    [[ -x "$LSREGISTER" ]] || {
        echo "LaunchServices registrar not found: $LSREGISTER" >&2
        return 1
    }
    "$LSREGISTER" -f "$1"
}

unregister_bundle() {
    [[ -x "$LSREGISTER" ]] || {
        echo "LaunchServices registrar not found: $LSREGISTER" >&2
        return 1
    }
    # -u exits nonzero when no record exists for the path, which is expected.
    "$LSREGISTER" -u "$1" >/dev/null 2>&1 || return 0
}

verify_bundle() {
    local bundle="$1"
    [[ -x "$bundle/Contents/MacOS/ClipboardTyper" ]] || return 1
    [[ -f "$bundle/Contents/Resources/AppIcon.icns" ]] || return 1
    plutil -lint "$bundle/Contents/Info.plist" || return 1
    codesign --verify --strict "$bundle"
}

stop_installed_app() {
    swift - "$1" <<'SWIFT'
import AppKit
let target = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath().path
let apps = NSWorkspace.shared.runningApplications.filter {
    $0.bundleURL?.resolvingSymlinksInPath().path == target
}
for app in apps where !app.terminate() && !app.isTerminated { exit(1) }
let deadline = Date().addingTimeInterval(5)
while apps.contains(where: { !$0.isTerminated }) {
    guard Date() < deadline else { exit(1) }
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
}
SWIFT
}

# The staging directory is also an exclusive per-destination lock. If recovery
# fails, leave it intact so the previous bundle can be recovered by hand.
install_bundle() (
    local bundle="$1" destination="${2%/}" mode="${3:-install}"
    [[ "$mode" == install || "$mode" == package ]] || return 2
    local staging="$destination.staging" committed=no replacing=no install_mode="$mode"
    mkdir -m 700 "$staging" || return 1
    trap 'restore_install' EXIT
    trap 'exit 1' INT TERM HUP

    # Remove ghost records left by earlier versions that staged *.app bundles.
    local legacy
    for legacy in new.app previous.app rejected.app; do
        unregister_bundle "$staging/$legacy" || return 1
    done

    # Staged payloads must not end in .app, or LaunchServices registers the
    # staging path inside /Applications and leaves a ghost record after the move.
    ditto "$bundle" "$staging/new.payload" || return 1
    verify_bundle "$staging/new.payload" || return 1
    if [[ -e "$destination" || -L "$destination" ]]; then
        [[ -d "$destination" && ! -L "$destination" ]] || return 1
        if [[ "$mode" == install ]]; then
            stop_installed_app "$destination" || return 1
        fi
        mv "$destination" "$staging/previous.payload" || return 1
    fi
    replacing=yes
    mv "$staging/new.payload" "$destination" || return 1
    if [[ "$mode" == install ]]; then
        open "$destination" || return 1
    fi
    if [[ "$mode" == install ]]; then
        register_bundle "$destination" || return 1
    fi
    committed=yes
)

restore_install() {
    trap '' INT TERM HUP
    if [[ "$committed" == no ]]; then
        if [[ "$replacing" == yes && ! -e "$staging/new.payload" && -e "$destination" ]]; then
            mv "$destination" "$staging/rejected.payload" || return 1
        fi
        if [[ -d "$staging/previous.payload" ]]; then
            echo "Restoring old app from $staging/previous.payload" >&2
            [[ ! -e "$destination" ]] || return 1
            mv "$staging/previous.payload" "$destination" || return 1
        fi
        if [[ "$install_mode" == install && -d "$destination" ]]; then
            register_bundle "$destination" || return 1
        fi
    fi
    rm -rf "$staging"
}
