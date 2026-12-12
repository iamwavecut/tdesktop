#!/usr/bin/env bash
set -euo pipefail
umask 022

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
local_root="$repo_root/out/macos-local"
prefix="$local_root/prefix"
version=1.6.1
sha256=6ffcb593207be92584df15b32466ed64bbec99109f007c82205f0194572411a1
archive="$local_root/sources/opus-$version.tar.gz"
source_dir="$local_root/sources/opus-$version"
build_dir="$local_root/build/opus-$version-dred"
mkdir -p "$source_dir" "$build_dir"

if [[ ! -f "$archive" ]]; then
    curl --fail --location --retry 2 -o "$archive.part" \
        "https://downloads.xiph.org/releases/opus/opus-$version.tar.gz"
    printf '%s  %s\n' "$sha256" "$archive.part" | shasum -a 256 -c -
    mv "$archive.part" "$archive"
fi
printf '%s  %s\n' "$sha256" "$archive" | shasum -a 256 -c -
tar -xzf "$archive" -C "$source_dir" --strip-components=1
GIT_CEILING_DIRECTORIES="$local_root/sources" git -C "$source_dir" apply \
    "$repo_root"/Telegram/ThirdParty/patches/opus/*.patch

# Match the libtool ABI versions required by the Homebrew FFmpeg dylibs.
cat > "$build_dir/apple-abi.cmake" <<'CMAKE'
cmake_language(DEFER CALL set_target_properties opus PROPERTIES
    MACHO_COMPATIBILITY_VERSION 12.0.0
    MACHO_CURRENT_VERSION 12.1.0)
CMAKE

cmake -G Ninja -S "$source_dir" -B "$build_dir" \
    -DCMAKE_BUILD_TYPE=Release \
    "-DCMAKE_OSX_ARCHITECTURES=$(uname -m)" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 \
    "-DCMAKE_INSTALL_PREFIX=$prefix" \
    "-DCMAKE_INSTALL_NAME_DIR=$prefix/lib" \
    "-DCMAKE_PROJECT_Opus_INCLUDE=$build_dir/apple-abi.cmake" \
    -DCMAKE_C_FLAGS=-DUSE_WEIGHTS_FILE \
    -DOPUS_DRED=ON -DOPUS_CUSTOM_MODES=ON \
    -DOPUS_BUILD_SHARED_LIBRARY=ON -DOPUS_BUILD_TESTING=OFF
cmake --build "$build_dir" --parallel 8
cmake --install "$build_dir"

python3 - "$prefix" <<'PY'
from pathlib import Path
import re
import sys

prefix = Path(sys.argv[1])
targets = prefix / 'lib/cmake/tg_owt/tg_owtTargets.cmake'
if targets.is_file():
    original = targets.read_text()
    updated = re.sub(
        r'/opt/homebrew/(?:Cellar/opus/[^/]+|opt/opus)/lib/libopus\.dylib',
        lambda match: str(prefix / 'lib/libopus.dylib'),
        original,
    )
    if updated != original:
        targets.write_text(updated)
PY
