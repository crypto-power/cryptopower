import 'dart:io';

import 'package:cryptopower_flutter/backend/operations.dart';
import 'package:cryptopower_flutter/backend/wallet_backend.dart';
import 'package:cryptopower_flutter/evm_wallet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Backend implements WalletBackend {
  final calls = <String>[];
  bool verified = true;
  bool privacy = false;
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
      case 'evmStatus':
        return {
          'exists': true,
          'verified': verified,
          'privacy': privacy,
          'address': '0x1111111111111111111111111111111111111111',
          'networks': [
            {
              'chainId': 11155111,
              'name': 'Ethereum Sepolia',
              'symbol': 'ETH',
              'endpoint': 'https://example.invalid',
              'usdc': '0x11',
            },
            {
              'chainId': 97,
              'name': 'BNB Smart Chain Testnet',
              'symbol': 'tBNB',
              'endpoint': 'https://example.invalid',
            },
          ],
        };
      case 'evmBalance':
        return {'amount': '1.23'};
      default:
        throw StateError(method);
    }
  }
}

void main() {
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
            final stopped = await Future.any([
              node.exitCode.then((_) => true),
              Future.delayed(const Duration(milliseconds: 700), () => false),
            ]);
            expect(stopped, isFalse, reason: 'Could not start local chain');
            final params = {'chainId': id, 'asset': asset};
            final balance = await backend.perform('evmBalance', params);
            expect(balance['amount'], '10000');
            final review = await backend.perform('evmReview', {
              ...params,
              'recipient': '0x70997970C51812dc3A010C7d01b50e0d17dc79C8',
              'amount': '0.01',
            });
            expect(review['asset'], asset);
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
