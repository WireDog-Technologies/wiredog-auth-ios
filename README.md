# WireDog Auth for iOS

A free app for two-factor (2FA) codes on iPhone and iPad from WireDog Technologies. It also runs on Macs with Apple
silicon. No account, no server, no analytics. The app makes no network requests.

## Build

You need a Mac with Xcode 16 or later. The app runs on iOS 17 or later; AutoFill needs iOS 18.

1. Create your settings files from the examples:

   ```
   cd Config
   cp Shared.xcconfig.example Shared.xcconfig
   cp Debug.xcconfig.example Debug.xcconfig
   cp Release.xcconfig.example Release.xcconfig
   ```

2. Open `WireDogAuthenticator.xcodeproj` and run the `WireDogAuthenticator` scheme.

### Using your own bundle ID

Set `DEVELOPMENT_TEAM` and `WDA_BUNDLE_ID` in `Shared.xcconfig`, then replace `com.wiredog.authenticator` in the two
`.entitlements` files in `Config/`, in `Config/Info.plist`, in `Shared/AppGroup.swift`, in
`Core/Sources/WAuthCore/Keys.swift` and in `WireDogAuthenticator/Features/Export.swift`.

## Test

```
cd Core && swift test
```

## Layout

```
Core/                   Swift package with no UI: codes, storage, merge, backup, transfer, import
Shared/                 theme, components and fonts used by the app and AutoFill
WireDogAuthenticator/   the app
AutoFill/               AutoFill extension (iOS 18)
Config/                 Info.plist files, entitlements, example build settings
docs/file-format.md     the file and transfer formats
scripts/                makes the shared test files, the site list and the logos
```

## Security

Please report vulnerabilities privately: see [SECURITY.md](SECURITY.md).

## License

[GNU AGPL v3](LICENSE), with [additional terms](ADDITIONAL-TERMS.md). Third-party components are listed in
[ACKNOWLEDGMENTS.md](ACKNOWLEDGMENTS.md). Outside contributions are not accepted at this time.
