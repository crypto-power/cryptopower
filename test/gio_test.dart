import 'package:cryptopower_flutter/main.dart' as wallet;
import 'package:cryptopower_flutter/wallet_screens.dart';
import 'fake_wallet_backend.dart';
import '../tool/ui_preview.dart' as preview;
import 'package:cryptopower_flutter/gio_details.dart';
import 'package:cryptopower_flutter/gio_shell.dart';
import 'package:cryptopower_flutter/gio_features.dart';
import 'package:cryptopower_flutter/gio_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('extra recipients never submit only the first address', (
    tester,
  ) async {
    final backend = FakeWalletBackend();
    await tester.pumpWidget(
      MaterialApp(
        home: SendScreen(backend: backend, walletId: 42, asset: 'DCR'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add recipient'));
    await tester.pumpAndSettle();
    expect(find.text('Recipient 2'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('send-confirm')),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('send-confirm')))
          .onPressed,
      isNull,
    );
    expect(backend.calls, ['accounts']);
  });
  testWidgets('preview changes theme and opens a sample wallet', (
    tester,
  ) async {
    await tester.pumpWidget(const preview.Preview());
    await tester.tap(find.byTooltip('Switch theme'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wallet overview'));
    await tester.pumpAndSettle();
    expect(find.text('Market Overview'), findsOneWidget);
    expect(
      Theme.of(tester.element(find.text('Market Overview'))).brightness,
      Brightness.dark,
    );
  });
  testWidgets('history searches locally and requests the selected category', (
    tester,
  ) async {
    final backend = FakeWalletBackend();
    await tester.pumpWidget(
      MaterialApp(
        home: wallet.TransactionHistoryScreen(
          backend: backend,
          walletId: 42,
          asset: 'DCR',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byTooltip('Filter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'unmatched');
    await tester.pump();
    expect(find.text('No matching transactions'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'history');
    await tester.pump();
    expect(find.text('History deposit'), findsOneWidget);
    expect(backend.calls, ['transactions']);
    await tester.tap(find.text('Staking Transactions'));
    await tester.pumpAndSettle();
    expect(find.text('History deposit'), findsNothing);
    expect(backend.calls, ['transactions', 'transactions']);
  });
  testWidgets('setup language updates without modifying the wallet', (
    tester,
  ) async {
    final backend = FakeWalletBackend();
    await tester.pumpWidget(
      wallet.CryptopowerApp(
        backend: backend,
        home: wallet.SetupTypeScreen(backend: backend),
      ),
    );
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Español').last);
    await tester.pumpAndSettle();
    expect(find.text('Elige una configuración'), findsOneWidget);
    expect(backend.calls, isEmpty);
  });

  for (final size in [
    const Size(320, 568),
    const Size(600, 480),
    const Size(1024, 768),
  ]) {
    testWidgets('Gio routes at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final page in const <Widget>[
        Governance(),
        CoinSelection(),
        MigrationPage(['Example']),
        LogPage(),
        DexMarket(server: 'example', pair: 'DCR/BTC'),
        AccountMixer(
          mixed: '0 DCR',
          unmixed: '0 DCR',
          progress: 0,
          mixedAccount: 'Mixed',
          unmixedAccount: 'Unmixed',
        ),
        ProposalDetails(
          title: 'Example',
          version: '1',
          published: 'Today',
          token: 'example',
          yes: 1,
          no: 2,
          quorum: '20%',
          discussions: 1,
        ),
        OrderDetails(
          sending: '1 DCR',
          receiving: '0.1 LTC',
          status: 'Pending',
          expires: '10m',
        ),
        GovernanceTabs(),
        Trade(),
        DexSetup(),
        ExchangeOrder(),
        MixerIntro(),
        MixerSetup(),
        Staking(),
        AppSettings(),
        HelpPage(),
        AboutPage(),
        AppLicense(),
        MessagePage(MessageTool.sign),
        MessagePage(MessageTool.verify),
        MessagePage(MessageTool.validate),
      ]) {
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: page)));
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: page.runtimeType.toString(),
        );
      }
    });
  }
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('Gio navigation on $platform', (tester) async {
      tester.view.physicalSize = const Size(360, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var current = Section.overview;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          home: StatefulBuilder(
            builder: (context, update) => GioShell(
              section: current,
              select: (item) => update(() => current = item),
              settings: () => openPage(context, const AppSettings()),
              actions: const Text('Send'),
              body: Text('Page ${current.label}'),
            ),
          ),
        ),
      );
      expect(
        find.text('Trade'),
        platform == TargetPlatform.iOS ? findsNothing : findsOneWidget,
      );
      for (final tab in Section.values) {
        if (platform == TargetPlatform.iOS && tab == Section.trade) continue;
        await tester.tap(find.text(tab.label));
        await tester.pumpAndSettle();
        expect(find.text('Page ${tab.label}'), findsOneWidget);
      }
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Network Privacy'), findsOneWidget);
    });
  }
}
