# Tbilisi AutoConnect for iOS

Native Swift / SwiftUI port of Android AutoConnect v1.7. iOS 16+, no third-party runtime dependencies. Bundle identifier: ge.usltd.autoconnect.ios.

## Build

Open AutoConnect.xcodeproj in Xcode, choose your development team, enable Access WiFi Information, and run on a physical iPhone. The provisioning profile must authorize the Wi-Fi information entitlement. Enable precise location access when requested, and local network access if prompted. Join the target open Wi-Fi through Settings. Keep the Home tab visible.

Run `swift test` to test the platform-independent adapter registry. GitHub Actions also builds an unsigned device application. The artifact is not a signed, installable IPA.

## Supported portals

- Cambium cnPilot e600 (POST) and XV2-23T (GET): detected from the current redirect and page contract, with the original portal button and timing. No fixed AP address, model or credentials.
- Cisco WLC: recognize the redirect; use system sign-in until a complete successful capture is available.
- Unknown: system sign-in.

The Android readiness checks (button, sessionReady, waitThenConnect, afterBrandTransition, vendor and timer) are preserved for normal login. The Android foreground service, process network binding, boot receiver, background virtual display and FAST timer modifications are intentionally not ported.

## Limitations

iOS public APIs do not expose Android-style captive/validated network capabilities or process-wide Wi-Fi binding. The initial browser request and separate HTTPS verification disallow cellular access, but WebKit's entire page session cannot be bound to a specific interface through public APIs. On first device tests, turn off cellular data and VPN to eliminate ambiguity. The app cancels attempts when the foreground Home tab is left and checks the SSID/BSSID before clicking and before accepting HTTPS verification. A portal HTTP 400 or a portal-reported success is not conclusive by itself.

Background hotspot authentication would require Apple's special hotspot-helper entitlement. No private APIs or artificial background modes are used.

Logs are stored locally with bounded rotation. The screen shows the last 500 lines; Save exports both retained files. URLs are redacted by default; enabling full URLs may expose session information, so share such logs privately. No captured logs, credentials or signing material are committed.

## Version 0.1.1

Aligned the initial iOS port with the uploaded Android v1.7 LoginEngine: use the actual page button variable rather than an assumed DOM ID, retain the original timing, and log portal status and elapsed time until independent HTTPS verification. Swift core tests and CI are included; device behavior remains unverified.
