import 'package:cryptopower_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fake_wallet_backend.dart';

class ActivityBackend extends FakeWalletBackend {
  bool enabled = true;
  bool connected = false;
  int revision = 0;
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    if (method == 'walletOverview') {
      return {...await super.call(method, params), 'activitySupported': true};
    }
    if (method == 'rates') {
      calls.add(method);
      return {'DCR': 1.0};
    }
    if (method == 'walletActivity' || method == 'resumeSync') {
      calls.add(method);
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
  testWidgets('react to rate revisions and resume only eligible sync', (
    tester,
  ) async {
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
    expect(count('rates'), 1);
    await tester.pump(const Duration(seconds: 6));
    expect(count('rates'), 1);
    backend.revision++;
    await tester.pump(const Duration(seconds: 3));
    expect(count('rates'), 2);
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
