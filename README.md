# XCombiner

Native macOS control layer over the Claude Code CLI.

## Requirements

- macOS 14 or later, Apple silicon first
- Xcode 16 or later
- Claude Code CLI installed by the user
- For local Debug builds: Node.js 18.14 or later on PATH, `/opt/homebrew/bin/node`, or `/usr/local/bin/node`
- Release builds bundle Node.js 22.19.0

## Setup

```bash
cd Helper
npm install --omit=optional
```

Open `XCombiner.xcodeproj` and run the XCombiner scheme. The first build downloads SwiftTerm 1.99.6 for the Terminal tab and HighlighterSwift 4.0.0 for chat code and diffs. If Xcode asks to trust the SwiftTerm build plugin, allow it.

The helper uses the installed `claude` binary. It does not bundle the SDK's optional Claude binary.

## Tests

```bash
xcodebuild -project XCombiner.xcodeproj -scheme XCombiner -destination 'platform=macOS,arch=arm64' -skipPackagePluginValidation test
```

## Release

The app ships outside the Mac App Store as a Developer ID signed, Hardened Runtime, notarized `.dmg`. App Sandbox stays off.

```bash
export XCOMBINER_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
export XCOMBINER_NOTARY_PROFILE="xcombiner-notary"
./Scripts/release.sh
```

Store notary credentials once with `xcrun notarytool store-credentials`. Without those values the script still writes an ad-hoc signed `.dmg` under `build/release/`.

