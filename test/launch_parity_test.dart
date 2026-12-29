import 'package:cryptopower_flutter/branding.dart';
import 'package:cryptopower_flutter/main.dart';
import 'package:cryptopower_flutter/gio_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_wallet_backend.dart';

class _LaunchBackend extends FakeWalletBackend {
  bool startupLocked = false;
  bool blocked = false;
  bool browseOnly = false, fetched = false;
  int initializations = 0;
  Map<String, dynamic> voteOverrides = {};
  final preferences = <String, Object?>{};

  @override
  Future<Map<String, dynamic>> initialize(String network) async {
    initializations++;
    if (startupLocked) return {'startupLocked': true, 'wallets': []};
    return super.initialize(network);
  }

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    switch (method) {
      case 'settings':
        calls.add(method);
        return {'privacy': blocked, 'Governance API(s)': true};
      case 'governanceSync':
        calls.add(method);
        expect(params["choice"], "public");
        fetched = true;
        return {};
      case 'governance':
        calls.add(method);
        return {
          'browseOnly': browseOnly,
          'agendas': [
            for (final id in [
              'maxtreasuryspend',
              'blake3pow',
              'changesubsidysplitr2',
              'changesubsidysplit',
            ])
              {
                'agenda_id': id,
                'description':
                    'Change maximum treasury expenditure policy as defined in DCP0013',
                'status': 'finished',
              },
          ],
          'keys': [
            {
              'key':
                  '03f6e7041f1cf51ee10e0a01cd2b0385ce3cd9debaabb2296f7e9dee9329da946c',
              'policy': 'abstain',
            },
          ],
          'proposals': <Map<String, dynamic>>[
            if (!browseOnly || fetched)
              {
                'token': 'test-token',
                'readOnly': browseOnly,
                'name': 'Local proposal',
                'author': 'Author',
                'version': '1',
                'yes': 12,
                'no': 5,
                'pass': 60,
                'quorum': 20,
                'eligible': 100,
                'status': 'Approved',
                'published': 1700000000,
                'timestamp': 1700000000,
                ...voteOverrides,
              },
          ],
        };
      case 'proposalDescription':
        calls.add(method);
        return {'body': '## Summary\nExample text'};
      case 'setPreference':
        preferences[params['name'] as String] =
            params['enabled'] ?? params['value'];
      case 'status':
        return {'wallets': existingWallets};
    }
    return super.call(method, params);
  }
}

void main() {
  void phone(WidgetTester tester, {double width = 360}) {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> tap(WidgetTester tester, String title) async {
    await tester.tap(find.text(title).first);
    await tester.pumpAndSettle();
  }

  testWidgets('launch is recorded even when the user exits during onboarding', (
    tester,
  ) async {
    final backend = _LaunchBackend();
    await tester.pumpWidget(CryptopowerApp(backend: backend));
    await tester.pumpAndSettle();
    expect(find.text('Multi-wallet support'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(CryptopowerApp(backend: backend));
    await tester.pumpAndSettle();
    expect(find.text('Multi-wallet support'), findsNothing);
    expect(find.text('Add wallet'), findsOneWidget);
    expect(backend.initializations, 2);
    expect(backend.preferences, isEmpty);
  });

  testWidgets(
    'Recommended applies Gio defaults exactly once on a single backend',
    (tester) async {
      final backend = _LaunchBackend();
      await tester.pumpWidget(CryptopowerApp(backend: backend));
      await tester.pumpAndSettle();
      await tap(tester, 'Skip');
      await tap(tester, 'Next');
      expect(backend.preferences['exchange'], 'binance');
      expect(backend.preferences['Governance API(s)'], true);
      expect(backend.preferences['notifications'], true);
      expect(backend.preferences.length, 7);
      expect(backend.initializations, 1);
      expect(find.text('Add wallet'), findsOneWidget);
      expect(
        Navigator.canPop(tester.element(find.text('Add wallet'))),
        isFalse,
      );
    },
  );

  testWidgets(
    'startup authentication comes before launch recording or wallet data',
    (tester) async {
      final backend = _LaunchBackend()..startupLocked = true;
      await tester.pumpWidget(CryptopowerApp(backend: backend));
      await tester.pumpAndSettle();
      expect(find.text('Unlock $walletAppName'), findsOneWidget);
      expect(find.text('Multi-wallet support'), findsNothing);
      expect(backend.calls, isEmpty);
      await tap(tester, 'Cancel');
      expect(find.text('Unlock'), findsOneWidget);
      expect(backend.calls, isEmpty);
    },
  );

  testWidgets(
    'existing wallet skips onboarding and retains locked spending keys',
    (tester) async {
      phone(tester);
      final backend = _LaunchBackend()
        ..locked = true
        ..existingWallets = [
          {
            'id': 42,
            'asset': 'DCR',
            'name': 'Primary',
            'opened': true,
            'locked': true,
          },
        ];
      await tester.pumpWidget(CryptopowerApp(backend: backend));
      await tester.pumpAndSettle();
      expect(find.text('Multi-wallet support'), findsNothing);
      expect(find.text('Overview'), findsOneWidget);
      expect(backend.calls, isNot(contains('unlockWallet')));
      final settings = tester.getRect(find.byTooltip('Settings'));
      expect(
        settings.right,
        tester.view.physicalSize.width / tester.view.devicePixelRatio - 16,
      );
      expect(
        settings.center.dy,
        tester.getCenter(find.byTooltip('About Total USD Value')).dy,
      );
      await tester.tap(find.byTooltip('About Total USD Value'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('valuation of all the wallets'),
        findsOneWidget,
      );
      await tap(tester, 'OK');
      backend.existingWallets.addAll([
        for (final id in [43, 44])
          {
            'id': id,
            'asset': 'BTC',
            'name': 'Bitcoin $id',
            'opened': false,
            'locked': true,
          },
      ]);
      await tap(tester, 'Wallets');
      // A single wallet is already visible, with no expansion step.
      expect(find.text('Primary'), findsNothing);
      expect(find.byTooltip('Add DCR wallet'), findsOneWidget);
      expect(find.text('Bitcoin 43'), findsNothing);
      await tap(tester, 'Decred');
      expect(find.byTooltip('Switch wallet'), findsNothing);
      expect(find.text('Unlock wallet'), findsNothing);
      expect(backend.calls, isNot(contains('unlockWallet')));
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tap(tester, 'Bitcoin');
      expect(find.text('Primary'), findsNothing);
      expect(find.text('Bitcoin 43'), findsOneWidget);
      expect(find.text('Bitcoin 44'), findsOneWidget);
      expect(find.text('Add wallet'), findsOneWidget);
      expect(find.text('Total USD Value'), findsOneWidget);
    },
  );

  testWidgets(
    'five Version taps show Stakey, long gaps and the reveal reset the count',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: AboutPage()));
      for (var i = 0; i < 4; i++) {
        await tap(tester, 'Version');
      }
      expect(find.byType(Dialog), findsNothing);
      await tester.pump(const Duration(seconds: 6));
      await tap(tester, 'Version');
      expect(find.byType(Dialog), findsNothing);
      for (var i = 0; i < 4; i++) {
        await tap(tester, 'Version');
      }
      expect(find.bySemanticsLabel('Stakey'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tap(tester, 'Version');
      expect(find.byType(Dialog), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Voting starts with an empty bar and missing results remain distinct',
    (tester) async {
      phone(tester, width: 320);
      final backend = _LaunchBackend()
        ..voteOverrides = {'status': 'Voting', 'yes': 0, 'no': 0};
      await tester.pumpWidget(
        CryptopowerApp(
          backend: backend,
          home: WalletHomeScreen(
            backend: backend,
            walletId: 42,
            name: 'Primary',
            asset: 'DCR',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, 'Governance');
      final bar = find.byKey(const ValueKey('vote-bar-test-token'));
      expect(bar, findsOneWidget);
      expect(find.text('0 votes'), findsOneWidget);
      expect(find.textContaining('NaN', findRichText: true), findsNothing);
      backend.voteOverrides = {
        'status': 'Vote data unavailable',
        'yes': null,
        'no': null,
        'version': null,
      };
      await tap(tester, 'Overview');
      await tap(tester, 'Governance');
      expect(find.text('Local proposal'), findsOneWidget);
      expect(bar, findsNothing);
      expect(find.textContaining('Version null'), findsNothing);
    },
  );

  testWidgets('Testnet public browsing is explicit and read only', (
    tester,
  ) async {
    phone(tester, width: 320);
    final backend = _LaunchBackend()..browseOnly = true;
    await tester.pumpWidget(
      CryptopowerApp(
        backend: backend,
        home: WalletHomeScreen(
          backend: backend,
          walletId: 42,
          name: 'Primary',
          asset: 'DCR',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Governance');
    expect(backend.calls, isNot(contains('governanceSync')));
    await tap(tester, 'Browse Mainnet proposals');
    final bar = find.byKey(const ValueKey('vote-bar-test-token'));
    expect(bar, findsOneWidget);
    expect(find.text('Quorum 20'), findsOneWidget);
    expect(find.text('17 votes'), findsOneWidget);
    expect(find.byTooltip('Pass threshold 60%'), findsOneWidget);
    expect(
      find.descendant(of: bar, matching: find.byType(Spacer)),
      findsOneWidget,
    );
    await tap(tester, 'Local proposal');
    expect(find.text('Review eligible tickets'), findsNothing);
    expect(bar, findsOneWidget);
    expect(find.text('Mainnet · Read only'), findsOneWidget);
    expect(find.text('Total votes'), findsOneWidget);
    expect(find.text('View on Politeia'), findsOneWidget);
  });

  for (final width in [430.0, 320.0]) {
    testWidgets(
      'Governance displays agenda details and stages treasury changes at $width',
      (tester) async {
        phone(tester, width: width);
        final backend = _LaunchBackend();
        await tester.pumpWidget(
          CryptopowerApp(
            backend: backend,
            home: WalletHomeScreen(
              backend: backend,
              walletId: 42,
              name: 'test',
              asset: 'DCR',
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tap(tester, 'Governance');
        await tester.ensureVisible(find.text('Consensus Changes'));
        await tap(tester, 'Consensus Changes');
        expect(find.text('maxtreasuryspend'), findsOneWidget);
        expect(find.text('finished'), findsWidgets);
        await tester.ensureVisible(find.text('Treasury Spending'));
        await tap(tester, 'Treasury Spending');
        expect(find.text('Pi key'), findsOneWidget);
        final button = find.widgetWithText(FilledButton, 'Set Choice');
        expect(tester.widget<FilledButton>(button).onPressed, isNull);
        await tester.ensureVisible(find.text('yes'));
        await tap(tester, 'yes');
        expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tap(tester, 'Cancel');
        expect(backend.calls, isNot(contains('treasuryVote')));
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final blocked in [true, false]) {
    testWidgets(
      'governance uses live data and honors network privacy ($blocked)',
      (tester) async {
        phone(tester, width: 320);
        final backend = _LaunchBackend()..blocked = blocked;
        await tester.pumpWidget(
          CryptopowerApp(
            backend: backend,
            home: WalletHomeScreen(
              backend: backend,
              walletId: 42,
              name: 'Primary',
              asset: 'DCR',
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tap(tester, 'Governance');
        if (blocked) {
          expect(backend.calls, isNot(contains('governance')));
          expect(
            find.text('Enable Governance API in settings'),
            findsOneWidget,
          );
          return;
        }
        expect(find.text('Consensus Changes'), findsOneWidget);
        expect(find.text('Treasury Spending'), findsOneWidget);
        await tap(tester, 'Local proposal');
        expect(find.text('Total votes'), findsOneWidget);
        expect(find.text('17'), findsOneWidget);
        expect(find.text('View on Politeia'), findsOneWidget);
        expect(backend.calls, contains('proposalDescription'));
      },
    );
  }
}
