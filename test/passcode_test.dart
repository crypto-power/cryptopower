import 'package:cryptopower_flutter/passcode.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fake_wallet_backend.dart';

void main() {
  const channel = MethodChannel(
    'com.dreacotdigital.cryptopower_flutter/wallet',
  );
  late List<String> methods;
  late bool configured;
  late bool enabled;
  late bool cancelBiometric;
  late String biometric;
  WalletAccess? result;
  setUp(() {
    methods = [];
    configured = false;
    enabled = false;
    cancelBiometric = false;
    biometric = 'Face ID';
    result = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          methods.add(call.method);
          switch (call.method) {
            case 'passcode.status':
              return {
                'configured': configured,
                'faceAvailable': biometric.isNotEmpty,
                'biometricName': biometric,
                'biometricEnabled': enabled,
                'face': configured,
              };
            case 'passcode.unlock':
              if (call.arguments != '012345') {
                throw PlatformException(
                  code: 'pin',
                  message: 'Incorrect passcode.',
                );
              }
              return 'device-credential';
            case 'passcode.create':
              expect(call.arguments, '012345');
              configured = true;
              return 'device-credential';
            case 'passcode.change':
              expect(call.arguments, {
                'credential': 'device-credential',
                'pin': '456789',
              });
              return 'device-credential';
            case 'passcode.disableFace':
            case 'passcode.enableFace':
              enabled = call.method == 'passcode.enableFace';
              expect(call.arguments, 'device-credential');
              return true;
            case 'passcode.face':
              if (cancelBiometric) {
                throw PlatformException(
                  code: 'biometric',
                  message: 'Cancelled',
                );
              }
              return 'device-credential';
            default:
              throw StateError(call.method);
          }
        });
  });
  Future<void> start(
    WidgetTester tester, {
    bool setup = true,
    bool dark = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await WalletAccess.request(
                  context,
                  'Authorize transfer',
                  setup: setup,
                  legacy: setup ? null : () async => 'legacy',
                );
                if (context.mounted) {
                  await result?.options(context, FakeWalletBackend());
                }
              },
              child: const Text('Begin'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Begin'));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String value) async {
    await tester.enterText(find.byType(TextField), value);
    await tester.pumpAndSettle();
  }

  Future<void> settings(WidgetTester t) async {
    await t.pumpWidget(
      const MaterialApp(home: Scaffold(body: WalletProtectionSettings())),
    );
    await t.pumpAndSettle();
  }

  testWidgets('Set up and change passcode without enrolled biometrics', (
    t,
  ) async {
    biometric = '';
    await settings(t);
    expect(find.byType(Switch), findsNothing);
    await t.tap(find.text('Set up wallet passcode'));
    await t.pumpAndSettle();
    await type(t, '012345');
    await type(t, '012345');
    expect(find.textContaining('Passcode created.'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    await t.tap(find.text('Change wallet passcode'));
    await t.pumpAndSettle();
    await type(t, '111111');
    expect(methods, isNot(contains('passcode.change')));
    await type(t, '012345');
    expect(find.text('New passcode'), findsOneWidget);
    await type(t, '456789');
    await type(t, '456789');
    expect(methods, contains('passcode.change'));
    expect(find.text('Wallet passcode changed.'), findsOneWidget);
  });
  for (final name in ['Face ID', 'Touch ID', 'Fingerprint', 'Biometrics']) {
    testWidgets('General requires passcode to enable and disable $name', (
      t,
    ) async {
      configured = true;
      biometric = name;
      await settings(t);
      for (final target in [true, false]) {
        await t.tap(find.text(name));
        await t.pumpAndSettle();
        expect(find.text('Use $name'), findsNothing);
        await type(t, '012345');
        expect(t.widget<Switch>(find.byType(Switch)).value, target);
      }
      expect(
        methods,
        containsAllInOrder([
          'passcode.unlock',
          'passcode.enableFace',
          'passcode.unlock',
          'passcode.disableFace',
        ]),
      );
    });
  }
  testWidgets('Passcode follows dark app and keyboard settings', (
    tester,
  ) async {
    await start(tester, dark: true);
    expect(
      Theme.of(tester.element(find.text('Create passcode'))).brightness,
      Brightness.dark,
    );
    expect(
      tester.widget<TextField>(find.byType(TextField)).keyboardAppearance,
      Brightness.dark,
    );
  });

  testWidgets(
    'Create, mismatch, leading zero, voluntary Face ID and skip alerts',
    (tester) async {
      await start(tester);
      expect(find.text('Create passcode'), findsOneWidget);
      expect(
        Theme.of(tester.element(find.text('Create passcode'))).brightness,
        Brightness.light,
      );
      await type(tester, '0a1234');
      expect(find.byIcon(Icons.circle), findsNWidgets(5));
      expect(
        tester.widget<TextField>(find.byType(TextField)).decoration,
        isNull,
      );
      await type(tester, '012345');
      expect(find.text('Confirm passcode'), findsOneWidget);
      await type(tester, '912345');
      expect(find.textContaining('did not match'), findsOneWidget);
      expect(methods, ['passcode.status']);
      await type(tester, '012345');
      await type(tester, '012345');
      expect(find.text('Protect your wallet'), findsOneWidget);
      expect(
        Theme.of(tester.element(find.text('Protect your wallet'))).brightness,
        Brightness.light,
      );
      await tester.tap(find.text('Enable Face ID'));
      await tester.pumpAndSettle();
      expect(find.text('Enable notifications'), findsOneWidget);
      expect(
        Theme.of(tester.element(find.text('Enable notifications'))).brightness,
        Brightness.light,
      );
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      expect(result?.credential, 'device-credential');
      expect(methods, [
        'passcode.status',
        'passcode.create',
        'passcode.enableFace',
      ]);
    },
  );
  testWidgets('Wrong PIN clears digits and a valid PIN unlocks', (
    tester,
  ) async {
    configured = true;
    await start(tester, setup: false);
    await type(tester, '123456');
    expect(find.text('Incorrect passcode.'), findsOneWidget);
    expect(find.byIcon(Icons.circle), findsNothing);
    await type(tester, '012345');
    expect(result?.credential, 'device-credential');
  });
  testWidgets('Fingerprint cancellation permits passcode fallback', (
    tester,
  ) async {
    configured = true;
    biometric = 'Fingerprint';
    cancelBiometric = true;
    await start(tester, setup: false);
    await tester.tap(find.text('Use Fingerprint'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.text('Cancelled'), findsOneWidget);
    await type(tester, '012345');
    expect(result?.credential, 'device-credential');
  });
  testWidgets('Face ID and legacy password are explicit choices', (
    tester,
  ) async {
    configured = true;
    await start(tester, setup: false);
    await tester.tap(find.text('Use Face ID'));
    await tester.pumpAndSettle();
    expect(methods.last, 'passcode.face');
    expect(result?.credential, 'device-credential');
    await tester.tap(find.text('Begin'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use wallet password'));
    await tester.pumpAndSettle();
    expect(result?.credential, 'legacy');
  });
  testWidgets('Background cancels confirmation and clears entry', (
    tester,
  ) async {
    await start(tester);
    await type(tester, '012345');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.byType(TextField), findsNothing);
    expect(methods, ['passcode.status']);
  });
}
