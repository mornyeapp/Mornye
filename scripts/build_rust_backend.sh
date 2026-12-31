#!/usr/bin/env bash
# Stage Rust libraries and UniFFI bindings for the Rust backend, the app's only backend.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
RUST_BACKEND_DIR="$PROJECT_DIR/rust_backend"
PLATFORM="${1:-host}"

case "$PLATFORM" in
  host|android|ios|desktop) ;;
  *) echo "Usage: bash scripts/build_rust_backend.sh [host|android|ios|desktop]" >&2; exit 1 ;;
esac

if [[ "$PLATFORM" == "android" ]]; then
  ANDROID_ABIS_RAW="${MORNYE_RUST_ANDROID_ABIS-arm64-v8a,armeabi-v7a}"
  case "$ANDROID_ABIS_RAW" in
    arm64-v8a|armeabi-v7a|arm64-v8a,armeabi-v7a|armeabi-v7a,arm64-v8a) ;;
    *)
      echo "Error: MORNYE_RUST_ANDROID_ABIS must contain arm64-v8a and/or armeabi-v7a, comma-separated without spaces or duplicates." >&2
      exit 1
      ;;
  esac
  IFS=',' read -r -a ANDROID_ABIS <<< "$ANDROID_ABIS_RAW"
fi

cd "$RUST_BACKEND_DIR"
export CARGO_TARGET_DIR="$RUST_BACKEND_DIR/target"
# Trim unused subsystems from the bundled SQLite on every platform, while
# preserving FTS5/trigram, JSON1, WAL, and triggers.
BUNDLED_SQLITE_FLAGS="-USQLITE_ENABLE_FTS3 -USQLITE_ENABLE_FTS3_PARENTHESIS -USQLITE_ENABLE_RTREE -USQLITE_ENABLE_MATH_FUNCTIONS -DSQLITE_OMIT_LOAD_EXTENSION -DSQLITE_OMIT_DEPRECATED -DSQLITE_OMIT_UTF16 -DSQLITE_OMIT_GET_TABLE -DSQLITE_OMIT_SHARED_CACHE -DSQLITE_OMIT_COMPLETE -DSQLITE_OMIT_TCL_VARIABLE"
export LIBSQLITE3_FLAGS="${LIBSQLITE3_FLAGS:-} $BUNDLED_SQLITE_FLAGS"
# AES 0.9 detects ARM64 AES at runtime and retains the software fallback;
# do not force target-feature=+aes on Android.

# Desktop: the C ABI library loaded by dart:ffi (crates/desktop). It needs no
# UniFFI bindings. Output: target/desktop/<os>/libmornye_desktop.{dylib,so}.
# The macOS app embeds it from an Xcode build phase
# (scripts/embed_rust_backend_macos.sh); linux/CMakeLists.txt installs it.
#
# Windows is built by the PowerShell companion script
# scripts/build_rust_backend_windows.ps1 (cargo build of mornye-desktop for
# x86_64-pc-windows-msvc, or aarch64-pc-windows-msvc with -Target, staged as
# target\desktop\windows\mornye_desktop.dll for windows/CMakeLists.txt).
if [[ "$PLATFORM" == "desktop" ]]; then
  case "$(uname -s)" in
    Darwin)
      # Same default as the host build. The Flutter macOS runner's deployment
      # target must not be older than this.
      export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-11.0}"
      # C dependencies (ring) need the SDK headers. Inside Xcode, `cc` is the
      # toolchain clang rather than the /usr/bin shim, which finds no SDK on
      # its own; naming it here also keeps Xcode and command line builds on
      # one Cargo cache.
      export SDKROOT="${SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}"
      MACOS_ARCH="${MORNYE_MACOS_ARCH:-universal}"
      case "$MACOS_ARCH" in
        arm64) MACOS_TARGETS=(aarch64-apple-darwin) ;;
        x86_64|x64) MACOS_TARGETS=(x86_64-apple-darwin) ;;
        universal) MACOS_TARGETS=(aarch64-apple-darwin x86_64-apple-darwin) ;;
        *)
          echo "Error: MORNYE_MACOS_ARCH must be arm64, x86_64, x64, or universal." >&2
          exit 1
          ;;
      esac
      DESKTOP_DIR="$CARGO_TARGET_DIR/desktop/macos"
      export CFLAGS_aarch64_apple_darwin="${CFLAGS_aarch64_apple_darwin:-} -fvisibility=hidden"
      export CFLAGS_x86_64_apple_darwin="${CFLAGS_x86_64_apple_darwin:-} -fvisibility=hidden"
      rustup target add "${MACOS_TARGETS[@]}"
      for target in "${MACOS_TARGETS[@]}"; do
        cargo rustc --locked --release -p mornye-desktop --lib --target "$target" -- \
          -C link-arg=-Wl,-dead_strip
      done
      mkdir -p "$DESKTOP_DIR"
      if [[ "${#MACOS_TARGETS[@]}" -eq 1 ]]; then
        cp "$CARGO_TARGET_DIR/${MACOS_TARGETS[0]}/release/libmornye_desktop.dylib" \
          "$DESKTOP_DIR/libmornye_desktop.dylib"
      else
        xcrun lipo -create \
          "$CARGO_TARGET_DIR/aarch64-apple-darwin/release/libmornye_desktop.dylib" \
          "$CARGO_TARGET_DIR/x86_64-apple-darwin/release/libmornye_desktop.dylib" \
          -output "$DESKTOP_DIR/libmornye_desktop.dylib"
      fi
      # Load by rpath from the app bundle's Frameworks directory.
      install_name_tool -id "@rpath/libmornye_desktop.dylib" \
        "$DESKTOP_DIR/libmornye_desktop.dylib"
      # Strip local symbols from the shipped dylib before ad hoc signing.
      xcrun strip -x "$DESKTOP_DIR/libmornye_desktop.dylib"
      # install_name_tool and strip drop the linker's ad hoc signature, and
      # arm64 refuses unsigned code. The app build re-signs with its identity.
      codesign --force --sign - "$DESKTOP_DIR/libmornye_desktop.dylib"
      ;;
    Linux)
      DESKTOP_DIR="$CARGO_TARGET_DIR/desktop/linux"
      export CFLAGS="${CFLAGS:-} -fvisibility=hidden"
      cargo rustc --locked --release -p mornye-desktop --lib -- \
        -C link-arg=-Wl,--gc-sections \
        -C link-arg=-Wl,-O2
      mkdir -p "$DESKTOP_DIR"
      cp "$CARGO_TARGET_DIR/release/libmornye_desktop.so" "$DESKTOP_DIR/"
      strip --strip-unneeded "$DESKTOP_DIR/libmornye_desktop.so"
      ;;
    *) echo "Error: use macOS or Linux for desktop builds (Windows: scripts/build_rust_backend_windows.ps1)." >&2; exit 1 ;;
  esac
  echo "Rust desktop library is staged in $DESKTOP_DIR."
  exit 0
fi

case "$(uname -s)" in
  Darwin)
    HOST_LIBRARY="$CARGO_TARGET_DIR/release/libmornye_mobile.dylib"
    # Keep cc-rs (QuickJS) and Rust compatible with the Swift host executable.
    export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-11.0}"
    ;;
  Linux) HOST_LIBRARY="$CARGO_TARGET_DIR/release/libmornye_mobile.so" ;;
  *) echo "Error: use macOS or Linux for this build script." >&2; exit 1 ;;
esac

# Build separately from bindgen so CLI and cargo-metadata features are not
# enabled in the shipped library through Cargo's workspace feature unification.
cargo build --locked --release -p mornye-mobile
# Bindgen discovers each crate's uniffi.toml through Cargo metadata.
for language in kotlin swift; do
  cargo run --locked -p mornye-bindgen -- generate \
    --library "$HOST_LIBRARY" \
    --language "$language" \
    --out-dir "$CARGO_TARGET_DIR/bindings/$language" \
    --no-format
done

if [[ "$PLATFORM" == "android" ]]; then
  if [[ -z "${ANDROID_NDK_HOME:-}" ]]; then
    echo "Error: set ANDROID_NDK_HOME to Android NDK 30.0.16248370." >&2
    exit 1
  fi
  case "$(uname -s)" in
    Darwin) NDK_HOST="darwin-x86_64" ;;
    Linux) NDK_HOST="linux-x86_64" ;;
  esac
  NDK_BIN="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/$NDK_HOST/bin"
  NDK_SYSROOT="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/$NDK_HOST/sysroot"

  ANDROID_TARGETS=()
  ANDROID_LINKERS=()
  for ABI in "${ANDROID_ABIS[@]}"; do
    case "$ABI" in
      arm64-v8a)
        ANDROID_TARGETS+=(aarch64-linux-android)
        ANDROID_LINKERS+=("$NDK_BIN/aarch64-linux-android24-clang")
        # QuickJS is compiled C. Configure cc-rs and libclang for the same
        # target/API as Rust; the host SDK cannot supply Android headers or
        # ABI layouts.
        export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$NDK_BIN/aarch64-linux-android24-clang"
        export CC_aarch64_linux_android="$CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER"
        export AR_aarch64_linux_android="$NDK_BIN/llvm-ar"
        export BINDGEN_EXTRA_CLANG_ARGS_aarch64_linux_android="--sysroot=\"$NDK_SYSROOT\" --target=aarch64-linux-android24"
        ;;
      armeabi-v7a)
        ANDROID_TARGETS+=(armv7-linux-androideabi)
        ANDROID_LINKERS+=("$NDK_BIN/armv7a-linux-androideabi24-clang")
        export CARGO_TARGET_ARMV7_LINUX_ANDROIDEABI_LINKER="$NDK_BIN/armv7a-linux-androideabi24-clang"
        export CC_armv7_linux_androideabi="$CARGO_TARGET_ARMV7_LINUX_ANDROIDEABI_LINKER"
        export AR_armv7_linux_androideabi="$NDK_BIN/llvm-ar"
        export BINDGEN_EXTRA_CLANG_ARGS_armv7_linux_androideabi="--sysroot=\"$NDK_SYSROOT\" --target=armv7a-linux-androideabi24"
        # The NDK compiles C with NEON by default, Rust does not. Lyrics word
        # by word (vendor/tinyasr) has NEON code for these phones.
        export CARGO_TARGET_ARMV7_LINUX_ANDROIDEABI_RUSTFLAGS="-C target-feature=+neon"
        ;;
    esac
  done

  for linker in "${ANDROID_LINKERS[@]}"; do
    if [[ ! -x "$linker" ]]; then
      echo "Error: Android API 24 linker was not found: $linker" >&2
      exit 1
    fi
  done

  rustup target add "${ANDROID_TARGETS[@]}"
  # No -O flag here: C code takes its level from the Cargo profile of its crate.
  export CFLAGS_aarch64_linux_android="${CFLAGS_aarch64_linux_android:-} -fvisibility=hidden -ffunction-sections -fdata-sections"
  export CFLAGS_armv7_linux_androideabi="${CFLAGS_armv7_linux_androideabi:-} -fvisibility=hidden -ffunction-sections -fdata-sections"
  # Align ELF segments for 16 KB pages, pack relocations (Android API 23+),
  # and fold identical functions whose addresses are not significant.
  # Keep APS2 rather than RELR, which requires API 28; our minimum is API 24.
  for target in "${ANDROID_TARGETS[@]}"; do
    cargo rustc --locked --release -p mornye-mobile --lib --target "$target" -- \
      -C link-arg=-Wl,-z,max-page-size=16384 \
      -C link-arg=-Wl,--pack-dyn-relocs=android \
      -C link-arg=-Wl,--icf=safe
    case "$target" in
      aarch64-linux-android) ABI="arm64-v8a" ;;
      armv7-linux-androideabi) ABI="armeabi-v7a" ;;
    esac
    mkdir -p "$CARGO_TARGET_DIR/android/jniLibs/$ABI"
    cp "$CARGO_TARGET_DIR/$target/release/libmornye_mobile.so" \
      "$CARGO_TARGET_DIR/android/jniLibs/$ABI/"
  done
elif [[ "$PLATFORM" == "ios" ]]; then
  if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "Error: iOS builds require macOS and Xcode." >&2
    exit 1
  fi
  rustup target add aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios
  export IPHONEOS_DEPLOYMENT_TARGET=15.0
  # Cargo can reuse objects from a newer iOS when only the deployment target changes.
  IOS_TARGET_DIR="$CARGO_TARGET_DIR/ios-$IPHONEOS_DEPLOYMENT_TARGET"
  export CFLAGS_aarch64_apple_ios="${CFLAGS_aarch64_apple_ios:-} -fvisibility=hidden"
  export CFLAGS_aarch64_apple_ios_sim="${CFLAGS_aarch64_apple_ios_sim:-} -fvisibility=hidden"
  export CFLAGS_x86_64_apple_ios="${CFLAGS_x86_64_apple_ios:-} -fvisibility=hidden"
  IOS_SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
  SIMULATOR_SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"
  export BINDGEN_EXTRA_CLANG_ARGS_aarch64_apple_ios="-isysroot \"$IOS_SDK\" --target=arm64-apple-ios${IPHONEOS_DEPLOYMENT_TARGET}"
  export BINDGEN_EXTRA_CLANG_ARGS_aarch64_apple_ios_sim="-isysroot \"$SIMULATOR_SDK\" --target=arm64-apple-ios${IPHONEOS_DEPLOYMENT_TARGET}-simulator"
  export BINDGEN_EXTRA_CLANG_ARGS_x86_64_apple_ios="-isysroot \"$SIMULATOR_SDK\" --target=x86_64-apple-ios${IPHONEOS_DEPLOYMENT_TARGET}-simulator"
  for target in aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios; do
    cargo build --locked --release -p mornye-mobile --target "$target" --target-dir "$IOS_TARGET_DIR"
  done
  HEADERS_DIR="$CARGO_TARGET_DIR/ios/headers"
  FRAMEWORK_DIR="$CARGO_TARGET_DIR/ios/MornyeBackendFFI.xcframework"
  SIMULATOR_LIBRARY="$CARGO_TARGET_DIR/ios/simulator/libmornye_mobile.a"
  mkdir -p "$HEADERS_DIR" "$(dirname "$SIMULATOR_LIBRARY")"
  cp "$CARGO_TARGET_DIR/bindings/swift/MornyeBackendFFI.h" "$HEADERS_DIR/"
  cp "$CARGO_TARGET_DIR/bindings/swift/MornyeBackendFFI.modulemap" "$HEADERS_DIR/module.modulemap"
  # Flutter/CocoaPods may request both simulator architectures, even on an
  # ARM64 Mac. Supply one universal simulator slice.
  xcrun lipo -create \
    "$IOS_TARGET_DIR/aarch64-apple-ios-sim/release/libmornye_mobile.a" \
    "$IOS_TARGET_DIR/x86_64-apple-ios/release/libmornye_mobile.a" \
    -output "$SIMULATOR_LIBRARY"
  # xcodebuild refuses to overwrite an existing generated XCFramework.
  if [[ -d "$FRAMEWORK_DIR" ]]; then
    rm -rf "$FRAMEWORK_DIR"
  fi
  xcodebuild -create-xcframework \
    -library "$IOS_TARGET_DIR/aarch64-apple-ios/release/libmornye_mobile.a" -headers "$HEADERS_DIR" \
    -library "$SIMULATOR_LIBRARY" -headers "$HEADERS_DIR" \
    -output "$FRAMEWORK_DIR"
  # CocoaPods does not traverse nested symlinks, including a relocated target/.
  # Stage one pod root that Podfile can resolve before scanning its files.
  cp "$CARGO_TARGET_DIR/bindings/swift/MornyeBackend.swift" "$CARGO_TARGET_DIR/ios/"
  cp "$RUST_BACKEND_DIR/MornyeBackend.podspec" "$CARGO_TARGET_DIR/ios/"
  cp "$PROJECT_DIR/LICENSE" "$CARGO_TARGET_DIR/ios/"
fi

echo "Rust $PLATFORM artifacts are staged in $CARGO_TARGET_DIR."
