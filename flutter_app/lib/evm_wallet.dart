import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'backend/operations.dart';
import 'backend/wallet_backend.dart';
import 'seed_backup.dart';
import 'wallet_services.dart' show confirmAction, passwordFor;

class EvmEntry extends StatelessWidget {
  const EvmEntry(this.backend, {super.key, this.hidden = false});
  final WalletBackend backend;
  final bool hidden;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: Icon(
        Icons.account_balance_wallet_outlined,
        color: Theme.of(context).colorScheme.primary,
      ),
      title: const Text('Ethereum & BNB Smart Chain'),
      subtitle: const Text('Test networks only'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => EvmWallet(backend, hidden: hidden),
        ),
      ),
    ),
  );
}

class EvmWallet extends StatefulWidget {
  const EvmWallet(this.backend, {super.key, this.hidden = false});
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
  Map get chain => status!['networks'][network] as Map;
  String? contract;
  List<Map> get tokens => (chain['tokens'] as List? ?? []).cast<Map>();
  Map? get token => tokens.where((t) => t['contract'] == contract).firstOrNull;
  String get symbol => (token?['symbol'] ?? chain['symbol']) as String;
  Map? cursor;
  int? oldest;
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
      epoch++;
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
    if (working) return;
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
      setState(() {
        status = info;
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

  Future<void> importToken() async {
    tokenInput.clear();
    final id = await showDialog<String>(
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
      synced = true;
    });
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
    final password = await passwordFor(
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
    final info = await backend.call(restoring ? 'evmRestore' : 'evmCreate', {
      'passphrase': password,
      if (restoring) 'seed': phrase.text,
    });
    if (!mounted) return;
    phrase.clear();
    setState(() => status = info);
    if (!restoring && generation == epoch) await backup();
  }

  Future<void> refresh() async {
    setState(() => balance = null);
    final data = await backend.perform('evmBalance', params);
    if (mounted) setState(() => balance = data['amount'] as String);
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
            const Text(
              'Use this test network only. Check the network in the sending wallet.',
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

  Future<void> send() async {
    final generation = epoch;
    final review = await backend.perform('evmReview', {
      ...params,
      'recipient': address.text.trim(),
      'amount': amount.text.trim(),
    });
    if (!mounted || generation != epoch) return;
    final net = review['network'] as Map;
    final agreed = await confirmAction(
      context,
      'Review test transfer',
      '${net["name"]} · Chain ${net["chainId"]}\n\n'
          'Send ${review["amount"]} ${review["asset"]}\n'
          'From ${review["from"]}\n\nTo ${review["recipient"]}\n\n'
          'Maximum fee ${review["maxFee"]} ${net["symbol"]}'
          '${review["contract"] != null ? "\n\nToken contract ${review["contract"]}" : ""}',
    );
    if (!mounted || !agreed || generation != epoch) return;
    final pass = await passwordFor(context, 'Authorize transfer');
    if (!mounted || generation != epoch || pass == null) return;
    final result = await backend.perform('evmSend', {
      'chainId': net['chainId'],
      'reviewId': review['reviewId'],
      'passphrase': pass,
    });
    if (!mounted) return;
    setState(() {
      transfers.insert(0, result);
      sending = false;
      address.clear();
      amount.clear();
      balance = null;
    });
  }

  void change(int index, String? selected) {
    setState(() {
      network = index;
      contract = selected;
      cursor = null;
      oldest = null;
      synced = false;
      limit = 20;
      address.clear();
      amount.clear();
      balance = null;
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
      'One account for ETH and BNB',
      style: Theme.of(context).textTheme.titleLarge,
    ),
    const Text(
      'Both networks use the same address and recovery phrase. Your existing wallets stay separate.',
    ),
    const Text(
      'Only use test funds and a dedicated test phrase. Never enter a mainnet recovery phrase.',
    ),
    if (restoring) ...[
      const Text(
        "English BIP39 · m/44'/60'/0'/0/0 · No additional BIP39 passphrase",
      ),
      TextField(
        controller: phrase,
        obscureText: true,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        decoration: const InputDecoration(labelText: 'Test recovery phrase'),
      ),
    ],
    FilledButton(
      onPressed: () => run(setup),
      child: Text(restoring ? 'Restore account' : 'Create test account'),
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
          else if (symbol == 'USDT')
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
        const Text('Balance'),
        Text(
          '${widget.hidden ? "••••" : balance ?? "—"} $symbol',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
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
            "Receive and check balances only. Sending is unavailable on this test network.",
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
                ? 'Scan 16 blocks at a time for direct transactions and listed token transfers. This shares your address with $provider when tokens are listed.'
                : 'Fetch transactions, internal transfers and ERC-20 activity from $provider. This shares your address.',
          ),
          OutlinedButton.icon(
            onPressed: () => run(history),
            icon: const Icon(Icons.sync),
            label: const Text('Refresh history'),
          ),
          if (chain['explorer'] == null)
            TextButton(
              onPressed: () => run(jumpToBlock),
              child: const Text('Scan a specific block'),
            ),
          if (oldest != null) Text('Last scan reached block $oldest'),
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
          SelectableText(row['hash'] as String),
          if (row['event'] == null)
            OutlinedButton(
              onPressed: private
                  ? null
                  : () => run(() async {
                      final data = await backend.perform('evmReceipt', {
                        'chainId': row['chainId'],
                        'hash': row['hash'],
                      });
                      if (mounted) setState(() => row['state'] = data['state']);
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
    appBar: AppBar(title: const Text('ETH & BNB · Test networks')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            children: [
              if (working) const LinearProgressIndicator(),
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
