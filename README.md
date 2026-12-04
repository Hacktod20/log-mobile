# LOG

LOG is a Flutter Android app for finding and connecting to a desktop on the
same Wi-Fi network.

## Current milestone

- Uses Android's local network service discovery through Bonsoir.
- Searches for `_log-control._tcp` services only; it does not scan IP ranges.
- Includes a Linux desktop companion that advertises the PC on the local network.
- Opens and closes a direct TCP connection to a discovered desktop companion.
- Does not use cloud discovery or send discovery data to an account service.
- This initial connection handshake is local-network only; pairing, encryption,
  and remote control are not implemented.
- Supports GitHub Release checks and Android's user-approved APK installer.
- GitHub release checks require a public release repository and an
  `app-release.apk` asset. The release repository is
  `SimCore-Labs/log-mobile`; the app contains no GitHub credentials.
- Android always shows its own confirmation before replacing the installed app.

Start the PC companion on Linux and keep its window open while searching from
the phone:

```sh
flutter run -d linux --target lib/pc_companion.dart
```

The companion advertises `_log-control._tcp` and responds to the app's initial
connection handshake. It does not pair devices or accept commands.

## Android releases

The `Android release` workflow runs for semantic version tags such as `v1.1.1`.
Configure these repository Actions secrets before tagging:

- `ANDROID_SIGNING_KEY_BASE64`: base64-encoded release keystore
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`

Keep the original signing keystore and passwords backed up securely. The
workflow never stores them in source control. Signed APKs must use the same
keystore for every update or Android will reject the replacement.

## Development

```sh
flutter pub get
flutter test
flutter run
```

Official LOG marks are copied from `../loog/frontend/public/png/` into
`assets/brand/`. The source brand assets are left unchanged.
