#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/install.sh
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
destination="$root/ClipboardTyper.app"
mkdir "$destination"
echo original > "$destination/marker"

lsregister_log="$root/lsregister.log"
fake_lsregister="$root/lsregister"
cat > "$fake_lsregister" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$FAKE_LSREGISTER_LOG"
EOF
chmod +x "$fake_lsregister"
: > "$lsregister_log"
LSREGISTER="$fake_lsregister"
export FAKE_LSREGISTER_LOG="$lsregister_log"

assert_staging_unregistered() {
    if grep -qF -- "-f $destination.staging" "$lsregister_log"; then
        echo "$1: staging path was registered" >&2
        exit 1
    fi
    local legacy
    for legacy in new.app previous.app rejected.app; do
        if ! grep -qxF -- "-u $destination.staging/$legacy" "$lsregister_log"; then
            echo "$1: legacy staging path $legacy was not unregistered" >&2
            exit 1
        fi
    done
}

assert_destination_registered() {
    assert_staging_unregistered "$1"
    if ! grep -qxF -- "-f $destination" "$lsregister_log"; then
        echo "$1: destination was not registered" >&2
        exit 1
    fi
}

assert_destination_not_registered() {
    assert_staging_unregistered "$1"
    if grep -qxF -- "-f $destination" "$lsregister_log"; then
        echo "$1: destination was registered" >&2
        exit 1
    fi
}

# Exercise replacement with the real signed bundle but never terminate or launch apps.
stop_installed_app() { [[ "$1" == "$destination" ]]; }
open() { [[ "$1" == "$destination" && "$scenario" != launch ]]; }
ditto() {
    [[ "$2" != *.app ]] || {
        echo "Staging payload must not end in .app: $2" >&2
        return 1
    }
    if [[ "$scenario" == copy ]]; then
        return 12
    fi
    command ditto "$@"
}
mv() {
    if [[ "$scenario" == replace && "$1" == */new.payload ]]; then
        return 13
    fi
    command mv "$@"
}
for scenario in copy replace launch; do
    : > "$lsregister_log"
    if install_bundle dist/ClipboardTyper.app "$destination"; then
        echo "Expected $scenario failure" >&2
        exit 1
    fi
    grep -qx original "$destination/marker"
    assert_destination_registered "$scenario rollback"
done
mv "$destination" "$root/old.app"
: > "$lsregister_log"
scenario=launch
if install_bundle dist/ClipboardTyper.app "$destination"; then
    echo "Expected first launch failure" >&2
    exit 1
fi
[[ ! -e "$destination" ]]
assert_staging_unregistered "first launch failure"
if grep -qF -- "-f $destination" "$lsregister_log"; then
    echo "first launch failure: absent destination was registered" >&2
    exit 1
fi
mv "$root/old.app" "$destination"
scenario=success
mkdir "$destination.staging"
if install_bundle dist/ClipboardTyper.app "$destination" package; then
    echo "Concurrent replacement should be rejected" >&2
    exit 1
fi
rmdir "$destination.staging"
grep -qx original "$destination/marker"
: > "$lsregister_log"
install_bundle dist/ClipboardTyper.app "$destination"
verify_bundle "$destination"
[[ ! -e "$destination/marker" ]]
assert_destination_registered "success"
: > "$lsregister_log"
install_bundle dist/ClipboardTyper.app "$destination" package
verify_bundle "$destination"
assert_destination_not_registered "package success"
echo "Install rollback and replacement passed"
