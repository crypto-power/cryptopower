import 'dart:async';
import 'package:cryptopower_flutter/gio_shell.dart';
import 'package:cryptopower_flutter/main.dart' as wallet;
import 'package:cryptopower_flutter/wallet_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_wallet_backend.dart';

const _syncing = <String, dynamic>{
  'id': 1,
  'name': 'Primary',
  'asset': 'DCR',
  'opened': true,
  'synced': false,
  'syncing': true,
  'syncHeight': 965463,
  'syncTarget': 1143068,
  'total': '1 DCR',
  'spendable': '0.75 DCR',
};

const _ready = <String, dynamic>{
  'id': 2,
  'name': 'Savings',
  'asset': 'BTC',
  'opened': true,
  'synced': true,
  'syncing': false,
  'total': '1 BTC',
  'spendable': '0.75 BTC',
};

class _Wallets extends FakeWalletBackend {
  int? addressWallet;
  int? detailsWallet;
  bool completed = false;
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    final id = params['walletId'] as int?;
    if (method == 'walletActivity') {
      calls.add(method);
      return {
        'synced': completed,
        'syncing': !completed,
        'syncHeight': 965470,
        'syncTarget': 1143068,
      };
    }
    if (method == 'receiveAddress') {
      calls.add(method);
      addressWallet = id;
      return {'address': 'request-$id-${params["accountNumber"]}'};
    }
    if (method == 'transactionDetails') detailsWallet = id;
    final data = await super.call(method, params);
    if (method == 'transactionDetails') {
      return {
        ...data,
        'explorerUrl':
            'https://live.blockcypher.com/btc-testnet/tx/${params["hash"]}',
      };
    }
    if (method == 'accounts') {
      return {
        ...data,
        'synced': completed || id == 2,
        'syncing': !completed && id != 2,
        'reviewedSend': true,
        'accounts': [
          {
            'name': 'Mixed',
            'number': 1,
            'canSend': true,
            'canSendReceive': false,
            'spendable': '0.75000000',
            'total': '1.00000000',
          },
          {
            'name': 'Regular',
            'number': 2,
            'canSend': false,
            'canSendReceive': true,
            'spendable': '0.75000000',
            'total': '1.00000000',
          },
        ],
      };
    }
    if (method == 'transactions') {
      return {
        'transactions': [
          {
            'hash': 'hash-$id',
            'direction': id == 1 ? 1 : 0,
            'timestamp': 1730000000 + id!,
            'type': 'Regular',
            'amount': '0.00000009',
            'blockHeight': 123,
          },
        ],
        'requiredConfirmations': id == 1 ? 2 : 6,
        'bestHeight': 125,
      };
    }
    return data;
  }
}

void main() {
  void compact(WidgetTester tester) {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('embedded receive waits for sync and never displays a stale QR', (
    tester,
  ) async {
    final backend = _Wallets();
    compact(tester);
    Widget home(bool synced) => MaterialApp(
      home: Scaffold(
        body: ReceiveScreen(
          backend: backend,
          walletId: 1,
          asset: 'DCR',
          embedded: true,
          wallets: [
            {..._syncing, 'synced': synced, 'syncing': !synced},
          ],
        ),
      ),
    );
    await tester.pumpWidget(home(false));
    await tester.pumpAndSettle();
    expect(
      find.text('This function is unavailable until sync is complete.'),
      findsOneWidget,
    );
    expect(find.text('Block header fetched 965463 of 1143068'), findsOneWidget);
    expect(find.text('My Address'), findsOneWidget);
    expect(backend.addressWallet, isNull);
    await tester.pumpWidget(home(true));
    await tester.pumpAndSettle();
    expect(find.text('request-1-2'), findsOneWidget);
    expect(find.text('Mixed'), findsNothing);
    await tester.pumpWidget(home(false));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('receive-qr')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'receive dialog selects another wallet and account while syncing',
    (tester) async {
      compact(tester);
      final backend = _Wallets();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveScreen(
              backend: backend,
              walletId: 1,
              asset: 'DCR',
              wallets: const [_syncing, _ready],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(backend.addressWallet, isNull);
      await tester.tap(find.byKey(const ValueKey('receive-wallet')));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check), findsOneWidget);
      await tester.tap(find.text('Savings'));
      await tester.pumpAndSettle();
      expect(find.text('request-2-2'), findsOneWidget);
      expect(backend.addressWallet, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('send dialog uses wallet activity and account spending rules', (
    tester,
  ) async {
    compact(tester);
    final backend = _Wallets();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SendScreen(
            backend: backend,
            walletId: 1,
            asset: 'DCR',
            wallets: const [
              {..._syncing, 'activitySupported': true},
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Mixed'), findsOneWidget);
    expect(find.text('Regular'), findsNothing);
    expect(find.text('Block header fetched 965470 of 1143068'), findsOneWidget);
    expect(find.byKey(const ValueKey('send-amount')), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('send-confirm')))
          .onPressed,
      isNull,
    );
    backend.completed = true;
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('send-address')),
      'fixture',
    );
    await tester.enterText(
      find.byKey(const ValueKey('send-amount')),
      '0.00000001',
    );
    await tester.ensureVisible(find.text('Review fee'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review fee'));
    await tester.pumpAndSettle();
    expect(find.text('0.00001001 DCR'), findsOneWidget);
    expect(find.text('0.74998999 DCR'), findsOneWidget);
    expect(backend.calls, isNot(contains('sendBroadcast')));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'details keep portfolio controls and restore the filtered list on Back',
    (tester) async {
      compact(tester);
      final backend = _Wallets();
      Section? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: GioShell(
            section: Section.transactions,
            select: (section) => selected = section,
            total: r'$0.74',
            settings: () {},
            actions: const Text('Receive'),
            body: wallet.TransactionHistoryScreen(
              backend: backend,
              walletId: 1,
              asset: 'DCR',
              wallets: const [_syncing, _ready],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final first = find.byKey(const ValueKey('transaction-hash-1'));
      final second = find.byKey(const ValueKey('transaction-hash-2'));
      expect(find.text('-0.00000009 BTC'), findsOneWidget);
      expect(find.text('0.00000009 DCR'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('transaction-wallet')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PopupMenuItem<int>, 'Primary'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(first);
      await tester.pumpAndSettle();
      final position = tester.getTopLeft(first);
      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(find.text('Transaction details'), findsOneWidget);
      expect(find.text('Receive'), findsOneWidget);
      expect(find.text(r'$0.74'), findsOneWidget);
      expect(find.textContaining('Confirmed'), findsOneWidget);
      expect(find.textContaining('3 Confirmations'), findsOneWidget);
      await tester.tap(find.byTooltip('Transaction options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Technical details'));
      await tester.pumpAndSettle();
      expect(find.text('250 bytes'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(first), position);
      expect(second, findsNothing);
      await tester.tap(first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Wallets'));
      await tester.pumpAndSettle();
      expect(selected, Section.wallets);
      expect(find.text('Transaction details'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test('transaction timestamps distinguish summary and precise local time', () {
    final stamp =
        DateTime(2026, 12, 21, 14, 43, 15).millisecondsSinceEpoch ~/ 1000;
    expect(transactionDate(stamp), '2026-12-21 at 02:43 PM');
    expect(
      transactionDate(stamp, detailed: true),
      'Dec 21, 2026 at 02:43:15 PM',
    );
    expect(transactionDate(null, detailed: true), isEmpty);
  });

  testWidgets(
    'cross-wallet history sorts, filters and opens the correct transaction details',
    (tester) async {
      compact(tester);
      final backend = _Wallets();
      await tester.pumpWidget(
        MaterialApp(
          home: wallet.TransactionHistoryScreen(
            backend: backend,
            walletId: 1,
            asset: 'DCR',
            wallets: const [_syncing, _ready],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tx1 = find.byKey(const ValueKey('transaction-hash-1'));
      final tx2 = find.byKey(const ValueKey('transaction-hash-2'));
      expect(tester.getTopLeft(tx2).dy, lessThan(tester.getTopLeft(tx1).dy));
      expect(find.text('Pending (3/6)'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('transaction-wallet')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PopupMenuItem<int>, 'Savings'));
      await tester.pumpAndSettle();
      expect(tx1, findsNothing);
      await tester.tap(tx2);
      await tester.pumpAndSettle();
      expect(backend.detailsWallet, 2);
      await tester.tap(find.byTooltip('Transaction options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View on explorer'));
      await tester.pumpAndSettle();
      expect(
        find.text('https://live.blockcypher.com/btc-testnet/tx/hash-2'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('1 Inputs consumed'),
        150,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 Inputs consumed'));
      await tester.pumpAndSettle();
      expect(find.text('previous:0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'send hides watch-only wallets and clears credentials on a wallet switch',
    (tester) async {
      final backend = _Wallets()..completed = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SendScreen(
              backend: backend,
              walletId: 2,
              asset: 'BTC',
              wallets: [
                _ready,
                {..._syncing, 'synced': true, 'syncing': false, 'locked': true},
                {..._ready, 'name': 'Watch-only', 'id': 3, 'watchOnly': true},
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final password = find.byKey(const ValueKey('send-passphrase'));
      final address = find.byKey(const ValueKey('send-address'));
      await tester.enterText(address, 'bitcoin-only');
      final feeRate = find.byKey(const ValueKey('send-fee-rate'));
      await tester.enterText(feeRate, '2500');
      await tester.enterText(password, 'test-only');
      await tester.pumpAndSettle();
      final menu = find.byKey(const ValueKey('send-wallet'));
      await tester.ensureVisible(menu);
      await tester.pumpAndSettle();
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(find.text('Watch-only'), findsNothing);
      await tester.tap(find.text('Primary'));
      await tester.pumpAndSettle();
      expect(backend.calls.where((c) => c == 'accounts'), hasLength(2));
      expect(backend.calls, isNot(contains('unlockWallet')));
      expect(find.byKey(const ValueKey('unlock-passphrase')), findsNothing);
      expect(tester.widget<TextField>(password).controller!.text, isEmpty);
      expect(tester.widget<TextField>(address).controller!.text, isEmpty);
      expect(feeRate, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'wallet destination picker keeps manual input until selection and limits choices to eligible accounts',
    (tester) async {
      tester.view.physicalSize = const Size(500, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final backend = _InternalWallets();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SendScreen(
              backend: backend,
              walletId: 1,
              asset: 'DCR',
              embedded: true,
              wallets: [
                {..._syncing, 'synced': true, 'syncing': false},
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey('send-address'));
      final chooser = find.byTooltip('Choose a wallet account');
      await tester.enterText(field, 'manual');
      await tester.tap(chooser);
      await tester.pumpAndSettle();
      expect(find.text('Primary · DCR'), findsOneWidget);
      expect(find.text('Wrong network · DCR'), findsNothing);
      expect(find.text('Savings · BTC'), findsNothing);
      expect(find.widgetWithText(ListTile, 'Source'), findsNothing);
      expect(find.widgetWithText(ListTile, 'Mixed'), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, 'manual');
      expect(backend.addressWallet, isNull);
      await tester.tap(find.text('Add recipient'));
      await tester.pumpAndSettle();
      await tester.tap(chooser.last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Regular'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, 'manual');
      expect(find.text('request-1-2'), findsOneWidget);
      expect(find.text('Primary · Regular'), findsOneWidget);
      expect(backend.calls, isNot(contains('sendPrepare')));
      await tester.tap(find.byTooltip('Remove recipient'));
      await tester.pumpAndSettle();
      expect(find.text('request-1-2'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final confirmed in [true, false]) {
    testWidgets(
      'broadcast guards dismissal and releases after ${confirmed ? "receipt" : "ambiguous result"}',
      (tester) async {
        tester.view.physicalSize = const Size(500, 1280);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final backend = _DelayedBroadcast();
        final events = <bool>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: ctx,
                    builder: (_) => SendScreen(
                      backend: backend,
                      walletId: 2,
                      asset: 'BTC',
                      wallets: const [_ready],
                      onBroadcasting: events.add,
                    ),
                  ),
                  child: const Text('Open send'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open send'));
        await tester.pumpAndSettle();
        Finder field(String name) => find.byKey(ValueKey('send-$name'));
        await tester.enterText(field('address'), 'fixture-address');
        await tester.enterText(field('amount'), '0.1');
        await tester.enterText(field('passphrase'), 'fixture-only');
        await tester.tap(field('confirm'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('confirm-send-transaction')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(events, [true]);
        expect(tester.widget<FilledButton>(field('confirm')).onPressed, isNull);
        final cancel = find.widgetWithText(OutlinedButton, 'Cancel');
        expect(tester.widget<OutlinedButton>(cancel).onPressed, isNull);
        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tapAt(const Offset(2, 2));
        await tester.pump(const Duration(milliseconds: 350));
        expect(field('confirm'), findsOneWidget);
        expect(backend.calls.where((m) => m == 'sendBroadcast'), hasLength(1));
        backend.pending.complete({'hash': confirmed ? 'ab' * 32 : ''});
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        if (confirmed) {
          expect(events, [true]);
          expect(find.text('Transaction sent'), findsOneWidget);
          await tester.tap(find.text('Done'));
        } else {
          expect(
            find.textContaining('Check transaction history'),
            findsOneWidget,
          );
          expect(
            tester.widget<FilledButton>(field('confirm')).onPressed,
            isNull,
          );
          expect(events, [true, false]);
          await tester.tap(cancel);
        }
        await tester.pumpAndSettle();
        expect(events, [true, false]);
        expect(field('confirm'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

class _DelayedBroadcast extends FakeWalletBackend {
  final pending = Completer<Map<String, dynamic>>();
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    final data = await super.call(method, params);
    if (method == 'accounts') {
      return {...data, 'network': 'testnet', 'reviewedSend': true};
    }
    if (method == 'sendPrepare') return {...data, 'draft': 7};
    if (method == 'sendBroadcast') return pending.future;
    return data;
  }
}

class _InternalWallets extends _Wallets {
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    if (method == 'dashboard') {
      return {
        'wallets': [
          {..._syncing, 'synced': true, 'syncing': false},
          {..._ready, 'id': 3, 'name': 'Wrong network', 'asset': 'DCR'},
          _ready,
        ],
      };
    }
    if (method == 'accounts') {
      return {
        'reviewedSend': true,
        'network': params['walletId'] == 1 ? 'mainnet' : 'testnet',
        'synced': true,
        'accounts': [
          {
            'name': 'Source',
            'number': 0,
            'canSend': true,
            'canSendReceive': true,
          },
          {
            'name': 'Mixed',
            'number': 1,
            'canSend': true,
            'canSendReceive': false,
          },
          {
            'name': 'Regular',
            'number': 2,
            'canSend': false,
            'canSendReceive': true,
          },
        ],
      };
    }
    if (method == 'receiveAddress') expect(params['next'], false);
    return super.call(method, params);
  }
}
