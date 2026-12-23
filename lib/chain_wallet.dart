import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'asset_badge.dart';
import 'passcode.dart';
import 'seed_backup.dart' show BackupPassword;
import 'backend/operations.dart';
import 'backend/wallet_backend.dart';
import 'wallet_services.dart' show confirmAction, passwordFor;

String chainName(String chain, {required bool testnet}) {
  if (chain == 'SOL') return testnet ? 'Solana Devnet' : 'Solana';
  return testnet ? 'TRON Nile' : 'TRON';
}

// Resolve the credential before submitting a review. Never retry a transfer.
Future<({String pass, String address})?> unlockChain(
  BuildContext context,
  WalletBackend backend,
  int walletId,
  String chain,
  String title, {
  bool? useDevice,
}) async {
  Future<String> verify(String pass) async {
    final result = await backend.call('chainAddress', {
      'walletId': walletId,
      'chain': chain,
      'passphrase': pass,
    });
    final address = result['address'] as String?;
    if (address == null || address.isEmpty) {
      throw const WalletBackendException('Wallet address unavailable.');
    }
    return address;
  }

  var legacy = false;
  Future<String?> password() {
    legacy = true;
    return showDialog<String>(
      context: context,
      builder: (_) => BackupPassword(title: title),
    );
  }

  final pass = (useDevice ?? usesWalletPasscode)
      ? (await WalletAccess.request(
          context,
          title,
          legacy: password,
        ))?.credential
      : await password();
  if (pass == null || !context.mounted) return null;
  try {
    return (pass: pass, address: await verify(pass));
  } on WalletBackendException catch (e) {
    if (legacy || e.message != 'incorrect spending password') rethrow;
  }
  if (!context.mounted) return null;
  final status = await backend.call('status');
  final wallet = (status['wallets'] as List)
      .cast<Map>()
      .where((w) => w['id'] == walletId)
      .firstOrNull;
  if (wallet == null || !context.mounted) return null;
  var convert = false;
  final previous = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => BackupPassword(
      title: chain == 'TRX' ? 'Unlock TRON' : 'Unlock Solana',
      label: 'Original spending password',
      seedPrompt: true,
      switchWallet: '${wallet["name"]} (${wallet["asset"]})',
      onSwitch: (value) => convert = value,
    ),
  );
  if (previous == null || !context.mounted) return null;
  final address = await verify(previous);
  if (!convert || !context.mounted) return (pass: previous, address: address);
  await backend.call('changeWalletPassphrase', {
    'walletId': walletId,
    'oldPassphrase': previous,
    'newPassphrase': pass,
  });
  return (pass: pass, address: address);
}

Future<String?> chainPublicAddress(
  BuildContext context,
  WalletBackend backend,
  int walletId,
  String chain,
) async {
  final account = {'walletId': walletId, 'chain': chain};
  final result = await backend.call('chainAddress', account);
  if (result['needsUnlock'] == true) {
    if (!context.mounted) return null;
    final unlocked = await unlockChain(
      context,
      backend,
      walletId,
      chain,
      'Unlock once to save public addresses',
    );
    return unlocked?.address;
  }
  final address = result['address'] as String?;
  if (address == null || address.isEmpty) {
    throw const WalletBackendException('Wallet address unavailable.');
  }
  return address;
}

class ChainEntry extends StatelessWidget {
  const ChainEntry({
    super.key,
    required this.backend,
    required this.profile,
    required this.hidden,
    this.usdt = false,
    this.quotes = const {},
    this.refreshWallets,
    this.showName = true,
  });
  final WalletBackend backend;
  final Map profile;
  final bool hidden, usdt, showName;
  final AssetQuotes quotes;
  final VoidCallback? refreshWallets;
  String get chain => profile['chain'] as String;
  bool get testnet => profile['network'] == 'testnet';
  String get network => chainName(chain, testnet: testnet);
  bool get needsEnable => usdt && profile['usdtEnabled'] == false;
  String get standard => chain == 'SOL' ? 'SPL' : 'TRC-20';

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 6),
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      dense: true,
      minTileHeight: 56,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      leading: AssetBadge(chain),
      title: Text(
        showName ? '$network · ${profile["name"]}' : network,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
      ),
      subtitle: Text(usdt ? 'USDT ($standard)' : chain),
      trailing: needsEnable
          ? Text(
              'Enable',
              style: TextStyle(color: Theme.of(context).colorScheme.primary),
            )
          : AssetAmounts(
              usdt ? 'USDT' : chain,
              profile['balances']?[usdt ? 'usdt' : 'native'],
              quotes[usdt ? 'USDT' : chain]?.price,
              hidden,
            ),
      onTap: () => open(context),
    ),
  );
  Future<void> open(BuildContext context, {bool send = false}) async {
    try {
      if (needsEnable) {
        final id = profile['walletId'] as int;
        final title = 'Enable USDT ($standard) on $network?';
        if (!testnet &&
            !await confirmAction(
              context,
              title,
              'This adds USDT to ${profile["name"]} on mainnet. Mainnet transfers use real funds.',
            )) {
          return;
        }
        if (!context.mounted) return;
        final access = await unlockChain(context, backend, id, chain, title);
        if (access == null || !context.mounted) return;
        await backend.call('addProfileAssets', {
          'walletId': id,
          'usdt': {chain: true},
          'confirmMainnet': !testnet,
          'passphrase': access.pass,
        });
        refreshWallets?.call();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('USDT ($standard) enabled on $network')),
          );
        }
        return;
      }
      final address = await chainPublicAddress(
        context,
        backend,
        profile['walletId'] as int,
        chain,
      );
      if (address == null || !context.mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => _ChainWallet(this, address, send),
        ),
      );
      refreshWallets?.call();
    } on Object catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }
}

class _ChainWallet extends StatefulWidget {
  const _ChainWallet(this.entry, this.address, this.send);
  final bool send;
  final ChainEntry entry;
  final String address;
  @override
  State<_ChainWallet> createState() => _ChainWalletState();
}

class _ChainWalletState extends State<_ChainWallet> {
  final recipient = TextEditingController();
  final amount = TextEditingController();
  ChainEntry get entry => widget.entry;
  late String asset = entry.usdt ? 'USDT' : entry.chain;
  late Map<String, dynamic>? balances = (entry.profile['balances'] as Map?)
      ?.cast<String, dynamic>();
  Map<String, dynamic>? receipt;
  bool busy = false;
  late bool sending = widget.send;
  List activity = const [];
  Future<void> history() => run(() async {
    final result = await entry.backend.perform('chainHistory', account);
    if (mounted) activity = result['transfers'] as List? ?? [];
  });
  String? error;
  Map<String, Object?> get account => {
    'chain': entry.chain,
    'walletId': entry.profile['walletId'],
    'address': widget.address,
  };

  @override
  void dispose() {
    recipient.dispose();
    amount.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } on Object catch (e) {
      error = e.toString();
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  Future<void> openFaucet(String url) async {
    try {
      if (await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {
      // Keep a copyable fallback for devices without a browser.
    }
    if (mounted) setState(() => error = 'Open $url in your browser.');
  }

  Future<void> refresh() => run(() async {
    balances = null;
    balances = await entry.backend.perform('chainBalance', account);
  });

  Future<void> send() => run(() async {
    final review = await entry.backend.perform('chainReview', {
      ...account,
      'asset': asset,
      'recipient': recipient.text.trim(),
      'amount': amount.text.trim(),
    });
    if (!mounted) return;
    if ((review['testnet'] == true) != entry.testnet) {
      throw const WalletBackendException(
        'Network changed. Reopen this wallet.',
      );
    }
    final confirmed = await confirmAction(
      context,
      entry.testnet
          ? 'Send on ${entry.network} (test only)?'
          : 'Send on ${entry.network} mainnet?',
      '${review["amount"]} ${review["asset"]}\n\nFrom\n${review["from"]}\n\nTo\n${review["to"]}\n\n${review["fee"]}\n\nCheck the address and network. Transfers cannot be reversed.',
    );
    if (!confirmed || !mounted) return;
    final title = 'Sign $asset transfer';
    String? pass;
    if (usesWalletPasscode) {
      final unlocked = await unlockChain(
        context,
        entry.backend,
        entry.profile['walletId'] as int,
        entry.chain,
        title,
      );
      if (unlocked == null || !mounted) return;
      if (unlocked.address != widget.address) {
        throw const WalletBackendException(
          'Address changed. Reopen the wallet and review again.',
        );
      }
      pass = unlocked.pass;
    } else {
      pass = await passwordFor(context, title);
    }
    if (pass == null || !mounted) return;
    receipt = await entry.backend.perform('chainSend', {
      ...account,
      'reviewId': review['id'],
      'confirmMainnet': !entry.testnet,
      'passphrase': pass,
    });
    if (!mounted) return;
    balances = null;
    recipient.clear();
    amount.clear();
    sending = false;
  });

  @override
  Widget build(BuildContext context) {
    final network = entry.network;
    final native = entry.chain;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(entry.testnet ? network : '$network · Mainnet'),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              AssetHeader(
                symbol: asset,
                network: network,
                amount: balances?[asset == native ? 'native' : 'usdt'],
                price: entry.quotes[asset]?.price,
                hidden: entry.hidden,
              ),
              for (final ticker in [
                native,
                if (entry.profile['usdtEnabled'] != false) 'USDT',
              ])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: AssetBadge(ticker),
                  title: Text(
                    ticker == 'USDT' ? 'USDT (${entry.standard})' : native,
                  ),
                  trailing: Text(
                    entry.hidden
                        ? '••••'
                        : balances?[ticker == native ? 'native' : 'usdt']
                                  as String? ??
                              '—',
                  ),
                ),
              OutlinedButton.icon(
                onPressed: busy ? null : refresh,
                icon: const Icon(Icons.refresh),
                label: const Text('Refresh balances'),
              ),
              if (balances == null)
                Text(
                  'Refreshing shares this public address with ${native == "SOL" ? "Solana RPC" : "TronGrid"}.',
                ),
              const SizedBox(height: 18),
              if (receipt != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(receipt!['state'] as String),
                        const SizedBox(height: 8),
                        SelectableText(receipt!['hash'] as String),
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => setState(() => receipt = null),
                          child: const Text('Dismiss'),
                        ),
                      ],
                    ),
                  ),
                ),
              if (busy) const LinearProgressIndicator(),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (receipt == null)
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(
                      value: false,
                      label: Text('Receive'),
                      icon: Icon(Icons.south_west),
                    ),
                    ButtonSegment(
                      value: true,
                      label: Text('Send'),
                      icon: Icon(Icons.north_east),
                    ),
                  ],
                  selected: {sending},
                  onSelectionChanged: busy
                      ? null
                      : (v) => setState(() {
                          sending = v.first;
                          error = null;
                        }),
                ),
              const SizedBox(height: 18),
              if (!sending && receipt == null) ...[
                Text(
                  entry.profile['usdtEnabled'] == false
                      ? 'Receive only $native on $network at this address.'
                      : 'Receive only $native or USDT (${entry.standard}) on $network at this address.',
                ),
                const SizedBox(height: 12),
                Center(
                  child: QrImageView(
                    data: widget.address,
                    size: 196,
                    backgroundColor: Colors.white,
                  ),
                ),
                const SizedBox(height: 12),
                SelectableText(widget.address, textAlign: TextAlign.center),
                TextButton.icon(
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy address'),
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: widget.address),
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Address copied')),
                      );
                    }
                  },
                ),
                if (entry.testnet) ...[
                  const Text(
                    'Test tokens have no value. Use only your public address at the faucet.',
                  ),
                  if (native == 'SOL') ...[
                    TextButton(
                      onPressed: () => openFaucet('https://faucet.solana.com/'),
                      child: const Text('Get Devnet SOL'),
                    ),
                    if (entry.profile['usdtEnabled'] != false)
                      TextButton(
                        onPressed: () => openFaucet(
                          'https://www.usetidepool.tech/docs/guides/faucet',
                        ),
                        child: const Text('Tidepool test USDT faucet guide'),
                      ),
                  ] else
                    TextButton(
                      onPressed: () =>
                          openFaucet('https://nileex.io/join/getJoinPage'),
                      child: const Text('Get Nile TRX and test USDT'),
                    ),
                ],
              ] else if (sending) ...[
                DropdownButtonFormField<String>(
                  initialValue: asset,
                  decoration: const InputDecoration(labelText: 'Asset'),
                  items: [
                    DropdownMenuItem(value: native, child: Text(native)),
                    if (entry.profile['usdtEnabled'] != false)
                      DropdownMenuItem(
                        value: 'USDT',
                        child: Text('USDT (${entry.standard})'),
                      ),
                  ],
                  onChanged: busy
                      ? null
                      : (v) => setState(() {
                          asset = v!;
                          amount.clear();
                        }),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: recipient,
                  enabled: !busy,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: '$network wallet address',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amount,
                  enabled: !busy,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(labelText: 'Amount in $asset'),
                ),
                const SizedBox(height: 12),
                Text('Keep $native for network fees.'),
                FilledButton(
                  onPressed: busy ? null : send,
                  child: const Text('Review transfer'),
                ),
              ],
              if (!sending && receipt == null) ...[
                OutlinedButton.icon(
                  onPressed: busy ? null : history,
                  icon: const Icon(Icons.history),
                  label: const Text('Refresh history'),
                ),
                const Text(
                  'History queries share this account with the network provider.',
                ),
                for (final row in activity)
                  ListTile(
                    title: Text(entry.hidden ? '••••' : row['label']),
                    subtitle: Text(row['state']),
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (_) => AlertDialog(
                        title: const Text('Transaction ID'),
                        content: SelectableText(row['hash']),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
