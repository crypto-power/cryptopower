import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cryptopower_flutter/backend/wallet_backend.dart';

void main() {
  final bridgePath = Platform.environment['CRYPTOPOWER_GO_BRIDGE'];

  test(
    'desktop transport reads live Go backend status and closes cleanly',
    () async {
      final dataDirectory = await Directory.systemTemp.createTemp(
        'cryptopower-bridge-test-',
      );
      final backend = DesktopWalletBackend(
        executablePath: bridgePath,
        dataDirectory: dataDirectory.path,
      );
      try {
        final status = await backend.initialize('mainnet');
        expect(status['network'], 'mainnet');
        expect(status['wallets'], isEmpty);

        final wallet = await backend.call('createWallet', {
          'asset': 'DCR',
          'name': 'flutter-integration-test',
          'passphrase': 'integration-only passphrase',
          'seedWordCount': 12,
        });
        final seed = await backend.call('getSeed', {
          'walletId': wallet['id'],
          'passphrase': 'integration-only passphrase',
        });
        final overview = await backend.call('walletOverview', {
          'walletId': wallet['id'],
        });
        final transactions = await backend.call('transactions', {
          'walletId': wallet['id'],
          'offset': 0,
          'limit': 50,
        });
        final accounts = await backend.call('accounts', {
          'walletId': wallet['id'],
        });
        final receiveAddress = await backend.call('receiveAddress', {
          'walletId': wallet['id'],
          'accountNumber': 0,
        });
        expect(
          (seed['value'] as String).trim().split(RegExp(r'\s+')),
          hasLength(12),
        );
        expect(overview['name'], 'flutter-integration-test');
        expect(overview['asset'], 'DCR');
        expect(overview['opened'], isTrue);
        expect(overview['total'], isNotEmpty);
        expect(transactions['transactions'], isA<List<dynamic>>());
        expect(accounts['accounts'], isNotEmpty);
        expect(receiveAddress['address'], isNotEmpty);
      } finally {
        await backend.close();
        await dataDirectory.delete(recursive: true);
      }
    },
    skip: bridgePath == null
        ? 'Set CRYPTOPOWER_GO_BRIDGE to run the Go sidecar integration test.'
        : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
