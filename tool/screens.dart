import 'package:cryptopower_flutter/gio_details.dart';
import 'package:flutter/services.dart';
import 'dart:convert';
import 'dart:math';
import '../test/fake_wallet_backend.dart';
import 'staking_preview.dart';
import 'package:cryptopower_flutter/ui_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cryptopower_flutter/main.dart';
import 'package:cryptopower_flutter/seed_backup.dart';
import 'package:cryptopower_flutter/wallet_screens.dart';
import 'package:cryptopower_flutter/gio_features.dart';
import 'package:cryptopower_flutter/gio_settings.dart';

class _HistoryPreview extends FakeWalletBackend {
  static const hash =
      '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    if (method == 'walletActivity') return {'synced': true, 'revision': 1};
    if (method == 'dashboard') {
      return {
        'wallets': [
          {
            'id': 43,
            'name': 'Savings',
            'asset': 'BTC',
            'opened': true,
            'synced': true,
            'total': '0 BTC',
          },
        ],
      };
    }
    if (method == 'walletOverview') {
      return {
        ...await super.call(method, params),
        'name': 'dex-dcr',
        'activitySupported': true,
        'total': '0.0999749 DCR',
      };
    }
    if (method != 'transactions' && method != 'transactionDetails') {
      return super.call(method, params);
    }
    final stamp =
        DateTime(2026, 12, 21, 14, 43, 15).millisecondsSinceEpoch ~/ 1000;
    final rows = [
      for (final (i, amount) in const [
        '0.0999749',
        '19.9998461',
        '0.0999749',
        '0.1',
        '9.9999747',
        '6.64961758',
        '5',
        '39.999965',
        '4',
      ].indexed)
        {
          'hash': i == 0 ? hash : 'sample-$i',
          'type': 'Regular',
          'blockHeight': 1143069 - i,
          'timestamp': stamp - i * 2592000,
          'amount': amount,
          'direction': [0, 2, 7].contains(i) ? 1 : 0,
        },
    ];
    final tip = {'bestHeight': 1143081, 'requiredConfirmations': 2};
    if (method == 'transactions') {
      return {
        ...tip,
        'transactions': params['walletId'] == 42 && params['staking'] != true
            ? rows
            : [],
      };
    }
    return {
      ...tip,
      ...rows.first,
      'fee': '0.0000251 DCR',
      'inputs': [
        {'previousOutpoint': 'sample:0', 'amount': '0.1 DCR'},
      ],
      'outputs': [
        {
          'index': 0,
          'amount': '0.0999749 DCR',
          'accountNumber': 0,
          'accountName': 'default',
        },
      ],
    };
  }
}

void main() {
  testWidgets('screens', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.runAsync(() async {
      for (final f in jsonDecode(
        await rootBundle.loadString('FontManifest.json'),
      )) {
        final loader = FontLoader(f['family']);
        for (final font in f['fonts']) {
          loader.addFont(rootBundle.load(font['asset']));
        }
        await loader.load();
      }
    });
    final backend = FakeWalletBackend();
    final session = UiSession(choiceShuffle: Random(42));
    final app = PreviewScope(
      session: session,
      child: CryptopowerApp(backend: backend),
    );
    await tester.pumpWidget(app);
    final theme = tester.widget<MaterialApp>(find.byType(MaterialApp)).theme;
    Future<void> snap(String name) async {
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await Future.wait(
          imageCache.pendingImageCount == 0
              ? <Future<void>>[]
              : [Future<void>.delayed(const Duration(milliseconds: 200))],
        );
      });
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../build/gio-screens/$name.png'),
      );
    }

    Future<void> tap(String s) async {
      await tester.tap(find.text(s));
      await tester.pumpAndSettle();
    }

    await snap('01-onboarding');
    await tap('Next');
    await snap('02-platform');
    await tap('Next');
    await snap('03-exchange');
    await tap('Get Started');
    await snap('04-setup');
    await tap('Next');
    await snap('05-welcome');
    await tap('Add wallet');
    await snap('06-add');
    await tap('New wallet');
    await snap('07-create');
    await tester.enterText(
      find.byKey(const ValueKey('wallet-name')),
      'Test DCR',
    );
    await tester.enterText(
      find.byKey(const ValueKey('wallet-passphrase')),
      'test passphrase',
    );
    await tester.enterText(
      find.byKey(const ValueKey('wallet-passphrase-confirm')),
      'test passphrase',
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Keep in mind'), findsOneWidget);
    expect(find.byKey(const ValueKey('recovery-phrase')), findsNothing);
    Future<void> press(Finder target) async {
      await tester.scrollUntilVisible(
        target,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await snap('47-instructions');
    for (var i = 0; i < 5; i++) {
      await press(find.byKey(ValueKey('warning-$i')));
    }
    await press(find.text('View seed phrase'));
    expect(find.byKey(const ValueKey('recovery-phrase')), findsOneWidget);
    await snap('48-sample-words');
    await press(find.text('I have written down all 6 words'));
    await snap('49-verification');
    for (final (i, word)
        in 'alpha beta gamma delta epsilon zeta'.split(' ').indexed) {
      await press(
        find.descendant(
          of: find.byKey(ValueKey('word-$i')),
          matching: find.text(word),
        ),
      );
    }
    await press(find.text('Verify'));
    await tester.enterText(find.byType(TextField), 'test passphrase');
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    await snap('50-verified');
    await press(find.text('Back to Wallets'));
    await snap('08-dashboard');
    await tap('Wallets');
    await tap('Decred');
    await snap('14-wallets');
    await tap('Test DCR');
    await snap('29-info');
    await tester.ensureVisible(find.text('Statistics'));
    await tester.pumpAndSettle();
    await tap('Statistics');
    await snap('51-statistics');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap('Governance');
    await snap('15-governance');
    await tap('Fetch proposals');
    await snap('16-proposals');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap('Trade');
    await snap('17-trade');
    await tap('Centralized Exchange');
    await snap('18-cex');
    await tap('Trade History');
    await snap('64-trade-history');
    await tester.tap(find.byTooltip('Settings'));
    await snap('19-settings');

    Future<void> show(Widget w, String name, {bool sample = true}) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) =>
              sample ? PreviewScope(session: session, child: child!) : child!,
          key: UniqueKey(),
          theme: theme,
          debugShowCheckedModeBanner: false,
          home: w,
        ),
      );
      await snap(name);
    }

    await show(
      SendScreen(backend: backend, walletId: 42, asset: 'DCR'),
      '09-send',
    );
    await tap('Add recipient');
    await snap('69-recipients');
    await tester.tap(find.byTooltip('Remove recipient'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('send-address')),
      'DsExampleDestination',
    );
    await tester.enterText(find.byKey(const ValueKey('send-amount')), '0.25');
    await tester.enterText(
      find.byKey(const ValueKey('send-passphrase')),
      'sample',
    );
    await press(find.byKey(const ValueKey('send-confirm')));
    await snap('70-review');

    await show(
      ReceiveScreen(backend: backend, walletId: 42, asset: 'DCR'),
      '10-receive',
    );
    await show(
      AccountsScreen(
        backend: backend,
        walletId: 42,
        asset: 'DCR',
        watchOnly: false,
      ),
      '11-accounts',
    );
    await show(
      TransactionHistoryScreen(backend: backend, walletId: 42, asset: 'DCR'),
      '12-history',
    );
    await tester.tap(
      find.byKey(const ValueKey('transaction-abcdef0123456789')),
    );
    await snap('13-details');
    // Compare the same isolated page bodies that the Gio harness renders.
    await show(
      const Scaffold(body: Governance()),
      'gio-15-governance',
      sample: false,
    );
    await show(
      Scaffold(body: Builder(builder: Trade.dex)),
      'gio-17-trade',
      sample: false,
    );
    await show(
      Scaffold(body: Builder(builder: Trade.centralized)),
      'gio-18-cex',
      sample: false,
    );
    await show(const AppSettings(), 'gio-19-settings', sample: false);
    await show(const HelpPage(), '20-help');
    await show(const AboutPage(), '21-about');
    for (var i = 0; i < 5; i++) {
      await tap('Version');
    }
    await snap('98-stakey');
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await show(const StakingPreview(), '22-stake');
    await show(const MixerIntro(), '23-mixer');
    await show(const MixerSetup(), '24-setup');
    await show(const DexSetup(), '25-dex', sample: false);
    await show(const MessagePage(MessageTool.verify), '26-verify');
    await show(const ExchangeOrder(), '27-exchange');
    await show(const AppLicense(), '28-license');
    await show(
      const CoinSelection(
        outputs: [
          (
            account: 'Default',
            address: 'Sample output',
            amount: '0.25 DCR',
            confirmations: 12,
            date: 'Today',
          ),
        ],
      ),
      '30-coins',
    );
    await show(const MigrationPage(['Sample DCR']), '31-migrate');
    await show(
      const LogPage(
        log: '''
2026-12-21 15:14:52.975 [INF] CRPW: Wallet service started on Testnet
2026-12-21 15:14:52.976 [INF] DLWL: Loaded 0 wallets
2026-12-21 15:14:56.912 [INF] SHWL: Creating Wallet
2026-12-21 15:15:00.076 [INF] SHWL: Created Wallet
2026-12-21 15:15:05.195 [INF] CRPW: Wallet sync started
2026-12-21 15:18:33.899 [INF] EXT: fetching DCR-USDT rate from binance
2026-12-21 15:18:34.003 [INF] EXT: fetching from other exchanges
2026-12-21 15:18:34.003 [INF] EXT: fetching DCR-USDT rate from binanceus
2026-12-21 15:18:34.224 [INF] EXT: fetching DCR-USDT rate from messari
2026-12-21 15:18:34.226 [INF] EXT: fetching DCR-USDT rate from kucoin
2026-12-21 15:18:35.483 [INF] EXT: kucoin is chosen
2026-12-21 15:18:56.832 [INF] EXT: fetching BTC-USDT rate from kucoin
2026-12-21 15:18:56.836 [INF] EXT: fetching from other exchanges
2026-12-21 15:18:56.836 [INF] EXT: fetching BTC-USDT rate from binance
2026-12-21 15:18:57.559 [INF] EXT: binance is chosen
2026-12-21 15:18:57.559 [INF] EXT: fetching LTC-USDT rate from binance
2026-12-21 15:18:57.609 [INF] EXT: fetching LTC-USDT rate from binanceus
2026-12-21 15:18:57.611 [INF] EXT: fetching LTC-USDT rate from messari
2026-12-21 15:18:58.368 [INF] EXT: kucoin is chosen
2026-12-21 15:19:02.671 [INF] CRPW: Wallet sync completed''',
      ),
      '32-log',
    );
    await show(
      const LogPage(
        title: 'Wallet log',
        log: '''
2026-12-21 16:02:00.624 [INF] DCR: The wallet has been unlocked without a time limit
2026-12-21 16:24:33.467 [INF] DCR: Discovering used accounts
2026-12-21 16:24:33.647 [INF] DCR: Discovering used addresses for 1 account(s)
2026-12-21 16:24:33.835 [INF] DCR: Updated address discovery indexes
2026-12-21 16:24:33.835 [INF] DCR: Updating DB with discovered addresses...
2026-12-21 16:24:33.836 [INF] DCR: Finished address discovery
2026-12-21 16:24:33.839 [INF] DCR: Loading active addresses and unspent outputs...
2026-12-21 16:24:33.857 [INF] DCR: Registered for HD address notifications
2026-12-21 16:24:33.861 [INF] DCR: Registered for transaction notifications for all relevant outputs
2026-12-21 16:24:33.862 [INF] DCR: Rescanning block range [1143079, 1143081]...
2026-12-21 16:24:33.865 [INF] DCR: Rescan complete
2026-12-21 16:24:33.867 [INF] DCR: Indexing transactions start height: 1143072, end height: 1143081
2026-12-21 16:24:33.890 [INF] DCR: Transaction index finished at 1143081, 22 transaction(s) indexed in total
2026-12-21 16:24:37.890 [INF] DCR: Sync completed''',
      ),
      '91-wallet-log',
    );
    await show(
      const DexMarket(server: 'Example', pair: 'DCR/BTC'),
      '33-market',
    );
    await show(
      const AccountMixer(
        mixed: '0.75 DCR',
        unmixed: '0.25 DCR',
        progress: 0.75,
        mixedAccount: 'Mixed',
        unmixedAccount: 'Unmixed',
      ),
      '34-mixed',
    );
    await show(
      const ProposalDetails(
        title: 'Sample proposal',
        version: '1',
        published: 'Today',
        token: 'example',
        yes: 75,
        no: 25,
        quorum: '20%',
        discussions: 1,
      ),
      '35-proposal',
    );
    await tap('Vote');
    await snap('36-vote');
    await show(
      const OrderDetails(
        sending: '1 DCR',
        receiving: '0.1 LTC',
        status: 'Pending',
        expires: '10m',
      ),
      '37-order',
    );
    await show(const MessagePage(MessageTool.sign), '38-sign');
    await show(const MessagePage(MessageTool.validate), '39-validate');
    await show(const StakingPreview(), '40-staking');
    await press(find.text('Auto ticket purchase'));
    await snap('41-tickets');
    await show(const Scaffold(body: GovernanceTabs()), '42-governance');
    await tap('Consensus Changes');
    await snap('43-consensus');
    await tap('Treasury Spending');
    await snap('44-treasury');
    await show(const MixerSetup(), '45-mixer');
    await tap('Manual Setup');
    await snap('46-manual');
    await show(
      WalletSetupScreen(backend: backend, restore: true),
      '52-restore',
    );
    await tap('Hex');
    await snap('73-hex');
    await show(
      WalletSetupScreen(backend: backend, watchOnly: true),
      '53-watch',
    );
    await show(
      const BackupPassword(title: 'Resume account discovery for Test DCR'),
      '54-unlock',
    );
    await show(
      WalletSettingsScreen(
        backend: backend,
        walletId: 42,
        name: 'Test DCR',
        asset: 'DCR',
        watchOnly: false,
      ),
      '55-wallet-settings',
    );
    await tap('Spending passphrase');
    await snap('65-change-password');
    await tap('Cancel');
    await tap('Rename wallet');
    await snap('66-rename');
    await tap('Cancel');
    await press(find.text('Remove wallet from device'));
    await snap('67-delete');
    await tap('Cancel');
    for (final ticker in ['DCR', 'BTC', 'LTC']) {
      await show(
        AccountDetailsScreen(
          backend: backend,
          walletId: 42,
          account: const {
            'number': 0,
            'name': 'Default',
            'total': '1.00000000',
            'spendable': '0.75000000',
            'locked': '0.25000000',
          },
          asset: ticker,
        ),
        '56-account-$ticker',
      );
    }
    await show(const ExchangeOrder(), '57-order-form');
    await press(find.text('Order scheduler'));
    await snap('58-scheduler');
    await tap('Cancel');
    await press(find.text('Settings'));
    await snap('59-order-settings');
    await show(const DexSetup(), '60-password');
    await tap('Next');
    await snap('61-server');
    await tap('Add server');
    await snap('68-add-server');
    await tap('Cancel');
    await tap('Next');
    await snap('62-bond');
    await press(find.widgetWithText(FilledButton, 'Post Bond'));
    await snap('74-confirm-bond');
    await tap('Confirm');
    await snap('75-tier');
    await tap('Start trading');
    await tap('Limit');
    await tester.enterText(find.byKey(const ValueKey('Lots')), '2');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await snap('76-limit');
    await press(find.text('Buy DCR'));
    await snap('77-review-order');
    await tap('Confirm order');
    await snap('78-open-order');
    await show(const Scaffold(body: Trade()), '79-trade');
    await tap('Trade History');
    await snap('80-history');
    await show(const Scaffold(body: GovernanceTabs()), '81-ballots');
    await tap('Consensus Changes');
    await tap('Vote');
    await snap('82-consensus-vote');
    await tap('Cancel');
    await tap('Treasury Spending');
    await tester.tap(find.text('Set policy').first);
    await snap('83-policy');
    await show(const MixerSetup(), '84-mixer');
    await tap('Auto Setup');
    await snap('85-confirm-mixer');
    await tap('Confirm');
    await tap('Mix');
    await snap('86-start-mixer');
    await tap('Confirm');
    await snap('87-active-mixer');
    await show(const AppSettings(), '88-settings');
    await tap('Network');
    await snap('89-network');

    await tester.pumpWidget(
      CryptopowerApp(
        key: UniqueKey(),
        backend: backend,
        themeMode: ThemeMode.dark,
        home: WalletHomeScreen(
          backend: backend,
          walletId: 42,
          name: 'Test DCR',
          asset: 'DCR',
        ),
      ),
    );
    await snap('71-dark');
    await tap('Wallets');
    await snap('72-dark-wallets');
    await show(
      WalletHomeScreen(
        backend: backend,
        walletId: 42,
        name: 'Test DCR',
        asset: 'DCR',
        quotes: const {
          'DCR': (price: r'$15.00', change: '+2.0%'),
          'BTC': (price: r'$65,000', change: '-0.7%'),
          'LTC': (price: r'$72.00', change: '+1.2%'),
        },
      ),
      '90-mixer-dashboard',
    );
    await tester.ensureVisible(find.text('Market Overview'));
    await snap('91-market-cards');
    final syncing = FakeWalletBackend()..synced = false;
    await syncing.call('setWalletAutoSync', {'walletId': 42, 'enabled': true});
    await show(
      WalletHomeScreen(
        backend: syncing,
        walletId: 42,
        name: 'Test DCR',
        asset: 'DCR',
      ),
      '96-sync-overview',
      sample: false,
    );
    await tester.tap(find.byIcon(Icons.arrow_forward).first);
    await snap('97-sync-info');
    await tap('Receive');
    await snap('99-sync-receive');
    await tap('Send');
    await snap('100-sync-send');
    await show(
      WalletHomeScreen(
        backend: backend,
        walletId: 42,
        name: 'Test DCR',
        asset: 'DCR',
        showInfo: true,
        key: UniqueKey(),
      ),
      '101-wallet-detail',
      sample: false,
    );
    await tap('Receive');
    await snap('102-receive-address');
    await show(
      TransactionHistoryScreen(backend: backend, walletId: 42, asset: 'DCR'),
      '92-transactions',
    );
    await tester.tap(find.byTooltip('Filter'));
    await tester.pumpAndSettle();
    await press(find.text('Export transactions'));
    await snap('93-export');
    final history = _HistoryPreview()..verified = true;
    await show(
      WalletHomeScreen(
        backend: history,
        walletId: 42,
        name: 'dex-dcr',
        asset: 'DCR',
        quotes: const {'DCR': (price: r'$7.40', change: '+1%')},
      ),
      '103-portfolio',
      sample: false,
    );
    await tap('Transactions');
    await snap('104-transactions');
    await tester.tap(
      find.byKey(const ValueKey('transaction-${_HistoryPreview.hash}')),
    );
    await snap('105-transaction-details');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('transaction-${_HistoryPreview.hash}')),
      findsOneWidget,
    );
    await show(const StakingPreview(), '94-staking');
    await tester.drag(find.byType(ListView), const Offset(0, -950));
    await tester.pumpAndSettle();
    await tap('June 12');
    await snap('95-ticket');
    tester.view.physicalSize = const Size(1100, 780);
    await show(
      WalletHomeScreen(
        quotes: const {
          'DCR': (price: r'$15.00', change: '+2.0%'),
          'BTC': (price: r'$65,000', change: '-0.7%'),
          'LTC': (price: r'$72.00', change: '+1.2%'),
        },
        backend: backend,
        walletId: 42,
        name: 'Test DCR',
        asset: 'DCR',
      ),
      '63-desktop',
    );
  });
}
