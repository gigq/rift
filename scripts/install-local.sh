#!/bin/sh
# Build this checkout and install it for the current user:
#   ~/.local/share/rift/Rift.app  the agent, signed
#   ~/.local/bin/rift, rift-cli   links for the shell and the launchd service
#
# Signing uses a "Developer ID Application" identity when the keychain has one,
# so the Accessibility grant survives rebuilds; otherwise the signature is
# ad hoc and macOS asks again after every build. Override with RIFT_SIGN_IDENTITY.
set -eu

cd "$(dirname "$0")/.."
bundle_id=git.acsandmann.rift
app="${RIFT_APP:-$HOME/.local/share/rift/Rift.app}"
bin="$HOME/.local/bin"
label="gui/$(id -u)/$bundle_id"

# Only ever replace a previous install of the agent, never some other bundle.
if [ -e "$app" ]; then
    found=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist" 2>/dev/null || true)
    if [ "$found" != "$bundle_id" ]; then
        echo "refusing to overwrite $app: it is not a Rift agent bundle" >&2
        exit 1
    fi
fi

# Cargo's built-in git client cannot fetch the git dependencies behind URL rewrites.
CARGO_NET_GIT_FETCH_WITH_CLI=true cargo build --release --locked

version=$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml | head -1)
identity=${RIFT_SIGN_IDENTITY:-$(security find-identity -v -p codesigning |
    awk '/Developer ID Application/ { print $2; exit }')}

running=false
if launchctl print "$label" >/dev/null 2>&1; then
    running=true
    # Stop through the installed agent so it can put parked windows back first.
    if [ -x "$bin/rift" ]; then "$bin/rift" service stop || true; fi
    launchctl bootout "$label" 2>/dev/null || true
fi

mkdir -p "$app/Contents/MacOS" "$bin"
cp target/release/rift "$app/Contents/MacOS/rift"
sed "s/@VERSION@/$version/g" assets/Info.plist > "$app/Contents/Info.plist"
codesign --force --timestamp=none --sign "${identity:--}" "$app"
codesign --verify --strict "$app"

ln -sf "$app/Contents/MacOS/rift" "$bin/rift"
cp target/release/rift-cli "$bin/rift-cli"

if $running; then "$bin/rift" service start; fi
echo "installed $("$bin/rift" --version) to $app"
