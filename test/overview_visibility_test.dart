import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:cryptopower_flutter/backend/wallet_backend.dart';
import 'package:cryptopower_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fake_wallet_backend.dart';

class _OverviewBackend extends FakeWalletBackend {
  bool secondary = false, mixing = false, recovery = false, populated = false;
  int? viewedMixer, seedWallet, verifyWallet;
  bool busy = false, bitcoin = false;
  String phase = 'Waiting for a block';
  int revision = 1;
  int proposalRevision = 0;

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    final id = params['walletId'];
    if (method == 'getSeed') seedWallet = id as int;
    if (method == 'verifySeed') verifyWallet = id as int;
    final dcr = <String, dynamic>{
      'backupNeeded': !verified,
      'id': 43,
      'asset': 'DCR',
      'name': 'Savings',
      'opened': true,
      'locked': true,
      'total': '1.00 DCR',
      'spendable': '1.00 DCR',
      'synced': true,
      if (mixing) 'mixer': {'progress': .6, 'unmixedBalance': '0.4 DCR'},
    };
    switch (method) {
      case 'walletOverview':
        if (busy) throw const WalletBackendException('Wallet busy');
        return {
          if (!secondary && mixing) 'mixer': dcr['mixer'],
          ...await super.call(method, params),
          'activitySupported': true,
          'name': 'Main',
          'asset': secondary || bitcoin ? 'BTC' : 'DCR',
          if (bitcoin) 'bitcoinMixer': true,
          if (bitcoin && mixing)
            'mixer': {'phase': phase, 'unmixedBalance': '0.01 BTC'},
          'locked': true,
          'autoSync': recovery,
        };
      case 'walletActivity':
        return {
          'walletId': id,
          if (bitcoin) 'mixerPhase': phase,
          'mixerActive': id == (secondary ? 43 : 42) && mixing,
          'revision': revision,
          'autoSync': recovery,
          'synced': !recovery,
          'syncing': false,
          'ratesRevision': 1,
          'proposalRevision': proposalRevision,
          'discoveryPasswordRequired': recovery,
        };
      case 'dashboard':
        if (busy) throw const WalletBackendException('Wallet busy');
        return {
          'wallets': [if (secondary) dcr],
          'quotes': {
            'DCR': {'price': 2.0},
            'BTC': {'price': 100.0},
          },
          'proposals': [
            if (populated)
              {
                'name': 'Fund the release',
                'token': 'demo',
                'author': 'Test',
                'version': '1',
                'status': 'Approved',
                'readOnly': true,
                'yes': 12,
                'no': 5,
                'pass': 60,
                'quorum': 20,
                'eligible': 100,
                'timestamp': 1730000000,
              },
          ],
        };
      case 'bitcoinMixer':
        viewedMixer = id as int;
        return {
          'configured': true,
          'active': mixing,
          'synced': true,
          'phase': phase,
        };
      case 'mixerStart':
        expect(params['walletId'], 42);
        expect(params['passphrase'], 'fake');
        mixing = true;
        return {};
      case 'mixerStop':
        expect(params['walletId'], 42);
        mixing = false;
        return {};
      case 'mixer':
        viewedMixer = id as int;
        return {
          'active': mixing,
          'configured': true,
          'progress': .6,
          'accounts': [],
          'unmixedBalance': '0.4 DCR',
          'mixedBalance': '0.6 DCR',
          'mixed': 1,
          'unmixed': 2,
        };
      case 'transactions':
        return {
          'transactions': [
            if (populated && params['staking'] == true)
              {
                'hash': 'sample-ticket',
                'timestamp': 1730000000,
                'type': 'Ticket',
                'amount': '0.4 DCR',
                'blockHeight': 100,
                'direction': 0,
                'fee': '0.0001 DCR',
              },
          ],
        };
      case 'setWalletAutoSync':
        calls.add(method);
        if (params['passphrase'] != 'discovery-only') {
          throw const WalletBackendException(
            'account_discovery_password_required',
          );
        }
        recovery = false;
        return call('walletOverview', params);
    }
    return super.call(method, params);
  }
}

Future<void> _open(WidgetTester t, _OverviewBackend backend) async {
  t.view.physicalSize = const Size(390, 1400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.runAsync(() async {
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
  backend.existingWallets = [
    {
      'id': 42,
      'name': 'Main',
      'asset': backend.secondary || backend.bitcoin ? 'BTC' : 'DCR',
      'opened': true,
      'locked': true,
    },
  ];
  await t.pumpWidget(CryptopowerApp(backend: backend));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Bitcoin Overview follows the phase and opens its own mixer', (
    t,
  ) async {
    final backend = _OverviewBackend()
      ..bitcoin = true
      ..mixing = true;
    await _open(t, backend);
    expect(find.text('Waiting for a block'), findsOneWidget);
    backend.phase = 'Mixing · waiting for peers';
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(find.text(backend.phase), findsOneWidget);
    await t.tap(find.text('Mixer running'));
    await t.pumpAndSettle();
    expect(backend.viewedMixer, 42);
    expect(find.text('Bitcoin mixer'), findsOneWidget);
    backend.mixing = false;
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Mixer running'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Exit and system back leave a pending backup unverified', (
    t,
  ) async {
    final backend = _OverviewBackend();
    await _open(t, backend);
    await t.tap(find.text('Wallet backup needed'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    await t.tap(find.text('Continue backup'));
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.tap(find.text('Exit'));
    await t.pumpAndSettle();
    expect(find.text('Wallet backup needed'), findsOneWidget);
    expect(backend.seedWallet, isNull);
    expect(backend.verifyWallet, isNull);
  });

  for (final secondary in [false, true]) {
    testWidgets(
      'Backup badge verifies the selected wallet (secondary=$secondary)',
      (t) async {
        final backend = _OverviewBackend()..secondary = secondary;
        await _open(t, backend);
        Future<void> tap(Finder target) async {
          await t.ensureVisible(target);
          await t.tap(target);
          await t.pumpAndSettle();
        }

        if (secondary) await tap(find.byIcon(Icons.chevron_right).last);
        await tap(find.text('Wallet backup needed'));
        expect(find.text('Keep in mind'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        for (var i = 0; i < 5; i++) {
          expect(
            t
                .widget<FilledButton>(
                  find.widgetWithText(FilledButton, 'View seed phrase'),
                )
                .onPressed,
            isNull,
          );
          await tap(find.byKey(ValueKey('warning-$i')));
        }
        await tap(find.text('View seed phrase'));
        expect(find.text('Confirm to show seed'), findsOneWidget);
        expect(backend.seedWallet, isNull);
        expect(t.widget<TextField>(find.byType(TextField)).obscureText, isTrue);
        await tap(find.text('Cancel'));
        expect(find.text('Keep in mind'), findsOneWidget);
        await tap(find.text('View seed phrase'));
        await t.enterText(find.byType(TextField), 'test passphrase');
        await tap(find.text('Confirm'));
        expect(backend.seedWallet, secondary ? 43 : 42);
        expect(find.text('Your 6-word seed phrase'), findsOneWidget);
        await tap(find.text('I have written down all 6 words'));
        expect(find.text('Step 2/2'), findsOneWidget);
        await tap(find.byType(Switch));
        final entry = find.byType(TextField);
        await t.enterText(entry, 'alpha beta');
        await t.pump();
        expect(
          t
              .widget<FilledButton>(find.widgetWithText(FilledButton, 'Verify'))
              .onPressed,
          isNull,
        );
        for (final valid in [false, true]) {
          await t.enterText(
            entry,
            valid
                ? ' alpha  beta\ngamma delta epsilon zeta  '
                : 'alpha beta gamma delta epsilon wrong',
          );
          await t.pump();
          await tap(find.text('Verify'));
          await t.enterText(find.byType(TextField).last, 'test passphrase');
          await tap(find.text('Confirm'));
          expect(backend.verified, valid);
          expect(backend.verifyWallet, backend.seedWallet);
        }
        await tap(find.text('Back to Wallets'));
        expect(find.text('Wallet backup needed'), findsNothing);
        expect(find.text('Overview'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'Overview refreshes read-only votes independently of wallet and rate changes',
    (t) async {
      final backend = _OverviewBackend();
      await _open(t, backend);
      expect(find.text('Recent Proposals'), findsNothing);
      await t.tap(find.text('Wallets'));
      await t.pumpAndSettle();
      backend.populated = true;
      backend.proposalRevision++;
      await t.tap(find.text('Overview'));
      await t.pumpAndSettle();
      expect(find.text('Recent Proposals'), findsOneWidget);
      expect(find.text('Mainnet · Read only'), findsOneWidget);
      expect(find.byKey(const ValueKey('vote-bar-demo')), findsOneWidget);
      expect(find.text('17 votes'), findsOneWidget);
      backend.populated = false;
      backend.proposalRevision++;
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      expect(find.text('Recent Proposals'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Empty and locked wallets show no empty cards or unlock prompt', (
    t,
  ) async {
    final backend = _OverviewBackend();
    await _open(t, backend);
    for (final title in [
      'Recent transactions',
      'Staking Activities',
      'Recent Proposals',
      'Recent Trades',
      'Mixer running',
      'Unlock wallet',
      'Open wallet',
    ]) {
      expect(find.text(title), findsNothing);
    }
    expect(find.text('Send'), findsOneWidget);
    await t.tap(find.text('Receive'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('receive-wallet')), findsNothing);
    expect(backend.calls, isNot(contains('unlockWallet')));
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Mixer activity survives busy balance reads and retries', (
    t,
  ) async {
    for (final secondary in [false, true]) {
      final backend = _OverviewBackend()..secondary = secondary;
      await _open(t, backend);
      backend.busy = true;
      backend.mixing = true;
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      expect(find.text('Mixer running'), findsOneWidget);
      expect(find.text('0.4 DCR'), findsNothing);
      backend.busy = false;
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      expect(find.text('0.4 DCR'), findsOneWidget);
      backend.busy = true;
      backend.mixing = false;
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      expect(find.text('Mixer running'), findsNothing);
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets(
    'Start StakeShuffle and return to Overview before the next poll',
    (t) async {
      final backend = _OverviewBackend();
      await _open(t, backend);
      Future<void> tap(String label) async {
        final target = find.text(label).last;
        await t.ensureVisible(target);
        await t.tap(target);
        // The busy indicator animates while the confirmation is open.
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        await t.pump(const Duration(milliseconds: 400));
      }

      await tap('Wallets');
      expect(find.byTooltip('Add DCR wallet'), findsOneWidget);
      expect(find.text('Main'), findsNothing);
      await tap('Decred');
      await tap('StakeShuffle');
      expect(find.text('Mixed transactions'), findsOneWidget);
      await tap('Start mixer');
      await tap('Confirm');
      await t.enterText(find.byType(TextField), 'fake');
      await tap('Confirm');
      expect(backend.mixing, isTrue);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await tap('Overview');
      expect(find.text('Mixer running'), findsOneWidget);
      await tap('Mixer running');
      expect(backend.viewedMixer, 42);
      await tap('Stop mixer');
      await tap('Confirm');
      await t.pageBack();
      await t.pumpAndSettle();
      expect(backend.mixing, isFalse);
      expect(find.text('Mixer running'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Fresh mixer summary wins over an earlier inactive poll', (
    t,
  ) async {
    final backend = _OverviewBackend();
    await _open(t, backend);
    backend.mixing = true;
    final refresh = t.widget<RefreshIndicator>(
      find.byType(RefreshIndicator).first,
    );
    await refresh.onRefresh();
    await t.pumpAndSettle();
    expect(find.text('Mixer running'), findsOneWidget);
    expect(find.text('0.4 DCR'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Secondary Decred mixer starts, respects privacy, opens its own wallet and disappears on stop',
    (t) async {
      final backend = _OverviewBackend()..secondary = true;
      await _open(t, backend);
      expect(find.text('Mixer running'), findsNothing);
      backend.mixing = true;
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      expect(find.text('Mixer running'), findsOneWidget);
      expect(find.text('Savings'), findsOneWidget);
      expect(find.text('0.4 DCR'), findsOneWidget);
      expect(find.text('60% mixed'), findsOneWidget);
      await t.tap(find.byTooltip('Hide balances').first);
      await t.pumpAndSettle();
      expect(find.text('0.4 DCR'), findsNothing);
      expect(find.text('60% mixed'), findsNothing);
      await t.tap(find.text('Mixer running'));
      await t.pumpAndSettle();
      expect(backend.viewedMixer, 43);
      expect(find.text('Stop mixer'), findsOneWidget);
      backend.mixing = false;
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Mixer running'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Activity on a secondary DCR wallet opens staking history and keeps its tab on refresh',
    (t) async {
      final backend = _OverviewBackend()
        ..secondary = true
        ..populated = true;
      await _open(t, backend);
      expect(find.text('Recent Proposals'), findsOneWidget);
      expect(find.text('Staking Activities'), findsOneWidget);
      expect(find.text('Recent transactions'), findsNothing);
      final card = find
          .ancestor(
            of: find.text('Staking Activities'),
            matching: find.byType(Card),
          )
          .first;
      await t.tap(find.descendant(of: card, matching: find.text('View All')));
      await t.pumpAndSettle();
      expect(find.text('Ticket'), findsOneWidget);
      expect(find.byKey(const ValueKey('transaction-wallet')), findsNothing);
      backend.revision++;
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      expect(find.text('Ticket'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Incomplete DCR discovery only asks on explicit resume and stays quiet after cancel',
    (t) async {
      final backend = _OverviewBackend()..recovery = true;
      await _open(t, backend);
      final resume = find.text('Resume account discovery');
      expect(resume, findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      await t.tap(resume);
      await t.pumpAndSettle();
      expect(find.text('Resume account discovery for Main'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 12));
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(backend.calls, isNot(contains('resumeSync')));
      expect(
        backend.calls.where((c) => c == 'setWalletAutoSync'),
        hasLength(1),
      );
      await t.tap(resume);
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'discovery-only');
      await t.tap(find.text('Confirm'));
      await t.pumpAndSettle();
      expect(backend.recovery, false);
      expect(resume, findsNothing);
      expect(backend.calls, isNot(contains('unlockWallet')));
      await t.pumpWidget(const SizedBox());
    },
  );
}
