# OpenSquig

[![CI](https://github.com/sainsw/opensquig/actions/workflows/ci.yml/badge.svg)](https://github.com/sainsw/opensquig/actions/workflows/ci.yml)

**A free, open-source, native macOS headphone EQ.** See your headphones' frequency response against a target, fit a parametric EQ automatically, tweak it by ear, and apply it to all system audio.

Built with Swift and SwiftUI. MIT licensed.

> Status: **early development (v0.1)**. The core DSP is tested; the app builds in CI but hasn't had much real-world listening yet. Bug reports are welcome.

## Features

- **System-wide EQ**: uses a Core Audio process tap (macOS 14.2+), so no virtual audio driver or kernel extension is needed. 64-bit floating-point processing.
- **Unlimited parametric filters**: peak, low/high shelf and low/high pass. Each filter can apply to both ears or just one.
- **Headphone database**: search thousands of measurements from the [AutoEq](https://github.com/jaakkopasanen/AutoEq) project. They're downloaded on demand; OpenSquig ships no measurement data.
- **Targets**: Harman, diffuse-field and other AutoEq targets, the measurement rig's own target, or your own file. You can adjust any target with tilt, bass, ear-gain and treble controls.
- **Auto-EQ**: fits filters to the target. You choose the filter count, frequency range, Q range and boost/cut limits, and can fit each ear separately.
- **Tilt**: dB/octave tilt with an optional flat midrange. It's built from cascaded shelves, so it exports to any EQ.
- **A/B comparison**: bypass is loudness-matched using K-weighting, A-weighting or no weighting.
- **Tone generator**: sine or pink noise (full range, 1 octave or ⅓ octave), sent to the left ear, right ear or both, and played through the EQ.
- **Graph**: log-frequency response plot with normalisation (default 630 Hz ± 2 octaves), fractional-octave smoothing, Y zoom from ±5 to ±60 dB, separate L/R curves, and PNG export at 1080p or 4K.
- **Import**: Equalizer APO / AutoEq ParametricEQ presets, plus measurements and targets as CSV/TXT (AutoEq, squig.link/CrinGraph, REW). Left and right ears can be imported as separate files.
- **Export**: Equalizer APO ParametricEQ, GraphicEQ (Wavelet), JSON presets, and stereo convolution WAV at 44.1, 48 or 96 kHz for Roon, foobar2000, CamillaDSP and others.

See [ROADMAP.md](ROADMAP.md) for what's next.

## Requirements

- macOS 14.2 or later (Apple silicon or Intel)
- Building: Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen)

## Build and run

```sh
brew install xcodegen
git clone https://github.com/sainsw/opensquig.git
cd opensquig
xcodegen generate
open OpenSquig.xcodeproj   # then ⌘R
```

The first time you turn on **System EQ**, macOS asks for *System Audio Recording* permission. If you denied it, enable OpenSquig under System Settings › Privacy & Security › Screen & System Audio Recording.

## Nightly builds

Every night at 03:17 UTC, if `main` has changed, CI publishes a build as the [**nightly** pre-release](https://github.com/sainsw/opensquig/releases/tag/nightly). The download link stays the same:

https://github.com/sainsw/opensquig/releases/download/nightly/OpenSquig-nightly.zip

Nightlies aren't signed or notarised yet, so macOS blocks the first launch. To allow it, use whichever applies:

- **macOS 15 or later:** open the app once and dismiss the warning. Then go to System Settings › Privacy & Security, click **Open Anyway**, and enter your password.
- **macOS 14:** right-click OpenSquig.app and choose **Open**.
- **Any version:** run `xattr -dr com.apple.quarantine OpenSquig.app` in Terminal.

Apps you build yourself in Xcode don't hit this, because they aren't quarantined.

## Project layout

| Path | What |
| --- | --- |
| `Sources/OpenSquigCore` | Pure Swift DSP and formats: biquads, curves, auto-EQ, tilt, loudness, file formats, real-time pipeline. No Apple-only frameworks, so it also builds and tests on Linux. |
| `Tests/OpenSquigCoreTests` | Unit tests for the core (`swift test`). |
| `App/Sources/Audio` | Core Audio process tap, aggregate device and IO proc. |
| `App/Sources/Model` | App state, persistence, downloads, import/export. |
| `App/Sources/Views` | SwiftUI views and Swift Charts graph. |
| `project.yml` | XcodeGen spec. The `.xcodeproj` is generated, not committed. |

## How the system-wide EQ works

1. A global stereo `CATapDescription` captures every other app's audio and mutes the original.
2. A private aggregate device joins that tap (input) to your output device (output), with drift compensation.
3. An IO proc runs the EQ cascade (transposed direct form II biquads in `Double`), preamp, volume and tone generator, then writes to the output.

Turn System EQ off and audio goes straight to your device again.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Issues and PRs are welcome, especially from people who know Core Audio or measure headphones.

## Credits and data

- Measurement data and targets come from the [AutoEq](https://github.com/jaakkopasanen/AutoEq) project (MIT) and the reviewers it credits: oratory1990, crinacle, Rtings, Innerfidelity and others. Please credit them when you share results.
- Biquad designs follow Robert Bristow-Johnson's *Audio EQ Cookbook*.
- K-weighting follows ITU-R BS.1770; A-weighting follows IEC 61672.

OpenSquig is an independent project. It isn't affiliated with Headphones.com, GraphWorks, squig.link or AutoEq.
