import 'package:cryptopower_flutter/wallet_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fake_wallet_backend.dart';

class _Exchange extends FakeWalletBackend {
  bool enabled = true, expired = false, waiting = true, noRoute = false;
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    calls.add(method);
    switch (method) {
      case 'exchangeHistory':
        return {
          'servers': ['godex', 'changenow'],
          'orders': [],
          'enabled': enabled,
        };
      case 'status':
        return {
          'wallets': [
            {'id': 1, 'name': 'Savings', 'asset': 'BTC', 'opened': true},
            {
              'id': 2,
              'name': 'Wallet',
              'asset': 'LTC',
              'opened': true,
              'watchOnly': true,
            },
          ],
        };
      case 'accounts':
        return {
          'accounts': [
            {
              'name': 'main',
              'number': 7,
              'canSendReceive': true,
              'canSend': true,
              'spendable': '0.5 BTC',
            },
          ],
        };
      case 'convertPreview':
        expect(params['amount'], '0.1');
        expect(params['from'], {'walletId': 1, 'account': 7, 'symbol': 'BTC'});
        expect(params['to'], {'walletId': 2, 'account': 7, 'symbol': 'LTC'});
        return {
          'offers': [
            if (!noRoute) ...[
              {
                'server': 'godex',
                'receive': 24,
                'rate': 240,
                'min': 0.01,
                'max': 0,
              },
              {
                'server': 'changenow',
                'receive': 23,
                'rate': 230,
                'min': 0,
                'max': 0,
              },
            ],
          ],
          'limits': [
            if (noRoute) {'server': 'godex', 'min': 0.2, 'max': 0},
          ],
          'quote': 99,
          'expires': expired
              ? 1
              : DateTime.now().millisecondsSinceEpoch ~/ 1000 + 60,
          'destination': 'receive',
          'refund': 'refund',
        };
      case 'convertCreate':
      case 'exchangeRefresh':
        if (method == 'convertCreate') expect(params, {'quote': 99});
        return {
          'id': 'abc',
          'address': 'deposit',
          'amount': 0.1,
          'ordered': 24,
          'destination': 'receive',
          'server': 'godex',
          'awaitingDeposit': waiting,
        };
      case 'sendPrepare':
        expect(params, {
          'walletId': 1,
          'accountNumber': 7,
          'amount': '0.1',
          'address': 'deposit',
        });
        return {'fee': '0.00001 BTC', 'draft': 42};
      default:
        throw StateError(method);
    }
  }
}

Future<void> start(WidgetTester t, _Exchange b) async {
  await t.pumpWidget(
    MaterialApp(
      theme: ThemeData(platform: TargetPlatform.iOS),
      home: QuickConvert(b),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, String text) async {
  await t.ensureVisible(find.text(text));
  await t.pumpAndSettle();
  await t.tap(find.text(text));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Exchange permission blocks all price requests', (t) async {
    final b = _Exchange()..enabled = false;
    await start(t, b);
    expect(find.text('Network Privacy'), findsOneWidget);
    expect(b.calls, ['exchangeHistory']);
  });
  for (final mode in ['cancel', 'expired', 'limits', 'fund', 'closed']) {
    testWidgets('iOS Quick Convert · $mode', (t) async {
      final b = _Exchange()
        ..expired = mode == 'expired'
        ..waiting = mode != 'closed'
        ..noRoute = mode == 'limits';
      await start(t, b);
      expect(
        t
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.swap_vert),
            )
            .onPressed,
        isNull,
      );
      expect(b.calls, isNot(contains('convertPreview')));
      await t.enterText(find.byType(TextField), '0,1');
      await tap(t, 'Preview conversion');
      if (mode == 'limits') {
        expect(
          find.textContaining('Min 0.2', findRichText: true),
          findsOneWidget,
        );
        expect(b.calls, isNot(contains('convertCreate')));
        return;
      }
      expect(
        find.textContaining('Best estimate · godex', findRichText: true),
        findsOneWidget,
      );
      await tap(t, mode == 'cancel' ? 'Cancel' : 'Confirm');
      if (mode == 'cancel' || mode == 'expired') {
        expect(b.calls, isNot(contains('convertCreate')));
        return;
      }
      expect(b.calls.last, 'convertCreate');
      await tap(t, 'Review deposit and fees');
      if (mode == 'closed') {
        expect(b.calls.last, 'exchangeRefresh');
        expect(
          find.textContaining('Deposit unavailable', findRichText: true),
          findsOneWidget,
        );
        return;
      }
      expect(
        find.textContaining('0.00001 BTC', findRichText: true),
        findsOneWidget,
      );
      await tap(t, 'Cancel');
      expect(b.calls.last, 'sendPrepare');
    });
  }
}
