#!/usr/bin/env bash
set -euo pipefail

test "$(uname -m)" = aarch64
root=$(cd "$(dirname "$0")/.." && pwd)
output=${1:-"$root/build/runtime"}
mkdir -p "$output"
output=$(cd "$output" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

FLUTTER_PI_REPO=https://github.com/ardera/flutter-pi.git
FLUTTER_PI_COMMIT=f0b333052f4e71e51f9049e5016082357175057a

DEVICE_INPUT_REPO=https://github.com/gizlet/device-input.git
DEVICE_INPUT_COMMIT=e02811147e741d05b693f9f9082a602999cc44ac # v1.4.2

RUST_VERSION=1.100.0
RUST_DIST=https://static.rust-lang.org/dist/2026-11-12
RUST_HOST=aarch64-unknown-linux-gnu
RUSTC_SHA256=fcbfa5b8a0cb28f0c4edfb6dda6910ee910993db31f05258613f5cd5b851263a
CARGO_SHA256=d07ee80eb6ba3c5845c554ac88086e1ff5d63f83d99c3c09cb32504cbedd6844
RUST_STD_SHA256=c73f62fbe5d837f9807ed9e0076575dd8d3475c79af2b30e3570d328e6713f8f

fetch_commit() {
  local dir=$1 url=$2 commit=$3 attempt
  git init -q "$dir"
  for attempt in 1 2 3; do
    if git -C "$dir" fetch -q --depth 1 "$url" "$commit"; then
      git -C "$dir" checkout -q --detach FETCH_HEAD
      test "$(git -C "$dir" rev-parse HEAD)" = "$commit"
      return 0
    fi
    sleep $((attempt * 2))
  done
  return 1
}

fetch_rust() {
  local rust_root="$work/rust"
  local parts="$work/rust-parts"
  mkdir -p "$rust_root" "$parts"
  local spec component sha archive dir
  for spec in \
    "rustc:$RUSTC_SHA256" \
    "cargo:$CARGO_SHA256" \
    "rust-std:$RUST_STD_SHA256"
  do
    component=${spec%%:*}
    sha=${spec#*:}
    archive="$parts/$component.tar.xz"
    curl -fsSL --retry 3 -o "$archive" \
      "$RUST_DIST/$component-$RUST_VERSION-$RUST_HOST.tar.xz"
    printf '%s  %s\n' "$sha" "$archive" | sha256sum --strict --check - >/dev/null
    mkdir -p "$parts/$component"
    tar -xJf "$archive" -C "$parts/$component" --strip-components 1
    rm -f "$archive"
    for dir in "$parts/$component"/*/; do
      [ -f "$dir/manifest.in" ] && cp -a "$dir." "$rust_root/"
    done
  done
  rm -f "$rust_root/manifest-"*
  rm -rf "$parts"
  test "$("$rust_root/bin/rustc" --version | cut -d' ' -f2)" = "$RUST_VERSION"
}

fetch_commit "$work/source" "$FLUTTER_PI_REPO" "$FLUTTER_PI_COMMIT"
fetch_commit "$work/device-input" "$DEVICE_INPUT_REPO" "$DEVICE_INPUT_COMMIT"
fetch_rust

env -u RUSTC -u RUSTC_WRAPPER -u RUSTDOCFLAGS -u RUSTUP_TOOLCHAIN \
  -u CARGO_BUILD_TARGET -u CARGO_TARGET_DIR -u CARGO_ENCODED_RUSTFLAGS \
  CARGO_HOME="$work/cargo-home" \
  CARGO_NET_RETRY=5 \
  RUSTFLAGS="--remap-path-prefix=$work=/build" \
  PATH="$work/rust/bin:$PATH" \
  "$work/rust/bin/cargo" rustc \
  --manifest-path "$work/device-input/Cargo.toml" \
  --target-dir "$work/device-input-target" \
  --locked --release --features capi,evdev --crate-type staticlib

device_input_lib="$work/device-input-target/release/libgizlet_device_input.a"
test -s "$device_input_lib"

cp "$root/native/main.c" "$work/source/src/main.c"
cp "$root/native/gizlet_input.c" "$work/source/src/plugins/gizlet_input.c"
cp "$work/device-input/rust/include/gizlet_device_input.h" \
  "$work/source/src/gizlet_device_input.h"

python3 - "$work/source/CMakeLists.txt" "$device_input_lib" <<'PY'
from pathlib import Path
import sys

cmake = Path(sys.argv[1])
device_input_lib = sys.argv[2]
text = cmake.read_text()

source_anchor = "  src/plugins/services.c\n)"
link_anchor = "  Threads::Threads\n  ${CMAKE_DL_LIBS}\n  rt m atomic"
assert text.count(source_anchor) == 1
assert text.count(link_anchor) == 1

text = text.replace(
    source_anchor,
    "  src/plugins/services.c\n  src/plugins/gizlet_input.c\n)",
)
text = text.replace(
    link_anchor,
    f'  "{device_input_lib}"\n' + link_anchor,
)
cmake.write_text(text)
PY

cmake -S "$work/source" -B "$work/build" \
  -DCMAKE_BUILD_TYPE=Release \
  -DENABLE_SESSION_SWITCHING=OFF -DENABLE_VULKAN=OFF \
  -DBUILD_GSTREAMER_AUDIO_PLAYER_PLUGIN=OFF \
  -DBUILD_GSTREAMER_VIDEO_PLAYER_PLUGIN=OFF \
  -DLTO=OFF
cmake --build "$work/build" --parallel 2

stage="$work/stage"
mkdir -p "$stage/runtime-libs" "$stage/runtime-notices"
install -m 0755 "$work/build/flutter-pi" "$stage/flutter-pi"
strip "$stage/flutter-pi"
cp "$work/source/LICENSE" "$stage/runtime-notices/flutter-pi.txt"
cp "$work/device-input/LICENSE" "$stage/runtime-notices/gizlet-device-input.txt"
for crate in "$work/cargo-home"/registry/src/*/*; do
  [ -d "$crate" ] || continue
  if [ -f "$crate/LICENSE-MIT" ]; then
    cp "$crate/LICENSE-MIT" "$stage/runtime-notices/$(basename "$crate").txt"
  elif [ -f "$crate/LICENSE" ]; then
    cp "$crate/LICENSE" "$stage/runtime-notices/$(basename "$crate").txt"
  else
    echo "Missing license notice in $crate" >&2
    exit 1
  fi
done
ldd "$stage/flutter-pi" | tee "$work/dependencies"
if grep -q 'not found' "$work/dependencies"; then exit 1; fi
while read -r library dependency; do
  case "$library" in
    ld-linux-*|libc.so.*|libm.so.*|libdl.so.*|libpthread.so.*|librt.so.*|\
    libdrm.so.*|libgbm.so.*|libEGL.so.*|libGLdispatch.so.*|libGLESv2.so.*|\
    libsystemd.so.*|libudev.so.*|libcap.so.*|libgcc_s.so.*|libstdc++.so.*|\
    libz.so.*|libzstd.so.*|liblzma.so.*|libselinux.so.*|libpcre2-8.so.*)
      continue ;;
  esac
  install -m 0644 "$dependency" "$stage/runtime-libs/$library"
  resolved=$(realpath "$dependency")
  owner=$(dpkg-query -S "$resolved" "${resolved#/usr}" 2>/dev/null | sed -n '1p' || true)
  test -n "$owner"
  package=${owner%%:*}
  cp -L "/usr/share/doc/$package/copyright" "$stage/runtime-notices/$package.txt"
done < <(awk '$2 == "=>" && $3 ~ /^\// {print $1, $3}' "$work/dependencies")
patchelf --force-rpath --set-rpath '$ORIGIN/runtime-libs' "$stage/flutter-pi"
"$stage/flutter-pi" --help > "$work/help" || true
grep -q 'Run the app in release mode' "$work/help"
strings "$stage/flutter-pi" > "$work/runner-strings"
grep -Fxq 'gizlet/input' "$work/runner-strings"
grep -Fxq 'gizlet input' "$work/runner-strings"
python3 - "$stage" "$output/flutter-gizlet-runtime-arm64.zip" <<'PY'
from pathlib import Path
import sys
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

stage = Path(sys.argv[1])
with ZipFile(sys.argv[2], 'w', ZIP_DEFLATED, allowZip64=False) as archive:
    for file in sorted(stage.rglob('*')):
        if file.is_file():
            name = file.relative_to(stage).as_posix()
            entry = ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 0))
            entry.create_system = 3
            entry.external_attr = (0o100755 if name == 'flutter-pi' else 0o100644) << 16
            archive.writestr(entry, file.read_bytes(), compress_type=ZIP_DEFLATED)
PY
