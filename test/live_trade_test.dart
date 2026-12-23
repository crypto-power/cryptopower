import 'package:cryptopower_flutter/backend/wallet_backend.dart';
import 'package:cryptopower_flutter/exchange_wallets.dart';
import 'package:cryptopower_flutter/live_trade.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Backend implements WalletBackend {
  final calls = <String, Map<String, Object?>>{};
  int tier = 1;
  bool soleWallet = false, multipleAccounts = false;
  bool registered = true, watching = false;
  int overlap = 0;
  List<String> recentServers = ['godex', 'trocador'];
  Map<String, Object> get market => {
    'base': 'DCR',
    'quote': 'BTC',
    'host': 'example.test:7232',
    'market': 'dcr_btc',
    'tier': tier,
    'viewOnly': watching,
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
            if (!soleWallet)
              {'id': 2, 'asset': 'BTC', 'name': 'dex-btc', 'opened': true},
          ],
        };
      case 'accounts':
        return {
          'accounts': [
            if (soleWallet)
              {
                'number': 77,
                'name': 'receive-only',
                'canSendReceive': true,
                'canSend': false,
              },
            {
              'number': 0,
              'name': 'default',
              'canSendReceive': true,
              'canSend': true,
            },
            if (multipleAccounts)
              {
                'number': 2,
                'name': 'savings',
                'canSendReceive': true,
                'canSend': true,
              },
          ],
        };
      case 'dexBookClose':
        return {};
      case 'dexWatch':
        watching = true;
        return {
          'loggedIn': true,
          'markets': [market],
          'orders': [],
        };
      case 'dexServer':
        return {
          'configured': registered || watching,
          'registered': registered,
          'host': params['host'],
          'target': 2,
          'tier': 1,
          'asset': 42,
          'bonds': [
            {
              'asset': 42,
              'symbol': 'DCR',
              'amount': 100000000,
              'linked': true,
              'required': 2,
            },
          ],
        };
      case 'dexBondOptionsReview':
      case 'dexBondReview':
        return {
          ...params,
          'asset': 'DCR',
          'tier': params['lots'],
          'currentTier': 1,
          'registered': registered,
          'target': 2,
          'amount': 100000000,
          'buffer': 5000,
          'cap': 800000000,
          'review': 45,
        };
      case 'dexMax':
        return {'lots': 3};
      case 'dexOrders':
        return {
          if (params['orderID'] == null) 'next': 'page2',
          'orders': [
            {
              'id': params['orderID'] == null ? 'fixture-1' : 'fixture-2',
              'sell': true,
              'type': 'limit',
              'quantity': 100000000,
              'rate': 12345,
              'filled': 100000000,
              'settled': '100%',
              'status': 'executed',
              'stamp': 100000,
              'matches': [
                {
                  'id': 'fixture-match',
                  'quantity': 100000000,
                  'rate': 12345,
                  'status': 'complete',
                  'redeem': 'fixture-redemption',
                },
              ],
            },
          ],
        };
      case 'dexBookUpdates':
      case 'dexBook':
        return {
          'stream': 17,
          'volume': {'base': 100000000, 'quote': 22405, 'end': 1700000000000},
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
            for (final s in recentServers)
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

Future<_Backend> _start(
  WidgetTester tester, {
  int tier = 1,
  bool soleWallet = false,
  bool multipleAccounts = false,
}) async {
  await tester.binding.setSurfaceSize(const Size(360, 740));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final backend = _Backend()
    ..tier = tier
    ..soleWallet = soleWallet
    ..multipleAccounts = multipleAccounts;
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

// The settings screen keeps its progress bar active while approval is pending.
Future<void> _approvalTap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pump(const Duration(milliseconds: 350));
  await tester.tap(target);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  testWidgets(
    'The sole DEX spending wallet and eligible account need no picker',
    (tester) async {
      final backend = await _start(tester, soleWallet: true);
      await tap(tester, find.byTooltip('DCRDEX settings'));
      expect(backend.calls['accounts']?['walletId'], 1);
      expect(find.text('dex-dcr · DCR'), findsOneWidget);
      expect(find.text('default'), findsOneWidget);
      expect(find.text('receive-only'), findsNothing);
      expect(find.byType(DropdownButtonFormField<int>), findsNothing);
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Link wallet'),
            )
            .onPressed,
        isNotNull,
      );
      expect(backend.calls.containsKey('dexWallet'), false);
    },
  );

  testWidgets(
    'A fixed DEX wallet still permits choosing another eligible account',
    (tester) async {
      final backend = await _start(
        tester,
        soleWallet: true,
        multipleAccounts: true,
      );
      await tap(tester, find.byTooltip('DCRDEX settings'));
      expect(find.byType(DropdownButtonFormField<int>), findsOneWidget);
      await tap(tester, find.text('default'));
      expect(find.text('receive-only'), findsNothing);
      await tap(tester, find.text('savings').last);
      await _approvalTap(tester, find.text('Link wallet'));
      expect(
        find.textContaining('dex-dcr · savings', findRichText: true),
        findsOneWidget,
      );
      await _approvalTap(tester, find.text('Cancel'));
      expect(backend.calls.containsKey('dexWallet'), false);
    },
  );

  testWidgets(
    'A single open wallet shows the CEX source and explains the missing destination',
    (tester) async {
      final backend = await _start(tester, soleWallet: true);
      await tap(tester, find.text('Centralized Exchange'));
      expect(find.text('Source: dex-dcr[default]'), findsOneWidget);
      expect(find.byTooltip('Exchange settings'), findsNothing);
      expect(find.byTooltip('Swap wallets'), findsNothing);
      expect(find.textContaining('two different chains'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'DCR'), findsNothing);
      expect(backend.calls.containsKey('exchangeQuote'), false);
    },
  );

  testWidgets(
    'Manual exchange keeps multiple sources selectable and shows the sole destination directly',
    (tester) async {
      final backend = _Backend();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ExchangeWallets(backend: backend),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DropdownButtonFormField<int>), findsOneWidget);
      expect(
        find.widgetWithText(FixedTradeSelection, 'dex-btc · BTC'),
        findsOneWidget,
      );
      await tap(tester, find.text('dex-dcr · DCR'));
      await tap(tester, find.text('dex-btc · BTC').last);
      expect(
        find.widgetWithText(FixedTradeSelection, 'dex-dcr · DCR'),
        findsOneWidget,
      );
      expect(backend.calls.keys, ['status']);
    },
  );

  testWidgets(
    'The live book uses server quote volume, depth and releases the subscription',
    (tester) async {
      final backend = await _start(tester);
      expect(find.text('0.00022405'), findsOneWidget);
      expect(find.textContaining('≈'), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(backend.calls['dexBookUpdates']?['stream'], 17);
      await tap(tester, find.text('10').first);
      await tap(tester, find.text('25').last);
      expect(backend.calls['dexBookUpdates']?['depth'], 25);
      await tap(tester, find.byTooltip('DCRDEX settings'));
      expect(backend.calls['dexBookClose']?['stream'], 17);
    },
  );

  testWidgets(
    'Max uses the current price without submitting, and history pages by market',
    (tester) async {
      final backend = await _start(tester);
      await tap(tester, find.text('Max'));
      expect(backend.calls['dexMax']?['rate'], 23150);
      expect(find.text('0.3'), findsOneWidget);
      await tap(tester, find.text('Trade History').last);
      expect(backend.calls['dexOrders']?['market'], 'dcr_btc');
      await tap(tester, find.text('Load more orders'));
      expect(backend.calls['dexOrders']?['orderID'], 'page2');
      expect(find.text('Sell DCR/BTC · limit'), findsNWidgets(2));
      await tap(tester, find.text('Sell DCR/BTC · limit').first);
      expect(find.text('Settled'), findsOneWidget);
      await tap(tester, find.text('1 DCR at 0.00012345 BTC'));
      expect(
        find.textContaining('fixture-redemption', findRichText: true),
        findsOneWidget,
      );
      expect(backend.calls.containsKey('dexReview'), false);
    },
  );

  testWidgets('View-only market needs consent and no trading identity', (
    tester,
  ) async {
    final backend = await _start(tester);
    backend.registered = false;
    await _approvalTap(tester, find.byTooltip('DCRDEX settings'));
    await _approvalTap(tester, find.text('Get server configuration'));
    final watch = find.text('Watch market without a bond');
    await _approvalTap(tester, watch);
    await _approvalTap(tester, find.text('Cancel'));
    expect(backend.calls.containsKey('dexWatch'), false);
    await _approvalTap(tester, watch);
    await _approvalTap(tester, find.text('Confirm'));
    expect(backend.calls['dexWatch'], {
      'host': 'example.test:7232',
      'certificate': '',
    });
    expect(find.textContaining('View only'), findsOneWidget);
    for (final method in [
      'dexDiscover',
      'dexWallet',
      'dexReview',
      'dexConfirm',
    ]) {
      expect(backend.calls.containsKey(method), false);
    }
  });

  testWidgets('Discovery and new bond renewal require explicit consent', (
    tester,
  ) async {
    final backend = await _start(tester);
    backend.registered = false;
    await _approvalTap(tester, find.byTooltip('DCRDEX settings'));
    await _approvalTap(tester, find.text('Discover account'));
    await _approvalTap(tester, find.text('Cancel'));
    expect(backend.calls.containsKey('dexDiscover'), false);
    await _approvalTap(tester, find.text('Get server configuration'));
    expect(backend.calls['dexServer']?['host'], 'example.test:7232');
    await _approvalTap(tester, find.text('Review DCR bond'));
    expect(backend.calls['dexBondReview']?['maintainTier'], false);
    await _approvalTap(tester, find.text('Cancel'));
    await _approvalTap(tester, find.text('Automatically renew this bond'));
    await _approvalTap(tester, find.text('Review DCR bond'));
    expect(backend.calls['dexBondReview']?['maintainTier'], true);
    expect(find.textContaining('8 DCR', findRichText: true), findsOneWidget);
    await _approvalTap(tester, find.text('Cancel'));
    expect(backend.calls.containsKey('dexConfirm'), false);
  });

  testWidgets(
    'Existing DEX renewal settings are reviewed independently of new bonds',
    (tester) async {
      final backend = await _start(tester);
      await _approvalTap(tester, find.byTooltip('DCRDEX settings'));
      await _approvalTap(tester, find.text('Get server configuration'));
      await _approvalTap(tester, find.text('Review DCR automatic renewal'));
      expect(backend.calls['dexBondOptionsReview']?['maintainTier'], true);
      await _approvalTap(tester, find.text('Cancel'));
      await _approvalTap(
        tester,
        find.text('Review stopping automatic renewal'),
      );
      expect(backend.calls['dexBondOptionsReview']?['maintainTier'], false);
      expect(backend.calls['dexBondOptionsReview']?['lots'], 0);
      await _approvalTap(tester, find.text('Cancel'));
      expect(backend.calls.containsKey('dexConfirm'), false);
      expect(backend.calls.containsKey('dexBondReview'), false);
    },
  );

  testWidgets(
    'Overview has no trade section while loading, empty, or unavailable',
    (tester) async {
      final backend = _Backend()..recentServers = [];
      Widget overview() => MaterialApp(
        home: Scaffold(
          body: RecentTrades(
            key: UniqueKey(),
            backend: backend,
            onViewAll: () {},
          ),
        ),
      );
      void hidden() {
        expect(find.byType(Card), findsNothing);
        expect(find.text('Recent Trades'), findsNothing);
        expect(find.text('View all'), findsNothing);
        expect(find.text('No recent trades'), findsNothing);
        expect(find.byType(LinearProgressIndicator), findsNothing);
      }

      await tester.pumpWidget(overview());
      hidden();
      await tester.pumpAndSettle();
      hidden();
      backend.overlap = 1;
      await tester.pumpWidget(overview());
      await tester.pumpAndSettle();
      hidden();
      expect(backend.calls.keys, ['exchangeHistory']);
    },
  );

  testWidgets(
    'Overview reloads the three newest cached orders after returning',
    (tester) async {
      final backend = _Backend()
        ..recentServers = ['godex', 'trocador', 'changenow', 'flypme'];
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: Scaffold(
            body: RecentTrades(
              backend: backend,
              onViewAll: () => navigator.currentState!.push(
                MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(body: Text('Order history')),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsOneWidget);
      expect(find.text('Recent Trades'), findsOneWidget);
      expect(find.textContaining('Completed'), findsNWidgets(3));
      expect(find.textContaining('Flypme'), findsNothing);
      await tester.tap(find.text('View all'));
      await tester.pumpAndSettle();
      expect(find.text('Order history'), findsOneWidget);
      backend.recentServers = ['flypme'];
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.textContaining('Flypme · Completed'), findsOneWidget);
      expect(find.textContaining('Godex'), findsNothing);
      expect(backend.calls.keys, ['exchangeHistory']);
    },
  );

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
