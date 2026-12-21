import 'ui_session.dart';
import 'gio_preferences.dart';
import 'gio_features.dart';
import 'gio_details.dart';
import 'gio_settings.dart';
import 'package:cryptopower_flutter/backend/wallet_backend.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

class WalletUnlockScreen extends StatefulWidget {
  const WalletUnlockScreen({
    super.key,
    required this.backend,
    required this.walletId,
    required this.name,
    required this.asset,
    this.watchOnly = false,
    this.requiresPassphrase = true,
  });

  final WalletBackend backend;
  final int walletId;
  final String name;
  final String asset;
  final bool watchOnly;
  final bool requiresPassphrase;

  @override
  State<WalletUnlockScreen> createState() => _WalletUnlockScreenState();
}

class _WalletUnlockScreenState extends State<WalletUnlockScreen> {
  final _passphraseController = TextEditingController();
  bool _isSubmitting = false;
  String? _error;

  @override
  void dispose() {
    _passphraseController.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    setState(() {
      _isSubmitting = true;
      _error = null;
    });
    try {
      await widget.backend.call('unlockWallet', {
        'walletId': widget.walletId,
        'passphrase': widget.requiresPassphrase
            ? _passphraseController.text
            : '',
      });
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _isSubmitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.requiresPassphrase ? 'Unlock wallet' : 'Open wallet',
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: ListView(
            padding: const EdgeInsets.all(24),
            shrinkWrap: true,
            children: [
              Text(
                widget.name,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(widget.asset),
              if (!widget.watchOnly && widget.requiresPassphrase) ...[
                const SizedBox(height: 24),
                TextField(
                  key: const ValueKey('unlock-passphrase'),
                  controller: _passphraseController,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _isSubmitting ? null : _unlock(),
                  decoration: const InputDecoration(
                    labelText: 'Wallet passphrase',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed:
                    _isSubmitting ||
                        (widget.requiresPassphrase &&
                            _passphraseController.text.isEmpty)
                    ? null
                    : _unlock,
                child: _isSubmitting
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        widget.requiresPassphrase
                            ? 'Unlock wallet'
                            : 'Open wallet',
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AccountsScreen extends StatefulWidget {
  const AccountsScreen({
    super.key,
    required this.backend,
    required this.walletId,
    required this.asset,
    required this.watchOnly,
  });

  final WalletBackend backend;
  final int walletId;
  final String asset;
  final bool watchOnly;

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  late Future<List<Map<String, dynamic>>> _accounts;
  String? _error;

  @override
  void initState() {
    super.initState();
    _accounts = _loadAccounts();
  }

  Future<List<Map<String, dynamic>>> _loadAccounts() async {
    final response = await widget.backend.call('accounts', {
      'walletId': widget.walletId,
    });
    final items = response['accounts'];
    if (items is! List) {
      throw const FormatException('Wallet backend returned invalid accounts.');
    }
    return items
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList(growable: false);
  }

  void _refresh() {
    setState(() {
      _error = null;
      _accounts = _loadAccounts();
    });
  }

  Future<void> _createAccount() async {
    final form = await showDialog<_NewAccountInput>(
      context: context,
      builder: (context) => const _NewAccountDialog(),
    );
    if (form == null) return;

    try {
      await widget.backend.call('createAccount', {
        'walletId': widget.walletId,
        'name': form.name,
        'passphrase': form.passphrase,
      });
      if (!mounted) return;
      _refresh();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Account created.')));
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const GioLabel('Accounts'),
        actions: [
          IconButton(
            tooltip: 'Refresh accounts',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: widget.watchOnly
          ? null
          : FloatingActionButton.extended(
              key: const ValueKey('create-account'),
              onPressed: _createAccount,
              icon: const Icon(Icons.add),
              label: const Text('New account'),
            ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: _accounts,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return _ScreenError(
                    message: 'Could not load accounts: ${snapshot.error}',
                    onRetry: _refresh,
                  );
                }
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                  children: [
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          _error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    for (final account in snapshot.data!)
                      Card(
                        child: ListTile(
                          leading: const CircleAvatar(
                            child: Icon(Icons.account_balance_wallet_outlined),
                          ),
                          title: Text(account['name'] as String? ?? 'Account'),
                          subtitle: Text(
                            'Spendable ${formatWalletAmount(account['spendable'] as String? ?? '0', widget.asset)}'
                            '\nLocked ${formatWalletAmount(account['locked'] as String? ?? '0', widget.asset)}'
                            '${widget.asset.toUpperCase() == 'DCR' ? '\nImmature ${formatWalletAmount(account['immatureReward'] as String? ?? '0', widget.asset)}' : ''}',
                          ),
                          isThreeLine: widget.asset.toUpperCase() == 'DCR',
                          trailing: Text(
                            formatWalletAmount(
                              account['total'] as String? ?? '0',
                              widget.asset,
                            ),
                            textAlign: TextAlign.end,
                          ),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => AccountDetailsScreen(
                                backend: widget.backend,
                                walletId: widget.walletId,
                                account: account,
                                asset: widget.asset,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _NewAccountInput {
  const _NewAccountInput(this.name, this.passphrase);

  final String name;
  final String passphrase;
}

class _NewAccountDialog extends StatefulWidget {
  const _NewAccountDialog();

  @override
  State<_NewAccountDialog> createState() => _NewAccountDialogState();
}

class _NewAccountDialogState extends State<_NewAccountDialog> {
  final _nameController = TextEditingController();
  final _passphraseController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    _passphraseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Create account'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('account-name'),
            controller: _nameController,
            decoration: const InputDecoration(labelText: 'Account name'),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('account-passphrase'),
            controller: _passphraseController,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Wallet passphrase'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const GioLabel('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final name = _nameController.text.trim();
            final passphrase = _passphraseController.text;
            if (name.isEmpty || passphrase.isEmpty) return;
            Navigator.pop(context, _NewAccountInput(name, passphrase));
          },
          child: const GioLabel('Create'),
        ),
      ],
    );
  }
}

class AccountDetailsScreen extends StatefulWidget {
  const AccountDetailsScreen({
    super.key,
    required this.backend,
    required this.walletId,
    required this.account,
    required this.asset,
  });

  final WalletBackend backend;
  final int walletId;
  final Map<String, dynamic> account;
  final String asset;

  @override
  State<AccountDetailsScreen> createState() => _AccountDetailsScreenState();
}

class _AccountDetailsScreenState extends State<AccountDetailsScreen> {
  late Map<String, dynamic> _account = Map<String, dynamic>.from(
    widget.account,
  );
  Map<String, dynamic> _details = const {};
  bool _isLoadingDetails = true;
  bool _showExtendedKey = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadDetails();
  }

  Future<void> _loadDetails() async {
    try {
      final details = await widget.backend.call('accountDetails', {
        'walletId': widget.walletId,
        'accountNumber': _account['number'],
      });
      if (!mounted) return;
      setState(() {
        _details = details;
        _account = {..._account, ...details};
        _error = null;
      });
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _isLoadingDetails = false);
    }
  }

  Future<void> _rename() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameWalletDialog(
        initialName: _account['name'] as String? ?? '',
        title: 'Rename account',
      ),
    );
    if (name == null || name.isEmpty) return;
    try {
      final result = await widget.backend.call('renameAccount', {
        'walletId': widget.walletId,
        'accountNumber': _account['number'],
        'name': name,
      });
      if (!mounted) return;
      setState(() {
        _account = {..._account, ...result};
        _error = null;
      });
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = _account['name'] as String? ?? 'Account';
    return Scaffold(
      appBar: AppBar(
        title: Text(name),
        actions: [
          IconButton(
            key: const ValueKey('rename-account'),
            tooltip: 'Rename account',
            onPressed: _rename,
            icon: const Icon(Icons.edit_outlined),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Account balance',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 16),
                      _DetailBalanceRow(
                        label: 'Total',
                        amount: formatWalletAmount(
                          _account['total'] as String? ?? '0',
                          widget.asset,
                        ),
                      ),
                      _DetailBalanceRow(
                        label: 'Spendable',
                        amount: formatWalletAmount(
                          _account['spendable'] as String? ?? '0',
                          widget.asset,
                        ),
                      ),
                      _DetailBalanceRow(
                        label: 'Locked',
                        amount: formatWalletAmount(
                          _account['locked'] as String? ?? '0',
                          widget.asset,
                        ),
                      ),
                      if (widget.asset.toUpperCase() == 'DCR') ...[
                        _DetailBalanceRow(
                          label: 'Immature reward',
                          amount: formatWalletAmount(
                            _account['immatureReward'] as String? ?? '0',
                            widget.asset,
                          ),
                        ),
                        _DetailBalanceRow(
                          label: 'Immature stake generation',
                          amount: formatWalletAmount(
                            _account['immatureStakeGeneration'] as String? ??
                                '0',
                            widget.asset,
                          ),
                        ),
                        _DetailBalanceRow(
                          label: 'Locked by tickets',
                          amount: formatWalletAmount(
                            _account['lockedByTickets'] as String? ?? '0',
                            widget.asset,
                          ),
                        ),
                        _DetailBalanceRow(
                          label: 'Voting authority',
                          amount: formatWalletAmount(
                            _account['votingAuthority'] as String? ?? '0',
                            widget.asset,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (_isLoadingDetails) ...[
                const SizedBox(height: 12),
                const Center(child: CircularProgressIndicator()),
              ],
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  title: const Text('Account number'),
                  trailing: Text('${_account['number']}'),
                ),
              ),
              if (_details['hdPath'] is String) ...[
                Card(
                  child: ListTile(
                    title: const Text('Derivation path'),
                    subtitle: SelectableText(_details['hdPath'] as String),
                  ),
                ),
                Card(
                  child: Column(
                    children: [
                      _DetailBalanceRow(
                        label: 'External keys',
                        amount: '${_details['externalKeyCount'] ?? 0}',
                      ),
                      _DetailBalanceRow(
                        label: 'Internal keys',
                        amount: '${_details['internalKeyCount'] ?? 0}',
                      ),
                      _DetailBalanceRow(
                        label: 'Imported keys',
                        amount: '${_details['importedKeyCount'] ?? 0}',
                      ),
                    ],
                  ),
                ),
                Card(
                  child: ListTile(
                    title: const GioLabel('Extended public key'),
                    subtitle: SelectableText(
                      _showExtendedKey
                          ? _details['extendedPublicKey'] as String? ?? ''
                          : '••••••••',
                    ),
                    trailing: Wrap(
                      children: [
                        IconButton(
                          key: const ValueKey('toggle-extended-key'),
                          tooltip: _showExtendedKey
                              ? 'Hide extended public key'
                              : 'Show extended public key',
                          onPressed: () => setState(
                            () => _showExtendedKey = !_showExtendedKey,
                          ),
                          icon: Icon(
                            _showExtendedKey
                                ? Icons.visibility_off
                                : Icons.visibility,
                          ),
                        ),
                        if (_showExtendedKey)
                          IconButton(
                            key: const ValueKey('copy-extended-key'),
                            tooltip: 'Copy extended public key',
                            onPressed: () async {
                              final key =
                                  _details['extendedPublicKey'] as String?;
                              if (key == null || key.isEmpty) return;
                              await Clipboard.setData(ClipboardData(text: key));
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Extended public key copied.'),
                                ),
                              );
                            },
                            icon: const Icon(Icons.copy),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailBalanceRow extends StatelessWidget {
  const _DetailBalanceRow({required this.label, required this.amount});

  final String label;
  final String amount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text(amount, style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class TransactionDetailsScreen extends StatefulWidget {
  const TransactionDetailsScreen({
    super.key,
    required this.transaction,
    required this.asset,
    required this.backend,
    required this.walletId,
  });

  final Map<String, dynamic> transaction;
  final String asset;
  final WalletBackend backend;
  final int walletId;

  @override
  State<TransactionDetailsScreen> createState() =>
      _TransactionDetailsScreenState();
}

class _TransactionDetailsScreenState extends State<TransactionDetailsScreen> {
  late Future<Map<String, dynamic>> _details = _loadDetails();

  Future<Map<String, dynamic>> _loadDetails() {
    return widget.backend.call('transactionDetails', {
      'walletId': widget.walletId,
      'hash': widget.transaction['hash'],
    });
  }

  Future<void> _copyHash(BuildContext context, String hash) async {
    await Clipboard.setData(ClipboardData(text: hash));
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Transaction ID copied.')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const GioLabel('Transaction details'),
        actions: [
          IconButton(
            tooltip: 'Refresh transaction details',
            onPressed: () => setState(() => _details = _loadDetails()),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _details,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _ScreenError(
              message: 'Could not load transaction details: ${snapshot.error}',
              onRetry: () => setState(() => _details = _loadDetails()),
            );
          }
          final transaction = {...widget.transaction, ...snapshot.data!};
          final hash = transaction['hash'] as String? ?? '';
          final timestamp = transaction['timestamp'] as int? ?? 0;
          final blockHeight = transaction['blockHeight'] as int? ?? 0;
          final direction = switch (transaction['direction'] as int? ?? -1) {
            0 => 'Sent',
            1 => 'Received',
            2 => 'Transferred',
            _ => transaction['type'] as String? ?? 'Transaction',
          };
          final date = timestamp > 0
              ? DateTime.fromMillisecondsSinceEpoch(
                  timestamp * 1000,
                ).toLocal().toString()
              : 'Pending';
          final inputs = transaction['inputs'] as List? ?? const [];
          final outputs = transaction['outputs'] as List? ?? const [];
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: Column(
                      children: [
                        _DetailBalanceRow(
                          label: 'Amount',
                          amount: formatWalletAmount(
                            transaction['amount'] as String? ?? '0',
                            widget.asset,
                          ),
                        ),
                        _DetailBalanceRow(
                          label: 'Direction',
                          amount: direction,
                        ),
                        _DetailBalanceRow(
                          label: 'Type',
                          amount: transaction['type'] as String? ?? '—',
                        ),
                        _DetailBalanceRow(
                          label: 'Status',
                          amount: blockHeight > 0
                              ? 'Confirmed · Block $blockHeight'
                              : 'Pending',
                        ),
                        _DetailBalanceRow(label: 'Date', amount: date),
                        _DetailBalanceRow(
                          label: 'Size',
                          amount: '${transaction['size'] ?? '—'} bytes',
                        ),
                        _DetailBalanceRow(
                          label: 'Version',
                          amount: '${transaction['version'] ?? '—'}',
                        ),
                        _DetailBalanceRow(
                          label: 'Lock time',
                          amount: '${transaction['lockTime'] ?? '—'}',
                        ),
                        _DetailBalanceRow(
                          label: 'Fee',
                          amount: formatWalletAmount(
                            transaction['fee'] as String? ?? '0',
                            widget.asset,
                          ),
                        ),
                        if ((transaction['label'] as String? ?? '').isNotEmpty)
                          _DetailBalanceRow(
                            label: 'Label',
                            amount: transaction['label'] as String,
                          ),
                      ],
                    ),
                  ),
                  if (inputs.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Card(
                      child: Column(
                        children: [
                          const ListTile(title: Text('Inputs')),
                          for (final item in inputs)
                            ListTile(
                              title: Text(
                                item['previousOutpoint'] as String? ?? '',
                              ),
                              subtitle: Text(
                                'Account ${item['accountNumber'] ?? '—'}',
                              ),
                              trailing: Text(
                                formatWalletAmount(
                                  item['amount'] as String? ?? '0',
                                  widget.asset,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (outputs.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Card(
                      child: Column(
                        children: [
                          const ListTile(title: Text('Outputs')),
                          for (final item in outputs)
                            ListTile(
                              title: Text(item['address'] as String? ?? ''),
                              subtitle: Text(
                                'Output ${item['index'] ?? '—'}'
                                '${item['internal'] == true ? ' · Change' : ''}'
                                ' · ${item['scriptType'] ?? ''}',
                              ),
                              trailing: Text(
                                formatWalletAmount(
                                  item['amount'] as String? ?? '0',
                                  widget.asset,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      title: const GioLabel('Transaction ID'),
                      subtitle: SelectableText(hash),
                      trailing: IconButton(
                        key: const ValueKey('copy-transaction-id'),
                        tooltip: 'Copy transaction ID',
                        onPressed: hash.isEmpty
                            ? null
                            : () => _copyHash(context, hash),
                        icon: const Icon(Icons.copy),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class SendScreen extends StatefulWidget {
  const SendScreen({
    super.key,
    required this.backend,
    required this.walletId,
    required this.asset,
  });

  final WalletBackend backend;
  final int walletId;
  final String asset;

  @override
  State<SendScreen> createState() => _SendScreenState();
}

class _SendScreenState extends State<SendScreen> with WidgetsBindingObserver {
  String? _network;
  int _session = 0;
  bool _unknownOutcome = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.paused &&
        state != AppLifecycleState.hidden) {
      return;
    }
    _session++;
    _passphraseController.clear();
    setState(() {
      draft = null;
      _estimatedFee = null;
    });
  }

  final _addressController = TextEditingController();
  final _amountController = TextEditingController();
  final _labelController = TextEditingController();
  final _passphraseController = TextEditingController();
  List<Map<String, dynamic>> _accounts = [];
  int? _accountNumber;
  bool reviewedSend = false;
  int? draft;
  Set<String> selected = {};
  Map<String, Object?> get extras => {
    if (reviewedSend) ...{
      'inputs': selected.toList(),
      'recipients': [
        for (final k in _additionalRecipients)
          {
            'address': _addresses[k]?.trim() ?? '',
            'amount': _amounts[k]?.trim() ?? '',
          },
      ],
    },
  };
  Future<void> coins() async {
    final account = _accountNumber;
    if (account == null) return;
    try {
      final res = await widget.backend.call('unspent', {
        'walletId': widget.walletId,
        'account': account,
      });
      if (!mounted || account != _accountNumber) return;
      final outputs = res['outputs'] as List;
      final picked = selected.intersection(
        outputs.map((r) => r['id'] as String).toSet(),
      );
      final apply = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (context, update) => AlertDialog(
            scrollable: true,
            title: const Text('Coin selection'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Leave all unchecked for automatic selection.'),
                if (outputs.isEmpty) const Text('No spendable outputs'),
                for (final row in outputs)
                  CheckboxListTile(
                    title: Text(row['amount']),
                    subtitle: Text(
                      "${row['id']} · ${row['confirmations']} confirmations",
                    ),
                    value: picked.contains(row['id']),
                    onChanged: (v) => update(() {
                      if (v == true) {
                        picked.add(row['id']);
                      } else {
                        picked.remove(row['id']);
                      }
                    }),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Apply'),
              ),
            ],
          ),
        ),
      );
      if (mounted && apply == true) {
        setState(() {
          selected = picked;
          _sendMax = false;
          _estimatedFee = null;
          _coins = picked.isEmpty ? null : picked.length.toString();
        });
      }
    } on Object catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  final _additionalRecipients = <UniqueKey>[];
  final _addresses = <UniqueKey, String>{}, _amounts = <UniqueKey, String>{};
  String? _coins;
  void _reviewRecipients() {
    final entries = [
      (_addressController.text, _amountController.text),
      for (final k in _additionalRecipients)
        (_addresses[k] ?? '', _amounts[k] ?? ''),
    ];
    if (entries.any(
      (e) =>
          e.$1.trim().isEmpty ||
          !RegExp(r'^\d+(\.\d{1,8})?$').hasMatch(e.$2) ||
          (double.tryParse(e.$2) ?? 0) <= 0,
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Enter an address and positive amount for each recipient.',
          ),
        ),
      );
      return;
    }
    reviewPreview(
      context,
      'Review transaction',
      entries.map((e) => '${e.$1} · ${e.$2} ${widget.asset}').join('\n'),
      action: 'Done',
    );
  }

  bool _sendMax = false;
  bool _isLoading = true;
  bool _isSubmitting = false;
  String? _estimatedFee;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadAccounts();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _addressController.dispose();
    _amountController.dispose();
    _labelController.dispose();
    _passphraseController.dispose();
    super.dispose();
  }

  Future<void> _loadAccounts() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final response = await widget.backend.call('accounts', {
        'walletId': widget.walletId,
      });
      final items = response['accounts'];
      if (items is! List || items.isEmpty) {
        throw const WalletBackendException('This wallet has no send accounts.');
      }
      final accounts = items
          .map((item) => Map<String, dynamic>.from(item as Map))
          .where((account) => account['canSendReceive'] != false)
          .toList(growable: false);
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _network = response['network'] as String?;
        reviewedSend = response['reviewedSend'] == true;
        _accountNumber ??= accounts.first['number'] as int;
      });
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _prepare() async {
    if (_isSubmitting || _unknownOutcome) return;
    final session = _session;
    draft = null;
    if (!reviewedSend && _additionalRecipients.isNotEmpty) return;
    final accountNumber = _accountNumber;
    final address = _addressController.text.trim();
    final amount = _amountController.text.trim();
    if (accountNumber == null ||
        address.isEmpty ||
        (!_sendMax && amount.isEmpty)) {
      setState(() => _error = 'Address and amount are required.');
      return;
    }
    setState(() {
      _isSubmitting = true;
      _error = null;
      _estimatedFee = null;
    });
    try {
      final result = await widget.backend.call('sendPrepare', {
        ...extras,
        'walletId': widget.walletId,
        'accountNumber': accountNumber,
        'address': address,
        'amount': amount,
        'sendMax': _sendMax,
      });
      if (!mounted || session != _session) return;
      setState(() {
        draft = result['draft'] as int?;
        _estimatedFee = result['fee'] as String?;
        if (_sendMax) {
          _amountController.text = result['amount'] as String? ?? '';
        }
      });
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _send() async {
    if (_isSubmitting || _unknownOutcome) return;
    final session = _session;
    if (!reviewedSend && _additionalRecipients.isNotEmpty) return;
    if (reviewedSend || _estimatedFee == null) {
      await _prepare();
      if (!mounted || _estimatedFee == null) return;
    }
    if (_passphraseController.text.isEmpty) {
      setState(() => _error = 'Wallet passphrase is required.');
      return;
    }
    if (reviewedSend && draft == null) {
      setState(
        () => _error = "Missing transaction review. Please review again.",
      );
      return;
    }
    final reviewedFee = _estimatedFee!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Review transaction'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_network != null) Text('Network: ${_network!.toUpperCase()}'),
            const GioLabel('From'),
            Text(
              _accounts.firstWhere(
                        (entry) => entry['number'] == _accountNumber,
                      )['name']
                      as String? ??
                  'Account',
            ),
            const SizedBox(height: 12),
            if (selected.isNotEmpty)
              for (final id in selected) SelectableText('Input $id'),
            for (final k in _additionalRecipients) ...[
              const GioLabel('To'),
              SelectableText(_addresses[k] ?? ''),
              Text('${_amounts[k]} ${widget.asset}'),
            ],
            const GioLabel('To'),
            SelectableText(_addressController.text.trim()),
            const SizedBox(height: 12),
            Text(
              'Amount: ${formatWalletAmount(_amountController.text.trim(), widget.asset)}',
            ),
            Text(
              'Estimated fee: '
              '${formatWalletAmount(reviewedFee, widget.asset)}',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const GioLabel('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('confirm-send-transaction'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm and send'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (confirmed != true || session != _session) {
      _passphraseController.clear();
      if (session != _session) {
        setState(
          () =>
              _error = 'Wallet was backgrounded. Review the transaction again.',
        );
      }
      return;
    }
    final passphrase = _passphraseController.text;
    _passphraseController.clear();

    setState(() {
      _isSubmitting = true;
      _error = null;
    });
    try {
      final result = await widget.backend.call('sendBroadcast', {
        ...extras,
        if (reviewedSend) 'draft': draft,
        'walletId': widget.walletId,
        'accountNumber': _accountNumber,
        'address': _addressController.text.trim(),
        'amount': _amountController.text.trim(),
        'sendMax': _sendMax,
        'passphrase': passphrase,
        'label': _labelController.text.trim(),
      });
      if (!mounted) return;
      final hash = result['hash'] as String? ?? '';
      if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(hash) || hash == '0' * 64) {
        throw const WalletBackendException('No valid transaction ID returned.');
      }
      await showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Transaction sent'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SelectableText(hash),
              if (result['warning'] case final String warning) Text(warning),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const GioLabel('Done'),
            ),
          ],
        ),
      );
      if (mounted) Navigator.of(context).pop();
    } on Object catch (error) {
      if (!mounted) return;
      if (error is WalletBackendException &&
          error.message == 'invalid_passphrase') {
        setState(() {
          _estimatedFee = null;
          draft = null;
          _error = 'Incorrect wallet passphrase. Review the transaction again.';
        });
        return;
      }
      // A transport error can arrive after the wallet published the transaction.
      // Require reconciliation in history before starting another submission.
      setState(() {
        _unknownOutcome = true;
        _error =
            'Could not confirm submission. Check transaction history before sending again.\n$error';
      });
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const GioLabel('Send'),
        actions: [
          IconButton(
            tooltip: 'Coin selection',
            icon: const Icon(Icons.tune),
            onPressed: _isSubmitting || _unknownOutcome
                ? null
                : () async {
                    if (PreviewScope.of(context) == null) {
                      if (reviewedSend) {
                        await coins();
                        return;
                      }
                      await openPage(context, const CoinSelection());
                      return;
                    }
                    final selection = await Navigator.push<String>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CoinSelection(
                          outputs: [
                            for (final n in [1, 2])
                              (
                                account: 'Default',
                                address: 'Sample output $n',
                                amount: '${n * .25} ${widget.asset}',
                                confirmations: n * 6,
                                date: 'Today',
                              ),
                          ],
                          returnAmount: true,
                        ),
                      ),
                    );
                    if (mounted && selection != null) {
                      setState(() => _coins = selection);
                    }
                  },
          ),
        ],
      ),
      body: AbsorbPointer(
        absorbing: _isSubmitting,
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null && _accounts.isEmpty
                  ? _ScreenError(message: _error!, onRetry: _loadAccounts)
                  : ListView(
                      padding: const EdgeInsets.all(24),
                      children: [
                        DropdownButtonFormField<int>(
                          key: const ValueKey('send-account'),
                          initialValue: _accountNumber,
                          decoration: const InputDecoration(
                            labelText: 'Source account',
                          ),
                          items: [
                            for (final account in _accounts)
                              DropdownMenuItem(
                                value: account['number'] as int,
                                child: Text(
                                  account['name'] as String? ?? 'Account',
                                ),
                              ),
                          ],
                          onChanged: (value) => setState(() {
                            _accountNumber = value;
                            selected.clear();
                            _coins = null;
                            _estimatedFee = null;
                          }),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          key: const ValueKey('send-address'),
                          controller: _addressController,
                          decoration: const InputDecoration(
                            labelText: 'Destination address',
                          ),
                          onChanged: (_) =>
                              setState(() => _estimatedFee = null),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          key: const ValueKey('send-amount'),
                          controller: _amountController,
                          enabled: !_sendMax,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: 'Amount (${widget.asset})',
                          ),
                          onChanged: (_) =>
                              setState(() => _estimatedFee = null),
                        ),
                        if (_additionalRecipients.isEmpty && selected.isEmpty)
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: _sendMax,
                            title: const Text('Send maximum amount'),
                            onChanged: (value) => setState(() {
                              _sendMax = value ?? false;
                              _estimatedFee = null;
                              if (!_sendMax) _amountController.clear();
                            }),
                          ),
                        if (_coins != null) Text('Selected UTXOs · $_coins'),
                        for (final key in _additionalRecipients)
                          Card(
                            key: key,
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'Recipient ${_additionalRecipients.indexOf(key) + 2}',
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Remove recipient',
                                        onPressed: () => setState(() {
                                          _additionalRecipients.remove(key);
                                          _estimatedFee = null;
                                          _addresses.remove(key);
                                          _amounts.remove(key);
                                        }),
                                        icon: const Icon(Icons.close),
                                      ),
                                    ],
                                  ),
                                  TextFormField(
                                    initialValue: _addresses[key],
                                    onChanged: (v) => setState(() {
                                      _addresses[key] = v;
                                      _estimatedFee = null;
                                    }),
                                    autocorrect: false,
                                    decoration: const InputDecoration(
                                      labelText: 'Destination address',
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextFormField(
                                    initialValue: _amounts[key],
                                    onChanged: (v) => setState(() {
                                      _amounts[key] = v;
                                      _estimatedFee = null;
                                    }),
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    decoration: InputDecoration(
                                      labelText: 'Amount (${widget.asset})',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: _isSubmitting || _sendMax
                                ? null
                                : () => setState(() {
                                    _estimatedFee = null;
                                    _additionalRecipients.add(UniqueKey());
                                  }),
                            icon: const Icon(Icons.add),
                            label: const Text('Add recipient'),
                          ),
                        ),
                        if (_additionalRecipients.isNotEmpty &&
                            PreviewScope.of(context) != null)
                          OutlinedButton(
                            onPressed: _reviewRecipients,
                            child: const Text('Review transaction'),
                          )
                        else if (!reviewedSend &&
                            _additionalRecipients.isNotEmpty)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 12),
                            child: Text(
                              'Multiple recipients are available for layout preview only. Remove the extra recipients to send.',
                            ),
                          ),
                        TextField(
                          controller: _labelController,
                          decoration: const InputDecoration(
                            labelText: 'Transaction label (optional)',
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          key: const ValueKey('send-passphrase'),
                          controller: _passphraseController,
                          autocorrect: false,
                          enableSuggestions: false,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'Wallet passphrase',
                          ),
                        ),
                        if (_estimatedFee != null) ...[
                          const SizedBox(height: 16),
                          Card(
                            child: ListTile(
                              title: const Text('Estimated network fee'),
                              trailing: Text(
                                formatWalletAmount(
                                  _estimatedFee!,
                                  widget.asset,
                                ),
                              ),
                            ),
                          ),
                        ],
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        OutlinedButton(
                          onPressed:
                              _unknownOutcome ||
                                  _isSubmitting ||
                                  (!reviewedSend &&
                                      _additionalRecipients.isNotEmpty)
                              ? null
                              : _prepare,
                          child: const Text('Review fee'),
                        ),
                        const SizedBox(height: 8),
                        FilledButton(
                          key: const ValueKey('send-confirm'),
                          onPressed:
                              _unknownOutcome ||
                                  _isSubmitting ||
                                  (!reviewedSend &&
                                      _additionalRecipients.isNotEmpty)
                              ? null
                              : _send,
                          child: _isSubmitting
                              ? const SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const GioLabel('Send'),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class ReceiveScreen extends StatefulWidget {
  const ReceiveScreen({
    super.key,
    required this.backend,
    required this.walletId,
    required this.asset,
  });

  final WalletBackend backend;
  final int walletId;
  final String asset;

  @override
  State<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends State<ReceiveScreen> {
  List<Map<String, dynamic>> _accounts = [];
  int? _accountNumber;
  String? _address;
  String? _error;
  bool _isLoading = true;
  bool _isGenerating = false;
  bool _isSynced = false;
  bool _isSyncing = false;
  bool _isStartingSync = false;
  int _blockHeight = 0;

  @override
  void initState() {
    super.initState();
    _loadAccounts();
  }

  Future<void> _loadAccounts() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final overview = await widget.backend.call('walletOverview', {
        'walletId': widget.walletId,
      });
      if (overview['synced'] != true) {
        if (!mounted) return;
        setState(() {
          _isSynced = false;
          _isSyncing = overview['syncing'] == true;
          _blockHeight = overview['blockHeight'] as int? ?? 0;
        });
        return;
      }
      final response = await widget.backend.call('accounts', {
        'walletId': widget.walletId,
      });
      final items = response['accounts'];
      if (items is! List || items.isEmpty) {
        throw const WalletBackendException(
          'This wallet has no receive accounts.',
        );
      }
      final accounts = items
          .map((item) => Map<String, dynamic>.from(item as Map))
          .where((account) => account['canSendReceive'] != false)
          .toList(growable: false);
      final selected =
          accounts.any((account) => account['number'] == _accountNumber)
          ? _accountNumber!
          : accounts.first['number'] as int;
      final addressResponse = await widget.backend.call('receiveAddress', {
        'walletId': widget.walletId,
        'accountNumber': selected,
        'next': false,
      });
      if (!mounted) return;
      setState(() {
        _isSynced = true;
        _isSyncing = false;
        _blockHeight = overview['blockHeight'] as int? ?? 0;
        _accounts = accounts;
        _accountNumber = selected;
        _address = addressResponse['address'] as String?;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _startSync() async {
    setState(() {
      _isStartingSync = true;
      _error = null;
    });
    try {
      final overview = await widget.backend.call('setWalletAutoSync', {
        'walletId': widget.walletId,
        'enabled': true,
      });
      if (!mounted) return;
      setState(() {
        _isSynced = overview['synced'] == true;
        _isSyncing = overview['syncing'] == true;
        _blockHeight = overview['blockHeight'] as int? ?? 0;
      });
      if (_isSynced) await _loadAccounts();
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _isStartingSync = false);
    }
  }

  Future<void> _selectAccount(int? accountNumber) async {
    if (accountNumber == null) return;
    setState(() {
      _accountNumber = accountNumber;
      _address = null;
      _isLoading = true;
      _error = null;
    });
    try {
      final response = await widget.backend.call('receiveAddress', {
        'walletId': widget.walletId,
        'accountNumber': accountNumber,
        'next': false,
      });
      if (mounted) setState(() => _address = response['address'] as String?);
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _generateNextAddress() async {
    final accountNumber = _accountNumber;
    if (accountNumber == null || _isGenerating) return;
    setState(() {
      _isGenerating = true;
      _error = null;
    });
    try {
      final response = await widget.backend.call('receiveAddress', {
        'walletId': widget.walletId,
        'accountNumber': accountNumber,
        'next': true,
      });
      if (mounted) setState(() => _address = response['address'] as String?);
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  Future<void> _copyAddress() async {
    final address = _address;
    if (address == null || address.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: address));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Address copied.')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const GioLabel('Receive'),
        actions: [
          IconButton(
            tooltip: 'Refresh address',
            onPressed: _isLoading ? null : _loadAccounts,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: _isLoading && _accounts.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : _error != null && _accounts.isEmpty
                ? _ScreenError(message: _error!, onRetry: _loadAccounts)
                : !_isSynced
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'Function unavailable',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          if (_isSyncing)
                            Text('Wallet syncing at block $_blockHeight.')
                          else
                            FilledButton(
                              onPressed: _isStartingSync ? null : _startSync,
                              child: _isStartingSync
                                  ? const SizedBox.square(
                                      dimension: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text('Start sync'),
                            ),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      DropdownButtonFormField<int>(
                        key: const ValueKey('receive-account'),
                        initialValue: _accountNumber,
                        decoration: const InputDecoration(
                          labelText: 'Account',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          for (final account in _accounts)
                            DropdownMenuItem(
                              value: account['number'] as int,
                              child: Text(
                                account['name'] as String? ?? 'Account',
                              ),
                            ),
                        ],
                        onChanged: _isLoading ? null : _selectAccount,
                      ),
                      const SizedBox(height: 24),
                      if (_isLoading || _address == null)
                        const Center(child: CircularProgressIndicator())
                      else
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              children: [
                                const Text(
                                  'My address',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                QrImageView(
                                  key: const ValueKey('receive-qr'),
                                  data: _address!,
                                  size: 192,
                                  backgroundColor: Colors.white,
                                ),
                                const SizedBox(height: 20),
                                Text(
                                  _address!,
                                  key: const ValueKey('receive-address'),
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                                const SizedBox(height: 16),
                                OutlinedButton.icon(
                                  onPressed: _copyAddress,
                                  icon: const Icon(Icons.copy),
                                  label: const Text('Copy address'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _isLoading || _isGenerating
                            ? null
                            : _generateNextAddress,
                        icon: const Icon(Icons.refresh),
                        label: Text(
                          _isGenerating
                              ? 'Generating…'
                              : 'Generate new address',
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Only send ${widget.asset} to this address.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class WalletSettingsScreen extends StatefulWidget {
  final VoidCallback? backup;
  final Widget? statistics;
  const WalletSettingsScreen({
    super.key,
    this.backup,
    this.statistics,
    required this.backend,
    required this.walletId,
    required this.name,
    required this.asset,
    required this.watchOnly,
  });

  final WalletBackend backend;
  final int walletId;
  final String name;
  final String asset;
  final bool watchOnly;

  @override
  State<WalletSettingsScreen> createState() => _WalletSettingsScreenState();
}

enum WalletSettingsResult { updated, deleted }

class _RenameWalletDialog extends StatefulWidget {
  const _RenameWalletDialog({
    required this.initialName,
    this.title = 'Rename wallet',
  });

  final String initialName;
  final String title;

  @override
  State<_RenameWalletDialog> createState() => _RenameWalletDialogState();
}

class _RenameWalletDialogState extends State<_RenameWalletDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialName,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Wallet name'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const GioLabel('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: const GioLabel('Save'),
        ),
      ],
    );
  }
}

class _ChangePassphraseInput {
  const _ChangePassphraseInput(this.oldPassphrase, this.newPassphrase);

  final String oldPassphrase;
  final String newPassphrase;
}

class _ChangePassphraseDialog extends StatefulWidget {
  const _ChangePassphraseDialog();

  @override
  State<_ChangePassphraseDialog> createState() =>
      _ChangePassphraseDialogState();
}

class _ChangePassphraseDialogState extends State<_ChangePassphraseDialog> {
  final _oldController = TextEditingController();
  final _newController = TextEditingController();
  final _confirmController = TextEditingController();

  @override
  void dispose() {
    _oldController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Change wallet passphrase'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _oldController,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Current passphrase'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _newController,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'New passphrase'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _confirmController,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Confirm new passphrase',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const GioLabel('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final oldPassword = _oldController.text;
            final newPassword = _newController.text;
            if (oldPassword.isEmpty ||
                newPassword.isEmpty ||
                newPassword != _confirmController.text) {
              return;
            }
            Navigator.pop(
              context,
              _ChangePassphraseInput(oldPassword, newPassword),
            );
          },
          child: const Text('Change'),
        ),
      ],
    );
  }
}

class _DeleteWalletInput {
  const _DeleteWalletInput(this.name, this.passphrase);

  final String name;
  final String passphrase;
}

class _DeleteWalletDialog extends StatefulWidget {
  const _DeleteWalletDialog({
    required this.walletName,
    required this.requiresPassphrase,
  });

  final String walletName;
  final bool requiresPassphrase;

  @override
  State<_DeleteWalletDialog> createState() => _DeleteWalletDialogState();
}

class _DeleteWalletDialogState extends State<_DeleteWalletDialog> {
  final _nameController = TextEditingController();
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Delete wallet'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'This removes the wallet and its data from this app. This cannot be undone.',
          ),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('delete-wallet-name'),
            controller: _nameController,
            decoration: const InputDecoration(
              labelText: 'Type the wallet name to confirm',
            ),
          ),
          if (widget.requiresPassphrase) ...[
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('delete-wallet-passphrase'),
              controller: _controller,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Wallet passphrase'),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const GioLabel('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (_nameController.text != widget.walletName) {
              setState(() => _error = 'Wallet name does not match.');
              return;
            }
            if (widget.requiresPassphrase && _controller.text.isEmpty) {
              setState(() => _error = 'Wallet passphrase is required.');
              return;
            }
            Navigator.pop(
              context,
              _DeleteWalletInput(
                _nameController.text,
                widget.requiresPassphrase ? _controller.text : '',
              ),
            );
          },
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
          child: const GioLabel('Delete'),
        ),
      ],
    );
  }
}

class _WalletSettingsScreenState extends State<WalletSettingsScreen> {
  late String _name = widget.name;
  String? _error;
  bool _isWorking = false;

  Future<void> _renameWallet() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameWalletDialog(initialName: _name),
    );
    if (name == null || name.trim().isEmpty) return;
    setState(() {
      _isWorking = true;
      _error = null;
    });
    try {
      final result = await widget.backend.call('renameWallet', {
        'walletId': widget.walletId,
        'name': name.trim(),
      });
      if (mounted) {
        setState(() => _name = result['name'] as String);
        Navigator.of(context).pop(WalletSettingsResult.updated);
      }
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _isWorking = false);
    }
  }

  Future<void> _lockWallet() async {
    setState(() {
      _isWorking = true;
      _error = null;
    });
    try {
      await widget.backend.call('lockWallet', {'walletId': widget.walletId});
      if (mounted) {
        Navigator.of(context).pop(WalletSettingsResult.updated);
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _isWorking = false;
        });
      }
    }
  }

  Future<void> _changePassphrase() async {
    final result = await showDialog<_ChangePassphraseInput>(
      context: context,
      builder: (_) => const _ChangePassphraseDialog(),
    );
    if (result == null) return;
    setState(() {
      _isWorking = true;
      _error = null;
    });
    try {
      await widget.backend.call('changeWalletPassphrase', {
        'walletId': widget.walletId,
        'oldPassphrase': result.oldPassphrase,
        'newPassphrase': result.newPassphrase,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Wallet passphrase changed.')),
      );
      setState(() => _isWorking = false);
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _isWorking = false;
        });
      }
    }
  }

  Future<void> _deleteWallet() async {
    final confirmation = await showDialog<_DeleteWalletInput>(
      context: context,
      builder: (_) => _DeleteWalletDialog(
        walletName: _name,
        requiresPassphrase: !widget.watchOnly,
      ),
    );
    if (confirmation == null) return;
    setState(() {
      _isWorking = true;
      _error = null;
    });
    try {
      await widget.backend.call('deleteWallet', {
        'walletId': widget.walletId,
        'passphrase': confirmation.passphrase,
      });
      if (mounted) {
        Navigator.of(context).pop(WalletSettingsResult.deleted);
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _isWorking = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PageList('Wallet settings', [
      if (_error != null)
        Text(
          _error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      Group('General', [
        if (!widget.watchOnly)
          ListTile(
            title: const Text('Spending password'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _isWorking ? null : _changePassphrase,
          ),
        ListTile(
          title: const GioLabel('Rename wallet'),
          subtitle: Text(_name),
          trailing: const Icon(Icons.edit_outlined),
          onTap: _isWorking ? null : _renameWallet,
        ),
        if (!widget.watchOnly) ...[
          ListTile(
            title: const GioLabel('Export wallet seed'),
            enabled: widget.backup != null,
            onTap: widget.backup,
            trailing: const Icon(Icons.chevron_right),
          ),
          SessionToggle(
            'Spend unconfirmed funds',
            group: widget.walletId.toString(),
          ),
          if (widget.asset == 'DCR')
            SessionToggle(
              'Allow spending from unmixed account',
              group: widget.walletId.toString(),
            ),
        ],
        SessionToggle(
          'Connect to specific peer',
          group: widget.walletId.toString(),
        ),
        if (!widget.watchOnly)
          OutlinedButton.icon(
            onPressed: _isWorking ? null : _lockWallet,
            icon: const Icon(Icons.lock_outline),
            label: const Text('Lock wallet'),
          ),
      ]),
      Group('Debug', [
        ListTile(
          title: const GioLabel('Rescan blockchain'),
          onTap: PreviewScope.of(context) == null
              ? null
              : () => reviewPreview(
                  context,
                  'Rescan blockchain',
                  _name,
                  action: 'Rescan',
                ),
        ),
        SessionChoice('Set gap limit', const [
          '20',
          '50',
          '100',
          '200',
        ], group: widget.walletId.toString()),
        link(context, 'View log', const LogPage(title: 'Wallet log')),
        if (widget.statistics != null)
          link(context, 'View statistics', widget.statistics!),
      ]),
      Group('Security tools', [
        for (final tool in [
          MessageTool.verify,
          MessageTool.validate,
          if (!widget.watchOnly) MessageTool.sign,
        ])
          link(
            context,
            tool.title,
            MessagePage(
              tool,
              backend: widget.backend,
              walletId: widget.walletId,
            ),
          ),
      ]),
      if (!widget.watchOnly)
        Group('Danger zone', [
          ListTile(
            key: const ValueKey('delete-wallet'),
            onTap: _isWorking ? null : _deleteWallet,
            textColor: Theme.of(context).colorScheme.error,
            title: const Text('Delete wallet'),
            trailing: const Icon(Icons.delete_outline),
          ),
        ]),
    ]);
  }
}

class _ScreenError extends StatelessWidget {
  const _ScreenError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}

String formatWalletAmount(String amount, String asset) {
  return amount.toUpperCase().endsWith(asset.toUpperCase())
      ? amount
      : '$amount $asset';
}
