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
        expect(
          (seed['value'] as String).trim().split(RegExp(r'\s+')),
          hasLength(12),
        );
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
