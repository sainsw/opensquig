# Roadmap

OpenSquig aims to match the features of commercial headphone EQ apps such as
GraphWorks EQ, as a free and native macOS app. This file tracks that.

Legend: ✅ done · 🟡 partial · ⬜ not started

## Feature parity

| Area | Feature | Status | Notes |
| --- | --- | --- | --- |
| Audio | System-wide EQ without a driver | ✅ | Core Audio process tap + private aggregate device |
| Audio | 64-bit float processing | ✅ | `Double` biquad state and coefficients |
| Audio | Output device selection | ✅ | |
| Audio | Follow default output device changes | ⬜ | Listen for `kAudioHardwarePropertyDefaultOutputDevice` |
| Audio | Bit-perfect / exclusive (hog) mode | ⬜ | |
| Audio | Automatic sample-rate switching to match the source | ⬜ | Incl. Apple Music |
| Audio | Upsampling | ⬜ | |
| Audio | Load a convolution WAV (FIR) | ⬜ | Mono and stereo |
| Audio | Volume keys control app volume | ⬜ | |
| Audio | Polarity inversion | ✅ | |
| Audio | Run in menu bar / at login | ⬜ | `MenuBarExtra` + `SMAppService` |
| EQ | Unlimited peak / shelf / pass filters | ✅ | |
| EQ | Per-ear filters | ✅ | |
| EQ | Preamp with auto-calculation | ✅ | |
| EQ | Tilt (dB/oct) with midrange exclusion | ✅ | Exported as cascaded shelves |
| EQ | Drag filter handles on the graph | ⬜ | |
| Auto-EQ | Parametric fit to target | ✅ | Greedy seeding + coordinate descent |
| Auto-EQ | Correct to 1 kHz by default, configurable | ✅ | |
| Auto-EQ | Per-ear (stereo) fit | ✅ | |
| Auto-EQ | "Precise" mode (FIR convolution) | ⬜ | Needs the convolution engine |
| Auto-EQ | Fit to preference bounds instead of a single target | ⬜ | |
| Targets | Built-in targets (Harman, DF, …) | ✅ | Downloaded from AutoEq |
| Targets | Import custom targets | ✅ | |
| Targets | Tilt / bass / treble / ear-gain adjustments | ✅ | |
| Targets | HRTF compensation for imported targets | ⬜ | |
| Measurements | Searchable headphone database | ✅ | AutoEq index, about 8,800 entries |
| Measurements | Import CSV/TXT, separate L/R files | ✅ | |
| Graph | Log graph, normalisation, smoothing, Y zoom | ✅ | |
| Graph | L/R traces | ✅ | |
| Graph | Percentile / difference trace modes | ⬜ | Needs multi-sample data |
| Graph | PNG export, 1080p and 4K | ✅ | |
| A/B | Loudness-matched bypass (K, A, unweighted) | ✅ | |
| A/B | Fenton-Lee weighting | ⬜ | |
| Tone generator | Sine / pink noise, octave and ⅓ octave bands, L/R/both | ✅ | Plays through the EQ |
| Presets | Local presets | ✅ | `~/Library/Application Support/OpenSquig` |
| Presets | Sync across Macs | ⬜ | iCloud Drive folder or CloudKit |
| Export | Equalizer APO, GraphicEQ, JSON, convolution WAV | ✅ | |

## Engineering

- ⬜ Signed and notarised releases (GitHub Releases + Sparkle updates)
- ⬜ Unit tests for the app model (needs an audio engine protocol to mock)
- ⬜ Real-time safety: avoid ARC traffic on the audio thread when configs swap
- ⬜ Localisation
- ⬜ App icon
