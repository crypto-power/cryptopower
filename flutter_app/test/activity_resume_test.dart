import 'package:cryptopower_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fake_wallet_backend.dart';

class ActivityBackend extends FakeWalletBackend {
  bool enabled = true;
  bool connected = false;
  int revision = 0, secondRevision = 0, secondEvents = 0;
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    if (method == 'walletOverview') {
      return {...await super.call(method, params), 'activitySupported': true};
    }
    if (method == 'dashboard') {
      calls.add(method);
      return {
        'quotes': {
          'DCR': {'price': 1.0, 'change': 2.0},
        },
        'wallets': [
          {
            'id': 43,
            'name': 'Second',
            'asset': 'BTC',
            'opened': true,
            'total': '0',
            'syncing': true,
            'autoSync': true,
          },
        ],
      };
    }
    if (method == 'walletActivity' || method == 'resumeSync') {
      calls.add(method);
      if (params['walletId'] == 43) {
        return {
          'syncing': true,
          'revision': secondRevision,
          'transactionEvents': secondEvents,
          'syncProgressUnits': 42000,
          'syncTarget': 100,
          'syncHeight': 42,
        };
      }
      if (method == 'resumeSync') connected = true;
      return {
        'autoSync': enabled,
        'syncing': connected,
        'synced': false,
        'revision': 1,
        'ratesRevision': revision,
      };
    }
    return super.call(method, params);
  }
}

void main() {
  testWidgets('a secondary wallet alerts once and opens history', (
    tester,
  ) async {
    final backend = ActivityBackend();
    await tester.pumpWidget(
      MaterialApp(
        home: WalletHomeScreen(
          backend: backend,
          walletId: 42,
          name: 'Wallet',
          asset: 'DCR',
        ),
      ),
    );
    await tester.pumpAndSettle();
    backend.secondEvents++;
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('New wallet transaction'), findsOneWidget);
    await tester.tap(find.text('View'));
    await tester.pumpAndSettle();
    expect(find.byType(TransactionHistoryScreen), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('New wallet transaction'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('react to rate revisions and resume only eligible sync', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final backend = ActivityBackend();
    int count(String method) => backend.calls.where((m) => m == method).length;
    await tester.pumpWidget(
      MaterialApp(
        home: WalletHomeScreen(
          backend: backend,
          walletId: 42,
          name: 'Wallet',
          asset: 'DCR',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(count('resumeSync'), 1);
    expect(count('dashboard'), 1);
    await tester.pump(const Duration(seconds: 6));
    expect(count('dashboard'), 1);
    backend.revision++;
    await tester.pump(const Duration(seconds: 3));
    expect(count('dashboard'), 2);
    backend.secondRevision++;
    await tester.pump(const Duration(seconds: 3));
    expect(count('dashboard'), 3);
    expect(find.text('1 DCR'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.chevron_right).last);
    await tester.pumpAndSettle();
    expect(find.text('SECOND'), findsOneWidget);
    expect(find.text('Step 1/2'), findsOneWidget);
    expect(find.text('42%'), findsOneWidget);
    expect(find.text('1 DCR'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    final before = count('walletActivity');
    backend.connected = false;
    await tester.pump(const Duration(seconds: 15));
    expect(count('walletActivity'), before);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(count('resumeSync'), 2);
    backend.enabled = false;
    backend.connected = false;
    await tester.pump(const Duration(seconds: 12));
    expect(count('resumeSync'), 2);
    await tester.pumpWidget(const SizedBox());
    final end = count('walletActivity');
    await tester.pump(const Duration(seconds: 6));
    expect(count('walletActivity'), end);
  });
}
