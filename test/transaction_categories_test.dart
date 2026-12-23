import 'dart:async';

import 'package:cryptopower_flutter/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_wallet_backend.dart';

const _wallets = <Map<String, dynamic>>[
  {'id': 1, 'asset': 'BTC', 'name': 'Bitcoin', 'opened': true},
  {'id': 2, 'asset': 'DCR', 'name': 'Primary', 'opened': true},
  {'id': 3, 'asset': 'DCR', 'name': 'Savings', 'opened': true},
  {'id': 4, 'asset': 'DCR', 'name': 'Closed', 'opened': false},
];

class _Backend extends FakeWalletBackend {
  final requests = <(int, bool, int, int)>[];
  bool empty = false;
  Completer<void>? pending;

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    if (method != 'transactions') return super.call(method, params);
    final id = params['walletId'] as int;
    final staking = params['staking'] == true;
    final limit = params['limit'] as int;
    final offset = params['offset'] as int;
    requests.add((id, staking, limit, offset));
    await pending?.future;
    Map<String, dynamic> row(String type, int timestamp) => {
      'type': type,
      'timestamp': timestamp,
      'hash': '$type-$timestamp',
      'amount': '0.20',
      'direction': 1,
      'blockHeight': 1,
    };
    return {
      'transactions': [
        if (!empty)
          if (!staking)
            row('Regular', id)
          else if (id == 2) ...[
            row('Vote', 10),
            row('Ticket', 7),
            row('Ticket', 4),
          ] else ...[
            row('Revocation', 9),
            row('Ticket', 8),
          ],
      ],
      'hasMore': false,
    };
  }
}

Finder _tx(String hash) => find.byKey(ValueKey('transaction-$hash'));

void main() {
  testWidgets(
    'overview samples six stakes per open DCR and shows the three newest purchases or revocations',
    (tester) async {
      final backend = _Backend();
      var viewed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: app.RecentTransactionsCard(
              backend: backend,
              wallets: _wallets,
              staking: true,
              onViewAll: () {
                viewed = true;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(backend.requests, [(2, true, 6, 0), (3, true, 6, 0)]);
      expect(find.text('Staking Activities'), findsOneWidget);
      expect(_tx('Vote-10'), findsNothing);
      expect(_tx('Ticket-4'), findsNothing);
      final positions = [
        for (final hash in ['Revocation-9', 'Ticket-8', 'Ticket-7'])
          tester.getTopLeft(_tx(hash)).dy,
      ];
      expect(positions[0], lessThan(positions[1]));
      expect(positions[1], lessThan(positions[2]));
      await tester.tap(find.text('View All'));
      expect(viewed, isTrue);
    },
  );

  for (final staking in [true, false]) {
    testWidgets('overview hides pending and empty activity, staking $staking', (
      tester,
    ) async {
      final backend = _Backend()
        ..pending = Completer<void>()
        ..empty = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: app.RecentTransactionsCard(
              backend: backend,
              wallets: _wallets,
              staking: staking,
              onViewAll: () {},
            ),
          ),
        ),
      );
      expect(find.byType(Card), findsNothing);
      backend.pending!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsNothing);
      expect(find.text('View All'), findsNothing);
    });
  }

  testWidgets(
    'regular history switches to a fresh DCR-only page including votes and hides a single-wallet selector',
    (tester) async {
      final backend = _Backend();
      final selector = find.byKey(const ValueKey('transaction-wallet'));
      await tester.pumpWidget(
        MaterialApp(
          home: app.TransactionHistoryScreen(
            backend: backend,
            wallets: _wallets.take(2).toList(),
            walletId: 1,
            asset: 'BTC',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(backend.requests, [(1, false, 50, 0), (2, false, 50, 0)]);
      expect(selector, findsOneWidget);
      expect(_tx('Regular-1'), findsOneWidget);
      await tester.tap(find.text('Staking Transactions'));
      await tester.pumpAndSettle();
      expect(backend.requests.last, (2, true, 50, 0));
      expect(selector, findsNothing);
      expect(_tx('Vote-10'), findsOneWidget);
      expect(_tx('Regular-1'), findsNothing);
      await tester.tap(find.text('Regular Transactions'));
      await tester.pumpAndSettle();
      expect(backend.requests.skip(3), [(1, false, 50, 0), (2, false, 50, 0)]);
      expect(selector, findsOneWidget);
      expect(_tx('Vote-10'), findsNothing);
    },
  );

  testWidgets(
    'a single open wallet never has a wallet selector and can enter on staking',
    (tester) async {
      final backend = _Backend();
      await tester.pumpWidget(
        MaterialApp(
          home: app.TransactionHistoryScreen(
            backend: backend,
            wallets: [_wallets[1], _wallets[3]],
            walletId: 2,
            asset: 'DCR',
            initialStaking: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(backend.requests, [(2, true, 50, 0)]);
      expect(find.byKey(const ValueKey('transaction-wallet')), findsNothing);
      expect(_tx('Ticket-7'), findsOneWidget);
      await tester.tap(find.text('Regular Transactions'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('transaction-wallet')), findsNothing);
      expect(_tx('Regular-2'), findsOneWidget);
    },
  );
}
