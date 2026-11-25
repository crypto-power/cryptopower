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
        title: const Text('Accounts'),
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
                            '\nLocked ${formatWalletAmount(account['locked'] as String? ?? '0', widget.asset)}',
                          ),
                          isThreeLine: true,
                          trailing: Text(
                            formatWalletAmount(
                              account['total'] as String? ?? '0',
                              widget.asset,
                            ),
                            textAlign: TextAlign.end,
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
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final name = _nameController.text.trim();
            final passphrase = _passphraseController.text;
            if (name.isEmpty || passphrase.isEmpty) return;
            Navigator.pop(context, _NewAccountInput(name, passphrase));
          },
          child: const Text('Create'),
        ),
      ],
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
        title: const Text('Receive'),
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
                : ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      DropdownButtonFormField<int>(
                        key: const ValueKey('receive-account'),
                        initialValue: _accountNumber,
                        decoration: const InputDecoration(
                          labelText: 'Receive account',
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
                                QrImageView(
                                  key: const ValueKey('receive-qr'),
                                  data: _address!,
                                  size: 220,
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
  const WalletSettingsScreen({
    super.key,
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

class _RenameWalletDialog extends StatefulWidget {
  const _RenameWalletDialog({required this.initialName});

  final String initialName;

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
      title: const Text('Rename wallet'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Wallet name'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: const Text('Save'),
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
        Navigator.of(context).pop(true);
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
      if (mounted) Navigator.of(context).pop(true);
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
    return Scaffold(
      appBar: AppBar(title: const Text('Wallet settings')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: ListTile(
                  leading: const Icon(Icons.account_balance_wallet_outlined),
                  title: Text(_name),
                  subtitle: Text(
                    '${widget.asset}${widget.watchOnly ? ' · Watch-only' : ''}',
                  ),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: _isWorking ? null : _renameWallet,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              if (!widget.watchOnly) ...[
                const SizedBox(height: 24),
                OutlinedButton.icon(
                  onPressed: _isWorking ? null : _lockWallet,
                  icon: const Icon(Icons.lock_outline),
                  label: const Text('Lock wallet'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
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
