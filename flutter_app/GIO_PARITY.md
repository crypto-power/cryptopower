# Flutter UI comparison with Gio

The reference is the Gio application at `8c4ca8b6`. The Flutter app is in
`flutter_app/` on the merged Flutter base `05f59398`. The repository root
still contains the separate Flutter starter project.

## Preview the screens

Run `flutter run -t tool/ui_preview.dart` from `flutter_app/` on a configured
desktop or mobile target. This entry point injects a fake wallet and lets
you browse views that require optional services. The toolbar switches
between light and dark themes. Only use the included sample data.

## Reproduce the captures

Run from `flutter_app/` with the Flutter SDK installed.

```sh
flutter pub get
flutter analyze
flutter test
flutter test --update-goldens tool/screens.dart
```

The capture tool loads the bundled fonts and a fake wallet. Its output is
in `build/gio-screens/`. It exercises routes at 390 × 844 and takes one
desktop capture at 1100 × 780. Some routes are captured twice during
navigation. The six words in the backup fixture are synthetic. Never run
the capture tool with a real wallet. These captures are for review and
are not reference goldens from Gio.

The desktop integration test uses a temporary wallet directory and needs
`CRYPTOPOWER_GO_BRIDGE` set to the absolute path of the compiled
`cmd/cryptopower-flutter-bridge` executable. For a test checkout without
`libwallet/instantswap/instant.json`, use the repository's CI example file.
Run `go test ./flutterbridge` from the repository root.

## Current scope

| Gio source under ui/page | Flutter implementation | Remaining work |
| --- | --- | --- |
| start_page, components, root | main.dart, gio_shell.dart, wallet_list.dart | Live market data, aggregate balances, migration service and desktop spacing |
| wallet, accounts, transaction | main.dart, wallet_screens.dart | Search and category filters cover loaded rows only. Export needs a service implementation |
| send, receive | wallet_screens.dart, gio_details.dart | Additional recipients disable sending until the bridge accepts multiple destinations. Coin selection and advanced fees need service support |
| seedbackup, security | seed_backup.dart, gio_features.dart, flutterbridge/service.go | Hex restore is preview only. Signing uses the existing wallet ownership check |
| staking, privacy | gio_features.dart, gio_details.dart | Service calls, VSP selection, tickets and mixer operations |
| governance | gio_features.dart, gio_details.dart | Live proposal data, votes, consensus and treasury services |
| exchange, dcrdex | gio_features.dart, gio_details.dart | Server discovery, rates, order book, orders, bonding and scheduling |
| settings | gio_settings.dart, wallet_screens.dart | Persisted settings, privacy APIs, logging, network selection and full translations |

Migration, populated mixer, market, proposal and order detail examples use
fixtures in the capture tool. They are not connected to live services.
Disabled controls do not change wallet preferences or submit operations.
Theme and language previews cover only part of the app. Physical phone validation,
iOS transport and pixel-level comparison against Gio remain outstanding.
