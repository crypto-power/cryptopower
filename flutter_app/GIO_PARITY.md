# Flutter UI comparison with Gio

The reference is the Gio application at `8c4ca8b6`. The Flutter app is in
`flutter_app/` on the merged Flutter base `05f59398`. The repository root
still contains the separate Flutter starter project.

## Wallet data in the normal app

The regular entry point uses the existing wallet interface. Staking shows
balances per account and opens the staking filter in transaction history.
Ticket purchases do not indicate whether a ticket is currently live.
Ticket purchases, votes, revocations and mixed transactions have separate
history views. They use the existing wallet transaction list, including
its paging, search and sort controls. On-chain votes are distinct from
Politeia ballots. Governance also offers the public Politeia link.
Manual mixer setup offers eligible account names.

The exchange calculator uses open wallets, excludes watch-only sources
and requires different assets. Enter an amount and a manual rate to see
a pre-fee estimate rounded down to eight decimal places. Save and delete
estimates in Trade History during the wallet session. The calculator is
also available in the DCRDEX toolbar. Server drafts stay on the setup
screen and never initiate a connection or store credentials.

Settings reads the network and startup protection from wallet status.
The theme and language controls update the current session.

No API was added. The UI cannot request rates, submit orders, cast votes,
mix funds or purchase tickets. The separate preview demonstrates those
screens without sending anything.

## Compare against Gio

With the Flutter dependencies installed, run the following from
`flutter_app/` on a Mac with Go, Metal and the pinned Git revision available.

```sh
bash tool/compare_gio.sh
```

The script exports the pinned Gio commit to a temporary directory. It
installs a test harness there, uses the example config and an empty wallet
directory, and renders 19 light-theme pages at 390 × 844 with Gio's headless
renderer. It also renders the Flutter pages and writes a self-contained
side-by-side report to `build/gio-comparison.html`. For embedded routes,
the comparison uses isolated page bodies to avoid counting navigation twice.
Run with `--strict` to exit with a failure for any changed pixel.

The report measures all differing pixels including text smoothing. It also
reports mean absolute RGB channel error. It does not use tolerances, scale
images or mask text. An empty wallet cannot represent the populated views.
The License page retains CryptoPower's copyright notice, which differs
from the older notice in the Gio UI.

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
| wallet, accounts, transaction | main.dart, wallet_screens.dart | Search, categories and CSV preview use loaded rows. File export is unavailable |
| send, receive | wallet_screens.dart, gio_details.dart | Review only for additional recipients. Coin selection and advanced fees still need service support |
| seedbackup, security | seed_backup.dart, gio_features.dart, flutterbridge/service.go | Hex restore is preview only. Signing uses the existing wallet ownership check |
| staking, privacy | staking_activity.dart, gio_features.dart, setup_views.dart | Live VSP, tickets and mixer operations |
| governance | governance_views.dart, gio_details.dart | Live proposal data, votes, consensus and treasury services |
| exchange, dcrdex | exchange_wallets.dart, trade_views.dart, setup_views.dart | Server discovery, rates, order book, orders, bonding and scheduling |
| settings | gio_settings.dart, wallet_screens.dart | Persisted settings, privacy APIs, logging, network selection and full translations |

The comparison shows remaining differences in text, controls, spacing
and content. Routes without Gio captures, desktop and dark-mode comparisons,
physical-device testing and full localization remain unverified.
