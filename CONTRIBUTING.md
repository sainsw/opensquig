# Contributing to OpenSquig

Thanks for helping. Bug reports, measurements know-how, DSP fixes and UI polish are all welcome.

## Getting started

1. Install Xcode 16+ and XcodeGen: `brew install xcodegen`
2. Run `xcodegen generate`, then `open OpenSquig.xcodeproj`
3. Run the core tests: `swift test` (also works on Linux)

`OpenSquig.xcodeproj` is generated from `project.yml` and git ignores it. Add new files under `App/Sources` and run `xcodegen generate` again.

## Where things go

- **DSP, maths, file formats** go in `Sources/OpenSquigCore`, with tests. Keep this module free of Apple-only frameworks (no AppKit, SwiftUI, CoreAudio) so CI can test it on Linux.
- **Core Audio** goes in `App/Sources/Audio`. Nothing on the render path may allocate, lock (except `try`), or call into Objective-C.
- **UI** goes in `App/Sources/Views`.

## Pull requests

- Keep each PR to one change. Explain *why*, and how you tested it, including what you listened to for audio changes.
- `swift test` must pass. CI also builds the app on macOS.
- Follow the existing style: Swift API Design Guidelines, 4-space indent, and doc comments on public core API.
- Don't commit measurement data. It belongs to the people who measured it; fetch it at runtime instead.

## Reporting bugs

Please include your macOS version, Mac model, output device, and steps to reproduce. For audio glitches, say what was playing and at what sample rate (Audio MIDI Setup shows it).

## Code of conduct

This project follows the [Contributor Covenant 2.1](https://www.contributor-covenant.org/version/2/1/code_of_conduct/). Be kind. Report problems to the maintainer via a private GitHub security advisory or the email on their profile.
