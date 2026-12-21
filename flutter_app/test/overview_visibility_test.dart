import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:cryptopower_flutter/backend/wallet_backend.dart';
import 'package:cryptopower_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fake_wallet_backend.dart';

class _OverviewBackend extends FakeWalletBackend {
  bool secondary = false, mixing = false, recovery = false, populated = false;
  int? viewedMixer;
  int revision = 1;
  int proposalRevision = 0;

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    final id = params['walletId'];
    final dcr = <String, dynamic>{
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
        return {
          ...await super.call(method, params),
          'activitySupported': true,
          'name': 'Main',
          'asset': secondary ? 'BTC' : 'DCR',
          'locked': true,
          'autoSync': recovery,
        };
      case 'walletActivity':
        return {
          'walletId': id,
          'mixerActive': id == 43 && mixing,
          'revision': revision,
          'autoSync': recovery,
          'synced': !recovery,
          'syncing': false,
          'ratesRevision': 1,
          'proposalRevision': proposalRevision,
          'discoveryPasswordRequired': recovery,
        };
      case 'dashboard':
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
      case 'mixer':
        viewedMixer = id as int;
        return {
          'active': true,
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
      'asset': backend.secondary ? 'BTC' : 'DCR',
      'opened': true,
      'locked': true,
    },
  ];
  await t.pumpWidget(CryptopowerApp(backend: backend));
  await t.pumpAndSettle();
}

void main() {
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
