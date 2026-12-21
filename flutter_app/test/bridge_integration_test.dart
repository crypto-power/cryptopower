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
        final status = await backend.initialize('testnet');
        expect(status['network'], 'testnet');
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
        expect(overview['backupNeeded'], isTrue);
        final verification = await backend.call('verifySeed', {
          'walletId': wallet['id'],
          'passphrase': 'integration-only passphrase',
          'seed': seed['value'],
        });
        expect(verification['verified'], isTrue);
        final after = await backend.call('walletOverview', {
          'walletId': wallet['id'],
        });
        expect(after['backupNeeded'], isFalse);
        expect(overview['name'], 'flutter-integration-test');
        expect(overview['asset'], 'DCR');
        expect(overview['opened'], isTrue);
        expect(overview['total'], isNotEmpty);
        expect(transactions['transactions'], isA<List<dynamic>>());
        expect(accounts['accounts'], isNotEmpty);
        expect(receiveAddress['address'], isNotEmpty);
        expect(accounts['reviewedSend'], isTrue);
        for (final method in [
          'staking',
          'mixer',
          'governance',
          'walletActivity',
        ]) {
          expect(
            await backend.call(method, {'walletId': wallet['id']}),
            isNotEmpty,
            reason: method,
          );
        }
        final appLog = (await backend.call('applicationLog'))['log'] as String;
        final walletLog =
            (await backend.call('walletLog', {'walletId': wallet['id']}))['log']
                as String;
        expect(appLog, contains('[INF] CRPW: Wallet service started'));
        expect(walletLog, contains('[INF] DCR: Connected peers:'));
        for (final log in [appLog, walletLog]) {
          expect(log, isNot(contains('integration-only passphrase')));
          expect(log, isNot(contains(seed['value'] as String)));
          expect(log, isNot(contains(dataDirectory.path)));
        }
        await backend.call('setPreference', {
          'name': 'privacy',
          'enabled': true,
        });
        await expectLater(
          backend.call('governanceSync', {'walletId': wallet['id']}),
          throwsA(isA<WalletBackendException>()),
        );
        await backend.call('setPreference', {
          'name': 'startup',
          'newPassphrase': 'test-only',
        });
        await backend.close();
        final reopened = DesktopWalletBackend(
          executablePath: bridgePath,
          dataDirectory: dataDirectory.path,
        );
        try {
          final locked = await reopened.initialize('testnet');
          expect(locked['startupLocked'], isTrue);
          expect(locked['wallets'], isEmpty);
          await expectLater(
            reopened.call('settings'),
            throwsA(isA<WalletBackendException>()),
          );
          await reopened.call('openWallets', {'passphrase': 'test-only'});
          expect((await reopened.call('settings'))['privacy'], isTrue);
          expect((await reopened.call('status'))['wallets'], hasLength(1));
        } finally {
          await reopened.close();
        }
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
