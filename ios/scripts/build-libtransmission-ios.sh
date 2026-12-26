#!/usr/bin/env bash
set -euo pipefail

# Builds upstream libtransmission and its vendored third-party libraries as an
# XCFramework targeting iOS 27 (iphoneos arm64 + iphonesimulator arm64).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$IOS_DIR/.." && pwd)"
BUILD_ROOT="$IOS_DIR/.build-libtransmission"
VENDOR_DIR="$IOS_DIR/Vendor"
XCFRAMEWORK_PATH="$VENDOR_DIR/LibTransmission.xcframework"
DEPLOYMENT_TARGET="${IOS_DEPLOYMENT_TARGET:-27.0}"
BUILD_TYPE="${CMAKE_BUILD_TYPE:-Release}"
JOBS="$(sysctl -n hw.ncpu)"

build_slice() {
    local slice_name="$1"
    local sdk_name="$2"
    local arch="$3"

    local sdk_path
    sdk_path="$(xcrun --sdk "$sdk_name" --show-sdk-path)"
    local slice_build_dir="$BUILD_ROOT/$slice_name"
    local slice_out_dir="$BUILD_ROOT/out-$slice_name"
    local headers_dir="$slice_out_dir/include"

    echo "==> Configuring libtransmission for $slice_name ($sdk_name / $arch / iOS $DEPLOYMENT_TARGET)..."
    mkdir -p "$slice_build_dir" "$slice_out_dir" "$headers_dir"

    cmake -S "$REPO_ROOT" -B "$slice_build_dir" -G Ninja \
        -DCMAKE_SYSTEM_NAME=iOS \
        -DCMAKE_OSX_SYSROOT="$sdk_path" \
        -DCMAKE_OSX_ARCHITECTURES="$arch" \
        -DCMAKE_OSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET" \
        -DCMAKE_BUILD_TYPE="$BUILD_TYPE" \
        -DCMAKE_MACOSX_BUNDLE=OFF \
        -DCMAKE_C_FLAGS="-I$IOS_DIR/shims/include" \
        -DWITH_CRYPTO=ccrypto \
        -DWITH_WEB=nsurlsession \
        -DUSE_SYSTEM_DEFAULT=OFF \
        -DENABLE_DAEMON=OFF \
        -DENABLE_GTK=OFF \
        -DENABLE_QT=OFF \
        -DENABLE_MAC=OFF \
        -DENABLE_UTILS=OFF \
        -DENABLE_CLI=OFF \
        -DENABLE_TESTS=OFF \
        -DENABLE_NLS=OFF \
        -DINSTALL_DOC=OFF \
        -DINSTALL_WEB=OFF \
        -DENABLE_UTP=ON \
        -DWITH_KQUEUE=ON

    echo "==> Building libtransmission ($slice_name)..."
    cmake --build "$slice_build_dir" --target transmission -j "$JOBS"

    echo "==> Combining static libraries for $slice_name..."
    local -a archives=()
    while IFS= read -r archive; do
        archives+=("$archive")
    done < <(find "$slice_build_dir" -name '*.a' ! -path '*CMakeFiles*' ! -path '*/src/_*-build/*' | sort)

    if [[ ${#archives[@]} -eq 0 ]]; then
        echo "ERROR: No static archives produced in $slice_build_dir" >&2
        exit 1
    fi

    echo "Merging ${#archives[@]} static archives:"
    printf '  %s\n' "${archives[@]}"
    libtool -static -o "$slice_out_dir/libtransmission_all.a" "${archives[@]}"

    echo "==> Staging headers for $slice_name..."
    rm -rf "$headers_dir"
    mkdir -p "$headers_dir/libtransmission"
    cp "$REPO_ROOT"/libtransmission/*.h "$headers_dir/libtransmission/"
    cp "$slice_build_dir/libtransmission/version.h" "$headers_dir/libtransmission/version.h"

    # Public transitive header-only / C headers required by libtransmission public headers
    mkdir -p "$headers_dir/fmt" "$headers_dir/sigslot" "$headers_dir/small" "$headers_dir/event2" "$headers_dir/wide-integer"
    cp -R "$REPO_ROOT/third-party/fmt/include/fmt/." "$headers_dir/fmt/"
    cp -R "$REPO_ROOT/third-party/sigslot/include/sigslot/." "$headers_dir/sigslot/"
    cp -R "$REPO_ROOT/third-party/small/include/small/." "$headers_dir/small/"
    cp -R "$REPO_ROOT/third-party/libevent/include/event2/." "$headers_dir/event2/"
    if [[ -d "$slice_build_dir/third-party/libevent.bld/include/event2" ]]; then
        cp -R "$slice_build_dir/third-party/libevent.bld/include/event2/." "$headers_dir/event2/"
    fi
    if [[ -d "$REPO_ROOT/third-party/wide-integer/math" ]]; then
        cp -R "$REPO_ROOT/third-party/wide-integer/math" "$headers_dir/"
    fi
}

build_slice "iphonesimulator-arm64" "iphonesimulator" "arm64"
build_slice "iphoneos-arm64" "iphoneos" "arm64"

echo "==> Creating LibTransmission.xcframework..."
mkdir -p "$VENDOR_DIR"
rm -rf "$XCFRAMEWORK_PATH"
xcodebuild -create-xcframework \
    -library "$BUILD_ROOT/out-iphonesimulator-arm64/libtransmission_all.a" \
    -headers "$BUILD_ROOT/out-iphonesimulator-arm64/include" \
    -library "$BUILD_ROOT/out-iphoneos-arm64/libtransmission_all.a" \
    -headers "$BUILD_ROOT/out-iphoneos-arm64/include" \
    -output "$XCFRAMEWORK_PATH"

echo "==> Built $XCFRAMEWORK_PATH successfully!"
