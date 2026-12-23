import 'package:cryptopower_flutter/wallet_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_wallet_backend.dart';

class _Fees extends FakeWalletBackend {
  final prepared = <Map<String, Object?>>[];
  final sent = <Map<String, Object?>>[];
  bool chargeProcessing = false;
  bool ignoreRate = false;

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    final data = await super.call(method, params);
    if (method == 'accounts') return {...data, 'reviewedSend': true};
    if (method == 'sendPrepare') {
      prepared.add(params);
      return {
        ...data,
        'draft': 9,
        if (chargeProcessing) ...{
          'serviceFee': '0.00001000 BTC',
          'serviceFeeAddress': 'fixture-payee',
        },
        'estimatedSizeUnit': 'vB',
        'feeRate': ignoreRate ? 50000 : params['feeRate'] ?? 50000,
      };
    }
    if (method == 'sendBroadcast') sent.add(params);
    return data;
  }
}

void main() {
  for (final (asset, unit) in [('BTC', 'Sat'), ('LTC', 'Lit')]) {
    testWidgets('$asset binds the editable rate to review and confirmation', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(480, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final backend = _Fees()..chargeProcessing = asset == 'BTC';
      await tester.pumpWidget(
        MaterialApp(
          home: SendScreen(backend: backend, walletId: 7, asset: asset),
        ),
      );
      await tester.pumpAndSettle();
      Finder field(String id) => find.byKey(ValueKey('send-$id'));
      final rate = field('fee-rate');
      final review = find.text('Review fee');
      expect(find.text('Fee rate ($unit/kvB)'), findsOneWidget);
      await tester.enterText(field('address'), 'fixture');
      await tester.enterText(field('amount'), '0.01');
      for (final invalid in ['1.5', '0', '999', '9999999999999999']) {
        await tester.enterText(rate, invalid);
        await tester.pumpAndSettle();
        expect(tester.widget<FilledButton>(field('confirm')).onPressed, isNull);
      }
      expect(backend.prepared, isEmpty);
      await tester.enterText(rate, '1100');
      await tester.pumpAndSettle();
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(backend.prepared.single['feeRate'], 1100);
      expect(find.text('1100 $unit/kvB · 250 vB'), findsOneWidget);
      await tester.tap(find.byTooltip('Use wallet default'));
      await tester.pumpAndSettle();
      expect(find.text('Estimated network fee'), findsNothing);
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(backend.prepared.last.containsKey('feeRate'), isFalse);
      expect(find.text('50000 $unit/kvB · 250 vB'), findsOneWidget);
      await tester.enterText(rate, '2500');
      await tester.enterText(field('passphrase'), 'fixture-only');
      await tester.pumpAndSettle();
      backend.ignoreRate = true;
      await tester.tap(field('confirm'));
      await tester.pumpAndSettle();
      expect(find.textContaining('could not confirm'), findsOneWidget);
      expect(backend.sent, isEmpty);
      backend.ignoreRate = false;
      await tester.tap(field('confirm'));
      await tester.pumpAndSettle();
      expect(find.text('Fee rate: 2500 $unit/kvB · 250 vB'), findsOneWidget);
      expect(find.textContaining('Estimated network fee:'), findsOneWidget);
      if (asset == 'BTC') {
        expect(find.text('Processing fee: 0.00001000 BTC'), findsOneWidget);
        expect(find.text('fixture-payee'), findsOneWidget);
        expect(find.text('Total cost: 0.01002000 BTC'), findsOneWidget);
        expect(find.text('Balance after send: 0.73998000 BTC'), findsOneWidget);
      } else {
        expect(find.textContaining('Processing fee'), findsNothing);
        expect(find.text('Total cost: 0.01001000 LTC'), findsOneWidget);
      }
      await tester.tap(find.text('Confirm and send'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(backend.sent.single['feeRate'], 2500);
      expect(backend.sent.single['draft'], 9);
      expect(
        backend.sent.single['serviceFee'],
        asset == 'BTC' ? '0.00001000 BTC' : null,
      );
      expect(
        backend.sent.single['serviceFeeAddress'],
        asset == 'BTC' ? 'fixture-payee' : null,
      );
    });
  }
}
