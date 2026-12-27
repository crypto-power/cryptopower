import 'passcode.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'asset_badge.dart';
import 'chain_wallet.dart';
import 'backend/operations.dart';
import 'backend/wallet_backend.dart';
import 'seed_backup.dart';
import 'wallet_services.dart' show confirmAction, passwordFor;

// Carry the vault selection through balance, review, signing and backup calls.
class _ProfileBackend implements WalletBackend {
  _ProfileBackend(this.parent, this.id);
  final WalletBackend parent;
  final String id;
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) => parent.call(
    method,
    method.startsWith('evm') ? {...params, 'profileId': id} : params,
  );
  @override
  Future<Map<String, dynamic>> initialize(String network) =>
      parent.initialize(network);
  @override
  Future<void> close() async {}
}

WalletBackend evmProfile(WalletBackend backend, String? id) =>
    id == null ? backend : _ProfileBackend(backend, id);

typedef _Account = ({
  WalletBackend backend,
  String name,
  Map<String, dynamic> info,
});

class EvmEntry extends StatefulWidget {
  const EvmEntry(
    this.backend, {
    super.key,
    this.hidden = false,
    this.chains = const [],
    this.quotes = const {},
    this.ratesEnabled = false,
    this.refreshWallets,
    this.enableNetwork,
  });
  final WalletBackend backend;
  final bool hidden;
  final List<Map> chains;
  final AssetQuotes quotes;
  final bool ratesEnabled;
  final VoidCallback? refreshWallets;
  final Future<void> Function(String)? enableNetwork;
  @override
  State<EvmEntry> createState() => _EvmEntryState();
}

class _EvmEntryState extends State<EvmEntry> {
  Timer? discovery;
  Future<void> refreshAssets(List<_Account> accounts) async {
    if (!widget.ratesEnabled) {
      final confirmed = await confirmAction(
        context,
        'Refresh network wallets?',
        'Fetch balances and recent activity for Ethereum-compatible wallets. This shares their public addresses with the enabled networks’ providers.',
      );
      if (!mounted || !confirmed) return;
    }
    for (final account in accounts) {
      if (account.info['verified'] != true || account.info['privacy'] == true) {
        continue;
      }
      try {
        await account.backend.call('evmRefreshAssets');
      } on WalletBackendException catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(e.toString())));
        }
      }
      if (!mounted) return;
    }
    refresh();
  }

  Future<List<_Account>> load() async {
    final backend = widget.backend;
    final result = await backend.call('evmWallets');
    final profiles = (result['profiles'] as List? ?? []).cast<Map>();
    final scopedAccounts = await Future.wait<_Account>(
      profiles.map((p) async {
        final scoped = _ProfileBackend(backend, p['id'] as String);
        Map<String, dynamic> info = {'unavailable': true};
        if (p['unavailable'] != true) {
          try {
            info = await scoped.call('evmWallets');
          } on Object {
            // Keep the other wallets accessible when a profile fails.
            info = {'failed': true};
          }
        }
        return (backend: scoped, name: p['name'] as String, info: info);
      }),
    );
    final accounts = <_Account>[
      ...scopedAccounts,
      (backend: backend, name: 'Standalone EVM wallet', info: result),
    ];
    if (mounted && backend == widget.backend) {
      discovery?.cancel();
      if (accounts.any((a) => a.info['discovery'] == 'running')) {
        discovery = Timer(const Duration(seconds: 2), refresh);
      }
    }
    return accounts;
  }

  @override
  void dispose() {
    discovery?.cancel();
    super.dispose();
  }

  late Future<List<_Account>> data = load();
  void refresh() {
    final next = load();
    setState(() {
      data = next;
    });
  }

  @override
  void didUpdateWidget(EvmEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.backend != widget.backend) {
      data = load();
    }
  }

  Future<void> open(WalletBackend backend, int id, String? contract) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EvmWallet(
          backend,
          hidden: widget.hidden,
          initialChainId: id,
          quotes: widget.quotes,
          initialContract: contract,
        ),
      ),
    );
    if (mounted) refresh();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: data,
    builder: (context, state) {
      if (state.hasError) {
        return TextButton.icon(
          onPressed: refresh,
          icon: const Icon(Icons.refresh),
          label: const Text('Retry loading network wallets'),
        );
      }
      if (!state.hasData) return const LinearProgressIndicator();
      final accounts = state.data!;
      final owners = accounts.where((a) => a.info['exists'] == true).length;
      final amounts = <String, List<String?>>{};
      Widget asset(_Account account, Map net, [Map? token]) {
        final info = account.info;
        final balances = info['balances'] as Map? ?? {};
        final verified = info['verified'] == true;

        final id = net['chainId'] as int;
        final name = net['name'] as String;
        final symbol = (token?['symbol'] ?? net['symbol']) as String;
        final address = token?['contract'] as String?;
        final value = balances['$id/${address ?? symbol}'];
        final custom = token?['custom'] == true;
        final title = token == null
            ? name
            : custom
            ? '$symbol · Custom'
            : symbol;
        final subtitle = token == null
            ? symbol
            : custom
            ? '$name · ${address!.substring(0, 8)}…${address.substring(address.length - 4)}'
            : name;
        if (!custom && verified) (amounts[symbol] ??= []).add(value as String?);
        final owner = owners > 1 ? ' · ${account.name}' : '';
        return Card(
          margin: const EdgeInsets.only(bottom: 6),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            dense: true,
            minTileHeight: 56,
            key: ValueKey('wallet-$id/${address ?? symbol}'),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            leading: AssetBadge(
              custom ? '?' : symbol,
              chainId: token == null ? id : null,
            ),
            title: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            subtitle: Text('$subtitle$owner'),
            trailing: !verified
                ? Text(info['exists'] == true ? 'Back up' : 'Set up')
                : AssetAmounts(
                    symbol,
                    value,
                    custom ? null : widget.quotes[symbol]?.price,
                    widget.hidden,
                  ),
            onTap:
                !verified &&
                    info['exists'] != true &&
                    widget.enableNetwork != null &&
                    accounts.length == 1
                ? () => widget.enableNetwork!('$id')
                : () => open(account.backend, id, address),
          ),
        );
      }

      Widget unavailable() => ListTile(
        leading: const Icon(Icons.warning_amber_rounded),
        title: const Text('EVM account unavailable'),
        subtitle: const Text(
          'Keep the original files. If retrying fails, restore from your backup on a separate installation.',
        ),
        trailing: IconButton(
          onPressed: refresh,
          tooltip: 'Retry',
          icon: const Icon(Icons.refresh),
        ),
      );
      Widget grouped(String kind, MapEntry<String, List<Widget>> group) {
        if (group.value.length == 1 &&
            (kind == 'coin' || group.value.first is! ChainEntry)) {
          return group.value.single;
        }
        return Card(
          margin: const EdgeInsets.only(bottom: 6),
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            key: ValueKey('$kind-${group.key}'),
            dense: true,
            minTileHeight: 56,
            tilePadding: const EdgeInsets.symmetric(horizontal: 12),
            leading: AssetBadge(group.key),
            title: Text(
              group.key,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            subtitle: const Text('Select network'),
            trailing: AssetAmounts(
              group.key,
              combinedBalance(amounts[group.key] ?? [null]),
              widget.quotes[group.key]?.price,
              widget.hidden,
              action: const Icon(Icons.keyboard_arrow_down),
            ),
            children: group.value,
          ),
        );
      }

      final nativeGroups = <String, List<Widget>>{};
      final groups = <String, List<Widget>>{};
      final custom = <Widget>[];
      final rows = <Widget>[];
      for (final account in accounts) {
        final info = account.info;
        if (info['failed'] == true) {
          rows.add(
            TextButton(
              onPressed: refresh,
              child: const Text('Retry loading network wallets'),
            ),
          );
          continue;
        }
        if (info['unavailable'] == true) {
          rows.add(unavailable());
          continue;
        }
        if (info['discovery'] == 'running') {
          rows.add(const LinearProgressIndicator());
        }
        if (info['discovery'] == 'partial') {
          rows.add(
            const Text(
              'Some balances or activity could not be loaded. Open a network to refresh it.',
            ),
          );
        }
        final networks = (info['networks'] as List).cast<Map>();
        if (info['verified'] != true) {
          final setup = [for (final net in networks) asset(account, net)];
          if (accounts.length > 1 &&
              account == accounts.last &&
              info['exists'] != true) {
            rows.add(
              ExpansionTile(
                title: const Text('Create or restore separately'),
                children: setup,
              ),
            );
          } else {
            rows.addAll(setup);
            if (info['exists'] != true &&
                widget.enableNetwork != null &&
                networks.isNotEmpty) {
              rows.add(
                TextButton(
                  onPressed: () =>
                      open(account.backend, networks.first['chainId'], null),
                  child: const Text('Create or restore standalone EVM wallet'),
                ),
              );
            }
          }
          continue;
        }
        for (final net in networks) {
          (nativeGroups[net['symbol'] as String] ??= []).add(
            asset(account, net),
          );
        }
        for (final net in networks) {
          for (final token in (net['tokens'] as List? ?? []).cast<Map>()) {
            final symbol = token['symbol'] as String;
            final tile = asset(account, net, token);
            // Imported contracts can claim any symbol. Only group catalog entries.
            if (token['custom'] != true) {
              (groups[symbol] ??= []).add(tile);
            } else {
              custom.add(tile);
            }
          }
        }
      }
      for (final chain in widget.chains) {
        final coin = chain['chain'] as String;
        final multiple =
            widget.chains.where((c) => c['chain'] == coin).length > 1;
        for (final isToken in [false, true]) {
          final ticker = isToken ? 'USDT' : coin;
          // Disabled token routes remain discoverable without changing totals.
          if (!isToken || chain['usdtEnabled'] != false) {
            (amounts[ticker] ??= []).add(
              chain['balances']?[isToken ? 'usdt' : 'native'],
            );
          }
          final target = isToken ? groups : nativeGroups;
          (target[ticker] ??= []).add(
            ChainEntry(
              backend: widget.backend,
              profile: chain,
              hidden: widget.hidden,
              usdt: isToken,
              showName: multiple,
              quotes: widget.quotes,
              refreshWallets: widget.refreshWallets,
            ),
          );
        }
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final group in nativeGroups.entries) grouped('coin', group),
          for (final group in groups.entries) grouped('token', group),
          ...custom,
          if (widget.refreshWallets != null &&
              accounts.any(
                (a) => a.info['verified'] == true && a.info['privacy'] != true,
              ))
            TextButton.icon(
              onPressed: accounts.any((a) => a.info['discovery'] == 'running')
                  ? null
                  : () => refreshAssets(accounts),
              icon: const Icon(Icons.refresh),
              label: const Text('Refresh EVM balances and history'),
            ),
          ...rows,
        ],
      );
    },
  );
}

class EvmWallet extends StatefulWidget {
  const EvmWallet(
    this.backend, {
    super.key,
    this.hidden = false,
    this.initialChainId,
    this.initialContract,
    this.initialSend = false,
    this.quotes = const {},
  });
  final int? initialChainId;
  final bool initialSend;
  final AssetQuotes quotes;
  final String? initialContract;
  final WalletBackend backend;
  final bool hidden;
  @override
  State<EvmWallet> createState() => _EvmWalletState();
}

class _EvmWalletState extends State<EvmWallet> with WidgetsBindingObserver {
  final phrase = TextEditingController();
  final address = TextEditingController();
  final amount = TextEditingController();
  final transfers = <Map<String, dynamic>>[];
  Map<String, dynamic>? status;
  int network = 0;
  bool working = false, restoring = false, sending = false;
  String? balance, error;
  int epoch = 0;
  bool get mainnet => status?['mainnet'] == true;
  Map get chain => status!['networks'][network] as Map;
  String? contract;
  List<Map> get tokens => (chain['tokens'] as List? ?? []).cast<Map>();
  Map? get token => tokens.where((t) => t['contract'] == contract).firstOrNull;
  String get symbol => (token?['symbol'] ?? chain['symbol']) as String;
  Map? cursor;
  int? oldest, newest;
  bool listedOnly = false;
  bool scanning = false;
  int limit = 20;
  bool synced = false;
  final tokenInput = TextEditingController();
  Map<String, Object> get params => {
    'chainId': chain['chainId'] as int,
    'asset': contract ?? symbol,
  };
  WalletBackend get backend => widget.backend;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    run(load);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      phrase.clear();
      setState(() => epoch++);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    phrase.dispose();
    tokenInput.dispose();
    address.dispose();
    amount.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (!mounted || working) return;
    setState(() {
      working = true;
      error = null;
    });
    try {
      await action();
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          error = e is WalletBackendException
              ? e.message
              : 'Could not complete this wallet operation. Try again.';
        });
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> load() async {
    final info = await backend.call('evmStatus');
    if (mounted) {
      if (status == null && widget.initialChainId != null) {
        final list = (info['networks'] as List).cast<Map>();
        final selected = list.indexWhere(
          (n) => n['chainId'] == widget.initialChainId,
        );
        if (selected < 0) {
          throw const WalletBackendException('This network is unavailable.');
        }
        network = selected;
        contract = widget.initialContract;
        if (contract != null &&
            !(list[selected]['tokens'] as List? ?? []).any(
              (t) => t['contract'] == contract,
            )) {
          throw const WalletBackendException('This token is no longer listed.');
        }
      }
      if (status == null && widget.initialSend) {
        if (info['verified'] != true ||
            info['exists'] != true ||
            info['privacy'] == true ||
            info['networks'][network]['readOnly'] == true) {
          throw const WalletBackendException(
            'Sending is unavailable for this wallet or network.',
          );
        }
        sending = true;
      }
      setState(() {
        status = info;
        if (info['verified'] == true) {
          balance =
              info['balances']?['${chain["chainId"]}/${contract ?? symbol}'];
        }
        transfers
          ..clear()
          ..addAll(
            (info['transfers'] as List? ?? []).cast<Map<String, dynamic>>(),
          );
        if (info['historyError'] == true) {
          error = 'Could not load local transfer history.';
        }
      });
    }
  }

  Future<void> importToken([String? discovered]) async {
    tokenInput.clear();
    final id =
        discovered ??
        await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            title: const Text('Add custom token'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${chain["name"]} · Check the contract with ${Uri.parse(chain["endpoint"] as String).host}.',
                ),
                TextField(
                  controller: tokenInput,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: 'Contract address',
                    hintText: '0x…',
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, tokenInput.text.trim()),
                child: const Text('Check contract'),
              ),
            ],
          ),
        );
    if (!mounted || id == null) return;
    final request = {...params, 'asset': id};
    final t = await backend.perform('evmInspectToken', request);
    if (!mounted ||
        !await confirmAction(
          context,
          'Add ${t["symbol"]}?',
          '${chain["name"]} · ${t["decimals"]} decimals\n\n${t["contract"]}\n\nAnyone can reuse a token symbol. Verify the contract address independently.',
        )) {
      return;
    }
    if (!mounted) return;
    await backend.perform('evmImportToken', {...request, 'token': t});
    await load();
    if (mounted) change(network, t['contract'] as String);
  }

  Future<void> removeToken() async {
    if (!await confirmAction(
      context,
      'Remove $symbol?',
      'Hide $contract on ${chain["name"]}. Your funds and saved activity will remain.',
    )) {
      return;
    }
    if (!mounted) return;
    await backend.perform('evmRemoveToken', {...params, 'token': token});
    if (!mounted) return;
    change(network, null);
    await load();
  }

  Future<void> jumpToBlock() async {
    String value = '';
    final height = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Scan through block'),
        content: TextField(
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(12),
          ],
          decoration: const InputDecoration(labelText: 'Block number'),
          onChanged: (s) => value = s,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final h = int.tryParse(value);
              if (h != null) Navigator.pop(ctx, h);
            },
            child: const Text('Scan'),
          ),
        ],
      ),
    );
    if (!mounted || height == null) return;
    await history(height: height);
  }

  Future<void> history({bool older = false, int? height}) async {
    final data = await backend.perform('evmHistory', {
      ...params,
      if (older) 'cursor': cursor,
      if (height != null) 'cursor': {'before': height + 1},
    });
    if (!mounted) return;
    setState(() {
      transfers
        ..clear()
        ..addAll((data['rows'] as List? ?? []).cast<Map<String, dynamic>>());
      cursor = data['next'] as Map?;
      oldest = data['oldest'] as int?;
      newest = data['newest'] as int?;
      listedOnly = data['listedOnly'] == true;
      synced = true;
    });
  }

  Future<void> scanMore() async {
    final generation = epoch;
    setState(() => scanning = true);
    try {
      for (
        var i = 0;
        i < 10 && mounted && generation == epoch && scanning && cursor != null;
        i++
      ) {
        await history(older: true);
      }
    } finally {
      if (mounted) {
        setState(() => scanning = false);
      }
    }
  }

  Future<void> backup() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => SeedBackupScreen(
          backend: backend,
          walletId: 0,
          evm: true,
          onDone: () => Navigator.pop(ctx),
        ),
      ),
    );
    if (mounted) await load();
  }

  Future<void> setup() async {
    final generation = epoch;
    if (restoring && phrase.text.trim().isEmpty) {
      throw const WalletBackendException('Enter the recovery phrase.');
    }
    if (mainnet) {
      final allowed = await confirmAction(
        context,
        restoring ? 'Restore mainnet wallet?' : 'Create mainnet wallet?',
        'Mainnet uses real assets. Keep this recovery phrase private and separate from all test accounts. Check every network before receiving or sending.',
      );
      if (!mounted || !allowed || generation != epoch) return;
    }
    WalletAccess? access;
    final String? password;
    if (usesWalletPasscode) {
      access = await WalletAccess.request(
        context,
        'Unlock to continue',
        setup: true,
      );
      password = access?.credential;
    } else {
      password = await passwordFor(
        context,
        'Set a spending password',
        label: 'At least 10 characters',
      );
      if (!mounted || generation != epoch || password == null) return;
      final confirm = await passwordFor(context, 'Repeat spending password');
      if (!mounted || generation != epoch || confirm == null) return;
      if (password != confirm) {
        throw const WalletBackendException('Passwords do not match.');
      }
    }
    if (!mounted || generation != epoch || password == null) return;
    final info = await backend.call(restoring ? 'evmRestore' : 'evmCreate', {
      'passphrase': password,
      if (mainnet) 'confirmMainnet': true,
      if (restoring) 'seed': phrase.text,
    });
    if (!mounted) return;
    phrase.clear();
    setState(() => status = info);
    await access?.options(context, backend);
    if (mounted && !restoring && generation == epoch) await backup();
  }

  Future<void> refresh() async {
    setState(() => balance = null);
    final data = await backend.perform('evmBalance', params);
    if (mounted) {
      setState(() {
        balance = data['amount'] as String;
        (status!['balances'] ??=
                <
                  String,
                  dynamic
                >{})['${chain["chainId"]}/${contract ?? symbol}'] =
            balance;
      });
    }
  }

  Future<void> receive() async {
    final value = status!['address'] as String;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text('Receive $symbol'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(chain['name'] as String),
            if (contract != null) SelectableText('Token contract\n$contract'),
            const SizedBox(height: 12),
            SizedBox.square(
              dimension: 196,
              child: QrImageView(
                data: value,
                size: 196,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: 12),
            SelectableText(value, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            Text(
              mainnet
                  ? 'Mainnet · Only send assets on ${chain["name"]}. Verify the network and address before continuing.'
                  : 'Use this test network only. Check the network in the sending wallet.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: value));
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('Address copied')));
              }
            },
            child: const Text('Copy address'),
          ),
        ],
      ),
    );
  }

  String speed = 'standard';
  Future<void> send([String? original]) async {
    final generation = epoch;
    final review = original != null
        ? await backend.perform('evmSpeedUp', {
            'chainId': chain['chainId'],
            'hash': original,
          })
        : await backend.perform('evmReview', {
            ...params,
            'speed': speed,
            'recipient': address.text.trim(),
            'amount': amount.text.trim(),
          });
    if (!mounted || generation != epoch) return;
    final net = review['network'] as Map;
    final agreed = await confirmAction(
      context,
      mainnet
          ? (original == null
                ? 'Confirm mainnet transfer'
                : 'Confirm mainnet replacement')
          : original == null
          ? 'Review test transfer'
          : 'Review replacement',
      '${mainnet ? "Real funds will move. Verify the address, amount and fees.\n\n" : ""}'
      '${net["name"]} · Chain ${net["chainId"]}\n\n'
      'Send ${review["amount"]} ${review["asset"]}\n'
      'From ${review["from"]}\n\nTo ${review["recipient"]}\n\n'
      'Gas price ${review["gasPriceGwei"]} gwei\n'
      '${review["rollupFee"] == null ? "Maximum fee" : "Estimated total fee"} ${review["maxFee"]} ${net["symbol"]}'
      '${review["rollupFee"] != null ? "\nIncludes estimated rollup fees of ${review['rollupFee']} ${net['symbol']}. Actual fees may vary." : ""}'
      '${original != null ? "\n\nReplace the pending transfer with the same nonce and a higher fee. Only one can be mined.\n$original" : ""}'
      '${review["contract"] != null ? "\n\nToken contract ${review["contract"]}" : ""}',
    );
    if (!mounted || !agreed || generation != epoch) return;
    final pass = await passwordFor(context, 'Authorize transfer');
    if (!mounted || generation != epoch || pass == null) return;
    final result = await backend.perform('evmSend', {
      'chainId': net['chainId'],
      'reviewId': review['reviewId'],
      if (mainnet) 'confirmMainnet': true,
      'passphrase': pass,
    });
    if (!mounted) return;
    setState(() {
      transfers.insert(0, result);
      sending = false;
      address.clear();
      amount.clear();
      balance = null;
      status?['balances'] = null;
    });
  }

  void change(int index, String? selected) {
    setState(() {
      network = index;
      speed = 'standard';
      contract = selected;
      cursor = null;
      oldest = null;
      newest = null;
      listedOnly = false;
      synced = false;
      limit = 20;
      address.clear();
      amount.clear();
      balance =
          status?['balances']?['${chain["chainId"]}/${contract ?? symbol}'];
      error = null;
      sending = false;
    });
  }

  Widget panel(List<Widget> children) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final child in children)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: child,
            ),
        ],
      ),
    ),
  );

  Widget createPanel() => panel([
    Text(
      'Set up ${chain["name"]}',
      style: Theme.of(context).textTheme.titleLarge,
    ),
    const Text(
      'One recovery phrase and address cover all Ethereum-compatible networks. Each network has its own balance and history.',
    ),
    Text(
      mainnet
          ? 'Mainnet · This wallet controls real funds. Never reuse a test recovery phrase.'
          : 'Only use test funds and a dedicated test phrase. Never enter a mainnet recovery phrase.',
    ),
    if (restoring) ...[
      const Text(
        "English BIP39 · m/44'/60'/0'/0/0 · No additional BIP39 passphrase",
      ),
      TextField(
        key: ValueKey(epoch),
        controller: phrase,
        obscureText: true,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        decoration: InputDecoration(
          labelText: mainnet
              ? 'Mainnet recovery phrase'
              : 'Test recovery phrase',
        ),
      ),
    ],
    FilledButton(
      onPressed: () => run(setup),
      child: Text(
        restoring
            ? 'Restore account'
            : mainnet
            ? 'Create mainnet account'
            : 'Create test account',
      ),
    ),
    TextButton(
      onPressed: () => setState(() {
        restoring = !restoring;
        phrase.clear();
        error = null;
      }),
      child: Text(
        restoring ? 'Create a new account' : 'Restore from a recovery phrase',
      ),
    ),
  ]);

  List<Widget> account() {
    final networks = status!['networks'] as List;
    final activity = transfers
        .where((r) => r['chainId'] == chain['chainId'])
        .toList();
    final provider = Uri.parse(
      (chain['explorer'] ?? chain['endpoint']) as String,
    ).host;
    final private = status!['privacy'] == true;
    return [
      AssetHeader(
        symbol: symbol,
        network: chain['name'],
        amount: balance,
        price: widget.quotes[symbol]?.price,
        hidden: widget.hidden,
        custom: token?['custom'] == true,
      ),
      panel([
        DropdownButtonFormField<int>(
          initialValue: network,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Network'),
          items: [
            for (var i = 0; i < networks.length; i++)
              DropdownMenuItem(
                value: i,
                child: Text(
                  networks[i]['name'] as String,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (i) {
            if (i != null) change(i, null);
          },
        ),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            ChoiceChip(
              label: Text(chain['symbol'] as String),
              selected: contract == null,
              onSelected: (_) => change(network, null),
            ),
            for (final t in tokens)
              ChoiceChip(
                label: Text(
                  t['custom'] == true
                      ? '${t["symbol"]} · ${(t["contract"] as String).substring(0, 8)}…'
                      : t['symbol'] as String,
                ),
                selected: contract == t['contract'],
                onSelected: (_) => change(network, t['contract'] as String),
              ),
            if (!private)
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: const Text('Add token'),
                onPressed: () => run(importToken),
              ),
          ],
        ),
        if (contract != null) ...[
          if (token?['custom'] == true)
            const Text('Custom token · Verify the contract before sending.')
          else if (!mainnet && symbol == 'USDT')
            const Text('Aave test USDT · Sepolia only'),
          SelectableText(
            contract!,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (!private && token?['custom'] == true)
            TextButton(
              onPressed: () => run(removeToken),
              child: const Text('Remove token'),
            ),
        ],
        if (private)
          const Text(
            'Network privacy is on. Balance checks and transfers are disabled.',
          )
        else ...[
          Text(
            'Checking balances or sending shares this address with ${Uri.parse(chain["endpoint"] as String).host}.',
          ),
          OutlinedButton.icon(
            onPressed: () => run(refresh),
            icon: const Icon(Icons.refresh),
            label: const Text('Check balance'),
          ),
        ],
        if (chain["readOnly"] == true)
          const Text(
            "Receive and check balances only. Sending is unavailable on this network.",
          ),
        Row(
          children: [
            Expanded(
              child: FilledButton(
                onPressed: private || chain["readOnly"] == true
                    ? null
                    : () => setState(() => sending = !sending),
                child: Text(sending ? 'Cancel' : 'Send'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton(
                onPressed: receive,
                child: const Text('Receive'),
              ),
            ),
          ],
        ),
      ]),
      if (sending)
        panel([
          TextField(
            controller: address,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Recipient address',
              hintText: '0x…',
            ),
          ),
          TextField(
            controller: amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Amount in $symbol'),
          ),
          DropdownButtonFormField<String>(
            initialValue: speed,
            decoration: const InputDecoration(labelText: 'Gas price'),
            items: const [
              DropdownMenuItem(
                value: 'standard',
                child: Text('Network estimate'),
              ),
              DropdownMenuItem(value: 'fast', child: Text('Fast (+20%)')),
              DropdownMenuItem(
                value: 'priority',
                child: Text('Priority (+50%)'),
              ),
            ],
            onChanged: (v) => setState(() => speed = v ?? 'standard'),
          ),
          FilledButton(
            onPressed: () => run(send),
            child: const Text('Review transfer'),
          ),
        ]),
      panel([
        Text(
          'Transaction history',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (!private) ...[
          Text(
            chain['explorer'] == null
                ? 'Scan 16 blocks per page for direct transfers and token events. This may share your address with $provider.'
                : 'Fetch transactions, internal transfers and ERC-20 activity from $provider. If unavailable, scan direct transfers and token events via ${Uri.parse(chain["endpoint"] as String).host}. This may share your address.',
          ),
          OutlinedButton.icon(
            onPressed: () => run(history),
            icon: const Icon(Icons.sync),
            label: const Text('Refresh history'),
          ),
          if (chain['explorer'] == null || oldest != null)
            TextButton(
              onPressed: () => run(jumpToBlock),
              child: const Text('Scan a specific block'),
            ),
          if (oldest != null)
            Text(
              'RPC blocks $oldest–$newest · Direct transfers and ${listedOnly ? "listed tokens only" : "token events"}. Internal calls excluded.',
            ),
          if (cursor != null)
            TextButton(
              onPressed: () => run(scanMore),
              child: const Text('Load up to 10 older pages'),
            ),
          if (cursor != null)
            TextButton(
              onPressed: () => run(() => history(older: true)),
              child: Text(
                oldest == null ? 'Load older activity' : 'Scan older blocks',
              ),
            ),
        ],
        if (activity.isEmpty)
          Text(
            synced
                ? 'No activity found in the pages checked.'
                : 'No saved activity on this network.',
          ),
      ]),
      for (final row in activity.take(limit))
        panel([
          Text(
            '${row["direction"] ?? "Sent"} · ${row["state"]}',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          Text(widget.hidden ? '••••' : row['label'] as String),
          if (row['time'] != null)
            Text(
              DateTime.fromMillisecondsSinceEpoch(
                (row['time'] as int) * 1000,
              ).toLocal().toString().split('.').first,
            ),
          if (row['block'] != null) Text('Block ${row["block"]}'),
          if (row['fee'] != null && !widget.hidden)
            Text('Gas fee ${row["fee"]}'),
          if (row['contract'] != null)
            SelectableText('Token contract\n${row["contract"]}'),
          if (row['from'] != null) SelectableText('From ${row["from"]}'),
          if (row['to'] != null) SelectableText('To ${row["to"]}'),
          if (!private &&
              row['contract'] != null &&
              !tokens.any(
                (t) =>
                    t['contract'].toString().toLowerCase() ==
                    row['contract'].toString().toLowerCase(),
              ))
            OutlinedButton(
              onPressed: () =>
                  run(() => importToken(row['contract'] as String)),
              child: const Text('Inspect unlisted token'),
            ),
          SelectableText(row['hash'] as String),
          if (!private &&
              chain['readOnly'] != true &&
              row['direction'] == 'Sent' &&
              const ['Submitted', 'Pending'].contains(row['state']) &&
              row['event'] == null)
            OutlinedButton(
              onPressed: () => run(() => send(row['hash'] as String)),
              child: const Text('Speed up'),
            ),
          if (row['event'] == null && row['state'] != 'Replaced')
            OutlinedButton(
              onPressed: private
                  ? null
                  : () => run(() async {
                      final data = await backend.perform('evmReceipt', {
                        'chainId': row['chainId'],
                        'hash': row['hash'],
                      });
                      if (mounted) {
                        setState(() {
                          row['state'] = data['state'];
                          if (data['state'] == 'Mined' ||
                              data['state'] == 'Failed') {
                            for (final other in transfers) {
                              if (other['chainId'] == row['chainId'] &&
                                  other['hash'] == row['replaces']) {
                                other['state'] = 'Replaced';
                              }
                            }
                          }
                        });
                      }
                    }),
              child: const Text('Check transaction'),
            ),
        ]),
      if (activity.length > limit)
        TextButton(
          onPressed: () => setState(() => limit += 20),
          child: const Text('Show more saved activity'),
        ),
      TextButton.icon(
        onPressed: () => run(backup),
        icon: const Icon(Icons.lock_outline),
        label: const Text('Verify recovery phrase'),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        status == null ? 'Wallet' : '${chain["name"]} · $symbol',
        overflow: TextOverflow.ellipsis,
      ),
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            children: [
              if (working) const LinearProgressIndicator(),
              if (scanning)
                TextButton(
                  onPressed: () => setState(() => scanning = false),
                  child: Text(
                    oldest == null
                        ? 'Stop after this page'
                        : 'Stop after this page · Block $oldest',
                  ),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              Expanded(
                child: AbsorbPointer(
                  absorbing: working,
                  child: ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      if (status == null) ...[
                        if (!working)
                          OutlinedButton(
                            onPressed: () => run(load),
                            child: const Text('Try again'),
                          ),
                      ] else if (status!['exists'] != true)
                        createPanel()
                      else if (status!['verified'] != true)
                        panel([
                          const Text(
                            'Verify your recovery phrase to start using this account.',
                          ),
                          FilledButton(
                            onPressed: () => run(backup),
                            child: const Text('Back up account'),
                          ),
                        ])
                      else
                        ...account(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
