import 'package:cryptopower_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fake_wallet_backend.dart';

class _Profiles extends FakeWalletBackend {
  Map<String, Object?>? submitted;
  bool standaloneOnly = false;
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    switch (method) {
      case 'status':
        return {'wallets': existingWallets};
      case 'profiles':
        return {
          'network': 'testnet',
          'evm': true,
          'networks': [
            {
              'chainId': 1,
              'name': 'Ethereum',
              'symbol': 'ETH',
              'tokens': [
                {'symbol': 'USDC', 'contract': 'abc'},
              ],
            },
            {'chainId': 8453, 'name': 'Base', 'symbol': 'ETH'},
          ],
          'profiles': standaloneOnly
              ? []
              : [
                  {
                    'walletId': 42,
                    'name': 'Everyday',
                    'assets': ['BTC'],
                    'verified': verified,
                  },
                ],
        };
      case 'addProfileAssets':
        submitted = params;
        return {};
      case 'createProfile':
        submitted = params;
        return super.call('createWallet', params);
      default:
        return super.call(method, params);
    }
  }
}

void main() {
  testWidgets(
    'Standalone wallet can start TRON setup without changing existing wallets',
    (tester) async {
      final backend = _Profiles()
        ..standaloneOnly = true
        ..existingWallets = [
          {'name': 'wallet-1'},
        ];
      await tester.pumpWidget(
        MaterialApp(home: ProfileAssets(backend, initialAsset: 'TRX')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Enable TRON Nile'), findsOneWidget);
      await tester.tap(find.text('Create multi-asset wallet'));
      await tester.pumpAndSettle();
      final setup = tester.widget<WalletSetupScreen>(
        find.byType(WalletSetupScreen),
      );
      expect(setup.profile, isTrue);
      expect(setup.requestedProfileAsset, 'TRX');
      expect(find.text('wallet-2'), findsOneWidget);
      expect(backend.submitted, isNull);
    },
  );

  testWidgets('No profile offers dedicated multi-asset restore', (
    tester,
  ) async {
    final backend = _Profiles()..standaloneOnly = true;
    await tester.pumpWidget(MaterialApp(home: ProfileAssets(backend)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore multi-asset wallet'));
    await tester.pumpAndSettle();
    expect(find.text('24-word seed'), findsOneWidget);
    expect(backend.submitted, isNull);
  });

  testWidgets(
    'After backup only the requested network is selected for review',
    (tester) async {
      final backend = _Profiles()..verified = true;
      final home = WalletHomeScreen(
        backend: backend,
        walletId: 42,
        name: 'Everyday',
        asset: 'BTC',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ProfileAssets(backend, home: home, initialAsset: 'SOL'),
        ),
      );
      await tester.pumpAndSettle();
      for (final key in ['SOL', 'SOL/USDT', 'TRX']) {
        final tile = find.byKey(ValueKey(key));
        await tester.scrollUntilVisible(tile, 80);
        expect(tester.widget<SwitchListTile>(tile).value, key == 'SOL');
      }
      expect(backend.submitted, isNull);
    },
  );

  testWidgets('Create suggests the first unused name and accepts edits', (
    tester,
  ) async {
    final backend = _Profiles()
      ..existingWallets = [
        {'name': 'Wallet-1 · DCR'},
        {'name': 'wallet-2'},
      ];
    await tester.pumpWidget(
      MaterialApp(home: WalletSetupScreen(backend: backend, profile: true)),
    );
    await tester.pumpAndSettle();
    expect(find.text('wallet-3'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('wallet-name')),
      'Savings',
    );
    await tester.pumpAndSettle();
    expect(find.text('Savings'), findsOneWidget);
  });

  testWidgets('Interrupted restore clears indexed, pasted and pending words', (
    tester,
  ) async {
    Future<void> interrupt() async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      MaterialApp(
        home: WalletSetupScreen(
          backend: _Profiles(),
          profile: true,
          restore: true,
        ),
      ),
    );
    final word = find.byKey(const ValueKey('recovery-word-0'));
    final paste = find.byKey(const ValueKey('wallet-seed'));
    await tester.enterText(word, 'example');
    await interrupt();
    expect(find.text('example'), findsNothing);
    await tester.tap(find.text('Paste Seed Words'));
    await tester.pumpAndSettle();
    final draft = List.filled(24, 'sample').join(' ');
    await tester.enterText(paste, draft);
    await interrupt();
    expect(find.text(draft), findsNothing);
    await tester.enterText(paste, draft);
    await tester.ensureVisible(find.text('Next'));
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('wallet-name')), findsOneWidget);
    await interrupt();
    expect(word, findsOneWidget);
    expect(find.text(draft), findsNothing);
  });

  testWidgets('Profile creation fixes the backup length and opens backup', (
    tester,
  ) async {
    final backend = _Profiles();
    await tester.pumpWidget(
      MaterialApp(home: WalletSelectionScreen(backend: backend)),
    );
    await tester.tap(find.text('Create multi-asset wallet'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('wallet-seed-length')), findsNothing);
    expect(find.text('wallet-1'), findsOneWidget);
    for (final field in [
      'wallet-name',
      'wallet-passphrase',
      'wallet-passphrase-confirm',
    ]) {
      await tester.enterText(
        find.byKey(ValueKey(field)),
        field == 'wallet-name' ? 'Everyday' : 'test passphrase',
      );
    }
    await tester.ensureVisible(find.text('Continue'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(backend.submitted?['seedWordCount'], 24);
    expect(find.text('Keep in mind'), findsOneWidget);
  });
  testWidgets('Restore only offers the 24-word profile phrase', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: WalletSetupScreen(
          backend: _Profiles(),
          profile: true,
          restore: true,
        ),
      ),
    );
    expect(find.text('24-word seed'), findsOneWidget);
    expect(find.text('Hex'), findsNothing);
  });
  testWidgets(
    'Add assets requests the password without requesting another phrase',
    (tester) async {
      final backend = _Profiles()..verified = true;
      await tester.pumpWidget(
        MaterialApp(home: WalletSelectionScreen(backend: backend)),
      );
      await tester.tap(find.text('Add assets to a profile'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SwitchListTile>(find.byType(SwitchListTile).first)
            .onChanged,
        isNull,
      );
      await tester.tap(find.text('Litecoin'));
      await tester.ensureVisible(find.text('Add selected assets'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add selected assets'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'test passphrase');
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(backend.submitted?['assets'], ['LTC']);
      expect(backend.submitted?['walletId'], 42);
      expect(backend.submitted?.containsKey('seed'), false);
    },
  );

  testWidgets('A token adds only its own network and contract', (tester) async {
    final backend = _Profiles()..verified = true;
    await tester.pumpWidget(MaterialApp(home: ProfileAssets(backend)));
    await tester.pumpAndSettle();
    final token = find.byKey(const ValueKey('1/abc'));
    await tester.dragUntilVisible(
      token,
      find.byType(ListView),
      const Offset(0, -120),
    );
    await tester.pumpAndSettle();
    await tester.tap(token);
    await tester.pumpAndSettle();
    expect(
      tester.widget<SwitchListTile>(find.byKey(const ValueKey('1'))).value,
      isTrue,
    );
    expect(
      tester.widget<SwitchListTile>(find.byKey(const ValueKey('8453'))).value,
      isFalse,
    );
    await tester.tap(find.text('Add selected assets'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'test passphrase');
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(backend.submitted?['assets'], ['EVM']);
    expect(backend.submitted?['evmAssets'], ['1', '1/abc']);
  });
}
