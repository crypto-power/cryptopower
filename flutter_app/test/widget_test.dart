import 'package:cryptopower_flutter/backend/wallet_backend.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cryptopower_flutter/main.dart';

void main() {
  testWidgets('welcome screen presents app identity and add-wallet action', (
    tester,
  ) async {
    await tester.pumpWidget(CryptopowerApp(backend: _FakeWalletBackend()));
    await tester.pumpAndSettle();

    expect(find.text('CRYPTOPOWER'), findsOneWidget);
    expect(find.text('Mainnet'), findsOneWidget);
    expect(find.text('Welcome to Cryptopower Wallet.'), findsOneWidget);
    expect(find.text('Add Wallet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('new wallet flow creates and backs up a Go wallet', (
    tester,
  ) async {
    final backend = _FakeWalletBackend();
    await tester.pumpWidget(CryptopowerApp(backend: backend));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add Wallet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create a new wallet'));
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
    expect(find.text('Wallet'), findsOneWidget);
    expect(find.text('Test DCR'), findsOneWidget);
  });

  testWidgets('wallet setup rejects mismatched passphrases', (tester) async {
    await tester.pumpWidget(CryptopowerApp(backend: _FakeWalletBackend()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Wallet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create a new wallet'));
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
    await tester.pumpWidget(CryptopowerApp(backend: backend));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Wallet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore an existing wallet'));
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

    expect(backend.calls, ['restoreWallet']);
    expect(find.text('Restored DCR'), findsOneWidget);
    expect(find.text('DCR'), findsOneWidget);
  });

  testWidgets('watch-only import calls the Go import operation', (
    tester,
  ) async {
    final backend = _FakeWalletBackend();
    await tester.pumpWidget(CryptopowerApp(backend: backend));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Wallet'));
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

    expect(backend.calls, ['importWatchOnly']);
    expect(find.text('Read-only DCR'), findsOneWidget);
  });

  testWidgets('welcome screen remains usable on a compact display', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(CryptopowerApp(backend: _FakeWalletBackend()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add Wallet'));

    expect(find.text('Add Wallet'), findsOneWidget);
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

class _FakeWalletBackend implements WalletBackend {
  final List<String> calls = [];

  @override
  Future<Map<String, dynamic>> initialize(String network) async => {
    'network': network,
    'wallets': <Object>[],
  };

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    calls.add(method);
    return switch (method) {
      'createWallet' || 'restoreWallet' || 'importWatchOnly' => {
        'id': 42,
        'name': params['name'] as String,
        'asset': params['asset'] as String,
      },
      'getSeed' => {'value': 'alpha beta gamma delta epsilon zeta'},
      'status' => {'network': 'mainnet', 'wallets': <Object>[]},
      _ => throw WalletBackendException('Unexpected method: $method'),
    };
  }

  @override
  Future<void> close() async {}
}
