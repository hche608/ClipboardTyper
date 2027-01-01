#!/bin/zsh
set -euo pipefail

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
    local staging="$destination.staging" committed=no replacing=no
    mkdir -m 700 "$staging" || return 1
    trap 'restore_install' EXIT
    trap 'exit 1' INT TERM HUP

    ditto "$bundle" "$staging/new.app" || return 1
    verify_bundle "$staging/new.app" || return 1
    if [[ -e "$destination" || -L "$destination" ]]; then
        [[ -d "$destination" && ! -L "$destination" ]] || return 1
        if [[ "$mode" == install ]]; then
            stop_installed_app "$destination" || return 1
        fi
        mv "$destination" "$staging/previous.app" || return 1
    fi
    replacing=yes
    mv "$staging/new.app" "$destination" || return 1
    if [[ "$mode" == install ]]; then
        open "$destination" || return 1
    fi
    committed=yes
)

restore_install() {
    trap '' INT TERM HUP
    if [[ "$committed" == no ]]; then
        if [[ "$replacing" == yes && ! -e "$staging/new.app" && -e "$destination" ]]; then
            mv "$destination" "$staging/rejected.app" || return 1
        fi
        if [[ -d "$staging/previous.app" ]]; then
            echo "Restoring old app from $staging/previous.app" >&2
            [[ ! -e "$destination" ]] || return 1
            mv "$staging/previous.app" "$destination" || return 1
        fi
    fi
    rm -rf "$staging"
}
