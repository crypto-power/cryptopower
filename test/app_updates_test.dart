import 'dart:async';

import 'package:cryptopower_flutter/app_updates.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_wallet_backend.dart';

class _Backend extends FakeWalletBackend {
  bool privacy = false;
  bool enabled = true;

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    if (method != "settings") throw UnsupportedError(method);
    return {'privacy': privacy, 'Check for Update API': enabled};
  }
}

void main() {
  test(
    'App Store must match the installed bundle and have a newer version',
    () {
      final installed = PackageInfo(
        appName: 'Dreacot Wallet',
        packageName: 'wallet',
        version: '2.9.3',
        buildNumber: '22',
      );
      WalletUpdate? check(String version, {String bundle = 'wallet'}) =>
          appleUpdate({
            'trackId': 123,
            'version': version,
            'bundleId': bundle,
          }, installed);
      expect(check('2.9.3'), isNull);
      expect(check('2.9'), isNull);
      expect(check('2.10')?.id, 'ios-2.10.0');
      expect(check('2.9.4')?.install, isNotNull);
      expect(() => check('3.0.0', bundle: 'other'), throwsFormatException);
      expect(() => check('invalid'), throwsFormatException);
    },
  );

  late _Backend backend;
  late BuildContext context;
  late WalletUpdate update;
  int lookups = 0;
  int installs = 0;
  WalletUpdates checker() => WalletUpdates(
    lookup: () async {
      lookups++;
      return update;
    },
  );

  Future<void> setup(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    SharedPreferences.setMockInitialValues({});
    backend = _Backend();
    lookups = installs = 0;
    update = WalletUpdate('play-30', 'Update available', () async {
      installs++;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) {
            context = ctx;
            return const Scaffold(body: Text('Wallet'));
          },
        ),
      ),
    );
  }

  Future<void> start(
    WidgetTester tester,
    WalletUpdates updates, {
    bool manual = false,
  }) async {
    unawaited(updates.check(context, backend, manual: manual));
    await tester.pumpAndSettle();
  }

  testWidgets('privacy and disabled API prevent any lookup', (tester) async {
    await setup(tester);
    backend.privacy = true;
    await start(tester, checker());
    backend.privacy = false;
    backend.enabled = false;
    await start(tester, checker(), manual: true);
    expect(lookups, 0);
  });

  testWidgets('Later persists across launches but manual check allows update', (
    tester,
  ) async {
    await setup(tester);
    await start(tester, checker());
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    await start(tester, checker());
    expect(lookups, 1);
    await start(tester, checker(), manual: true);
    expect(installs, 0);
    await tester.tap(find.text('Update Now'));
    await tester.pumpAndSettle();
    expect(installs, 1);
  });

  testWidgets('Skip only suppresses that store version', (tester) async {
    await setup(tester);
    await start(tester, checker());
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    await start(tester, checker());
    expect(find.byType(AlertDialog), findsNothing);
    update = WalletUpdate('play-31', 'New release', () async {});
    await start(tester, checker());
    expect(find.text('New release'), findsOneWidget);
  });

  testWidgets('a pending patch only asks the user to reopen', (tester) async {
    await setup(tester);
    update = const WalletUpdate('patch-1', 'Reopen', null);
    await start(tester, checker());
    expect(find.text('Update ready'), findsOneWidget);
    expect(find.text('Update Now'), findsNothing);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('no concurrent checks or late prompts over a sensitive route', (
    tester,
  ) async {
    await setup(tester);
    final result = Completer<WalletUpdate?>();
    final updates = WalletUpdates(
      lookup: () {
        lookups++;
        return result.future;
      },
    );
    await start(tester, updates);
    await start(tester, updates);
    expect(lookups, 1);
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Send')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    result.complete(update);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('offline startup stays quiet and manual checks report errors', (
    tester,
  ) async {
    await setup(tester);
    final updates = WalletUpdates(
      lookup: () async => throw StateError('offline'),
    );
    await start(tester, updates);
    expect(find.byType(SnackBar), findsNothing);
    await start(tester, updates, manual: true);
    expect(find.textContaining('Could not check'), findsOneWidget);
  });
}
