# Worldwide Equipment Guide

The iOS app is built with SwiftUI and uses a bundled copy of the WEG catalog as
its data source. Browsing, search, equipment details, and study cards work
without downloading catalog data from a server.

## Requirements

- Xcode 26.2 or newer
- iOS 18 or newer

Open `weg-ios.xcodeproj` in Xcode. Xcode resolves the Firebase Core and
Analytics Swift Package Manager dependencies automatically. To resolve them
from the command line:

```sh
xcodebuild -resolvePackageDependencies -project weg-ios.xcodeproj
```

## Bundled catalog

`WEG_Data_20261216-191458Z/` is included in the app bundle as a folder
resource. It contains the catalog indexes, per-equipment JSON records, and
local AVIF images. The export currently contains 4,205 records and is about
512 MB.

To update the catalog, replace that directory with the corresponding WEG
export and update `Catalog.directoryName` in `weg-ios/Catalog.swift`.

## App Store screenshots and creative assets

Install the screenshot script's dependency in a virtual environment:

```sh
python3 -m venv build/screenshot-venv
build/screenshot-venv/bin/python -m pip install -r scripts/requirements-app-store.txt
build/screenshot-venv/bin/python scripts/app_store_assets.py capture
```

`capture` builds the Debug simulator app and captures Land, Air, Cards setup,
and an untimed Cards study session on disposable iPhone and iPad simulators.
It does not modify existing simulators. The default device types are
`iPhone 17 Pro` and `iPad Pro 13-inch (M5)` on the latest installed iOS runtime.
Use `--phone-device-type`, `--ipad-device-type`, and `--runtime` to override
them; `xcrun simctl list devicetypes` lists installed types. Use `--app` to
reuse a Debug simulator `.app`, and `--startup-wait` to increase the image
settling delay (8 seconds by default, after the catalog loads). Capture launch
support is compiled out of Release builds.

To include iPhone Duo captures, pass `--duo-device-type` with an installed
matching simulator type. If Xcode does not provide one, supply real device
screenshots through `generate` instead; the script does not fabricate Duo
screens from iPhone or iPad images:

```sh
build/screenshot-venv/bin/python scripts/app_store_assets.py generate \
  --phone-screenshots-dir /path/to/iphone \
  --duo-screenshots-dir /path/to/iphone-duo \
  --ipad-screenshots-dir /path/to/ipad
```

Supply any combination of device families, with 1-10 PNG or JPEG files per
directory, sorted by filename. Output defaults to
`build/app-store-assets/en-US/{phone,duo,ipad}/`; override it with
`--output-dir` and `--locale`. Each selected family's numbered PNG files are
replaced on subsequent runs; unselected families and other files are preserved.

Screenshots are exported as opaque RGB PNGs at these exact pixel dimensions:

| Family | Portrait sizes | Landscape sizes |
| --- | --- | --- |
| iPhone | 1179 x 2556, 1206 x 2622 | 2556 x 1179, 2622 x 1206 |
| iPhone Duo | 1398 x 2034, 2007 x 2853 | 2034 x 1398, 2853 x 2007 |
| iPad | 2048 x 2732, 2064 x 2752 | 2732 x 2048, 2752 x 2064 |

Already compliant dimensions are preserved. Other resolutions must match a
supported aspect ratio within 1%; they are resized proportionally to the
closest supported size with minimal white padding, never stretched or cropped.
EXIF orientation is applied before checking dimensions. Unsupported aspect
ratios fail explicitly.

Both `capture` and `generate` also produce `header.png` and `search-results.png`
in the locale output directory. These opaque, sRGB PNGs pair the first and last
screenshots from the phone family (or Duo, then iPad if no phone is supplied)
on a consistent, understated map-grid background. A single screenshot is used
when only one is supplied. Full screens are scaled proportionally, not cropped,
and kept inside Apple's placement-specific central art safe areas.

| Creative asset | Default size | Other supported sizes |
| --- | --- | --- |
| Header | 3840 x 1646 | 5244 x 2950 |
| Search results | 1920 x 1280 | 3840 x 2560, 5244 x 2950 |

Use `--header-size` and `--search-results-size` with either command, for example:

```sh
build/screenshot-venv/bin/python scripts/app_store_assets.py generate \
  --phone-screenshots-dir /path/to/iphone \
  --header-size 5244x2950 --search-results-size 5244x2950
```

The 5244 x 2950 universal layout uses the same composition for both placements.
Creative assets are regenerated on every run; unrelated files are preserved.
The artwork intentionally contains no added marketing text, pricing, awards,
URLs, or third-party marketplace branding. For localized screenshots, supply
captures in the desired language and select `--locale` accordingly.

The layouts follow Apple's [asset best practices](https://developer.apple.com/app-store/asset-best-practices/)
and [creative asset specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/creative-assets-specifications).
Before submission, check the selected screenshots for all-ages-appropriate
content (including no weapons aimed at people or the viewer) and review both
placements in App Store Connect's Preview tool across devices and orientations.
Safe-area placement does not replace that review or guarantee Apple approval.

Run the focused script tests with:

```sh
build/screenshot-venv/bin/python -m unittest discover -s scripts -p 'test_*.py'
```
