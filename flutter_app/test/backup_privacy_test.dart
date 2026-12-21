import 'package:cryptopower_flutter/seed_backup.dart';
import 'package:cryptopower_flutter/backend/wallet_backend.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fake_wallet_backend.dart';

class _ProtectedWallet extends FakeWalletBackend {
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) {
    if (method == 'getSeed' && params['passphrase'] != 'right') {
      throw const WalletBackendException('invalid_passphrase');
    }
    return super.call(method, params);
  }
}

void main() {
  testWidgets(
    'background hides recovery words until spending password is verified',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: SeedBackupScreen(
            backend: _ProtectedWallet(),
            walletId: 42,
            seed: 'alpha beta gamma delta epsilon zeta',
            onDone: () {},
          ),
        ),
      );
      Future<void> tap(Finder target) async {
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        await t.pumpAndSettle();
      }

      for (var i = 0; i < 5; i++) {
        await tap(find.byKey(ValueKey('warning-$i')));
      }
      await tap(find.text('View seed phrase'));
      final words = find.byKey(const ValueKey('recovery-phrase'));
      expect(words, findsOneWidget);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(state);
        await t.pump();
      }
      expect(words, findsNothing);
      for (final password in ['wrong', 'right']) {
        await tap(find.text('Unlock'));
        await t.enterText(find.byType(TextField), password);
        await tap(find.text('Confirm'));
        expect(words, password == 'right' ? findsOneWidget : findsNothing);
      }
    },
  );
}
