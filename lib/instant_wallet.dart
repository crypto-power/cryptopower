part of 'main.dart';

class _WalletMode extends StatelessWidget {
  const _WalletMode({required this.instant, required this.onChanged});
  final bool instant;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Wallet mode · BTC, LTC and DCR',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('SPV')),
            ButtonSegment(value: true, label: Text('Instant')),
          ],
          selected: {instant},
          onSelectionChanged: onChanged == null
              ? null
              : (v) async {
                  if (v.single &&
                      !await confirmAction(
                        context,
                        'Use public explorers?',
                        'Blockstream, Litecoin Space or dcrdata will see your IP address and can link the addresses you check. They report balances and confirmations and relay signed transactions. Your keys stay on this device.\n\nInstant checks the default account only and stops after 20 unused addresses per branch. Use SPV for additional accounts, full recovery, staking and mixing.',
                      )) {
                    return;
                  }
                  if (context.mounted) onChanged?.call(v.single);
                },
        ),
        const SizedBox(height: 8),
        Text(
          instant
              ? 'Quick access through public explorers. Default account only.'
              : 'Sync with peers and verify headers locally.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
  );
}

class _InstantWallet extends StatefulWidget {
  const _InstantWallet({
    super.key,
    required this.backend,
    required this.wallet,
    required this.hidden,
    required this.back,
    required this.backup,
  });
  final WalletBackend backend;
  final Params wallet;
  final bool hidden;
  final VoidCallback back, backup;
  @override
  State<_InstantWallet> createState() => _InstantWalletState();
}

class _InstantWalletState extends State<_InstantWallet> {
  final address = TextEditingController(), amount = TextEditingController();
  late final rate = TextEditingController(text: asset == 'DCR' ? '10' : '2');
  String get asset => widget.wallet['asset'];
  int get id => widget.wallet['id'];
  Params? data;
  String? error, sent;
  bool busy = false, sending = false;
  late bool hidden = widget.hidden;

  @override
  void initState() {
    super.initState();
    if (widget.wallet['backupNeeded'] != true) unawaited(refresh());
  }

  @override
  void dispose() {
    address.dispose();
    amount.dispose();
    rate.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    setState(() {
      busy = true;
      error = null;
      data = null;
    });
    try {
      final result = await widget.backend.perform('instantRefresh', {
        'walletId': id,
      });
      if (mounted) setState(() => data = result);
    } on Object catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> send() async {
    final destination = address.text.trim();
    setState(() {
      busy = true;
      error = null;
      sent = null;
    });
    try {
      final review = await widget.backend.perform('instantPrepare', {
        'walletId': id,
        'address': destination,
        'amount': amount.text.trim(),
        'rate': int.tryParse(rate.text) ?? 0,
      });
      if (!mounted ||
          review['address'] != destination ||
          review['draft'] == null) {
        return;
      }
      final ok = await confirmAction(
        context,
        'Review $asset payment',
        [
          'Send ${review["amount"]} to',
          destination,
          '',
          'Network fee  ${review["fee"]}',
          if (review['serviceFee'] != null) ...[
            'Processing fee  ${review["serviceFee"]}',
            review['serviceFeeAddress'],
          ],
          if (review['change'] != null) ...[
            'Change to your wallet  ${review["change"]}',
            review['changeAddress'],
          ],
          '',
          'Total debit  ${review["total"]}',
          'The explorer reports confirmations. Payments cannot be reversed.',
        ].join('\n'),
      );
      if (!ok || !mounted) return;
      final password = await spendingPrompt(context, 'Sign and send $asset');
      if (password == null || !mounted) return;
      setState(() => sending = true);
      final result = await widget.backend.perform('instantSend', {
        'walletId': id,
        'draft': review['draft'],
        'passphrase': password,
      });
      if (!mounted) return;
      amount.clear();
      address.clear();
      setState(() {
        sent = result['hash'];
        data = null;
      });
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          if (sending) data = null;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          sending = false;
        });
      }
    }
  }

  Future<void> viewTransaction(String hash) async {
    final base = switch (asset) {
      'BTC' => 'https://blockstream.info/tx/',
      'LTC' => 'https://litecoinspace.org/tx/',
      _ => 'https://dcrdata.decred.org/tx/',
    };
    if (!RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(hash)) return;
    final ok = await launchUrl(
      Uri.parse('$base$hash'),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && mounted) {
      setState(() => error = 'Unable to open transaction details.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = data;
    final history = snapshot?['history'] as List? ?? [];
    final theme = Theme.of(context);
    final provider = switch (asset) {
      'BTC' => 'Blockstream',
      'LTC' => 'Litecoin Space',
      _ => 'dcrdata',
    };
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !busy) widget.back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            onPressed: busy ? null : widget.back,
            icon: const Icon(Icons.arrow_back),
          ),
          title: Text(widget.wallet['name']),
          actions: [
            IconButton(
              tooltip: 'Toggle balance visibility',
              onPressed: () => setState(() => hidden = !hidden),
              icon: Icon(hidden ? Icons.visibility_off : Icons.visibility),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Instant · $asset', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'Default account · $provider sees your IP and addresses. Balances and confirmations are reported by the explorer.',
            ),
            const SizedBox(height: 16),
            if (widget.wallet['backupNeeded'] == true)
              FilledButton(
                onPressed: () {
                  widget.backup();
                },
                child: const Text('Verify recovery phrase'),
              )
            else ...[
              if (busy) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 8),
                Text(
                  sending
                      ? 'Sending payment…'
                      : 'Checking receive and change addresses…',
                ),
              ],
              if (error != null)
                SelectableText(
                  error!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              if (sent != null)
                SelectableText(
                  'Broadcast accepted. Check for confirmation.\n$sent',
                ),
              if (snapshot != null) ...[
                Text(
                  hidden ? '••••' : snapshot['confirmed'],
                  style: theme.textTheme.headlineSmall,
                ),
                Text(
                  hidden
                      ? 'Confirmed'
                      : 'Confirmed · ${snapshot["pending"]} pending',
                ),
              ],
              OutlinedButton.icon(
                onPressed: busy ? null : refresh,
                icon: const Icon(Icons.refresh),
                label: const Text('Refresh balance and activity'),
              ),
              if (snapshot != null) ...[
                const Divider(),
                ExpansionTile(
                  title: Text('Receive $asset'),
                  children: [
                    QrImageView(
                      data: snapshot['address'],
                      size: 190,
                      backgroundColor: Colors.white,
                    ),
                    SelectableText(
                      snapshot['address'],
                      textAlign: TextAlign.center,
                    ),
                    TextButton(
                      onPressed: () => Clipboard.setData(
                        ClipboardData(text: snapshot['address']),
                      ),
                      child: const Text('Copy address'),
                    ),
                  ],
                ),
                ExpansionTile(
                  title: Text('Send $asset'),
                  children: [
                    TextField(
                      controller: address,
                      enabled: !busy,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(
                        labelText: 'Recipient address',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: amount,
                      enabled: !busy,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Amount in $asset',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: rate,
                      enabled: !busy,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: switch (asset) {
                          'BTC' => 'Fee rate (sat/vB)',
                          'LTC' => 'Fee rate (litoshi/vB)',
                          _ => 'Fee rate (atoms/byte)',
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: busy ? null : send,
                      child: const Text('Review payment'),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Text('Transaction history', style: theme.textTheme.titleMedium),
                const Text(
                  'Up to 25 transactions per address. Discovery stops after 20 unused addresses on each branch.',
                ),
                if (history.isEmpty) const Text('No transactions found.'),
                for (final tx in history)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        Expanded(child: SelectableText(tx['txid'])),
                        IconButton(
                          tooltip: 'Open in $provider',
                          onPressed: busy
                              ? null
                              : () => viewTransaction(tx['txid']),
                          icon: const Icon(Icons.open_in_new),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
