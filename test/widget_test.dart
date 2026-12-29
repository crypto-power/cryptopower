import 'package:cryptopower_flutter/branding.dart';
import 'fake_wallet_backend.dart';
import 'package:cryptopower_flutter/backend/wallet_backend.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:cryptopower_flutter/gio_settings.dart' show AppSettings;
import 'package:flutter_test/flutter_test.dart';

import 'package:cryptopower_flutter/main.dart';
import 'package:cryptopower_flutter/wallet_screens.dart';

void main() {
  testWidgets('General settings persists the iOS background sync switch', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    const channel = MethodChannel(
      'com.dreacotdigital.cryptopower_flutter/wallet',
    );
    final messenger = tester.binding.defaultBinaryMessenger;
    var enabled = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'backgroundSyncEnabled') return null;
      if (call.arguments is bool) enabled = call.arguments as bool;
      return enabled;
    });
    try {
      final tile = find.byKey(const ValueKey('background-sync'));
      Future<void> open() async {
        await tester.pumpWidget(
          MaterialApp(home: AppSettings(backend: FakeWalletBackend())),
        );
        await tester.pumpAndSettle();
      }

      await open();
      final toggle = find.descendant(of: tile, matching: find.byType(Switch));
      expect(tester.widget<Switch>(toggle).value, isTrue);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(enabled, isFalse);
      await tester.pumpWidget(const SizedBox());
      await open();
      expect(tester.widget<Switch>(toggle).value, isFalse);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(enabled, isTrue);
    } finally {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  testWidgets(
    'BTC scan at header tip shows wallet height and remaining blocks',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: WalletSyncProgress({
              'syncStage': 'recovery',
              'syncCurrent': 2862000,
              'syncHeight': 5418446,
              'syncTarget': 5418446,
              'syncProgressUnits': 52819,
              'rescanning': true,
            }, asset: 'BTC'),
          ),
        ),
      );
      expect(find.text('Step 2/2'), findsOneWidget);
      expect(find.text('52%'), findsOneWidget);
      expect(find.text('2862000 of 5418446'), findsOneWidget);
      expect(find.text('2556446'), findsOneWidget);
      expect(find.text('Checking wallet'), findsNothing);
    },
  );

  testWidgets('sync status never requires a second tap', (tester) async {
    Future<void> show(String? status) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WalletSyncProgress({
            'syncHeight': 5418444,
            'syncTarget': 5418444,
            'syncStage': 'headers',
            'walletId': 8,
            'backgroundSync': status,
          }, asset: 'BTC'),
        ),
      ),
    );
    await show('pending');
    expect(find.text('0%'), findsNothing);
    expect(find.text('Checking wallet'), findsOneWidget);
    expect(
      find.text('Waiting for iOS to start background sync'),
      findsOneWidget,
    );
    expect(find.text('Continue in background'), findsNothing);
    await show('active');
    expect(find.text('Background sync active'), findsOneWidget);
    expect(find.text('Continue in background'), findsNothing);
    await show('failed');
    expect(
      find.textContaining('Couldn’t start background sync'),
      findsOneWidget,
    );
    for (final status in [null, 'limited']) {
      await show(status);
      expect(
        find.textContaining('background', findRichText: true),
        findsNothing,
      );
      expect(find.textContaining('Background'), findsNothing);
    }
  });

  testWidgets('wallet sync text and progress bar share the same session', (
    tester,
  ) async {
    for (final (seconds, peers, estimate) in [
      (360, 2, '6 Mins left'),
      (12, 1, '12 Secs left'),
      (0, 2, 'Loading...'),
      (360, 0, 'Loading...'),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WalletSyncProgress({
              'syncProgressUnits': 9250,
              'syncHeight': 100,
              'syncTarget': 200,
              'blockTimestamp': 1,
              'peers': peers,
              'syncRemainingSeconds': seconds,
            }),
          ),
        ),
      );
      expect(find.text('9%'), findsOneWidget);
      expect(find.text('100 of 200'), findsOneWidget);
      expect(find.text('Step 1/3'), findsOneWidget);
      expect(find.text(estimate), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        .0925,
      );
    }
  });

  testWidgets('sync rows share space and stack at larger text sizes', (
    tester,
  ) async {
    for (final scale in [1.0, 2.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: const SizedBox(
                width: 430,
                child: SingleChildScrollView(
                  child: WalletSyncProgress({
                    'syncRemainingSeconds': 360,
                    'peers': 3,
                    'syncHeight': 1142975,
                    'syncTarget': 1142975,
                  }),
                ),
              ),
            ),
          ),
        ),
      );
      final step = tester.getRect(find.text('Step 1/3'));
      final phase = tester.getRect(find.text('Fetching block headers'));
      expect(phase.right, closeTo(430, .01));
      if (scale == 1) {
        expect(step.top, phase.top);
      } else {
        expect(phase.top, greaterThanOrEqualTo(step.bottom));
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('onboarding sequence opens without an app error', (tester) async {
    await tester.pumpWidget(CryptopowerApp(backend: FakeWalletBackend()));
    await tester.pumpAndSettle();

    expect(find.text('Multi-wallet support'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Cross platform'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Integrated Exchange'), findsOneWidget);

    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a setup type'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome to $walletAppName.'), findsOneWidget);
  });

  testWidgets('welcome screen presents app identity and add-wallet action', (
    tester,
  ) async {
    await tester.pumpWidget(_welcomeApp(FakeWalletBackend()));
    await tester.pumpAndSettle();

    expect(find.text(walletAppName.toUpperCase()), findsOneWidget);
    expect(find.text('Mainnet'), findsOneWidget);
    expect(find.text('Welcome to $walletAppName.'), findsOneWidget);
    expect(find.text('Add wallet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('new wallet flow creates and backs up a Go wallet', (
    tester,
  ) async {
    final backend = FakeWalletBackend();
    await tester.pumpWidget(_welcomeApp(backend));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add wallet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New wallet'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('wallet-name')),
      'Test DCR',
    );
    await tester.enterText(
      find.byKey(const ValueKey('wallet-passphrase')),
      'test passphrase',
    );
    await tester.enterText(
      find.byKey(const ValueKey('wallet-passphrase-confirm')),
      'test passphrase',
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.text('Keep in mind'), findsOneWidget);
    expect(find.byKey(const ValueKey('recovery-phrase')), findsNothing);
    Future<void> press(Finder target) async {
      await tester.scrollUntilVisible(
        target,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    for (var i = 0; i < 5; i++) {
      await press(find.byKey(ValueKey('warning-$i')));
    }
    await press(find.text('View seed phrase'));
    expect(find.byKey(const ValueKey('recovery-phrase')), findsOneWidget);
    await press(find.text('I have written down all 6 words'));
    for (final (i, word)
        in 'alpha beta gamma delta epsilon zeta'.split(' ').indexed) {
      await press(
        find.descendant(
          of: find.byKey(ValueKey('word-$i')),
          matching: find.text(word),
        ),
      );
    }
    await press(find.text('Verify'));
    await tester.enterText(find.byType(TextField), 'test passphrase');
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    await press(find.text('Back to Wallets'));
    expect(find.text('TEST DCR'), findsOneWidget);
    expect(find.byKey(const ValueKey('wallet-total-balance')), findsOneWidget);
    expect(backend.calls, [
      'status',
      'createWallet',
      'getSeed',
      'verifySeed',
      'walletOverview',
      'transactions',
      'transactions',
      'exchangeHistory',
      'status',
    ]);
  });

  testWidgets('wallet setup rejects mismatched passphrases', (tester) async {
    await tester.pumpWidget(_welcomeApp(FakeWalletBackend()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add wallet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New wallet'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('wallet-name')),
      'Test DCR',
    );
    await tester.enterText(
      find.byKey(const ValueKey('wallet-passphrase')),
      'first passphrase',
    );
    await tester.enterText(
      find.byKey(const ValueKey('wallet-passphrase-confirm')),
      'different passphrase',
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.text('Passphrases do not match.'), findsOneWidget);
  });

  testWidgets('restore wallet flow calls the Go restore operation', (
    tester,
  ) async {
    final backend = FakeWalletBackend();
    await tester.pumpWidget(_welcomeApp(backend));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add wallet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore existing wallet'));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('33-word seed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('12-word seed').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('wallet-seed')),
      'alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu',
    );
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('wallet-name')),
      'Restored DCR',
    );
    await tester.enterText(
      find.byKey(const ValueKey('wallet-passphrase')),
      'restore passphrase',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Restore wallet').last);
    await tester.pumpAndSettle();

    expect(backend.calls, [
      'restoreWallet',
      'walletOverview',
      'transactions',
      'transactions',
      'exchangeHistory',
      'status',
    ]);
    expect(find.text('RESTORED DCR'), findsOneWidget);
    expect(find.text('DECRED'), findsOneWidget);
    expect(find.text('Complete'), findsOneWidget);
  });

  testWidgets('watch-only import calls the Go import operation', (
    tester,
  ) async {
    final backend = FakeWalletBackend();
    await tester.pumpWidget(_welcomeApp(backend));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add wallet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import a watch-only wallet'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('wallet-name')),
      'Read-only DCR',
    );
    await tester.enterText(
      find.byKey(const ValueKey('wallet-xpub')),
      'extended-public-key',
    );
    await tester.tap(find.text('Import wallet'));
    await tester.pumpAndSettle();

    expect(backend.calls, [
      'importWatchOnly',
      'walletOverview',
      'transactions',
      'transactions',
      'exchangeHistory',
      'status',
    ]);
    expect(find.text('READ-ONLY DCR'), findsOneWidget);
    expect(find.textContaining('Watch-only'), findsOneWidget);
  });

  testWidgets('transaction history displays Go wallet transactions', (
    tester,
  ) async {
    final backend = FakeWalletBackend();
    await tester.pumpWidget(
      MaterialApp(
        home: TransactionHistoryScreen(
          backend: backend,
          walletId: 42,
          asset: 'DCR',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('History deposit'), findsOneWidget);
    expect(find.textContaining('Received'), findsOneWidget);
    expect(find.textContaining('0.25 DCR'), findsOneWidget);
    expect(backend.calls, ['transactions']);

    await tester.tap(
      find.byKey(const ValueKey('transaction-abcdef0123456789')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Transaction details'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Transaction ID'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Transaction ID'), findsOneWidget);
    expect(find.text('0.00001 DCR'), findsOneWidget);
    expect(find.text('1 Inputs consumed'), findsOneWidget);
    expect(find.text('1 Outputs created'), findsOneWidget);
  });

  testWidgets(
    'a closed wallet opens for browsing without a spending password',
    (tester) async {
      final backend = FakeWalletBackend()
        ..existingWallets = [
          {
            'id': 42,
            'name': 'Saved DCR',
            'asset': 'DCR',
            'watchOnly': false,
            'opened': false,
            'locked': false,
          },
        ];
      await tester.pumpWidget(_welcomeApp(backend));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Saved DCR'));
      await tester.tap(find.text('Saved DCR'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('unlock-passphrase')), findsNothing);
      expect(backend.calls, contains('openWallet'));
      expect(backend.calls, isNot(contains('unlockWallet')));
      expect(find.text('SAVED DCR'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('wallet-total-balance')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('wallet dashboard follows Go overview and updates auto-sync', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final backend = FakeWalletBackend()
      ..existingWallets = [
        {
          'id': 42,
          'name': 'Dashboard DCR',
          'asset': 'DCR',
          'watchOnly': false,
          'opened': true,
          'locked': false,
        },
      ];
    await tester.pumpWidget(_welcomeApp(backend));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dashboard DCR'));
    await tester.pumpAndSettle();
    expect(find.text('Open wallet'), findsNothing);
    expect(backend.calls, isNot(contains('openWallet')));
    expect(backend.calls, isNot(contains('unlockWallet')));

    expect(find.text('Send'), findsOneWidget);
    expect(find.text('Receive'), findsOneWidget);
    expect(find.text('DECRED'), findsOneWidget);
    expect(find.text('DASHBOARD DCR'), findsOneWidget);
    expect(find.text('Wallet backup needed'), findsOneWidget);
    expect(find.text('Latest block'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(backend.calls, contains('setWalletAutoSync'));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'send opens without unlocking, keeping authorization in the form',
    (tester) async {
      final backend = FakeWalletBackend()..locked = true;
      await tester.pumpWidget(
        MaterialApp(
          home: WalletHomeScreen(
            backend: backend,
            walletId: 42,
            name: 'Locked DCR',
            asset: 'DCR',
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('unlock-passphrase')), findsNothing);
      expect(find.byKey(const ValueKey('send-passphrase')), findsOneWidget);
      expect(find.byKey(const ValueKey('send-wallet')), findsNothing);
      expect(backend.calls, isNot(contains('unlockWallet')));
      expect(backend.locked, isTrue);
      expect(find.byKey(const ValueKey('send-address')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('wallet dashboard hides send for watch-only wallets', (
    tester,
  ) async {
    final backend = FakeWalletBackend();
    await backend.call('importWatchOnly', {
      'name': 'Watch-only DCR',
      'asset': 'DCR',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: WalletHomeScreen(
          backend: backend,
          walletId: 42,
          name: 'Watch-only DCR',
          asset: 'DCR',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Send'), findsNothing);
    expect(find.text('Receive'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('accounts screen creates and refreshes wallet accounts', (
    tester,
  ) async {
    final backend = FakeWalletBackend();
    await tester.pumpWidget(
      MaterialApp(
        home: AccountsScreen(
          backend: backend,
          walletId: 42,
          asset: 'DCR',
          watchOnly: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Default'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('create-account')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('account-name')),
      'Savings',
    );
    await tester.enterText(
      find.byKey(const ValueKey('account-passphrase')),
      'test passphrase',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    expect(find.text('Savings'), findsOneWidget);
    expect(backend.calls, contains('createAccount'));
    expect(backend.calls.where((call) => call == 'accounts'), hasLength(2));
  });

  testWidgets('account details displays balances and renames an account', (
    tester,
  ) async {
    final backend = FakeWalletBackend();
    await tester.pumpWidget(
      MaterialApp(
        home: AccountDetailsScreen(
          backend: backend,
          walletId: 42,
          account: const {
            'number': 0,
            'name': 'Default',
            'total': '1.00000000',
            'spendable': '0.75000000',
            'locked': '0.25000000',
          },
          asset: 'DCR',
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.text('Account balance'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.textContaining("44' / 42' / 0'"), findsOneWidget);
    expect(find.text('••••••••'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('toggle-extended-key')));
    await tester.pumpAndSettle();
    expect(find.text('public-key-value'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('rename-account')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Primary');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('Primary'), findsWidgets);
    expect(backend.calls, contains('renameAccount'));
  });

  testWidgets('send screen prepares and broadcasts a transaction', (
    tester,
  ) async {
    final backend = FakeWalletBackend();
    await tester.pumpWidget(
      MaterialApp(
        home: SendScreen(backend: backend, walletId: 42, asset: 'DCR'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('send-address')),
      'DsDestinationAddress',
    );
    await tester.enterText(
      find.byKey(const ValueKey('send-amount')),
      '0.25000000',
    );
    await tester.enterText(
      find.byKey(const ValueKey('send-passphrase')),
      'test passphrase',
    );
    await tester.ensureVisible(find.text('Review fee'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review fee'));
    await tester.pumpAndSettle();
    expect(find.text('0.00001000 DCR'), findsOneWidget);

    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('send-confirm')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Review transaction'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm-send-transaction')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Transaction sent'), findsOneWidget);
    expect(backend.calls, contains('sendPrepare'));
    expect(backend.calls, contains('sendBroadcast'));
  });

  testWidgets('wallet deletion requires matching name and passphrase', (
    tester,
  ) async {
    final backend = FakeWalletBackend();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push<WalletSettingsResult>(
                MaterialPageRoute<WalletSettingsResult>(
                  builder: (_) => WalletSettingsScreen(
                    backend: backend,
                    walletId: 42,
                    name: 'Test DCR',
                    asset: 'DCR',
                    watchOnly: false,
                  ),
                ),
              ),
              child: const Text('Open settings'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('delete-wallet')),
      250,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('delete-wallet')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('delete-wallet')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('delete-wallet-name')),
      'Wrong name',
    );
    await tester.enterText(
      find.byKey(const ValueKey('delete-wallet-passphrase')),
      'test passphrase',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Wallet name does not match.'), findsOneWidget);
    expect(backend.calls, isNot(contains('deleteWallet')));

    await tester.enterText(
      find.byKey(const ValueKey('delete-wallet-name')),
      'Test DCR',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(backend.calls, contains('deleteWallet'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('receive screen displays and rotates wallet addresses', (
    tester,
  ) async {
    final backend = FakeWalletBackend();
    await tester.pumpWidget(
      MaterialApp(
        home: ReceiveScreen(backend: backend, walletId: 42, asset: 'DCR'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('receive-qr')), findsOneWidget);
    expect(find.text('DCR-receive-address'), findsOneWidget);
    await tester.tap(find.text('Generate new address'));
    await tester.pumpAndSettle();

    expect(find.text('DCR-next-address'), findsOneWidget);
    expect(
      backend.calls.where((call) => call == 'receiveAddress'),
      hasLength(2),
    );
  });

  testWidgets('receive screen offers sync when the wallet is not synced', (
    tester,
  ) async {
    final backend = FakeWalletBackend()..synced = false;
    await tester.pumpWidget(
      MaterialApp(
        home: ReceiveScreen(backend: backend, walletId: 42, asset: 'DCR'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Function unavailable'), findsOneWidget);
    await tester.tap(find.text('Start sync'));
    await tester.pumpAndSettle();

    expect(backend.calls, contains('setWalletAutoSync'));
    expect(find.text('Wallet syncing at block 123.'), findsOneWidget);
  });

  testWidgets('wallet settings rename and lock a wallet', (tester) async {
    final backend = FakeWalletBackend();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push<WalletSettingsResult>(
                MaterialPageRoute<WalletSettingsResult>(
                  builder: (_) => WalletSettingsScreen(
                    backend: backend,
                    walletId: 42,
                    name: 'Test DCR',
                    asset: 'DCR',
                    watchOnly: false,
                  ),
                ),
              ),
              child: const Text('Open settings'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Test DCR'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Savings');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(backend.calls, contains('renameWallet'));

    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Lock wallet'));
    await tester.pumpAndSettle();
    expect(backend.calls, contains('lockWallet'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('welcome screen remains usable on a compact display', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_welcomeApp(FakeWalletBackend()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add wallet'));

    expect(find.text('Add wallet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('backend response decoder returns results and surfaces errors', () {
    expect(
      decodeWalletBackendResponse(
        '{"version":1,"id":"1","result":{"network":"mainnet"}}',
      ),
      {'network': 'mainnet'},
    );
    expect(
      () => decodeWalletBackendResponse(
        '{"version":1,"id":"1","error":"wallet database unavailable"}',
      ),
      throwsA(isA<WalletBackendException>()),
    );
  });
}

Widget _welcomeApp(WalletBackend backend) {
  return MaterialApp(home: WelcomeScreen(backend: backend));
}
