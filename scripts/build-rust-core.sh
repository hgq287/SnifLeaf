#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
CRATE_DIR="$ROOT_DIR/snifleaf-core"

PROFILE=""
IF_NEEDED=0
UNIVERSAL=0
CONFIG_NAME=""

for arg in "$@"; do
  case "$arg" in
    --debug) PROFILE="debug" ;;
    --release) PROFILE="release" ;;
    --if-needed) IF_NEEDED=1 ;;
    --universal) UNIVERSAL=1 ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
  esac
done

# Honor Xcode CONFIGURATION and ARCHS when invoked from a build phase.
if [ -n "${CONFIGURATION:-}" ]; then
  CONFIG_NAME="$CONFIGURATION"
  if [ -z "$PROFILE" ]; then
    if [ "$CONFIGURATION" = "Debug" ]; then
      PROFILE="debug"
    else
      PROFILE="release"
    fi
  fi
  if [ "$CONFIGURATION" = "Release" ]; then
    UNIVERSAL=1
  fi
fi

if [ -z "$PROFILE" ]; then
  PROFILE="release"
fi

if [ -z "$CONFIG_NAME" ]; then
  if [ "$PROFILE" = "debug" ]; then
    CONFIG_NAME="Debug"
  else
    CONFIG_NAME="Release"
  fi
fi

if [ -n "${ARCHS:-}" ]; then
  if echo " $ARCHS " | grep -q " arm64 " && echo " $ARCHS " | grep -q " x86_64 "; then
    UNIVERSAL=1
  fi
fi

OUT_DIR="$CRATE_DIR/build/macos/$CONFIG_NAME"
OUT_LIB="$OUT_DIR/libsnifleaf_core.a"

if ! command -v cargo >/dev/null 2>&1; then
  echo "error: cargo not found on PATH ($PATH). Install Rust via https://rustup.rs" >&2
  exit 1
fi

HOST_ARCH="$(uname -m)"
if [ "$UNIVERSAL" -eq 1 ]; then
  REQUIRED_ARCHS=("arm64" "x86_64")
elif [ -n "${ARCHS:-}" ] && [ "$(echo "$ARCHS" | wc -w | tr -d ' ')" -eq 1 ]; then
  REQUIRED_ARCHS=("$ARCHS")
else
  REQUIRED_ARCHS=("$HOST_ARCH")
fi

has_required_archs() {
  local lib="$1"
  if [ ! -f "$lib" ]; then
    return 1
  fi
  if ! command -v lipo >/dev/null 2>&1; then
    return 0
  fi
  local existing
  existing="$(lipo -archs "$lib" 2>/dev/null || true)"
  for arch in "${REQUIRED_ARCHS[@]}"; do
    if ! echo " $existing " | grep -q " $arch "; then
      return 1
    fi
  done
  return 0
}

if [ "$IF_NEEDED" -eq 1 ] && has_required_archs "$OUT_LIB"; then
  NEWEST_SRC="$(find "$CRATE_DIR/src" "$CRATE_DIR/Cargo.toml" "$CRATE_DIR/Cargo.lock" -type f -newer "$OUT_LIB" 2>/dev/null | head -n 1 || true)"
  if [ -z "$NEWEST_SRC" ]; then
    echo "snifleaf-core static library is up to date ($CONFIG_NAME: ${REQUIRED_ARCHS[*]}): $OUT_LIB"
    exit 0
  fi
fi

mkdir -p "$OUT_DIR"

CARGO_FLAGS=()
if [ "$PROFILE" = "release" ]; then
  CARGO_FLAGS+=(--release)
fi

if [ "$UNIVERSAL" -eq 1 ]; then
  if command -v rustup >/dev/null 2>&1; then
    INSTALLED="$(rustup target list --installed || true)"
    if ! echo "$INSTALLED" | grep -q "aarch64-apple-darwin" || ! echo "$INSTALLED" | grep -q "x86_64-apple-darwin"; then
      echo "error: universal build requires both aarch64-apple-darwin and x86_64-apple-darwin Rust targets." >&2
      echo "Run: rustup target add aarch64-apple-darwin x86_64-apple-darwin" >&2
      exit 1
    fi
  fi
  echo "Building universal snifleaf-core ($PROFILE: arm64 + x86_64)..."
  cargo build --manifest-path "$CRATE_DIR/Cargo.toml" ${CARGO_FLAGS[@]+"${CARGO_FLAGS[@]}"} --target aarch64-apple-darwin --lib
  cargo build --manifest-path "$CRATE_DIR/Cargo.toml" ${CARGO_FLAGS[@]+"${CARGO_FLAGS[@]}"} --target x86_64-apple-darwin --lib
  lipo -create \
    "$CRATE_DIR/target/aarch64-apple-darwin/$PROFILE/libsnifleaf_core.a" \
    "$CRATE_DIR/target/x86_64-apple-darwin/$PROFILE/libsnifleaf_core.a" \
    -output "$OUT_LIB"
  echo "Built universal library: $OUT_LIB"
  exit 0
fi

SINGLE_ARCH="${REQUIRED_ARCHS[0]}"
if [ "$SINGLE_ARCH" = "arm64" ]; then
  TARGET="aarch64-apple-darwin"
else
  TARGET="x86_64-apple-darwin"
fi

echo "Building snifleaf-core ($PROFILE: $TARGET)..."
cargo build --manifest-path "$CRATE_DIR/Cargo.toml" ${CARGO_FLAGS[@]+"${CARGO_FLAGS[@]}"} --target "$TARGET" --lib
cp "$CRATE_DIR/target/$TARGET/$PROFILE/libsnifleaf_core.a" "$OUT_LIB"
echo "Built library: $OUT_LIB"
