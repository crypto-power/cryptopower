import 'dart:async';

import 'package:cryptopower_flutter/backend/wallet_backend.dart';
import 'package:cryptopower_flutter/gio_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fake_wallet_backend.dart';

class _DexSettingsBackend extends FakeWalletBackend {
  bool configured = true;
  bool privacy = false;
  bool signedIn = false;
  bool active = false;
  bool failLogin = false;
  bool failReset = false;
  String exchange = 'binance';
  String level = 'info';
  int events = 0;
  Completer<void>? wait;
  Map<String, dynamic> get prefs => {
    'dexConfigured': configured,
    'privacy': privacy,
    'exchange': exchange,
    'logLevel': level,
  };

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    calls.add(method);
    if (method == 'dexLogin' || method == 'dexReset' || method == 'dexSeed') {
      expect(params, {'password': 'test-only'});
    }
    switch (method) {
      case 'status':
        return {'settings': prefs, 'network': 'testnet'};
      case 'applicationLog':
        expect(params, isEmpty);
        return {'log': 'Session event ${++events}'};
      case 'setPreference':
        if (params['name'] == 'logLevel') {
          expect(params, {'name': 'logLevel', 'value': 'debug'});
          level = params['value'] as String;
          return prefs;
        }
        expect(params, {'name': 'exchange', 'value': 'binanceus'});
        exchange = params['value'] as String;
        return prefs;
      case 'dexOpen':
        if (wait != null) await wait!.future;
        return {
          'initialized': true,
          'loggedIn': signedIn,
          'orders': [
            {'active': active},
          ],
        };
      case 'dexLogin':
        if (failLogin) {
          throw const WalletBackendException('redacted-login-error');
        }
        return {'initialized': true, 'loggedIn': true};
      case 'dexSeed':
        return {'operation': 42};
      case 'operation':
        expect(params, {'operation': 42});
        return {
          'done': true,
          'data': {'seed': 'sample-phrase'},
        };
      case 'dexReset':
        if (failReset) {
          throw const WalletBackendException('redacted-reset-error');
        }
        configured = false;
        return {};
      default:
        throw StateError('Unexpected call to $method');
    }
  }
}

void main() {
  late _DexSettingsBackend backend;
  setUp(() {
    backend = _DexSettingsBackend();
  });
  Future<void> show(
    WidgetTester t, {
    TargetPlatform platform = TargetPlatform.android,
  }) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: platform),
        home: AppSettings(backend: backend),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String text) async {
    final finder = find.text(text).last;
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  Future<void> password(WidgetTester t) async {
    expect(t.widget<TextField>(find.byType(TextField)).obscureText, isTrue);
    await t.enterText(find.byType(TextField), 'test-only');
    await tap(t, 'Confirm');
  }

  Future<void> background(WidgetTester t) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
      await t.pump();
    }
  }

  testWidgets('rate dialog uses readable labels and saves source ID', (
    t,
  ) async {
    await show(t);
    expect(find.text('USD (Binance)'), findsOneWidget);
    await tap(t, 'Fetch Exchange Rate');
    await tap(t, 'USD (Binance US)');
    expect(find.text('USD (Binance US)'), findsOneWidget);
    expect(backend.calls, ['status', 'setPreference']);
  });
  testWidgets('backup requires password, logs in, and discards on hide', (
    t,
  ) async {
    await show(t);
    await tap(t, 'Backup DEX Seed');
    expect(backend.calls, ['status']);
    await tap(t, 'Cancel');
    expect(backend.calls, ['status']);
    await tap(t, 'Backup DEX Seed');
    await password(t);
    expect(backend.calls, [
      'status',
      'dexOpen',
      'dexLogin',
      'dexSeed',
      'operation',
    ]);
    expect(find.text('sample-phrase'), findsOneWidget);
    await background(t);
    await t.pumpAndSettle();
    expect(find.text('sample-phrase'), findsNothing);
    expect(find.text('Backup DEX Seed'), findsOneWidget);
  });
  testWidgets('failed login cannot expose seed or backend error', (t) async {
    backend.failLogin = true;
    await show(t);
    await tap(t, 'Backup DEX Seed');
    await password(t);
    expect(backend.calls, ['status', 'dexOpen', 'dexLogin']);
    expect(find.textContaining('redacted-login-error'), findsNothing);
    expect(find.textContaining('Could not retrieve'), findsOneWidget);
  });
  testWidgets(
    'reset requires warning and password and hides section on success',
    (t) async {
      backend.signedIn = true;
      await show(t);
      await tap(t, 'Reset DEX data');
      expect(find.textContaining('pending bond records'), findsOneWidget);
      await tap(t, 'Cancel');
      await tap(t, 'Reset DEX data');
      await tap(t, 'Reset');
      await tap(t, 'Cancel');
      expect(backend.calls, ['status']);
      await tap(t, 'Reset DEX data');
      await tap(t, 'Reset');
      await password(t);
      expect(backend.calls, ['status', 'dexOpen', 'dexReset']);
      expect(find.text('Reset DEX data'), findsNothing);
      expect(find.text('DEX data reset successfully.'), findsOneWidget);
    },
  );
  testWidgets('reset fails closed during active trades', (t) async {
    backend.signedIn = true;
    backend.active = true;
    await show(t);
    await tap(t, 'Reset DEX data');
    await tap(t, 'Reset');
    await password(t);
    expect(backend.calls, ['status', 'dexOpen']);
    expect(find.textContaining('Finish all active trades'), findsOneWidget);
    expect(find.text('Reset DEX data'), findsOneWidget);
  });
  testWidgets('failed reset keeps settings and hides sensitive errors', (
    t,
  ) async {
    backend.failReset = true;
    await show(t);
    await tap(t, 'Reset DEX data');
    await tap(t, 'Reset');
    await password(t);
    expect(backend.calls, ['status', 'dexOpen', 'dexLogin', 'dexReset']);
    expect(find.textContaining('redacted-reset-error'), findsNothing);
    expect(find.text('Reset DEX data'), findsOneWidget);
    expect(find.textContaining('DEX reset failed.'), findsOneWidget);
  });
  testWidgets('background during login prevents a stale reset', (t) async {
    backend.wait = Completer<void>();
    await show(t);
    await tap(t, 'Reset DEX data');
    await tap(t, 'Reset');
    await t.enterText(find.byType(TextField), 'test-only');
    await t.tap(find.text('Confirm'));
    await t.pump();
    expect(backend.calls, ['status', 'dexOpen']);
    await background(t);
    backend.wait!.complete();
    await t.pumpAndSettle();
    expect(backend.calls, ['status', 'dexOpen']);
  });
  testWidgets('privacy mode prevents exchange edits and DEX calls', (t) async {
    backend.privacy = true;
    await show(t);
    await tap(t, 'Fetch Exchange Rate');
    await tap(t, 'Backup DEX Seed');
    await tap(t, 'Reset DEX data');
    expect(find.byType(AlertDialog), findsNothing);
    expect(backend.calls, ['status']);
  });
  testWidgets('an unconfigured wallet has no DEX actions', (t) async {
    backend.configured = false;
    await show(t);
    expect(find.text('Backup DEX Seed'), findsNothing);
    expect(find.text('Reset DEX data'), findsNothing);
    expect(backend.calls, ['status']);
  });
  testWidgets('iOS has no DEX actions', (t) async {
    await show(t, platform: TargetPlatform.iOS);
    expect(find.text('Backup DEX Seed'), findsNothing);
    expect(find.text('Reset DEX data'), findsNothing);
    expect(backend.calls, ['status']);
  });

  testWidgets(
    'debug levels persist through settings and logs refresh only while visible',
    (t) async {
      await show(t);
      await t.scrollUntilVisible(
        find.text('Log Level'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(t, 'Log Level');
      await tap(t, 'Debug');
      expect(backend.level, 'debug');
      await tap(t, 'View Application Log');
      expect(find.text('Session event 1'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(find.text('Session event 2'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 3));
      expect(backend.events, 2);
    },
  );
}
