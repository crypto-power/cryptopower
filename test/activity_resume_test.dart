import 'package:cryptopower_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fake_wallet_backend.dart';

class ActivityBackend extends FakeWalletBackend {
  int balanceRevision = 0;
  bool ratesEnabled = false, privacy = false;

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
    if (method == 'status' && ratesEnabled) {
      return {
        ...await super.call(method, params),
        'evmAvailable': true,
        'network': 'testnet',
      };
    }
    if (method == 'evmWallets') {
      return {
        'exists': true,
        'verified': true,
        'networks': [
          {
            'chainId': 11155111,
            'name': 'Sepolia',
            'symbol': 'ETH',
            'tokens': [
              {'contract': '0x11', 'symbol': 'USDC'},
            ],
          },
        ],
        if (balanceRevision > 0)
          'balances': {'11155111/ETH': '0', '11155111/0x11': '20'},
      };
    }
    if (method == 'refreshMissingBalances') {
      calls.add(method);
      balanceRevision++;
      return {};
    }
    if (method == 'dashboard') {
      calls.add(method);
      return {
        'testnet': balanceRevision > 0,
        'marketEnabled': ratesEnabled,
        'privacy': privacy,
        'networkBalances': balanceRevision == 0
            ? {
                'ETH': [''],
                'USDC': [''],
              }
            : {
                'ETH': ['0', '0'],
                'USDC': ['20', '0'],
              },
        'quotes': {
          'USDC': {'price': 1.0},
          'ETH': {'price': 2000.0},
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
        'balanceRevision': balanceRevision,
      };
    }
    return super.call(method, params);
  }
}

void main() {
  testWidgets(
    'cold start loads missing balances once when rates are enabled and privacy is off',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final backend = ActivityBackend();
      int starts() =>
          backend.calls.where((m) => m == 'refreshMissingBalances').length;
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
      expect(starts(), 0);
      backend.ratesEnabled = true;
      backend.privacy = true;
      backend.revision++;
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(starts(), 0);
      await tester.tap(find.text('Wallets'));
      await tester.pumpAndSettle();
      expect(find.text('— USDC'), findsOneWidget);
      expect(find.text('Total USD Value'), findsOneWidget);
      backend.privacy = false;
      backend.revision++;
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(starts(), 1);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text(r'$21.00'), findsOneWidget);
      expect(find.text('20 USDC'), findsOneWidget);
      expect(starts(), 1);
      await tester.pumpWidget(const SizedBox());
    },
  );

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
    backend.balanceRevision++;
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text(r'$21.00'), findsOneWidget);
    expect(find.text('Total USD Value'), findsOneWidget);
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
