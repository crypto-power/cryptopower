import 'package:cryptopower_flutter/main.dart' as wallet;
import 'package:cryptopower_flutter/gio_features.dart';
import 'package:cryptopower_flutter/gio_settings.dart';
import 'package:cryptopower_flutter/governance_views.dart';
import 'package:cryptopower_flutter/trade_views.dart';
import 'package:cryptopower_flutter/setup_views.dart';
import 'package:cryptopower_flutter/ui_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fake_wallet_backend.dart';

void main() {
  late UiSession session;
  late FakeWalletBackend backend;
  setUp(() {
    session = UiSession();
    backend = FakeWalletBackend();
  });
  tearDown(() {
    expect(backend.calls, isEmpty);
    session.dispose();
  });
  Future<void> show(
    WidgetTester tester,
    Widget page, {
    bool dark = false,
  }) async {
    await tester.pumpWidget(
      PreviewScope(
        session: session,
        child: wallet.CryptopowerApp(
          key: UniqueKey(),
          backend: backend,
          home: page,
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label).last;
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('Preview votes only update the selected proposal after Save', (
    tester,
  ) async {
    await show(tester, const Scaffold(body: BallotList(Ballot.proposal)));
    await tester.enterText(find.byType(TextField).first, 'wallet');
    await tester.pumpAndSettle();
    expect(find.text('Community outreach'), findsNothing);
    await tap(tester, 'Vote');
    await tap(tester, 'No');
    await tap(tester, 'Cancel');
    expect(session.read('vote/Wallet development'), isEmpty);
    await tap(tester, 'Vote');
    await tap(tester, 'No');
    await tap(tester, 'Save');
    expect(session.read('vote/Wallet development'), 'No');
  });
  testWidgets(
    'Trade confirmation is local and cancellation preserves history',
    (tester) async {
      await show(tester, const ExchangeForm(dex: true));
      await tester.enterText(find.byKey(const ValueKey('Amount (DCR)')), '2');
      await tester.pumpAndSettle();
      await tap(tester, 'Buy DCR');
      await tap(tester, 'Cancel');
      expect(session.orders, isEmpty);
      await tap(tester, 'Buy DCR');
      await tap(tester, 'Confirm order');
      expect(session.orders.single.from, '0.00050000 BTC');
      expect(session.orders.single.to, '2.00000000 DCR');
      await show(tester, const Scaffold(body: TradeHistory()));
      expect(find.text('DCRDEX · Open'), findsOneWidget);
    },
  );
  testWidgets('Network choice persists across preview routes only', (
    tester,
  ) async {
    await show(tester, const AppSettings());
    await tap(tester, 'Network');
    await tap(tester, 'Testnet');
    await show(tester, const AboutPage());
    expect(find.text('Testnet'), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(home: AppSettings()));
    await tester.pumpAndSettle();
    expect(find.text('Mainnet'), findsOneWidget);
    expect(
      tester
          .widget<SwitchListTile>(find.byType(SwitchListTile).first)
          .onChanged,
      isNull,
    );
  });
  for (final size in [const Size(320, 568), const Size(1100, 780)]) {
    testWidgets('Populated preview routes fit $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final page in const [
        DexWizard(),
        ManualMixer(),
        ExchangeForm(),
        ExchangeForm(dex: true),
        Scaffold(body: GovernanceTabs()),
        AppSettings(),
        MixerSetup(),
      ]) {
        await show(tester, page, dark: size.width < 600);
        expect(
          tester.takeException(),
          isNull,
          reason: page.runtimeType.toString(),
        );
      }
    });
  }
}
