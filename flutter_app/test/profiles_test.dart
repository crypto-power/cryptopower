import 'package:cryptopower_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fake_wallet_backend.dart';

class _Profiles extends FakeWalletBackend {
  Map<String, Object?>? submitted;
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    switch (method) {
      case 'profiles':
        return {
          'evm': true,
          'profiles': [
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
            .widget<CheckboxListTile>(find.byType(CheckboxListTile).first)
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
}
