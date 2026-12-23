import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:cryptopower_flutter/backend/wallet_backend.dart';

// Run only on a disposable, empty emulator or simulator.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kDebugMode || !const bool.fromEnvironment('EMPTY_DEVICE_TEST')) return;
  final backend = WalletBackend.platform();
  var stage = 'initialize';
  void check(bool ok) {
    if (!ok) throw StateError(stage);
  }

  Future<void> expectDenied(String method, Map<String, Object?> params) async {
    try {
      await backend.call(method, params);
    } on WalletBackendException {
      return;
    }
    throw StateError('Unexpected access during $stage');
  }

  final addresses = <int, String>{};
  const password = 'disposable-only';
  Future<void> verify(int id) async {
    final p = {'walletId': id, 'accountNumber': 0};
    stage = 'accounts $id';
    check((await backend.call('accounts', p))['accounts'].isNotEmpty);
    stage = 'start $id';
    await backend.call('walletActivity', p);
    await backend.call('setWalletAutoSync', {...p, 'enabled': true});
    stage = 'receive $id';
    for (var i = 0; i < 30; i++) {
      try {
        final addr =
            (await backend.call('receiveAddress', p))['address'] as String;
        check(addr.isNotEmpty && addresses.putIfAbsent(id, () => addr) == addr);
        break;
      } on WalletBackendException catch (e) {
        if (!e.message.contains('blockchain RPC is inactive') || i == 29) {
          rethrow;
        }
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
    stage = 'overview $id';
    check((await backend.call('walletOverview', p))['opened'] == true);
    stage = 'activity $id';
    check((await backend.call('walletActivity', p))['walletId'] == id);
  }

  try {
    final initial = await backend.initialize('testnet');
    check(
      initial['network'] == 'testnet' &&
          initial['startupLocked'] == false &&
          initial['wallets'].isEmpty,
    );
    for (final asset in ['DCR', 'BTC', 'LTC']) {
      stage = 'create $asset';
      final w = await backend.call('createWallet', {
        'asset': asset,
        'name': 'qa-$asset',
        'passphrase': password,
        'seedWordCount': 12,
      });
      await verify(w['id']);
      debugPrint('CPQA created $asset');
    }
    stage = 'startup';
    await backend.call('setPreference', {
      'name': 'startup',
      'newPassphrase': password,
    });
    await backend.close();
    stage = 'reopen';
    final status = await backend.initialize('testnet');
    check(status['startupLocked'] == true && status['wallets'].isEmpty);
    stage = 'protected startup';
    await expectDenied('dashboard', {});
    await expectDenied('openWallets', {'passphrase': 'wrong'});
    await expectDenied('accounts', {'walletId': addresses.keys.first});
    stage = 'unlock';
    final wallets =
        (await backend.call('openWallets', {'passphrase': password}))['wallets']
            as List;
    check(wallets.length == 3);
    for (final w in wallets) {
      final id = w['id'] as int;
      check(addresses.containsKey(id));
      stage = 'reject incorrect spending password';
      await expectDenied('getSeed', {'walletId': id, 'passphrase': 'wrong'});
      await verify(id);
    }
    debugPrint('CPQA reopened');
    for (final w in wallets) {
      final activity = await backend.call('walletActivity', {
        'walletId': w['id'],
      });
      debugPrint(
        "CPQA ${w['asset']} peers ${activity['peers']} syncing ${activity['syncing']}",
      );
    }
    stage = 'close';
    await backend.close();
    debugPrint('CPQA PASS');
  } catch (e) {
    debugPrint('CPQA FAIL $stage ${e.runtimeType}');
  }
}
