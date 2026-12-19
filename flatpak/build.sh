#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# flatpak/build.sh [OUT]: build the Flatpak bundle of the committed HEAD,
# into OUT (default ../linauto-flatpak). ARCH (default: this machine's
# architecture) is the Flatpak architecture (x86_64 or aarch64).
# Uncommitted changes are not part of the build.
#
# The version is <workspace version>+git<commit date UTC, YYYYMMDD.HHMMSS>
# .g<commit>, as for the Debian packages. The Flatpak runtime, SDK and the
# Rust and LLVM extensions (org.kde.Platform//6.11, org.kde.Sdk//6.11,
# org.freedesktop.Sdk.Extension.rust-stable//25.08 and
# org.freedesktop.Sdk.Extension.llvm20//25.08) must be installed in the
# Flatpak installation; flatpak-builder (or the org.flatpak.Builder app)
# is used to build the manifest.
#
# The crates of Cargo.lock are vendored by flatpak/cargo-sources.json;
# after a change of Cargo.lock regenerate it with flatpak-cargo-generator.py
# from https://github.com/flatpak/flatpak-builder-tools (see flatpak/README.md).
set -euo pipefail
cd "$(dirname "$0")/.."
ARCH=${ARCH:-$(uname -m)}
case $ARCH in
	arm64) ARCH=aarch64 ;;
	amd64) ARCH=x86_64 ;;
esac
OUT=$(mkdir -p "${1:-../linauto-flatpak}" && cd "${1:-../linauto-flatpak}" && pwd)
fail() { echo "build.sh: $*" >&2; exit 1; }

[ -z "$(git status --porcelain --untracked-files=no)" ] \
	|| echo "build.sh: uncommitted changes are left out, building HEAD" >&2
up=$(sed -n '/^\[workspace\.package\]/,/^\[/s/^version = "\(.*\)"$/\1/p' Cargo.toml)
[ -n "$up" ] || fail "no workspace version in Cargo.toml"
stamp=$(TZ=UTC git log -1 --date=format-local:%Y%m%d.%H%M%S --format=%cd HEAD)
rev=$(git rev-parse --short=7 HEAD)
V=$up+git$stamp.g$rev
echo "linauto $V for $ARCH"

W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
S=$W/linauto-$V
mkdir -p "$S"
git archive HEAD | tar -x -C "$S"
[ -f "$S/flatpak/org.linauto.Linauto.yml" ] || fail "flatpak/ is not committed"
[ -f "$S/flatpak/cargo-sources.json" ] || fail "flatpak/cargo-sources.json is not committed"

if command -v flatpak-builder >/dev/null 2>&1; then
	FB=(flatpak-builder)
elif flatpak info org.flatpak.Builder >/dev/null 2>&1; then
	FB=(flatpak run --command=flatpak-builder org.flatpak.Builder)
else
	fail "flatpak-builder not found"
fi

"${FB[@]}" --force-clean --disable-rofiles-fuse --arch="$ARCH" \
	--default-branch=stable --state-dir="$W/state" --repo="$W/repo" \
	"$W/build" "$S/flatpak/org.linauto.Linauto.yml"
flatpak build-bundle --arch="$ARCH" "$W/repo" "$OUT/linauto_${V}_${ARCH}.flatpak" org.linauto.Linauto stable

cd "$OUT"
sha256sum -- "linauto_${V}_${ARCH}.flatpak" > SHA256SUMS."$V"
cp SHA256SUMS."$V" SHA256SUMS
echo "version=$V" > VERSION
cat SHA256SUMS
