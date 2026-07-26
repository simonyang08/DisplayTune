# DisplayTune Camera for iPhone

This companion app is the optional third stage of DisplayTune's camera-assisted
display matching workflow.

## Requirements

- iPhone running iOS 16 or later.
- A Mac running the matching DisplayTune source version.
- Both devices on the same local network with Bluetooth enabled.
- Full Xcode for device signing and installation.

TrueDepth is used when available. Other iPhones fall back to the front wide-angle
camera and continue without depth measurements.

## Build and install

1. Open `DisplayTuneCamera.xcodeproj` in Xcode.
2. Select the `DisplayTuneCamera` target.
3. In **Signing & Capabilities**, choose your development team and change the
   bundle identifier if necessary.
4. Connect the iPhone and run the app on the physical device.
5. In the macOS DisplayTune calibration window, open **iPhone 摄像头**, choose
   **iPhone TrueDepth 配套应用**, and start the Mac pairing service.
6. Select the Mac in the iPhone app and enter the six-digit code shown on the Mac.

The app does not save camera images. It computes center-region RGB, noise,
clipping and optional depth locally, then sends those numeric samples through an
encrypted MultipeerConnectivity session.

This is an assisted relative-matching tool, not a measurement-grade colorimeter.
