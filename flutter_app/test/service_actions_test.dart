import 'package:cryptopower_flutter/backend/wallet_backend.dart';
import 'package:cryptopower_flutter/live_trade.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Exchange implements WalletBackend {
  final methods = <String>[];
  bool enabled = true;
  @override
  Future<Map<String, dynamic>> initialize(String network) async => {};
  @override
  Future<void> close() async {}
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    methods.add(method);
    switch (method) {
      case 'exchangeHistory':
        return {
          'enabled': enabled,
          'servers': ['provider'],
          'orders': [],
        };
      case 'accounts':
        return {
          'accounts': [
            {'number': 0, 'name': 'Default', 'canSendReceive': true},
          ],
        };
      case 'exchangeQuote':
        expect(params, {
          'walletId': 1,
          'destinationId': 2,
          'account': 0,
          'destinationAccount': 0,
          'server': 'provider',
          'amount': '1',
        });
        return {'operation': 9};
      case 'operation':
        expect(params['operation'], 9);
        return {
          'done': true,
          'data': {
            'quote': 9,
            'server': 'provider',
            'amount': '1',
            'from': 'DCR',
            'to': 'BTC',
            'refund': 'refundAddress',
            'destination': 'targetAddress',
            'receive': 0.1,
            'rate': 0.1,
          },
        };
      case 'exchangeRefresh':
        return {'completed': true};
      case 'exchangeCreate':
        expect(params, {'quote': 9});
        return {'id': 'new-order'};
      default:
        throw StateError(method);
    }
  }
}

void main() {
  testWidgets('disabled exchange only reads history', (tester) async {
    final backend = _Exchange()..enabled = false;
    await tester.pumpWidget(MaterialApp(home: LiveTrade(backend)));
    await tester.pumpAndSettle();
    expect(find.text('Network Privacy'), findsOneWidget);
    expect(backend.methods, ['exchangeHistory']);
  });
  test(
    'recurring quote must preserve receive amount, provider and addresses',
    () {
      final approved = {
        'quote': 1,
        'from': 'BTC',
        'to': 'DCR',
        'amount': '1',
        'server': 'server',
        'receive': 4,
        'refund': 'a',
        'destination': 'b',
      };
      expect(
        matchesApproval(approved, {...approved, 'quote': 2, 'receive': 5}),
        isTrue,
      );
      for (final key in [
        'amount',
        'server',
        'from',
        'to',
        'refund',
        'destination',
      ]) {
        expect(
          matchesApproval(approved, {...approved, key: 'changed'}),
          isFalse,
        );
      }
      for (final value in [null, 3, double.nan, double.infinity]) {
        expect(
          matchesApproval(approved, {...approved, 'receive': value}),
          isFalse,
        );
      }
    },
  );
  for (final scenario in ['decline', 'once', 'repeat', 'stop']) {
    final accept = scenario != 'decline';
    final recurring = scenario == 'repeat' || scenario == 'stop';
    testWidgets(
      'exchange quote approval $scenario never initiates a transfer',
      (tester) async {
        final backend = _Exchange();
        await tester.pumpWidget(
          MaterialApp(home: LiveTrade(backend, from: 1, to: 2)),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Exchange provider'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('provider').last);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField), '1');
        if (recurring) {
          await tester.ensureVisible(find.text('Once'));
          await tester.tap(find.text('Once'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('3 orders · every 1 h').last);
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(find.text('Request quote'));
        await tester.tap(find.text('Request quote'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('Create exchange order'), findsOneWidget);
        final summary = tester
            .widget<SelectableText>(find.byType(SelectableText))
            .data;
        expect(summary, contains('refundAddress'));
        expect(summary, contains('targetAddress'));
        expect(backend.methods, isNot(contains('exchangeCreate')));
        await tester.tap(find.text(accept ? 'Confirm' : 'Cancel'));
        await tester.pumpAndSettle();
        expect(
          backend.methods.where((m) => m == 'exchangeCreate'),
          hasLength(accept ? 1 : 0),
        );
        if (recurring) {
          expect(find.text('Stop schedule'), findsOneWidget);
          if (scenario == 'stop') {
            await tester.tap(find.text('Stop schedule'));
            await tester.pumpAndSettle();
          }
          for (var i = 0; i < 3; i++) {
            await tester.pump(const Duration(hours: 1));
            await tester.pump(const Duration(milliseconds: 400));
            await tester.pumpAndSettle();
          }
          expect(
            backend.methods.where((m) => m == 'exchangeCreate'),
            hasLength(scenario == 'stop' ? 1 : 3),
          );
        }
        expect(backend.methods.where((m) => m.startsWith('send')), isEmpty);
      },
    );
  }
}
