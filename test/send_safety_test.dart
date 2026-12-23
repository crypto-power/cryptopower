import 'package:cryptopower_flutter/wallet_screens.dart';
import 'package:cryptopower_flutter/backend/wallet_backend.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fake_wallet_backend.dart';

class _ReviewBackend extends FakeWalletBackend {
  bool wrongPassword = false;
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    final data = await super.call(method, params);
    switch (method) {
      case 'accounts':
        return {...data, 'network': 'testnet', 'reviewedSend': true};
      case 'sendPrepare':
        return {...data, 'draft': 7};
      case 'sendBroadcast':
        expect(params['draft'], 7);
        if (wrongPassword) {
          throw const WalletBackendException('invalid_passphrase');
        }
        return {'hash': ''};
      default:
        return data;
    }
  }
}

void main() {
  for (final scenario in ['suspension', 'wrong password', 'missing ID']) {
    final pause = scenario == 'suspension';
    final wrong = scenario == 'wrong password';
    testWidgets(
      pause
          ? 'suspension invalidates review and clears passphrase'
          : wrong
          ? 'rejected password requires a fresh review'
          : 'missing transaction ID blocks accidental retry',
      (tester) async {
        tester.view.physicalSize = const Size(460, 1500);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final backend = _ReviewBackend()..wrongPassword = wrong;
        await tester.pumpWidget(
          MaterialApp(
            home: SendScreen(backend: backend, walletId: 1, asset: 'DCR'),
          ),
        );
        await tester.pumpAndSettle();
        Finder field(String id) => find.byKey(ValueKey('send-$id'));
        await tester.enterText(field('address'), 'fixture');
        await tester.enterText(field('amount'), '0.1');
        await tester.enterText(field('passphrase'), 'fixture-only');
        await tester.ensureVisible(field('confirm'));
        await tester.pumpAndSettle();
        await tester.tap(field('confirm'));
        await tester.pumpAndSettle();
        expect(find.text('Network: TESTNET'), findsOneWidget);
        if (pause) {
          for (final state in [
            AppLifecycleState.inactive,
            AppLifecycleState.hidden,
            AppLifecycleState.paused,
            AppLifecycleState.hidden,
            AppLifecycleState.inactive,
            AppLifecycleState.resumed,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(state);
            await tester.pump();
          }
          await tester.pumpAndSettle();
        }
        await tester.tap(
          find.byKey(const ValueKey('confirm-send-transaction')),
        );
        await tester.pumpAndSettle();
        expect(
          backend.calls.where((e) => e == 'sendBroadcast').length,
          pause ? 0 : 1,
        );
        expect(find.text('Transaction sent'), findsNothing);
        expect(
          tester.widget<TextField>(field('passphrase')).controller!.text,
          isEmpty,
        );
        if (wrong) {
          expect(
            find.textContaining('Incorrect wallet passphrase'),
            findsOneWidget,
          );
          expect(
            tester.widget<FilledButton>(field('confirm')).onPressed,
            isNotNull,
          );
        } else if (!pause) {
          expect(
            find.textContaining('Check transaction history'),
            findsOneWidget,
          );
          expect(
            tester.widget<FilledButton>(field('confirm')).onPressed,
            isNull,
          );
        }
      },
    );
  }
}
