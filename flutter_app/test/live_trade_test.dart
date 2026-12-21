import 'package:cryptopower_flutter/backend/wallet_backend.dart';
import 'package:cryptopower_flutter/live_trade.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Backend implements WalletBackend {
  final calls = <String, Map<String, Object?>>{};
  int tier = 1;
  int overlap = 0;
  Map<String, Object> get market => {
    'base': 'DCR',
    'quote': 'BTC',
    'host': 'example.test:7232',
    'market': 'dcr_btc',
    'tier': tier,
    'pending': tier == 0 ? 1 : 0,
    'lot': 10000000,
    'step': 10,
    'connected': true,
    'baseLinked': true,
    'quoteLinked': true,
    'baseAvailable': 50000000,
    'quoteAvailable': 3000000,
    'spot': {
      'rate': 23150,
      'vol24': 100000000,
      'change24': .0123,
      'high24': 24150,
      'low24': 21200,
    },
  };
  @override
  Future<Map<String, dynamic>> initialize(String network) async => {};
  @override
  Future<void> close() async {}
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    calls[method] = params;
    switch (method) {
      case 'dexOpen':
        return {
          'loggedIn': true,
          'markets': [market],
          'orders': [],
        };
      case 'status':
        return {
          'wallets': [
            {'id': 1, 'asset': 'DCR', 'name': 'dex-dcr', 'opened': true},
            {'id': 2, 'asset': 'BTC', 'name': 'dex-btc', 'opened': true},
          ],
        };
      case 'accounts':
        return {
          'accounts': [
            {
              'number': 0,
              'name': 'default',
              'canSendReceive': true,
              'canSend': true,
            },
          ],
        };
      case 'dexBook':
        return {
          'epoch': 24,
          'mid': 23150,
          'market': market,
          'orders': [
            {'quantity': 5000000, 'rate': 23140, 'sell': false},
            {'quantity': 10000000, 'rate': 23160, 'sell': true},
          ],
        };
      case 'dexEstimate':
      case 'dexReview':
        return {
          ...params,
          'review': 42,
          'quantity': 20000000,
          'estimate': {
            'swap': {
              'estimate': {'maxFees': 120},
            },
            'redeem': {
              'estimate': {'realisticBestCase': 20},
            },
          },
        };
      case 'exchangeHistory':
        if (overlap > 0) {
          overlap--;
          throw const WalletBackendException(
            'a wallet operation is in progress',
          );
        }
        return {
          'enabled': true,
          'lastSynced': 0,
          'servers': ['godex', 'trocador', 'changenow', 'flypme'],
          'orders': [
            for (final s in ['godex', 'trocador'])
              {
                'id': s,
                'server': s,
                'from': 'DCR',
                'to': 'BTC',
                'amount': 1,
                'receive': .002,
                'status': 'Completed',
                'created': 100,
              },
          ],
        };
      case 'exchangeRate':
        return {'min': .4, 'max': 3, 'rate': .003};
      case 'exchangeQuote':
        return {
          ...params,
          'quote': 4,
          'from': 'DCR',
          'to': 'BTC',
          'receive': .006,
          'rate': .003,
          'destination': 'dest',
          'refund': 'refund',
        };
      case 'exchangeSync':
        return {};
      default:
        throw StateError(method);
    }
  }
}

Future<_Backend> _start(WidgetTester tester, {int tier = 1}) async {
  await tester.binding.setSurfaceSize(const Size(360, 740));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final backend = _Backend()..tier = tier;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: LiveTradeTabs(backend: backend)),
    ),
  );
  await tester.pumpAndSettle();
  return backend;
}

Future<void> tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Overview reads cached trades and opens history without starting DEX',
    (tester) async {
      final backend = _Backend();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => RecentTrades(
                backend: backend,
                onViewAll: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => Scaffold(
                      body: LiveTradeTabs(backend: backend, showHistory: true),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(backend.calls.keys, ['exchangeHistory']);
      await tester.tap(find.textContaining('Godex · Completed'));
      await tester.pumpAndSettle();
      expect(find.text('All servers'), findsOneWidget);
      expect(backend.calls.containsKey('dexOpen'), isFalse);
    },
  );

  testWidgets(
    'A pending bond blocks trading while the order book stays readable',
    (tester) async {
      final backend = await _start(tester, tier: 0);
      expect(find.textContaining('Effective tier 0'), findsOneWidget);
      expect(find.text('Epoch 24'), findsOneWidget);
      expect(find.text('0.0002314'), findsOneWidget);
      expect(find.text('+1.23%'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Buy DCR'))
            .onPressed,
        isNull,
      );
      backend.tier = 1;
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(find.textContaining('Effective tier 0'), findsNothing);
      expect(backend.calls.containsKey('dexReview'), isFalse);
    },
  );
  testWidgets(
    'Immediate DEX review uses exact price and lots without submitting on cancel',
    (tester) async {
      final backend = await _start(tester);
      await tester.enterText(find.byKey(const ValueKey("Lots I'll get")), '2');
      await tester.pumpAndSettle();
      expect(find.text('0.0000463'), findsOneWidget);
      await tap(tester, find.text('Immediate'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(backend.calls['dexEstimate']?['rate'], 23150);
      await tap(tester, find.text('Buy DCR'));
      expect(backend.calls['dexReview']?['immediate'], true);
      expect(backend.calls['dexReview']?['lots'], 2);
      expect(find.text('Submit limit order'), findsOneWidget);
      await tap(tester, find.text('Cancel'));
      expect(backend.calls.containsKey('dexConfirm'), false);
    },
  );
  testWidgets('Market buys use quote atoms and never submit lots', (
    tester,
  ) async {
    final backend = await _start(tester);
    await tap(tester, find.text('Limit'));
    await tap(tester, find.text('Market').last);
    await tester.enterText(
      find.byKey(const ValueKey("Total I'll give")),
      '0.00123456',
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('Buy DCR'));
    final params = backend.calls['dexReview']!;
    expect(params['quoteBudget'], 123456);
    expect(params.containsKey('lots'), false);
    expect(params.containsKey('rate'), false);
    expect(params['immediate'], false);
    await tap(tester, find.text('Cancel'));
  });
  testWidgets(
    'CEX rate preview, approval, account swap, order sync and server filter',
    (tester) async {
      final backend = await _start(tester);
      backend.overlap = 1;
      await tap(tester, find.text('Centralized Exchange'));
      expect(backend.overlap, 0);
      expect(find.text('Source: dex-dcr[default]'), findsOneWidget);
      await tap(tester, find.text('Select Server'));
      await tap(tester, find.text('Godex').last);
      expect(backend.calls.containsKey('exchangeQuote'), false);
      await tester.enterText(find.byType(TextField), '2');
      await tester.pumpAndSettle();
      expect(find.text('0.006'), findsOneWidget);
      await tap(tester, find.text('Create order'));
      expect(backend.calls['exchangeQuote']?['walletId'], 1);
      expect(find.text('Create exchange order'), findsOneWidget);
      await tap(tester, find.text('Cancel'));
      expect(backend.calls.containsKey('exchangeCreate'), false);
      await tap(tester, find.byTooltip('Swap wallets'));
      expect(find.text('Source: dex-btc[default]'), findsOneWidget);
      expect(backend.calls['exchangeRate']?['walletId'], 2);
      await tap(tester, find.byTooltip('Sync orders'));
      expect(backend.calls.containsKey('exchangeSync'), true);
      await tap(tester, find.text('View all orders'));
      await tap(tester, find.text('All servers'));
      await tap(
        tester,
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Trocador'),
      );
      expect(find.textContaining('Godex · Completed'), findsNothing);
      expect(find.textContaining('Trocador · Completed'), findsOneWidget);
    },
  );
}
