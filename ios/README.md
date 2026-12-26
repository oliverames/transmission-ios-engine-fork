# Transmission for iOS 27

Native Swift 6 and SwiftUI iOS 27 client powered directly by upstream `libtransmission`.

## Building

1. Cross-compile upstream `libtransmission` and its vendored third-party libraries into `ios/Vendor/LibTransmission.xcframework` (iOS 27 device + simulator):

```bash
./ios/scripts/build-libtransmission-ios.sh
```

2. Generate the Xcode project with XcodeGen:

```bash
cd ios && xcodegen generate
```

3. Open `ios/TransmissioniOS.xcodeproj` in Xcode 27 and build the `Transmission` scheme.

## Architecture

- `libtransmission/web-nsurlsession.mm`: `NSURLSession` implementation of `tr_web` selected automatically by CMake on iOS (`WITH_WEB=nsurlsession`), keeping upstream `libtransmission` intact without requiring `libcurl`.
- `ios/Bridge/`: Thin Objective-C++ bridge (`TRSessionBridge`) wrapping `libtransmission`'s public API.
- `ios/App/`: Swift 6 + SwiftUI iOS 27 Liquid Glass UI with full Mac feature parity, `BGContinuedProcessingTask` background downloads, `ActivityKit` Live Activities, `magnet:` and `.torrent` system handlers, and adaptive iPhone Duo / iPad layouts.
- `ios/Widgets/`: WidgetKit Live Activity extension for Lock Screen and Dynamic Island.
- `ios/Tests/` and `ios/UITests/`: Unit tests exercising live `libtransmission` sessions and XCUITests.
