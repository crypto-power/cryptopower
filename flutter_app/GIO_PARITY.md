llet # Flutter UI comparison with Gio

The reference is the Gio application at `8c4ca8b6`. The Flutter app is in
`flutter_app/` on the merged Flutter base `05f59398`. The repository root
still contains the separate Flutter starter project.

## Wallet data in the normal app

The regular entry point uses the [Go wallet bridge](README.md). It can
submit transactions and votes, start the mixer, buy tickets and interact
with trading services. Use the separate preview for sample data and
navigation tests. The comparison below measures preview screens only.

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

## Connected features and remaining work

The following table covers the regular app. Preview screens use sample data
and can expose controls ahead of the live implementation.

| Area | Connected to Go | Remaining work |
| --- | --- | --- |
| Startup and overview | Saved launch state, authentication, wallet reopening, balances, sync, recent transactions, proposals, exchange orders and transaction alerts across wallets. Android and iOS can show local alerts during background sync. | Verify upgrades from shipping builds, desktop layouts and OS permission prompts on devices. |
| Wallet and account settings | Wallet selection, rename, lock, passphrase, deletion, accounts, peer preferences, stats, blockchain rescan and cancellation, Decred address discovery and spending preferences | Validate a full rescan on each chain with a known history. |
| Transactions and transfers | Search and filter, details, explorer links, address generation, QR code, inputs, multiple recipients, internal destinations, manual BTC/LTC fee rates, fee review, broadcast and full CSV export for selected wallets | Search uses loaded rows. Manual rebroadcast remains open. Test mobile save dialogs and funded sends on public test networks. |
| Backup and security | Seed backup, word recovery, watch-only import, message signing and verification | Hex restore remains in preview. |
| Staking and privacy | VSP selection, ticket purchases, automatic buyer, balances, mixer setup, account reassignment and progress | Verify funded ticket and mixer workflows and complete ticket-specific details. |
| Governance | Cached proposals and details, agenda choices, treasury policies and voting with eligible wallets | Verify a ballot against a compatible service. |
| Trading on supported platforms | Provider history, sync, quotes and orders. DCRDEX known servers, opt-in discovery, view-only books, candles, maximum lots, bond and renewal review, market and limit orders, fees, paged history, settlement details, backup and reset | Verify funded bonds, live execution, settlement and provider schedules in a controlled trading environment. |
| App settings | Per-API permissions, exchange rates, preferences, log levels and live and archived application and asset logs | Runtime network switching, update checks and complete translations remain open. |

### Verify alerts, exports and trading

1. On a disposable synced wallet, enable Transaction Notification. Check the
   permission prompt, foreground alert, tap to history and background alert.
   Repeat with permission denied. A rescan must not replay old alerts.
2. In Transactions, select one wallet or all wallets. Choose Export
   transactions, check the scope and save. Confirm that the CSV includes
   pages beyond the displayed list and that cancellation leaves no export.
3. In Settings, change Log Level and open View Application Log. Reopen
   after restart, load older records, then check View Log for each asset.
4. On Android or desktop, open DCRDEX settings, select a server and get
   its configuration. Choose Watch market without a bond. Confirm the
   connection and check that depth and volume load with trading disabled.
   Account discovery and posting or renewing a bond require separate approval.

See [the integration test commands](README.md#isolated-payments-and-public-market-data)
for funded local payments, matching and public market data.

### Verify launch, About and rescan

1. In an empty test installation, quit during onboarding and relaunch. The
   wallet setup page should open. With an existing wallet, complete startup
   authentication if configured and confirm that Overview opens directly.
2. In Settings → About, tap Version five times with less than five seconds
   between taps. Dismiss Stakey and verify that pausing for more than five
   seconds resets the count.
3. On a synced disposable wallet, open its Settings tab and choose Rescan
   blockchain. Cancel the confirmation first, then repeat and confirm. Check
   progress on Info, cancel, and verify that a second rescan can finish.
   Send must stay blocked while a rescan is active.
4. On Android, open Recent Trades → View all. Confirm that Trade History
   uses local orders and the server selector filters them. Trading is
   unavailable on iOS. Testnet cannot request live centralized quotes.

The iOS progress tests cover temporary status loss, retry limits, parallel
wallets, time estimates and rescans. The operating system can still end a
background task. Device tests should cover expiration and cancellation.

Use the HTML report to inspect differences in text, controls, spacing and
content. The 19 reference views omit populated wallet states, dark mode,
desktop layouts and most interactions. See the widget tests for those flows.
