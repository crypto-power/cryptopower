# Flutter UI comparison with Gio

The reference is the Gio application at `8c4ca8b6`. The Flutter app is in
`flutter_app/` on the merged Flutter base `05f59398`. The repository root
still contains the separate Flutter starter project.

## Preview the screens

Run `flutter run -t tool/ui_preview.dart` from `flutter_app/` on a configured
desktop or mobile target. This entry point injects a fake wallet and lets
you browse views that require optional services. The toolbar switches
between light and dark themes. Only use the included sample data. All changes made through the preview
are temporary. Restart it to reset the session. The normal entry point does
not install a preview session.

### Walk through the interactive states

- Open Trade, choose DCRDEX and continue through the sample password,
  server and bond steps. Choose Limit, enter two lots and review the order.
  Cancel leaves history untouched. Confirm adds a sample row to Trade History.
- Open Centralized Exchange, pick a destination and enter an amount. The
  scheduler and account preferences live only in the preview session.
- In Governance, search or sort the proposals. Choose a vote in an open
  proposal, a consensus change or a treasury policy. Save updates the row.
- In StakeShuffle, choose Auto Setup or select distinct accounts in Manual
  Setup. Confirm Mix and return to Wallet overview to see progress.
- In Staking, explore ticket details and review the automatic purchase settings.
- In Send, select sample outputs or add recipients and review their amounts.
  A multi-recipient preview cannot broadcast a transaction.
- Change the network in Settings and open About to verify the selection.
  Changing API switches does not enable real network connections.

## Reproduce the captures

Run from `flutter_app/` with the Flutter SDK installed.

```sh
flutter pub get
flutter analyze
flutter test
flutter test --update-goldens tool/screens.dart
flutter test tool/screens.dart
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
| send, receive | wallet_screens.dart, gio_details.dart | Review only for additional recipients. Coin selection and advanced fees still need service support |
| seedbackup, security | seed_backup.dart, gio_features.dart, flutterbridge/service.go | Hex restore is preview only. Signing uses the existing wallet ownership check |
| staking, privacy | gio_features.dart, setup_views.dart, tool/staking_preview.dart | Live VSP, tickets and mixer operations |
| governance | governance_views.dart, gio_details.dart | Live proposal data, votes, consensus and treasury services |
| exchange, dcrdex | trade_views.dart, setup_views.dart | Server discovery, rates, order book, orders, bonding and scheduling |
| settings | gio_settings.dart, wallet_screens.dart | Persisted settings, privacy APIs, logging, network selection and full translations |

The source comparison covers the page structure, control labels, shared
colors, card and button dimensions, and responsive overview layout. The
capture tests compare two Flutter runs. They cannot establish a pixel match
to Gio. Localization is partial, and several previews use simplified data,
fixed sample credentials or confirmation dialogs. Native integration and
physical device comparisons are outside the scope of these UI changes.
