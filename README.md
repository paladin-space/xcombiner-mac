# XCombiner

Native macOS control layer over the Claude Code CLI.

## Requirements

- macOS 14 or later, Apple silicon first
- Xcode 16 or later
- Node.js 18.14 or later on PATH, `/opt/homebrew/bin/node`, or `/usr/local/bin/node`
- Claude Code CLI installed by the user

## Setup

```bash
cd Helper
npm install --omit=optional
```

Open `XCombiner.xcodeproj` and run the XCombiner scheme.

The helper uses the installed `claude` binary. It does not bundle the SDK's optional Claude binary.

## Tests

```bash
xcodebuild -project XCombiner.xcodeproj -scheme XCombiner -destination 'platform=macOS' test
```
