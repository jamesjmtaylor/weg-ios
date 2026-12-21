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
