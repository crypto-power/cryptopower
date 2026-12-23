import 'package:cryptopower_flutter/backend/wallet_backend.dart';

class FakeWalletBackend implements WalletBackend {
  final List<String> calls = [];
  final Map<int, String> _walletNames = {};
  List<Map<String, Object?>> existingWallets = [];
  bool launched = false;
  bool _watchOnly = false;
  bool verified = false;
  bool locked = false;
  bool _autoSync = false;
  bool synced = true;
  bool syncing = false;
  bool _nextAddress = false;
  bool _accountCreated = false;

  @override
  Future<Map<String, dynamic>> initialize(String network) async => {
    'network': network,
    'wallets': existingWallets,
  };

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    calls.add(method);
    if (method == 'setPreference') return {};
    if (method == 'recordLaunch') {
      final first = !launched;
      launched = true;
      return {'firstLaunch': first};
    }
    if (method == 'createWallet' ||
        method == 'restoreWallet' ||
        method == 'importWatchOnly') {
      _walletNames[42] = params['name'] as String;
      _watchOnly = method == 'importWatchOnly';
    }
    if (method == 'unlockWallet') locked = false;
    if (method == 'lockWallet') locked = true;
    if (method == 'setWalletAutoSync') {
      _autoSync = params['enabled'] as bool;
      syncing = _autoSync && !synced;
    }
    if (method == 'receiveAddress') _nextAddress = params['next'] as bool;
    if (method == 'createAccount') _accountCreated = true;
    return switch (method) {
      'createWallet' || 'restoreWallet' || 'importWatchOnly' => {
        'id': 42,
        'name': params['name'] as String,
        'asset': params['asset'] as String,
      },
      'verifySeed' => {
        'verified': verified =
            params['seed'] == 'alpha beta gamma delta epsilon zeta' &&
            params['passphrase'] == 'test passphrase',
      },
      'getSeed' => {'value': 'alpha beta gamma delta epsilon zeta'},
      'walletOverview' => {
        'id': params['walletId'],
        'name': _walletNames[params['walletId'] as int],
        'asset': 'DCR',
        'watchOnly': _watchOnly,
        'backupNeeded': !verified,
        'opened': true,
        'locked': locked,
        'autoSync': _autoSync,
        'synced': synced,
        'syncing': syncing,
        'peers': 4,
        'blockHeight': 123,
        'total': '1.00000000',
        'spendable': '0.75000000',
        'lockedFunds': '0.25000000',
      },
      'openWallet' || 'unlockWallet' || 'lockWallet' => {
        'id': params['walletId'],
        'name': 'Saved DCR',
        'asset': 'DCR',
        'watchOnly': _watchOnly,
        'backupNeeded': !verified,
        'opened': true,
        'locked': locked,
        'autoSync': _autoSync,
        'synced': synced,
        'syncing': syncing,
        'peers': 4,
        'blockHeight': 123,
        'total': '1.00000000',
        'spendable': '0.75000000',
        'lockedFunds': '0.25000000',
      },
      'setWalletAutoSync' => {
        'id': params['walletId'],
        'name': _walletNames[params['walletId'] as int] ?? 'Saved DCR',
        'asset': 'DCR',
        'watchOnly': _watchOnly,
        'backupNeeded': !verified,
        'opened': true,
        'locked': locked,
        'autoSync': _autoSync,
        'synced': synced,
        'syncing': syncing,
        'peers': 4,
        'blockHeight': 123,
        'total': '1.00000000',
        'spendable': '0.75000000',
        'lockedFunds': '0.25000000',
      },
      'accounts' => {
        'synced': synced,
        'syncing': syncing,
        'accounts': [
          {
            'number': 0,
            'name': 'Default',
            'total': '1.00000000',
            'spendable': '0.75000000',
            'locked': '0.25000000',
          },
          if (_accountCreated)
            {
              'number': 1,
              'name': 'Savings',
              'total': '0.00000000',
              'spendable': '0.00000000',
              'locked': '0.00000000',
            },
        ],
      },
      'createAccount' => {
        'number': 1,
        'name': params['name'],
        'total': '0.00000000',
        'spendable': '0.00000000',
        'locked': '0.00000000',
      },
      'renameAccount' => {
        'number': params['accountNumber'],
        'name': params['name'],
        'total': '1.00000000',
        'spendable': '0.75000000',
        'locked': '0.25000000',
      },
      'sendPrepare' => {
        'amount': params['sendMax'] as bool
            ? '0.75000000'
            : params['amount'] as String,
        'fee': '0.00001000',
        'estimatedSize': 250,
      },
      'sendBroadcast' => {'hash': 'ab' * 32},
      'changeWalletPassphrase' => {'network': 'mainnet', 'wallets': <Object>[]},
      'deleteWallet' => {'network': 'mainnet', 'wallets': <Object>[]},
      'receiveAddress' => {
        'address': _nextAddress ? 'DCR-next-address' : 'DCR-receive-address',
      },
      'renameWallet' => {
        'id': params['walletId'],
        'name': params['name'],
        'asset': 'DCR',
      },
      'exchangeHistory' => {
        'servers': <String>[],
        'orders': <Map<String, dynamic>>[],
        'enabled': false,
      },
      'transactions' => {
        'transactions': [
          {
            'hash': 'abcdef0123456789',
            'type': 'Regular',
            'timestamp': 1730000000,
            'blockHeight': 123,
            'direction': 1,
            'amount': '0.25000000',
            'fee': '0.00001000',
            'label': 'History deposit',
          },
        ],
        'hasMore': false,
      },
      'transactionDetails' => {
        'hash': params['hash'],
        'type': 'Regular',
        'timestamp': 1730000000,
        'blockHeight': 123,
        'direction': 1,
        'amount': '0.25000000',
        'fee': '0.00001000',
        'label': 'History deposit',
        'version': 1,
        'lockTime': 0,
        'size': 250,
        'feeRate': 10,
        'inputs': [
          {
            'previousOutpoint': 'previous:0',
            'amount': '0.30000000',
            'accountNumber': 0,
          },
        ],
        'outputs': [
          {
            'index': 0,
            'amount': '0.25000000',
            'scriptType': 'pubkeyhash',
            'address': 'DsTestAddress',
            'internal': false,
            'accountNumber': 0,
          },
        ],
      },
      'accountDetails' => {
        'number': params['accountNumber'],
        'name': 'Default',
        'total': '1.00000000',
        'spendable': '0.75000000',
        'locked': '0.25000000',
        'immatureReward': '0.00000000',
        'immatureStakeGeneration': '0.00000000',
        'lockedByTickets': '0.00000000',
        'votingAuthority': '0.00000000',
        'hdPath': "m / 44' / 42' / 0'",
        'extendedPublicKey': 'public-key-value',
      },
      'walletStats' => {
        'network': 'testnet',
        'peers': 4,
        'height': 123,
        'uptime': 360,
      },
      'walletSettings' => {
        'database': 'badgerdb',
        'canExportSeed': true,
        'peer': '',
      },
      'status' => {'network': 'mainnet', 'wallets': <Object>[]},
      _ => throw WalletBackendException('Unexpected method: $method'),
    };
  }

  @override
  Future<void> close() async {}
}
