import 'package:cryptopower_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fake_wallet_backend.dart';

class _Backend extends FakeWalletBackend {
  Map<String, Object?>? created;
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    if (method == 'createWallet') created = params;
    if (method == 'instantRefresh') {
      calls.add(method);
      return {
        'confirmed': '1 DCR',
        'pending': '0 DCR',
        'address': 'test-address',
        'history': [],
      };
    }
    final data = await super.call(method, params);
    if (method == 'walletOverview') {
      return {...data, 'instant': true, 'backupNeeded': false, 'name': 'Fast'};
    }
    return data;
  }
}

void main() {
  testWidgets('SPV stays selected until explorer disclosure is accepted', (
    tester,
  ) async {
    final backend = _Backend();
    await tester.pumpWidget(
      MaterialApp(home: WalletSetupScreen(backend: backend)),
    );
    await tester.pumpAndSettle();
    Set<bool> selection() => tester
        .widget<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>))
        .selected;
    expect(selection(), {false});
    for (final choice in ['Cancel', 'Confirm']) {
      await tester.tap(find.text('Instant'));
      await tester.pumpAndSettle();
      expect(find.textContaining('IP address'), findsOneWidget);
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
      expect(selection(), {choice == 'Confirm'});
    }
    for (final field in ['wallet-passphrase', 'wallet-passphrase-confirm']) {
      final target = find.byKey(ValueKey(field));
      await tester.ensureVisible(target);
      await tester.enterText(target, 'test passphrase');
    }
    await tester.ensureVisible(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(backend.created?['instant'], true);
  });
  testWidgets(
    'Instant details load explorer data and expose send and receive without SPV',
    (tester) async {
      final backend = _Backend();
      await tester.pumpWidget(
        MaterialApp(
          home: WalletHomeScreen(
            backend: backend,
            walletId: 42,
            name: 'Fast',
            asset: 'DCR',
            showInfo: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 DCR'), findsOneWidget);
      expect(find.text('Send DCR'), findsOneWidget);
      await tester.tap(find.text('Receive DCR'));
      await tester.pumpAndSettle();
      expect(find.text('test-address'), findsOneWidget);
      expect(backend.calls, isNot(contains('resumeSync')));
    },
  );
}
