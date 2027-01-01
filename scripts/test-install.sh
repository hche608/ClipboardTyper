#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/install.sh
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
destination="$root/ClipboardTyper.app"
mkdir "$destination"
echo original > "$destination/marker"

# Exercise replacement with the real signed bundle but never terminate or launch apps.
stop_installed_app() { [[ "$1" == "$destination" ]]; }
open() { [[ "$1" == "$destination" && "$scenario" != launch ]]; }
ditto() {
    if [[ "$scenario" == copy ]]; then
        return 12
    fi
    command ditto "$@"
}
mv() {
    if [[ "$scenario" == replace && "$1" == */new.app ]]; then
        return 13
    fi
    command mv "$@"
}
for scenario in copy replace launch; do
    if install_bundle dist/ClipboardTyper.app "$destination"; then
        echo "Expected $scenario failure" >&2
        exit 1
    fi
    grep -qx original "$destination/marker"
done
mv "$destination" "$root/old.app"
scenario=launch
if install_bundle dist/ClipboardTyper.app "$destination"; then
    echo "Expected first launch failure" >&2
    exit 1
fi
[[ ! -e "$destination" ]]
mv "$root/old.app" "$destination"
scenario=success
mkdir "$destination.staging"
if install_bundle dist/ClipboardTyper.app "$destination" package; then
    echo "Concurrent replacement should be rejected" >&2
    exit 1
fi
rmdir "$destination.staging"
grep -qx original "$destination/marker"
install_bundle dist/ClipboardTyper.app "$destination"
verify_bundle "$destination"
[[ ! -e "$destination/marker" ]]
echo "Install rollback and replacement passed"
