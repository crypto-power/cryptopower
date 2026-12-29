import 'package:cryptopower_flutter/branding.dart';
import 'package:cryptopower_flutter/gio_settings.dart';
import 'package:cryptopower_flutter/main.dart' as app;
import 'package:cryptopower_flutter/asset_badge.dart';
import 'package:cryptopower_flutter/evm_wallet.dart';
import 'package:cryptopower_flutter/wallet_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fake_wallet_backend.dart';

const wallets = <Map<String, dynamic>>[
  {'id': 7, 'name': 'Test', 'asset': 'BTC', 'opened': true, 'synced': true},
];

class _Backend extends FakeWalletBackend {
  List<String> chains = ['SOL', 'TRX'];
  String network = 'mainnet';
  bool tronUsdt = true;
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    switch (method) {
      case 'profiles':
        return {
          'mainnet': network == 'mainnet',
          'network': network,
          'profiles': [
            {
              'walletId': 7,
              'name': 'Test',
              'verified': true,
              'assets': ['BTC', ...chains],
            },
          ],
        };
      case 'status':
        return {
          'network': network,
          'wallets': wallets,
          'evmAvailable': true,
          'profileNetworks': [
            for (final coin in chains)
              {
                'chain': coin,
                'network': network,
                'usdtEnabled': coin != 'TRX' || tronUsdt,
                'walletId': 7,
                'name': 'Test',
                'balances': {'native': '0', 'usdt': '0'},
              },
          ],
        };
      case 'addProfileAssets':
        expect(params['walletId'], 7);
        expect(params['usdt'], {'TRX': true});
        expect(params['confirmMainnet'], false);
        expect(params['passphrase'], 'fixture-password');
        tronUsdt = true;
        return {};
      case 'chainAddress':
        return {'address': 'example'};
      case 'chainLocal':
        return {
          'transfers': [
            {
              'label': '4 ${params["chain"]}',
              'direction': 'Sent',
              'state': 'Confirmed',
              'hash': 'tx-${params["chain"]}',
              'time': 1800000001,
            },
          ],
        };
      case 'evmStatus':
      case 'evmWallets':
        if (params.isEmpty) {
          return {
            'exists': false,
            'networks': [],
            'profiles': [
              {'id': 'profile', 'name': 'Test'},
            ],
          };
        }
        expect(params['profileId'], 'profile');
        return {
          'exists': true,
          'mainnet': true,
          'verified': true,
          'address': '0x1111111111111111111111111111111111111111',
          'networks': [
            for (final id in [1, 8453])
              {
                'chainId': id,
                'name': id == 1 ? 'Ethereum' : 'Base',
                'symbol': 'ETH',
                'endpoint': 'https://example.invalid',
              },
          ],
          'balances': {'1/ETH': '1.5', '8453/ETH': '0.25'},
          'transfers': [
            {
              'label': '2 ETH',
              'direction': 'Received',
              'state': 'Mined',
              'hash': 'evm-tx',
              'chainId': 1,
              'time': 1800000002,
            },
          ],
        };
    }
    return super.call(method, params);
  }
}

void main() {
  testWidgets('Enable a hidden TRC-20 route from USDT alongside SPL', (
    t,
  ) async {
    t.view.physicalSize = const Size(430, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final backend = _Backend()
      ..network = 'testnet'
      ..tronUsdt = false;
    await t.pumpWidget(
      app.CryptopowerApp(
        backend: backend,
        home: app.WalletHomeScreen(
          backend: backend,
          walletId: 7,
          name: 'Test',
          asset: 'BTC',
        ),
      ),
    );
    await t.pumpAndSettle();
    Future<void> tap(String label) async {
      await t.tap(find.text(label).last);
      await t.pumpAndSettle();
    }

    await tap('Wallets');
    await tap('USDT');
    expect(find.text('USDT (SPL)'), findsOneWidget);
    expect(find.text('USDT (TRC-20)'), findsOneWidget);
    await tap('Enable');
    await tap('Cancel');
    expect(backend.tronUsdt, isFalse);
    await tap('Enable');
    await t.enterText(find.byType(TextField).last, 'fixture-password');
    await tap('Confirm');
    expect(backend.tronUsdt, isTrue);
    if (find.text('USDT (SPL)').evaluate().isEmpty) await tap('USDT');
    expect(find.text('USDT (TRC-20)'), findsOneWidget);
    expect(find.text('Enable'), findsNothing);
  });

  for (final network in ['mainnet', 'testnet']) {
    testWidgets('Existing profiles discover supported chains on $network', (
      t,
    ) async {
      final backend = _Backend()
        ..chains = []
        ..network = network;
      await t.pumpWidget(
        app.CryptopowerApp(
          backend: backend,
          home: app.WalletHomeScreen(
            backend: backend,
            walletId: 7,
            name: 'Test',
            asset: 'BTC',
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Wallets'));
      await t.pumpAndSettle();
      final labels = network == 'testnet'
          ? ['Solana Devnet', 'TRON Nile']
          : ['Solana', 'TRON'];
      expect(find.text('Enable'), findsNWidgets(2));
      for (final name in labels) {
        await t.ensureVisible(find.text(name));
        await t.pumpAndSettle();
        await t.tap(find.text(name));
        await t.pumpAndSettle();
        for (final label in labels) {
          await t.dragUntilVisible(
            find.text(label),
            find.byType(ListView),
            const Offset(0, -100),
          );
          await t.pumpAndSettle();
          final tile = t.widget<SwitchListTile>(
            find.widgetWithText(SwitchListTile, label),
          );
          expect(tile.value, label == name);
        }
        await t.pageBack();
        await t.pumpAndSettle();
      }
    });
  }

  for (final width in [320.0, 430.0]) {
    testWidgets('Wallet balances share one right edge at $width points', (
      t,
    ) async {
      t.view.physicalSize = Size(width, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final backend = _Backend();
      await t.pumpWidget(
        app.CryptopowerApp(
          backend: backend,
          home: app.WalletHomeScreen(
            backend: backend,
            walletId: 7,
            name: 'Test',
            asset: 'BTC',
            quotes: const {'ETH': (price: '2000', change: '0')},
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Wallets'));
      await t.pumpAndSettle();
      final right = t.getTopRight(find.text('0 DCR')).dx;
      void aligned(String label) {
        final texts = find.text(label);
        expect(texts, findsWidgets);
        for (var i = 0; i < texts.evaluate().length; i++) {
          expect(
            t.getTopRight(texts.at(i)).dx,
            closeTo(right, 0.01),
            reason: label,
          );
        }
      }

      aligned('0 LTC');
      aligned('1.75 ETH');
      aligned('0 SOL');
      aligned('0 TRX');
      expect(find.text('Enable'), findsNothing);
      aligned('0 USDT');
      aligned(r'$3,500.00');
      aligned(r'$0.00');
      await t.tap(find.text('ETH'));
      await t.pumpAndSettle();
      aligned('0.25 ETH');
      aligned('1.5 ETH');
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('Help opens the $walletAppName link in a phone-width dialog', (
    t,
  ) async {
    t.view.physicalSize = const Size(430, 932);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      app.CryptopowerApp(backend: _Backend(), home: const HelpPage()),
    );
    await t.pumpAndSettle();
    expect(find.text('Email support'), findsOneWidget);
    expect(find.text('support@dreacotwallet.com'), findsOneWidget);
    await t.ensureVisible(find.text(walletAppName));
    await t.tap(find.text(walletAppName));
    await t.pumpAndSettle();
    expect(find.text('https://www.dreacotwallet.com/'), findsOneWidget);
    final card = find
        .descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(Material),
        )
        .first;
    expect(t.getSize(card).width, closeTo(398, 1));
  });

  test('Amounts keep decimal precision and missing balances stay unknown', () {
    expect(combinedBalance(['1.001', '2.999']), '4');
    expect(
      combinedBalance(['0.000000000000000001', '1']),
      '1.000000000000000001',
    );
    expect(combinedBalance(['1', null]), isNull);
    expect(assetValue('1.75', r'$2,000.00'), r'$3,500.00');
    expect(assetValue(null, '1'), '—');
  });
  testWidgets(
    'Unified card has a USD value and omits the redundant profile label',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                EvmEntry(
                  _Backend(),
                  quotes: const {'ETH': (price: '2000', change: '0')},
                ),
              ],
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Test'), findsNothing);
      expect(find.text('1.75 ETH'), findsOneWidget);
      expect(find.text(r'$3,500.00'), findsOneWidget);
    },
  );
  testWidgets(
    'Send routes to a verified network and keeps the selected profile',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SendScreen(
              backend: _Backend(),
              walletId: 7,
              asset: 'BTC',
              wallets: wallets,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('send-wallet')));
      await t.pumpAndSettle();
      expect(find.text('SOL'), findsWidgets);
      expect(find.text('TRX'), findsWidgets);
      expect(find.text('USDT'), findsOneWidget);
      await t.tap(find.text('ETH'));
      await t.pumpAndSettle();
      await t.tap(find.byType(InputDecorator).first);
      await t.pumpAndSettle();
      await t.tap(find.text('Base').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Send ETH'));
      await t.pumpAndSettle();
      expect(t.widget<EvmWallet>(find.byType(EvmWallet)).initialChainId, 8453);
      expect(find.text('Recipient address'), findsOneWidget);
      expect(find.text('0.25 ETH'), findsOneWidget);
    },
  );
  testWidgets('All Wallets merges cached EVM, Solana and TRON activity', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: app.TransactionHistoryScreen(
            backend: _Backend(),
            walletId: 7,
            asset: 'BTC',
            wallets: wallets,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Received 2 ETH'), findsOneWidget);
    expect(find.text('Sent 4 SOL'), findsOneWidget);
    expect(find.text('Sent 4 TRX'), findsOneWidget);
    await t.tap(find.text('Sent 4 TRX'));
    await t.pumpAndSettle();
    expect(find.textContaining('tx-TRX'), findsOneWidget);
  });
}
