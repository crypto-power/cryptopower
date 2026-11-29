import 'package:cryptopower_flutter/backend/wallet_backend.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cryptopower_flutter/main.dart';
import 'package:cryptopower_flutter/wallet_screens.dart';

void main() {
  testWidgets('onboarding sequence opens without an app error', (tester) async {
    await tester.pumpWidget(CryptopowerApp(backend: _FakeWalletBackend()));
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
    expect(find.text('Welcome to Cryptopower Wallet.'), findsOneWidget);
  });

  testWidgets('welcome screen presents app identity and add-wallet action', (
    tester,
  ) async {
    await tester.pumpWidget(_welcomeApp(_FakeWalletBackend()));
    await tester.pumpAndSettle();

    expect(find.text('CRYPTOPOWER'), findsOneWidget);
    expect(find.text('Mainnet'), findsOneWidget);
    expect(find.text('Welcome to Cryptopower Wallet.'), findsOneWidget);
    expect(find.text('Add wallet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('new wallet flow creates and backs up a Go wallet', (
    tester,
  ) async {
    final backend = _FakeWalletBackend();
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

    expect(find.text('Back up recovery phrase'), findsOneWidget);
    expect(find.byKey(const ValueKey('recovery-phrase')), findsOneWidget);
    expect(backend.calls, ['createWallet', 'getSeed']);

    await tester.tap(find.text('I have written down my recovery phrase.'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton).last).onPressed,
      isNotNull,
    );
    await tester.tap(find.text('Continue to wallet'));
    await tester.pumpAndSettle();
    expect(find.text('TEST DCR'), findsOneWidget);
    expect(find.byKey(const ValueKey('wallet-total-balance')), findsOneWidget);
    expect(backend.calls, ['createWallet', 'getSeed', 'walletOverview']);
  });

  testWidgets('wallet setup rejects mismatched passphrases', (tester) async {
    await tester.pumpWidget(_welcomeApp(_FakeWalletBackend()));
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
    final backend = _FakeWalletBackend();
    await tester.pumpWidget(_welcomeApp(backend));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add wallet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore existing wallet'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('wallet-name')),
      'Restored DCR',
    );
    await tester.enterText(
      find.byKey(const ValueKey('wallet-seed')),
      'alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu',
    );
    await tester.enterText(
      find.byKey(const ValueKey('wallet-passphrase')),
      'restore passphrase',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Restore wallet').last);
    await tester.pumpAndSettle();

    expect(backend.calls, ['restoreWallet', 'walletOverview']);
    expect(find.text('RESTORED DCR'), findsOneWidget);
    expect(find.text('DECRED'), findsOneWidget);
    expect(find.text('Complete'), findsOneWidget);
  });

  testWidgets('watch-only import calls the Go import operation', (
    tester,
  ) async {
    final backend = _FakeWalletBackend();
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

    expect(backend.calls, ['importWatchOnly', 'walletOverview']);
    expect(find.text('READ-ONLY DCR'), findsOneWidget);
    expect(find.textContaining('Watch-only'), findsOneWidget);
  });

  testWidgets('transaction history displays Go wallet transactions', (
    tester,
  ) async {
    final backend = _FakeWalletBackend();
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
    expect(find.textContaining('+0.25000000 DCR'), findsOneWidget);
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
    expect(find.text('0.00001000 DCR'), findsOneWidget);
    expect(find.text('Inputs'), findsOneWidget);
    expect(find.text('Outputs'), findsOneWidget);
  });

  testWidgets('an existing wallet can be unlocked from the welcome screen', (
    tester,
  ) async {
    final backend = _FakeWalletBackend()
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
    expect(find.byKey(const ValueKey('unlock-passphrase')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('unlock-passphrase')),
      'test passphrase',
    );
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('unlock-passphrase')))
          .controller!
          .text,
      'test passphrase',
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Unlock wallet'),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock wallet'));
    await tester.pumpAndSettle();

    expect(backend.calls, contains('unlockWallet'));
    expect(find.text('SAVED DCR'), findsOneWidget);
    expect(find.byKey(const ValueKey('wallet-total-balance')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wallet dashboard follows Go overview and updates auto-sync', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final backend = _FakeWalletBackend()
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
    await tester.tap(find.widgetWithText(FilledButton, 'Open wallet'));
    await tester.pumpAndSettle();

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

  testWidgets('send action unlocks a locked wallet before opening send', (
    tester,
  ) async {
    final backend = _FakeWalletBackend()..locked = true;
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
    expect(find.byKey(const ValueKey('unlock-passphrase')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('unlock-passphrase')),
      'test passphrase',
    );
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Unlock wallet'),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock wallet'));
    await tester.pumpAndSettle();

    expect(
      backend.calls,
      containsAllInOrder(['unlockWallet', 'walletOverview', 'accounts']),
    );
    expect(find.byKey(const ValueKey('send-address')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wallet dashboard hides send for watch-only wallets', (
    tester,
  ) async {
    final backend = _FakeWalletBackend();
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
    final backend = _FakeWalletBackend();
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
    final backend = _FakeWalletBackend();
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
    final backend = _FakeWalletBackend();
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
    final backend = _FakeWalletBackend();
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
    final backend = _FakeWalletBackend();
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
    final backend = _FakeWalletBackend()..synced = false;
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
    final backend = _FakeWalletBackend();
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

    await tester.pumpWidget(_welcomeApp(_FakeWalletBackend()));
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

class _FakeWalletBackend implements WalletBackend {
  final List<String> calls = [];
  final Map<int, String> _walletNames = {};
  List<Map<String, Object?>> existingWallets = [];
  bool _watchOnly = false;
  bool locked = false;
  bool _autoSync = false;
  bool synced = true;
  bool syncing = false;
  bool _nextAddress = false;
  bool _accountCreated = false;

  @override
  Future<Map<String, dynamic>> initialize(String network) async => {
    'network': network,
    'wallets': existingWallets,
  };

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    calls.add(method);
    if (method == 'createWallet' ||
        method == 'restoreWallet' ||
        method == 'importWatchOnly') {
      _walletNames[42] = params['name'] as String;
      _watchOnly = method == 'importWatchOnly';
    }
    if (method == 'unlockWallet') locked = false;
    if (method == 'lockWallet') locked = true;
    if (method == 'setWalletAutoSync') {
      _autoSync = params['enabled'] as bool;
      syncing = _autoSync && !synced;
    }
    if (method == 'receiveAddress') _nextAddress = params['next'] as bool;
    if (method == 'createAccount') _accountCreated = true;
    return switch (method) {
      'createWallet' || 'restoreWallet' || 'importWatchOnly' => {
        'id': 42,
        'name': params['name'] as String,
        'asset': params['asset'] as String,
      },
      'getSeed' => {'value': 'alpha beta gamma delta epsilon zeta'},
      'walletOverview' => {
        'id': params['walletId'],
        'name': _walletNames[params['walletId'] as int],
        'asset': 'DCR',
        'watchOnly': _watchOnly,
        'backupNeeded': true,
        'opened': true,
        'locked': locked,
        'autoSync': _autoSync,
        'synced': synced,
        'syncing': syncing,
        'peers': 4,
        'blockHeight': 123,
        'total': '1.00000000',
        'spendable': '0.75000000',
        'lockedFunds': '0.25000000',
      },
      'unlockWallet' || 'lockWallet' => {
        'id': params['walletId'],
        'name': 'Saved DCR',
        'asset': 'DCR',
        'watchOnly': _watchOnly,
        'backupNeeded': true,
        'opened': true,
        'locked': locked,
        'autoSync': _autoSync,
        'synced': synced,
        'syncing': syncing,
        'peers': 4,
        'blockHeight': 123,
        'total': '1.00000000',
        'spendable': '0.75000000',
        'lockedFunds': '0.25000000',
      },
      'setWalletAutoSync' => {
        'id': params['walletId'],
        'name': _walletNames[params['walletId'] as int] ?? 'Saved DCR',
        'asset': 'DCR',
        'watchOnly': _watchOnly,
        'backupNeeded': true,
        'opened': true,
        'locked': locked,
        'autoSync': _autoSync,
        'synced': synced,
        'syncing': syncing,
        'peers': 4,
        'blockHeight': 123,
        'total': '1.00000000',
        'spendable': '0.75000000',
        'lockedFunds': '0.25000000',
      },
      'accounts' => {
        'accounts': [
          {
            'number': 0,
            'name': 'Default',
            'total': '1.00000000',
            'spendable': '0.75000000',
            'locked': '0.25000000',
          },
          if (_accountCreated)
            {
              'number': 1,
              'name': 'Savings',
              'total': '0.00000000',
              'spendable': '0.00000000',
              'locked': '0.00000000',
            },
        ],
      },
      'createAccount' => {
        'number': 1,
        'name': params['name'],
        'total': '0.00000000',
        'spendable': '0.00000000',
        'locked': '0.00000000',
      },
      'renameAccount' => {
        'number': params['accountNumber'],
        'name': params['name'],
        'total': '1.00000000',
        'spendable': '0.75000000',
        'locked': '0.25000000',
      },
      'sendPrepare' => {
        'amount': params['sendMax'] as bool
            ? '0.75000000'
            : params['amount'] as String,
        'fee': '0.00001000',
        'estimatedSize': 250,
      },
      'sendBroadcast' => {'hash': 'deadbeef01234567'},
      'changeWalletPassphrase' => {'network': 'mainnet', 'wallets': <Object>[]},
      'deleteWallet' => {'network': 'mainnet', 'wallets': <Object>[]},
      'receiveAddress' => {
        'address': _nextAddress ? 'DCR-next-address' : 'DCR-receive-address',
      },
      'renameWallet' => {
        'id': params['walletId'],
        'name': params['name'],
        'asset': 'DCR',
      },
      'transactions' => {
        'transactions': [
          {
            'hash': 'abcdef0123456789',
            'type': 'Regular',
            'timestamp': 1730000000,
            'blockHeight': 123,
            'direction': 1,
            'amount': '0.25000000',
            'fee': '0.00001000',
            'label': 'History deposit',
          },
        ],
        'hasMore': false,
      },
      'transactionDetails' => {
        'hash': params['hash'],
        'type': 'Regular',
        'timestamp': 1730000000,
        'blockHeight': 123,
        'direction': 1,
        'amount': '0.25000000',
        'fee': '0.00001000',
        'label': 'History deposit',
        'version': 1,
        'lockTime': 0,
        'size': 250,
        'feeRate': 10,
        'inputs': [
          {
            'previousOutpoint': 'previous:0',
            'amount': '0.30000000',
            'accountNumber': 0,
          },
        ],
        'outputs': [
          {
            'index': 0,
            'amount': '0.25000000',
            'scriptType': 'pubkeyhash',
            'address': 'DsTestAddress',
            'internal': false,
            'accountNumber': 0,
          },
        ],
      },
      'accountDetails' => {
        'number': params['accountNumber'],
        'name': 'Default',
        'total': '1.00000000',
        'spendable': '0.75000000',
        'locked': '0.25000000',
        'immatureReward': '0.00000000',
        'immatureStakeGeneration': '0.00000000',
        'lockedByTickets': '0.00000000',
        'votingAuthority': '0.00000000',
        'hdPath': "m / 44' / 42' / 0'",
        'extendedPublicKey': 'public-key-value',
      },
      'status' => {'network': 'mainnet', 'wallets': <Object>[]},
      _ => throw WalletBackendException('Unexpected method: $method'),
    };
  }

  @override
  Future<void> close() async {}
}
