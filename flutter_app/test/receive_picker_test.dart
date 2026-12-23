import 'package:cryptopower_flutter/wallet_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'fake_wallet_backend.dart';

class _Backend extends FakeWalletBackend {
  bool valid = true;
  String network = 'mainnet';
  String? profile;
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    if (method == 'status') {
      return {
        'network': network,
        'evmAvailable': true,
        'profileNetworks': [
          for (final chain in ['SOL', 'TRX'])
            {'name': 'Test', 'walletId': 42, 'chain': chain},
        ],
      };
    }
    if (method == 'chainAddress') {
      expect(params['walletId'], 42);
      expect(params.containsKey('passphrase'), isFalse);
      return {'address': '${params["chain"]}-address'};
    }
    if (method == 'evmWallets' && params.isEmpty) {
      return {
        'profiles': [
          {'id': 'one', 'name': 'Primary'},
          {'id': 'two', 'name': 'Savings'},
          {'id': 'pending', 'name': 'Pending'},
        ],
        'exists': false,
      };
    }
    if (method == 'evmWallets' || method == 'evmStatus') {
      profile = params['profileId'] as String;
      return {
        'exists': true,
        'verified': profile != 'pending' && valid,
        'mainnet': true,
        'address': 'address-$profile',
        'networks': [
          {
            'chainId': 1,
            'symbol': 'ETH',
            'name': 'Ethereum',
            'tokens': [
              {
                'symbol': 'USDT',
                'contract': '0x1111111111111111111111111111111111111111',
              },
              {
                'symbol': 'ABC',
                'custom': true,
                'contract': '0x2222222222222222222222222222222222222222',
              },
            ],
          },
          {'chainId': 8453, 'symbol': 'ETH', 'name': 'Base'},
          {
            'chainId': 43114,
            'symbol': 'AVAX',
            'name': 'Avalanche C-Chain',
            'tokens': [
              {
                'symbol': 'USDT',
                'contract': '0x3333333333333333333333333333333333333333',
              },
            ],
          },
        ],
      };
    }
    return super.call(method, params);
  }
}

void main() {
  const picker = ValueKey('receive-wallet');
  const search = ValueKey('receive-search');
  Future<void> open(WidgetTester t, _Backend backend) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReceiveScreen(
            backend: backend,
            walletId: 42,
            asset: 'DCR',
            wallets: const [
              {'name': 'Test · DCR', 'asset': 'DCR', 'id': 42, 'synced': true},
            ],
            addAssets: () {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(picker));
    await t.pumpAndSettle();
  }

  Future<void> filter(WidgetTester t, String query) async {
    await t.enterText(find.byKey(search), query);
    await t.pumpAndSettle();
  }

  Future<void> choose(WidgetTester t, String hint, String option) async {
    await t.tap(
      find
          .ancestor(
            of: find.text(hint).first,
            matching: find.byType(InputDecorator),
          )
          .first,
    );
    await t.pumpAndSettle();
    await t.tap(find.text(option).last);
    await t.pumpAndSettle();
  }

  testWidgets(
    'ETH appears once and changing networks clears the previous wallet QR',
    (t) async {
      await open(t, _Backend());
      await filter(t, 'eth');
      expect(find.text('ETH'), findsOneWidget);
      await t.tap(find.text('ETH'));
      await t.pumpAndSettle();
      expect(find.byType(QrImageView), findsNothing);
      await choose(t, 'Select network', 'Base');
      await choose(t, 'Select wallet', 'Savings');
      expect(find.text('address-two'), findsOneWidget);
      await choose(t, 'Base', 'Ethereum');
      expect(find.byType(QrImageView), findsNothing);
      expect(find.text('address-two'), findsNothing);
      await choose(t, 'Select wallet', 'Primary');
      expect(find.text('address-one'), findsOneWidget);
    },
  );

  testWidgets(
    'Receive filters by profile, network and token and routes EVM QR codes',
    (t) async {
      final backend = _Backend();
      await open(t, backend);
      await filter(t, 'pending');
      expect(find.textContaining('No matching'), findsOneWidget);
      expect(find.text('Add assets to a profile'), findsOneWidget);
      await filter(t, 'ABC primary');
      expect(find.text('ABC · Custom'), findsOneWidget);
      await filter(t, 'uSdT savings avalanche');
      expect(find.text('USDT'), findsOneWidget);
      await t.tap(find.text('USDT'));
      await t.pumpAndSettle();
      expect(find.byType(QrImageView), findsNothing);
      await choose(t, 'Select network', 'Avalanche C-Chain');
      await choose(t, 'Select wallet', 'Savings');
      expect(backend.profile, 'two');
      expect(find.text("address-two"), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.text('Next Address'), findsNothing);
      expect(find.text('Destination Account'), findsNothing);
      await t.tap(find.byKey(picker));
      await t.pumpAndSettle();
      await filter(t, 'Decred');
      await t.tap(find.text('Test · DCR'));
      await t.pumpAndSettle();
      expect(find.text('DCR-receive-address'), findsOneWidget);
      expect(find.text('Next Address'), findsOneWidget);
    },
  );
  testWidgets('Unverified EVM cannot display a stale native or token address', (
    t,
  ) async {
    final backend = _Backend();
    await open(t, backend);
    await filter(t, 'erc-20 tether primary');
    backend.valid = false;
    await t.tap(find.text('USDT'));
    await t.pumpAndSettle();
    await choose(t, 'Select network', 'Ethereum');
    await choose(t, 'Select wallet', 'Primary');
    expect(find.byType(QrImageView), findsNothing);
    expect(find.textContaining('unavailable'), findsOneWidget);
  });
  for (final chain in ['SOL', 'TRX']) {
    for (final network in ['mainnet', 'testnet']) {
      testWidgets(
        '$network Receive routes USDT through the selected $chain profile',
        (t) async {
          await open(t, _Backend()..network = network);
          await filter(t, chain == 'SOL' ? 'usdt spl' : 'usdt trc20');
          await t.tap(find.text('USDT'));
          await t.pumpAndSettle();
          await choose(
            t,
            'Select network',
            network == 'testnet'
                ? (chain == 'SOL'
                      ? 'Solana Devnet (SPL) · Test network'
                      : 'TRON Nile (TRC-20) · Test network')
                : chain == 'SOL'
                ? 'Solana (SPL)'
                : 'TRON (TRC-20)',
          );
          expect(find.byType(QrImageView), findsOneWidget);
          expect(find.text('$chain-address'), findsOneWidget);
          expect(find.text('Next Address'), findsNothing);
        },
      );
    }
  }
}
