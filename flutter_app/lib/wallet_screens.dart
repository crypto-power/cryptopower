import 'dart:async';
import 'ui_session.dart';
import 'gio_preferences.dart';
import 'gio_features.dart';
import 'gio_details.dart';
import 'gio_settings.dart';
import 'package:cryptopower_flutter/backend/wallet_backend.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

part 'wallet_settings.dart';
part 'transfers.dart';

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
    this.embedded = false,
  });
  final bool embedded;

  final WalletBackend backend;
  final int walletId;
  final String asset;
  final bool watchOnly;

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  bool _creating = false;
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
      builder: (context) => _NewAccountDialog(embedded: widget.embedded),
    );
    if (!mounted || form == null || _creating) return;
    setState(() => _creating = true);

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
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final list = RefreshIndicator(
      onRefresh: () async {
        _refresh();
        try {
          await _accounts;
        } on Object {
          // The FutureBuilder displays the error and retry action.
        }
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Accounts',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 19,
                          ),
                        ),
                      ),
                      if (!widget.watchOnly)
                        TextButton.icon(
                          key: const ValueKey('create-account'),
                          onPressed: _creating ? null : _createAccount,
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Add account'),
                        ),
                    ],
                  ),
                  if (_creating) const LinearProgressIndicator(),
                  if (_error != null)
                    Text(_error!, style: TextStyle(color: colors.error)),
                  FutureBuilder<List<Map<String, dynamic>>>(
                    future: _accounts,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return _ScreenError(
                          message: 'Could not load accounts: ${snapshot.error}',
                          onRetry: _refresh,
                        );
                      }
                      if (!snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snapshot.data!.isEmpty) {
                        return const Text('No accounts');
                      }
                      return Column(
                        children: [
                          for (final account in snapshot.data!)
                            Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () async {
                                  await Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => AccountDetailsScreen(
                                        backend: widget.backend,
                                        walletId: widget.walletId,
                                        account: account,
                                        asset: widget.asset,
                                      ),
                                    ),
                                  );
                                  if (mounted) _refresh();
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                      color: colors.outlineVariant,
                                    ),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Column(
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              account['name'] ?? 'Account',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 17,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              formatWalletAmount(
                                                account['total'] ?? '0',
                                                widget.asset,
                                              ),
                                              textAlign: TextAlign.end,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 17,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const Divider(height: 22),
                                      for (final (name, field) in const [
                                        ('Spendable', 'spendable'),
                                        ('Locked', 'locked'),
                                      ])
                                        _DetailBalanceRow(
                                          label: name,
                                          amount: formatWalletAmount(
                                            account[field] ?? '0',
                                            widget.asset,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    final body = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: list,
      ),
    );
    return widget.embedded
        ? body
        : Scaffold(
            appBar: AppBar(
              actions: [
                IconButton(
                  tooltip: 'Refresh accounts',
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            body: SafeArea(child: body),
          );
  }
}

class _NewAccountInput {
  const _NewAccountInput(this.name, this.passphrase);

  final String name;
  final String passphrase;
}

class _NewAccountDialog extends StatefulWidget {
  const _NewAccountDialog({required this.embedded});
  final bool embedded;

  @override
  State<_NewAccountDialog> createState() => _NewAccountDialogState();
}

class _NewAccountDialogState extends State<_NewAccountDialog> {
  bool _visible = false;
  bool _invalid = false;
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
      scrollable: true,
      title: const Text('Create new account'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('account-name'),
            controller: _nameController,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Account name',
              errorText: _invalid && _nameController.text.trim().isEmpty
                  ? 'Enter an account name'
                  : null,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('account-passphrase'),
            controller: _passphraseController,
            onChanged: (_) => setState(() {}),
            obscureText: !_visible,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Wallet passphrase',
              errorText: _invalid && _passphraseController.text.isEmpty
                  ? 'Enter the wallet passphrase'
                  : null,
              suffixIcon: _PasswordToggle(
                visible: _visible,
                toggle: () => setState(() => _visible = !_visible),
              ),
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
            final name = _nameController.text.trim();
            final passphrase = _passphraseController.text;
            if (name.isEmpty || passphrase.isEmpty) {
              setState(() => _invalid = true);
              return;
            }
            Navigator.pop(context, _NewAccountInput(name, passphrase));
          },
          child: GioLabel(widget.embedded ? 'Confirm' : 'Create'),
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
              if ((_details['hdPath'] as String? ?? '').isNotEmpty) ...[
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
          Flexible(
            flex: 2,
            child: Text(
              amount,
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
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

String transactionDirection(Map<String, dynamic> tx) =>
    switch (tx['direction']) {
      0 => 'Sent',
      1 => 'Received',
      2 => 'Transferred',
      _ => tx['type'] ?? 'Transaction',
    };

String transactionDate(int? timestamp) {
  if (timestamp == null || timestamp <= 0) return '';
  final date = DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)} at ${two((date.hour + 11) % 12 + 1)}:${two(date.minute)} ${date.hour < 12 ? "AM" : "PM"}';
}

({String label, bool complete, int? count}) transactionStatus(
  Map<String, dynamic> tx,
) {
  final block = tx['blockHeight'] as int? ?? -1;
  final height = tx['bestHeight'] as int?;
  final required = tx['requiredConfirmations'] as int?;
  if (block < 0) return (label: 'Unconfirmed', complete: false, count: 0);
  if (height == null) return (label: 'Mined', complete: false, count: null);
  final count = (height - block + 1).clamp(0, 0x7fffffff);
  final complete = count > 0 && required != null && count >= required;
  final label = complete
      ? 'Completed'
      : count == 0
      ? 'Unconfirmed'
      : required == null
      ? 'Mined'
      : 'Pending ($count/$required)';
  return (label: label, complete: complete, count: count);
}

class TransactionGlyph extends StatelessWidget {
  const TransactionGlyph(this.tx, {super.key});
  final Map<String, dynamic> tx;
  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (tx['direction']) {
      0 => (Icons.north_east, const Color(0xffed6d47)),
      1 => (Icons.south_west, const Color(0xff00a05f)),
      _ => (Icons.swap_horiz, Theme.of(context).colorScheme.primary),
    };
    return CircleAvatar(
      radius: 17,
      backgroundColor: color.withValues(alpha: .12),
      child: Icon(
        icon,
        size: 21,
        color: color,
        semanticLabel: transactionDirection(tx),
      ),
    );
  }
}

class TransactionAmount extends StatelessWidget {
  const TransactionAmount(this.tx, this.asset, {super.key, this.size = 19});
  final Map<String, dynamic> tx;
  final String asset;
  final double size;

  @override
  Widget build(BuildContext context) {
    final sign = switch (tx['direction']) {
      0 => '−',
      1 => '+',
      _ => '',
    };
    final amount = formatWalletAmount(tx['amount'] ?? '0', asset);
    final point = amount.indexOf('.');
    final split = point < 0
        ? amount.length
        : (point + 3).clamp(0, amount.length);
    final end = amount.indexOf(' ', split);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text.rich(
        TextSpan(
          text: '$sign${amount.substring(0, split)}',
          style: TextStyle(fontSize: size, fontWeight: FontWeight.bold),
          children: [
            if (split < amount.length)
              TextSpan(
                text: amount.substring(split, end < 0 ? null : end),
                style: TextStyle(fontSize: size * .73),
              ),
            if (end >= 0) TextSpan(text: amount.substring(end)),
          ],
        ),
        maxLines: 1,
      ),
    );
  }
}

class _TransactionDetailsScreenState extends State<TransactionDetailsScreen> {
  late Future<Map<String, dynamic>> _details = _loadDetails();

  Future<Map<String, dynamic>> _loadDetails() => widget.backend.call(
    'transactionDetails',
    {'walletId': widget.walletId, 'hash': widget.transaction['hash']},
  );

  Future<void> _copy(String name, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$name copied.')));
    }
  }

  Future<void> _viewExplorer(Uri url) async {
    final open = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('View on explorer'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Opening this link shares the transaction ID with ${url.host}.',
            ),
            const SizedBox(height: 12),
            SelectableText(url.toString()),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const GioLabel('Cancel'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _copy('Link', url.toString());
            },
            child: const Text('Copy link'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Open'),
          ),
        ],
      ),
    );
    if (open != true || !mounted) return;
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } on Object {
      // A supported browser may not be installed.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open the explorer. Use Copy link instead.'),
        ),
      );
    }
  }

  Widget _copyable(String name, String value) => InkWell(
    key: name == 'Transaction ID'
        ? const ValueKey('copy-transaction-id')
        : null,
    onTap: () => _copy(name, value),
    child: Text(
      value,
      style: TextStyle(
        color: Theme.of(context).colorScheme.primary,
        fontWeight: FontWeight.w600,
      ),
      textAlign: TextAlign.end,
    ),
  );

  Widget _entries(String name, List rows) {
    final input = name == 'Inputs';
    return Card(
      child: ExpansionTile(
        title: Text(name),
        leading: CircleAvatar(radius: 15, child: Text('${rows.length}')),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          for (final item in rows) ...[
            const Divider(height: 16),
            _DetailBalanceRow(
              label: [
                if (!input) 'Output ${item["index"]}',
                if ((item['accountNumber'] as int? ?? -1) >= 0)
                  item['accountName'] ?? 'Account ${item["accountNumber"]}',
                if (item['internal'] == true) 'Change',
                if (item['scriptType'] != null) item['scriptType'],
              ].join(' · '),
              amount: formatWalletAmount(item['amount'] ?? '0', widget.asset),
            ),
            if ((item[input ? 'previousOutpoint' : 'address'] as String? ?? '')
                .isNotEmpty)
              _copyable(
                input ? 'Outpoint' : 'Address',
                item[input ? 'previousOutpoint' : 'address'],
              ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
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
        if (snapshot.hasError) {
          return _ScreenError(
            message: 'Could not load transaction details: ${snapshot.error}',
            onRetry: () => setState(() => _details = _loadDetails()),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final tx = {...widget.transaction, ...snapshot.data!};
        final hash = tx['hash'] as String? ?? '';
        final inputs = tx['inputs'] as List? ?? const [];
        final outputs = tx['outputs'] as List? ?? const [];
        final status = transactionStatus(tx);
        final source = {
          for (final input in inputs)
            if ((input['accountNumber'] as int? ?? -1) >= 0)
              input['accountName'] ?? 'Account ${input["accountNumber"]}',
        };
        final explorer = Uri.tryParse(tx['explorerUrl'] as String? ?? '');
        final toAccounts = {
          for (final output in outputs)
            if (output['internal'] != true &&
                output['accountName'] is String &&
                tx['direction'] != 0)
              output['accountName'] as String,
        };
        final destinations = {
          for (final output in outputs)
            if (output['internal'] != true &&
                (output['address'] as String? ?? '').isNotEmpty &&
                (tx['direction'] != 1 ||
                    (output['accountNumber'] as int? ?? -1) >= 0))
              output['address'] as String,
        };
        final date = transactionDate(tx['timestamp']);
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            TransactionGlyph(tx),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  TransactionAmount(tx, widget.asset, size: 24),
                                  Text(
                                    [
                                      transactionDirection(tx),
                                      ?tx['walletName'],
                                      if (date.isNotEmpty) date,
                                    ].join(' · '),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 28),
                        if (source.isNotEmpty && tx['direction'] != 1)
                          _DetailBalanceRow(
                            label: 'From',
                            amount: source.join(', '),
                          ),
                        if (toAccounts.isNotEmpty)
                          _DetailBalanceRow(
                            label: 'To',
                            amount: toAccounts.join(', '),
                          )
                        else if (destinations.isNotEmpty)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('To'),
                              const SizedBox(width: 32),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    for (final address in destinations)
                                      _copyable('Address', address),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        if ((tx['blockHeight'] as int? ?? -1) >= 0)
                          _DetailBalanceRow(
                            label: 'Included in block',
                            amount: '${tx["blockHeight"]}',
                          ),
                        _DetailBalanceRow(
                          label: 'Type',
                          amount: tx['type'] ?? '—',
                        ),
                        _DetailBalanceRow(
                          label: 'Confirmation status',
                          amount: status.label,
                        ),
                        if (status.count != null)
                          _DetailBalanceRow(
                            label: 'Confirmations',
                            amount: '${status.count}',
                          ),
                        _DetailBalanceRow(
                          label: 'Transaction fee',
                          amount: formatWalletAmount(
                            tx['fee'] ?? '0',
                            widget.asset,
                          ),
                        ),
                        if ((tx['label'] as String? ?? '').isNotEmpty)
                          _DetailBalanceRow(
                            label: 'Label',
                            amount: tx['label'],
                          ),
                        const SizedBox(height: 8),
                        const GioLabel('Transaction ID'),
                        if (hash.isNotEmpty) _copyable('Transaction ID', hash),
                        if (explorer != null &&
                            explorer.scheme == 'https' &&
                            explorer.host.isNotEmpty &&
                            hash.isNotEmpty &&
                            explorer.pathSegments.lastOrNull == hash)
                          TextButton.icon(
                            onPressed: () => _viewExplorer(explorer),
                            icon: const Icon(Icons.open_in_new, size: 16),
                            label: const Text('View on explorer'),
                          ),
                      ],
                    ),
                  ),
                ),
                _entries('Inputs', inputs),
                _entries('Outputs', outputs),
                Card(
                  child: ExpansionTile(
                    title: const Text('Technical details'),
                    childrenPadding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      _DetailBalanceRow(
                        label: 'Size',
                        amount: '${tx["size"] ?? "—"} bytes',
                      ),
                      _DetailBalanceRow(
                        label: 'Version',
                        amount: '${tx["version"] ?? "—"}',
                      ),
                      _DetailBalanceRow(
                        label: 'Lock time',
                        amount: '${tx["lockTime"] ?? "—"}',
                      ),
                    ],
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
