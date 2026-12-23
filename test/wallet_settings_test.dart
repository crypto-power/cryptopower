import 'package:cryptopower_flutter/backend/wallet_backend.dart';
import 'package:cryptopower_flutter/wallet_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_wallet_backend.dart';

class _SettingsBackend extends FakeWalletBackend {
  final settings = <String, dynamic>{
    'database': 'badgerdb',
    'peer': '',
    'canExportSeed': true,
  };
  final writes = <Map<String, Object?>>[];
  String? failure;
  int logLines = 0;

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    expect(params['walletId'], 42);
    calls.add(method);
    switch (method) {
      case 'walletSettings':
        return {...settings};
      case 'setWalletPreference':
        writes.add(params);
        final name = params['name'] as String;
        settings[name] = switch (name) {
          'peer' => params['value'] ?? '',
          'gapLimit' => params['count'].toString(),
          _ => params['enabled'],
        };
        return {...settings};
      case 'startRescan':
      case 'cancelRescan':
        if (failure != null) throw WalletBackendException(failure!);
        return {};
      case 'walletLog':
        return {'log': 'Connected peers: ${++logLines}'};
      case 'walletStats':
        return {
          'height': 4567,
          'network': 'Testnet',
          'transactions': 22,
          'bytes': 25000000,
          'accounts': 3,
        };
      default:
        throw StateError('Unexpected call to $method');
    }
  }
}

void main() {
  late _SettingsBackend backend;
  final results = <WalletSettingsResult>[];
  setUp(() {
    backend = _SettingsBackend();
    results.clear();
  });

  Future<void> show(
    WidgetTester tester, {
    String asset = 'DCR',
    bool watchOnly = false,
  }) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WalletSettingsScreen(
            backend: backend,
            walletId: 42,
            name: 'Example',
            asset: asset,
            watchOnly: watchOnly,
            backup: () {},
            embedded: true,
            onResult: results.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    final label = find.text(text).last;
    if (label.evaluate().isEmpty) {
      await tester.scrollUntilVisible(label, 200);
    }
    await tester.ensureVisible(label);
    await tester.pumpAndSettle();
    await tester.tap(label);
    await tester.pumpAndSettle();
  }

  testWidgets('rescan needs confirmation and returns to wallet info', (
    tester,
  ) async {
    await show(tester);
    await tap(tester, 'Rescan blockchain');
    expect(find.text('badgerdb'), findsOneWidget);
    await tap(tester, 'Cancel');
    expect(backend.calls, isNot(contains('startRescan')));
    await tap(tester, 'Rescan blockchain');
    await tap(tester, 'Rescan');
    expect(backend.calls.where((m) => m == 'startRescan'), hasLength(1));
    expect(results, [WalletSettingsResult.updated]);
  });

  testWidgets('rescan errors stay visible and do not report success', (
    tester,
  ) async {
    backend.failure = 'Sync this wallet first';
    await show(tester);
    await tap(tester, 'Rescan blockchain');
    await tap(tester, 'Rescan');
    expect(find.text(backend.failure!), findsOneWidget);
    expect(results, isEmpty);
  });

  testWidgets('cancel goes to the current wallet and releases refresh timer', (
    tester,
  ) async {
    backend.settings['rescanning'] = true;
    await show(tester);
    await tap(tester, 'Cancel rescan');
    await tap(tester, 'Stop');
    expect(backend.calls, contains('cancelRescan'));
    expect(results, [WalletSettingsResult.updated]);
  });

  testWidgets('spending toggles use the backend only after confirmation', (
    tester,
  ) async {
    await show(tester);
    await tap(tester, 'Allow spending unconfirmed funds');
    expect(backend.writes.single, {
      'name': 'spendUnconfirmed',
      'walletId': 42,
      'enabled': true,
    });
    await tap(tester, 'Allow spending from unmixed account');
    await tap(tester, 'Confirm');
    expect(backend.writes, hasLength(1));
    await tester.enterText(
      find.byType(TextFormField),
      'I am aware of the risks',
    );
    await tap(tester, 'Confirm');
    expect(backend.writes.last['name'], 'spendUnmixed');
    expect(backend.writes.last['enabled'], true);
    expect(backend.writes.last['value'], 'I am aware of the risks');
  });

  testWidgets('peer editing and removal require an explicit choice', (
    tester,
  ) async {
    await show(tester, asset: 'BTC');
    expect(find.text('Allow spending unconfirmed funds'), findsNothing);
    expect(find.text('Allow spending from unmixed account'), findsNothing);
    await tap(tester, 'Connect to specific peer');
    await tester.enterText(find.byType(TextFormField), '127.0.0.1:8333');
    await tap(tester, 'Confirm');
    expect(backend.writes.single['value'], '127.0.0.1:8333');
    expect(find.text('127.0.0.1:8333'), findsOneWidget);
    await tap(tester, 'Connect to specific peer');
    await tap(tester, 'Cancel');
    expect(backend.writes, hasLength(1));
    await tap(tester, 'Connect to specific peer');
    await tap(tester, 'Remove');
    expect(backend.writes.last['enabled'], false);
    expect(find.text('127.0.0.1:8333'), findsNothing);
  });

  testWidgets('watch-only and privacy restrictions applied to live settings', (
    tester,
  ) async {
    backend.settings['privacy'] = true;
    await show(tester, asset: 'BTC', watchOnly: true);
    expect(find.text('Spending passphrase'), findsNothing);
    expect(find.text('Export wallet seed'), findsNothing);
    expect(find.text('Sign message'), findsNothing);
    expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
    expect(find.text('Set Gap Limit'), findsNothing);
    expect(find.text('Verify message'), findsOneWidget);
  });

  testWidgets('gap limit is validated before requesting discovery', (
    tester,
  ) async {
    await show(tester);
    await tap(tester, 'Set Gap Limit');
    await tester.enterText(find.byType(TextFormField), '1001');
    await tap(tester, 'Discover address usage');
    expect(backend.writes, isEmpty);
    await tester.enterText(find.byType(TextFormField), '35');
    await tap(tester, 'Discover address usage');
    expect(backend.writes.single, {
      'name': 'gapLimit',
      'walletId': 42,
      'count': 35,
    });
    expect(results, [WalletSettingsResult.updated]);
  });

  testWidgets('log refreshes while visible, stats load from selected wallet', (
    tester,
  ) async {
    await show(tester);
    await tap(tester, 'View Log');
    expect(find.text('Connected peers: 1'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Connected peers: 2'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, 'View Stats');
    expect(find.text('4567'), findsOneWidget);
    expect(find.text('25.00 MB'), findsOneWidget);
    expect(find.text('Testnet'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(backend.logLines, 2);
  });
}
