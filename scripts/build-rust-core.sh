#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
CRATE_DIR="$ROOT_DIR/snifleaf-core"
OUT_DIR="$CRATE_DIR/build/macos"
OUT_LIB="$OUT_DIR/libsnifleaf_core.a"

PROFILE="release"
IF_NEEDED=0
UNIVERSAL=0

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

if ! command -v cargo >/dev/null 2>&1; then
  echo "error: cargo not found on PATH ($PATH). Install Rust via https://rustup.rs" >&2
  exit 1
fi

if [ "$IF_NEEDED" -eq 1 ] && [ -f "$OUT_LIB" ]; then
  NEWEST_SRC="$(find "$CRATE_DIR/src" "$CRATE_DIR/Cargo.toml" "$CRATE_DIR/Cargo.lock" -type f -newer "$OUT_LIB" 2>/dev/null | head -n 1 || true)"
  if [ -z "$NEWEST_SRC" ]; then
    echo "snifleaf-core static library is up to date: $OUT_LIB"
    exit 0
  fi
fi

mkdir -p "$OUT_DIR"

CARGO_FLAGS=()
if [ "$PROFILE" = "release" ]; then
  CARGO_FLAGS+=(--release)
fi

HOST_ARCH="$(uname -m)"
if [ "$HOST_ARCH" = "arm64" ]; then
  HOST_TARGET="aarch64-apple-darwin"
else
  HOST_TARGET="x86_64-apple-darwin"
fi

if [ "$UNIVERSAL" -eq 1 ] && command -v rustup >/dev/null 2>&1; then
  INSTALLED="$(rustup target list --installed || true)"
  if echo "$INSTALLED" | grep -q "aarch64-apple-darwin" && echo "$INSTALLED" | grep -q "x86_64-apple-darwin"; then
    echo "Building universal snifleaf-core ($PROFILE: arm64 + x86_64)..."
    cargo build --manifest-path "$CRATE_DIR/Cargo.toml" "${CARGO_FLAGS[@]}" --target aarch64-apple-darwin --lib
    cargo build --manifest-path "$CRATE_DIR/Cargo.toml" "${CARGO_FLAGS[@]}" --target x86_64-apple-darwin --lib
    lipo -create       "$CRATE_DIR/target/aarch64-apple-darwin/$PROFILE/libsnifleaf_core.a"       "$CRATE_DIR/target/x86_64-apple-darwin/$PROFILE/libsnifleaf_core.a"       -output "$OUT_LIB"
    echo "Built universal library: $OUT_LIB"
    exit 0
  fi
fi

echo "Building snifleaf-core ($PROFILE: $HOST_TARGET)..."
cargo build --manifest-path "$CRATE_DIR/Cargo.toml" "${CARGO_FLAGS[@]}" --target "$HOST_TARGET" --lib
cp "$CRATE_DIR/target/$HOST_TARGET/$PROFILE/libsnifleaf_core.a" "$OUT_LIB"
echo "Built library: $OUT_LIB"
