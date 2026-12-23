import 'dart:io';

import 'package:cryptopower_flutter/backend/operations.dart';
import 'package:cryptopower_flutter/backend/wallet_backend.dart';
import 'package:cryptopower_flutter/evm_wallet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Backend implements WalletBackend {
  final calls = <String>[];
  bool verified = true;
  bool mainnet = false;
  bool exists = true;
  bool privacy = false;
  bool imported = false;
  bool multiple = false;
  final sample = {
    'symbol': 'DEMO',
    'custom': true,
    'contract': '0x1234567812345678123456781234567812345678',
    'decimals': 8,
  };
  Object? asset;
  @override
  Future<Map<String, dynamic>> initialize(String network) => call('evmStatus');
  @override
  Future<void> close() async {}
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    calls.add(method);
    switch (method) {
      case 'evmWallets':
      case 'evmStatus':
        return {
          'exists': exists,
          'mainnet': mainnet,
          'verified': verified,
          'privacy': privacy,
          'address': '0x1111111111111111111111111111111111111111',
          'networks': [
            {
              'chainId': mainnet ? 1 : 11155111,
              'name': mainnet ? 'Ethereum' : 'Ethereum Sepolia',
              'symbol': 'ETH',
              'endpoint': 'https://example.invalid',
              'tokens': [
                if (imported) sample,
                {'contract': '0x11', 'symbol': 'USDC'},
                {'contract': '0x22', 'symbol': 'USDT'},
              ],
            },
            if (multiple)
              {
                'chainId': 84532,
                'name': 'Base Sepolia',
                'symbol': 'ETH',
                'endpoint': 'https://example.invalid',
              },
            {
              'chainId': 97,
              'name': 'BNB Smart Chain Testnet',
              'symbol': 'tBNB',
              if (multiple)
                'tokens': [
                  {'contract': '0x33', 'symbol': 'USDT'},
                  {'contract': '0x44', 'symbol': 'USDC'},
                  {...sample, 'symbol': 'USDT'},
                ],
              'endpoint': 'https://example.invalid',
            },
          ],
        };
      case 'evmRefreshAssets':
        return {};
      case 'evmInspectToken':
        return sample;
      case 'evmImportToken':
        imported = params['token'] == sample;
        return sample;
      case 'evmRemoveToken':
        imported = false;
        return {};
      case 'evmHistory':
        return {
          'rows': [
            {
              'chainId': 11155111,
              'direction': 'Received',
              'label': '5 DEMO',
              'state': 'Mined',
              'hash': '0xabc',
            },
          ],
        };
      case 'evmReview':
        return {
          'network': {'name': 'Ethereum', 'chainId': 1, 'symbol': 'ETH'},
          'reviewId': 'fake',
          'amount': '1',
          'asset': 'ETH',
          'from': '0x1111111111111111111111111111111111111111',
          'recipient': '0x2222222222222222222222222222222222222222',
          'maxFee': '0.000021',
          'gasPriceGwei': '1',
        };
      case 'evmBalance':
        asset = params['asset'];
        return {'amount': '1.23'};
      default:
        throw StateError(method);
    }
  }
}

void main() {
  testWidgets('EVM refresh follows exchange rate and privacy settings', (
    tester,
  ) async {
    final backend = _Backend();
    Future<void> show(bool ratesEnabled) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                EvmEntry(
                  backend,
                  key: ValueKey(backend.privacy),
                  ratesEnabled: ratesEnabled,
                  refreshWallets: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final refresh = find.text('Refresh EVM balances and history');
    final prompt = find.text('Refresh network wallets?');
    await show(false);
    await tester.ensureVisible(refresh);
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    expect(prompt, findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(backend.calls, isNot(contains('evmRefreshAssets')));

    await show(true);
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    expect(prompt, findsNothing);
    expect(backend.calls.where((c) => c == 'evmRefreshAssets'), hasLength(1));

    backend.privacy = true;
    await show(true);
    expect(refresh, findsNothing);
  });

  testWidgets('ETH opens the selected network from a single card', (
    tester,
  ) async {
    final backend = _Backend()..multiple = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ListView(children: [EvmEntry(backend)])),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('ETH'), findsOneWidget);
    expect(find.text('Base Sepolia'), findsNothing);
    await tester.tap(find.text('ETH'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Base Sepolia'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<EvmWallet>(find.byType(EvmWallet)).initialChainId,
      84532,
    );
  });

  testWidgets(
    'Stablecoins expand to network-specific contracts and exclude custom lookalikes',
    (tester) async {
      tester.view.physicalSize = const Size(320, 660);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final backend = _Backend()..multiple = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                EvmEntry(
                  backend,
                  chains: const [
                    {'walletId': 7, 'name': 'Savings', 'chain': 'SOL'},
                    {'walletId': 7, 'name': 'Savings', 'chain': 'TRX'},
                  ],
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('USDC'), findsOneWidget);
      expect(find.text('USDT'), findsOneWidget);
      expect(find.text('USDT · Custom'), findsOneWidget);
      final choice = find.byKey(const ValueKey('wallet-97/0x33'));
      expect(choice, findsNothing);
      await tester.tap(find.text('USDT'));
      await tester.pumpAndSettle();
      expect(find.text('USDT (SPL)'), findsOneWidget);
      expect(find.text('USDT (TRC-20)'), findsOneWidget);
      await tester.ensureVisible(choice);
      await tester.pumpAndSettle();
      await tester.tap(choice);
      await tester.pumpAndSettle();
      final wallet = tester.widget<EvmWallet>(find.byType(EvmWallet));
      expect(wallet.initialChainId, 97);
      expect(wallet.initialContract, '0x33');
    },
  );

  testWidgets(
    'Mainnet setup requires explicit approval and cancel makes no changes',
    (tester) async {
      final backend = _Backend()
        ..mainnet = true
        ..exists = false
        ..verified = false;
      await tester.pumpWidget(MaterialApp(home: EvmWallet(backend)));
      await tester.pumpAndSettle();
      expect(find.text('Mainnet · Real funds'), findsNothing);
      expect(find.text('Create test account'), findsNothing);
      await tester.tap(find.text('Create mainnet account'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Create mainnet wallet?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(backend.calls, ['evmStatus']);
    },
  );

  testWidgets('Cancelling a mainnet review never requests a signature', (
    tester,
  ) async {
    final backend = _Backend()..mainnet = true;
    await tester.pumpWidget(MaterialApp(home: EvmWallet(backend)));
    await tester.pumpAndSettle();
    for (final label in ['Send', 'Review transfer']) {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(find.text('Confirm mainnet transfer'), findsOneWidget);
    expect(
      find.textContaining('Real funds will move', findRichText: true),
      findsWidgets,
    );
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Authorize transfer'), findsNothing);
    expect(backend.calls, ['evmStatus', 'evmReview']);
  });

  testWidgets(
    'Individual network and token entries open the requested chain without RPC',
    (tester) async {
      final backend = _Backend();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ListView(children: [EvmEntry(backend)])),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ethereum Sepolia'), findsWidgets);
      expect(find.text('BNB Smart Chain Testnet'), findsOneWidget);
      expect(find.text('USDT'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('wallet-97/tBNB')));
      await tester.pumpAndSettle();
      expect(find.text('— tBNB'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      final item = find.byKey(const ValueKey('wallet-11155111/0x22'));
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
      expect(find.text('— USDT'), findsOneWidget);
      expect(backend.calls.toSet(), {'evmStatus', 'evmWallets'});
    },
  );
  testWidgets(
    'No RPC until requested, switching chains clears the balance and token',
    (tester) async {
      final backend = _Backend();
      await tester.pumpWidget(MaterialApp(home: EvmWallet(backend)));
      await tester.pumpAndSettle();
      expect(backend.calls, ['evmStatus']);
      await tester.tap(find.text('USDC'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check balance'));
      await tester.pumpAndSettle();
      expect(find.text('1.23 USDC'), findsOneWidget);
      await tester.tap(find.text('Ethereum Sepolia').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('BNB Smart Chain Testnet').last);
      await tester.pumpAndSettle();
      expect(find.text('— tBNB'), findsOneWidget);
      expect(find.text('USDC'), findsNothing);
      await tester.ensureVisible(find.text('Receive'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Receive'));
      await tester.pumpAndSettle();
      expect(find.text('Receive tBNB'), findsOneWidget);
      expect(
        find.text('0x1111111111111111111111111111111111111111'),
        findsOneWidget,
      );
      expect(backend.calls, ['evmStatus', 'evmBalance']);
    },
  );
  testWidgets('Backup verification and network privacy gate transfers', (
    tester,
  ) async {
    final backend = _Backend()..verified = false;
    await tester.pumpWidget(MaterialApp(home: EvmWallet(backend)));
    await tester.pumpAndSettle();
    expect(find.text('Back up account'), findsOneWidget);
    expect(find.text('Receive'), findsNothing);
    await tester.tap(find.text('Back up account'));
    await tester.pumpAndSettle();
    expect(find.text('Keep in mind'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    backend.verified = true;
    backend.privacy = true;
    await tester.pumpWidget(MaterialApp(home: EvmWallet(backend)));
    await tester.pumpAndSettle();
    expect(find.text('Check balance'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Send'))
          .onPressed,
      isNull,
    );
  });

  testWidgets(
    'Review a custom contract before adding it and fetch received activity',
    (tester) async {
      final backend = _Backend();
      await tester.pumpWidget(MaterialApp(home: EvmWallet(backend)));
      await tester.pumpAndSettle();
      Future<void> tap(String text) async {
        final target = find.text(text);
        await tester.ensureVisible(target);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(target);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      await tap('Add token');
      await tester.enterText(
        find.byType(TextField),
        backend.sample['contract'] as String,
      );
      await tap('Check contract');
      expect(backend.imported, isFalse);
      await tap('Confirm');
      expect(backend.imported, isTrue);
      await tap('Check balance');
      expect(backend.asset, backend.sample['contract']);
      await tap('Remove token');
      await tap('Confirm');
      expect(backend.imported, isFalse);
      await tap('Refresh history');
      expect(find.text('Received · Mined'), findsOneWidget);
    },
  );
  final bridge = Platform.environment['CRYPTOPOWER_GO_BRIDGE'];
  final anvil = Platform.environment['CP_ANVIL'];
  test(
    'Flutter bridge reviews and submits both local EVM transfers',
    () async {
      final dir = await Directory.systemTemp.createTemp('cp-evm-');
      final backend = DesktopWalletBackend(
        executablePath: bridge,
        dataDirectory: dir.path,
      );
      try {
        final status = await backend.initialize('simulation');
        expect(status['evmAvailable'], isTrue);
        const pass = 'local test account';
        final wallet = await backend.call('evmRestore', {
          'passphrase': pass,
          'seed': 'test test test test test test test test test test test junk',
        });
        expect(wallet['address'], '0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266');
        for (final (id, asset, port) in [
          (31337, 'ETH', 8545),
          (31338, 'tBNB', 8546),
        ]) {
          final node = await Process.start(anvil!, [
            '--silent',
            '--host',
            '127.0.0.1',
            '--chain-id',
            '$id',
            '--port',
            '$port',
          ]);
          try {
            // A cold Anvil start can take longer than a fixed delay on CI.
            var ready = false;
            for (var i = 0; i < 100; i++) {
              final stopped = await Future.any([
                node.exitCode.then((_) => true),
                Future.delayed(const Duration(milliseconds: 100), () => false),
              ]);
              expect(stopped, isFalse, reason: 'Could not start local chain');
              try {
                final socket = await Socket.connect(
                  InternetAddress.loopbackIPv4,
                  port,
                  timeout: const Duration(milliseconds: 200),
                );
                socket.destroy();
                ready = true;
                break;
              } on SocketException {
                continue;
              }
            }
            expect(ready, isTrue, reason: 'Local chain did not start');
            final params = {'chainId': id, 'asset': asset};
            final balance = await backend.perform('evmBalance', params);
            expect(balance['amount'], '10000');
            final listing = await backend.call('evmWallets');
            expect(listing['balances']['$id/$asset'], '10000');
            expect(listing.containsKey('transfers'), isFalse);
            final review = await backend.perform('evmReview', {
              ...params,
              'recipient': '0x70997970C51812dc3A010C7d01b50e0d17dc79C8',
              'amount': '0.01',
              'speed': 'fast',
            });
            expect(review['asset'], asset);
            expect(review['gasPriceGwei'], isNotEmpty);
            final auth = {
              'chainId': id,
              'reviewId': review['reviewId'],
              'passphrase': pass,
            };
            final result = await backend.perform('evmSend', auth);
            expect(result['state'], 'Submitted');
            await expectLater(
              backend.perform('evmSend', auth),
              throwsA(isA<WalletBackendException>()),
            );
            final receipt = await backend.perform('evmReceipt', {
              'chainId': id,
              'hash': result['hash'],
            });
            expect(receipt['state'], 'Mined');
            final history = await backend.call('evmStatus');
            final recent = (history['transfers'] as List).first;
            expect(recent['hash'], result['hash']);
            expect(recent['state'], 'Mined');
            expect(recent['chainId'], id);
            final page = await backend.perform('evmHistory', params);
            final rows = (page['rows'] as List).where(
              (r) => r['chainId'] == id,
            );
            expect(rows.single['direction'], 'Sent');
            expect(rows.single['block'], 1);
            expect(rows.single['label'], '0.01 $asset');
          } finally {
            node.kill();
            await node.exitCode;
          }
        }
      } finally {
        await backend.close();
        await dir.delete(recursive: true);
      }
    },
    skip: bridge == null || anvil == null
        ? 'Set CRYPTOPOWER_GO_BRIDGE and CP_ANVIL for local transfers.'
        : false,
  );
}
