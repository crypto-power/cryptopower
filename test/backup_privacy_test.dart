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
  for (final length in [12, 24, 33]) {
    testWidgets('Repeated words still have four options at length $length', (
      t,
    ) async {
      t.view.physicalSize = const Size(360, 720);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        MaterialApp(
          home: SeedBackupScreen(
            backend: _ProtectedWallet(),
            walletId: 42,
            seed: List.filled(
              length,
              length == 33 ? 'aardvark' : 'able',
            ).join(' '),
            onDone: () {},
          ),
        ),
      );
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.tap(f);
        await t.pumpAndSettle();
      }

      for (var i = 0; i < 5; i++) {
        await tap(find.byKey(ValueKey('warning-$i')));
      }
      await tap(find.text('View seed phrase'));
      await tap(find.text('I have written down all $length words'));
      final buttons = find.descendant(
        of: find.byKey(const ValueKey('word-0')),
        matching: find.byType(OutlinedButton),
      );
      final labels = t
          .widgetList<OutlinedButton>(buttons)
          .map((button) => (button.child as Text).data)
          .toSet();
      expect(labels, hasLength(4));
      expect(labels, contains(length == 33 ? 'aardvark' : 'able'));
      await tap(find.byType(Switch));
      await t.enterText(find.byType(TextField), 'discard this entry');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.text('Recovery phrase locked'), findsOneWidget);
      expect(find.text('discard this entry'), findsNothing);
    });
  }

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
