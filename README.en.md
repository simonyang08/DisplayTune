# DisplayTune

[简体中文](README.md) · [Documentation](docs/index.md) ·
[Compatibility](docs/monitor-compatibility.md) · [Troubleshooting](docs/troubleshooting.md)

DisplayTune is a SwiftUI menu bar utility for macOS 13 and later. It manages external-display
resolutions, DDC/CI hardware controls, ColorSync ICC profiles, visual matching, colorimeter
workflows, and day/night automation.

> **Status: public beta.** Resolution and ICC operations include recovery paths, but DDC/CI
> behavior depends on the monitor, firmware, input, cable, dock, and private macOS interfaces.

![DisplayTune menu](docs/images/displaytune-menu.png)

## Highlights

- Multi-monitor identification using EDID vendor/product IDs, serial numbers, and product names.
- Automatic classification of 1080p, 1440p, 4K, 5K, ultrawide, and high-refresh displays.
- Resolution recommendations based on native pixels, aspect ratio, HiDPI, and refresh rate.
- A 15-second confirmation timer with automatic resolution rollback.
- Independent probing of DDC brightness, contrast, and red/green/blue gain.
- Safe Core Graphics-to-IORegistry DDC mapping; ambiguous multi-monitor mappings are read-only.
- Native-gamut, sRGB, and Display P3 targets.
- Per-display Mac Match, sRGB Target, and Apple Display P3 ICC generation.
- Visual matching against a built-in Mac display or another calibrated reference display.
- Automatic visual search across RGB balance, brightness, and gamma.
- Optional physical colorimeter integration through ArgyllCMS.
- Launch at login, reconnect restore, and day/night schedules.
- An extensible vendor/model strategy catalog with safe generic fallbacks.

## Requirements

- macOS 13 Ventura or later.
- Apple Silicon is hardware-tested. Intel builds are possible, but the DDC path is not yet
  hardware-validated.
- Xcode Command Line Tools and Swift 6 for source builds.
- A DDC/CI-capable monitor and connection path for hardware controls.
- Optional physical colorimeter plus ArgyllCMS for measurement-based calibration.

## Build

```bash
cd DisplayTune

./scripts/check.sh
./scripts/build-app.sh
open dist/DisplayTune.app
```

Move the app to `/Applications` before enabling launch at login.

## DDC safety

DisplayTune probes each VCP feature independently:

| Feature | VCP |
|---|---|
| Brightness | `0x10` |
| Contrast | `0x12` |
| Red gain | `0x16` |
| Green gain | `0x18` |
| Blue gain | `0x1A` |

A control becomes writable only after that exact code responds successfully on the current
monitor and connection. EDID model data never bypasses this rule.

## Color targets

- **Native gamut:** preferred when using a factory or measured monitor ICC.
- **sRGB:** recommended for web, office, and general SDR compatibility.
- **Display P3:** for wide-gamut panels close to P3; it cannot expand the physical gamut of an
  sRGB-class panel.

Visual matching is subjective. Measurement-grade calibration requires a physical instrument.

## Documentation

- [Documentation index](docs/index.md)
- [Installation](docs/installation.md)
- [Usage](docs/usage.md)
- [Architecture](docs/architecture.md)
- [Color management](docs/color-management.md)
- [DDC/CI design](docs/ddc-ci.md)
- [Monitor compatibility](docs/monitor-compatibility.md)
- [Troubleshooting](docs/troubleshooting.md)
- [Development](docs/development.md)
- [Roadmap](docs/roadmap.md)
- [Security policy](SECURITY.md)

Most detailed documentation is currently written in Simplified Chinese. Documentation and
translation contributions are welcome.

## Contributing

Please read [CONTRIBUTING.md](CONTRIBUTING.md), the
[Code of Conduct](CODE_OF_CONDUCT.md), and the [Security Policy](SECURITY.md).

## Version and license

Current version: **0.7.1 (Build 12)**

DisplayTune is released under the [MIT License](LICENSE).
