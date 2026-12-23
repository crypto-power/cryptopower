part of 'wallet_screens.dart';

class WalletSettingsScreen extends StatefulWidget {
  final VoidCallback? backup;
  final Widget? statistics;
  final bool embedded;
  final ValueChanged<WalletSettingsResult>? onResult;
  const WalletSettingsScreen({
    super.key,
    this.backup,
    this.statistics,
    this.embedded = false,
    this.onResult,
    this.locked = false,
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
  final bool locked;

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
      scrollable: true,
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
  String? _error;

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
      scrollable: true,
      title: const Text('Change wallet passphrase'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!usesWalletPasscode)
            TextField(
              controller: _oldController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Current passphrase',
              ),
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
            decoration: InputDecoration(
              labelText: 'Confirm new passphrase',
              errorText: _error,
              errorMaxLines: 2,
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
          onPressed: () async {
            final oldPassword = usesWalletPasscode
                ? await spendingPrompt(context, 'Authorize password change')
                : _oldController.text;
            if (!context.mounted || oldPassword == null) return;
            final newPassword = _newController.text;
            if (oldPassword.isEmpty ||
                newPassword.isEmpty ||
                newPassword != _confirmController.text) {
              setState(
                () => _error = oldPassword.isEmpty || newPassword.isEmpty
                    ? 'Enter the current and new passphrases.'
                    : 'The new passphrases do not match.',
              );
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
      scrollable: true,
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
          if (widget.requiresPassphrase && !usesWalletPasscode) ...[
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
          onPressed: () async {
            if (_nameController.text != widget.walletName) {
              setState(() => _error = 'Wallet name does not match.');
              return;
            }
            final password = widget.requiresPassphrase && usesWalletPasscode
                ? await spendingPrompt(context, 'Delete wallet')
                : _controller.text;
            if (!context.mounted || password == null) return;
            if (widget.requiresPassphrase && password.isEmpty) {
              setState(() => _error = 'Wallet passphrase is required.');
              return;
            }
            Navigator.pop(
              context,
              _DeleteWalletInput(
                _nameController.text,
                widget.requiresPassphrase ? password : '',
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
        _finish(WalletSettingsResult.updated);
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
        _finish(WalletSettingsResult.updated);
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

  Future<void> _usePasscode() async {
    final current = await showDialog<String>(
      context: context,
      builder: (_) => const BackupPassword(
        title: 'Switch this wallet to a passcode',
        label: 'Current wallet password',
        seedPrompt: true,
      ),
    );
    if (!mounted || current == null) return;
    final access = await WalletAccess.request(
      context,
      'Confirm your wallet passcode',
      setup: true,
    );
    if (!mounted || access == null) return;
    await _updatePassword(
      _ChangePassphraseInput(current, access.credential),
      access: access,
    );
  }

  Future<void> _changePassphrase() async {
    final result = await showDialog<_ChangePassphraseInput>(
      context: context,
      builder: (_) => const _ChangePassphraseDialog(),
    );
    if (!mounted || result == null) return;
    await _updatePassword(result);
  }

  Future<void> _updatePassword(
    _ChangePassphraseInput result, {
    WalletAccess? access,
  }) async {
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
      await access?.options(context, widget.backend);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            access == null
                ? 'Wallet passphrase changed.'
                : 'This wallet now uses your passcode.',
          ),
        ),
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
        _finish(WalletSettingsResult.deleted);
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

  Map<String, dynamic>? _settings;
  String? _loadError;
  bool _initialized = false;
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final session = PreviewScope.of(context);
    if (session == null) {
      _load();
    } else {
      _settings = {
        'canExportSeed': true,
        'spendUnmixed': session.enabled('spendUnmixed/$_name'),
        'spendUnconfirmed': session.enabled('spendUnconfirmed/$_name'),
        'gapLimit': session.read('gapLimit/$_name', '20'),
        'peer': session.read('peer/$_name'),
      };
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final settings = await widget.backend.call('walletSettings', {
        'walletId': widget.walletId,
      });
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _loadError = null;
      });
      if (settings['rescanning'] == true) {
        _timer = Timer(const Duration(seconds: 2), _load);
      }
    } on Object catch (error) {
      if (mounted) setState(() => _loadError = error.toString());
    }
  }

  void _finish(WalletSettingsResult result) {
    if (widget.onResult != null) {
      widget.onResult!(result);
    } else if (!widget.embedded) {
      Navigator.of(context).pop(result);
    }
  }

  Future<void> _save(
    String name, {
    bool? enabled,
    String? value,
    int? count,
  }) async {
    final session = PreviewScope.of(context);
    if (session != null) {
      session.set('$name/$_name', switch (name) {
        'peer' => value ?? '',
        'gapLimit' => count.toString(),
        _ => enabled == true ? 'on' : 'off',
      });
      setState(() {
        _settings![name] = switch (name) {
          'peer' => value ?? '',
          'gapLimit' => count.toString(),
          _ => enabled,
        };
      });
      return;
    }
    setState(() => _isWorking = true);
    try {
      final data = await widget.backend.call('setWalletPreference', {
        'walletId': widget.walletId,
        'name': name,
        'enabled': ?enabled,
        'value': ?value,
        'count': ?count,
      });
      if (!mounted) return;
      setState(() => _settings = data);
      if (name == 'gapLimit') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Address discovery started.')),
        );
        _finish(WalletSettingsResult.updated);
      }
    } on Object catch (error) {
      if (mounted) _notify(error.toString());
    } finally {
      if (mounted) setState(() => _isWorking = false);
    }
  }

  void _notify(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> _confirm(String title, String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: GioLabel(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const GioLabel('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: GioLabel(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _rescan(bool cancel) async {
    final title = cancel ? 'Cancel rescan' : 'Rescan blockchain';
    final action = cancel ? 'Stop' : 'Rescan';
    final message = cancel
        ? 'Stop rescanning this wallet?'
        : 'Rescanning can resolve some balance errors. Checking the entire blockchain for this wallet’s transactions may take some time.';
    if (PreviewScope.of(context) != null) {
      await reviewPreview(context, title, message, action: action);
      return;
    }
    if (!await _confirm(title, message, action) || !mounted || _isWorking) {
      return;
    }
    _timer?.cancel();
    setState(() => _isWorking = true);
    try {
      await widget.backend.call(cancel ? 'cancelRescan' : 'startRescan', {
        'walletId': widget.walletId,
      });
      if (!mounted) return;
      _notify(
        cancel
            ? 'Rescan cancellation requested.'
            : 'Blockchain rescan started.',
      );
      _finish(WalletSettingsResult.updated);
    } on Object catch (error) {
      if (mounted) {
        _notify(error.toString());
        await _load();
      }
    } finally {
      if (mounted) setState(() => _isWorking = false);
    }
  }

  Future<String?> _input({
    required String title,
    required String help,
    required String field,
    required String? Function(String) validate,
    String initial = '',
    String action = 'Confirm',
    bool numeric = false,
  }) {
    var text = initial;
    final form = GlobalKey<FormState>();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: GioLabel(title),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(help),
              const SizedBox(height: 16),
              TextFormField(
                initialValue: initial,
                autofocus: true,
                autocorrect: false,
                keyboardType: numeric
                    ? TextInputType.number
                    : TextInputType.text,
                decoration: InputDecoration(labelText: field, errorMaxLines: 2),
                onChanged: (value) => text = value.trim(),
                validator: (_) => validate(text),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const GioLabel('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(context, text);
            },
            child: GioLabel(action),
          ),
        ],
      ),
    );
  }

  Future<void> _unmixed(bool enabled) async {
    String? confirmation;
    if (enabled) {
      const phrase = 'I am aware of the risks';
      confirmation = await _input(
        title: 'Confirm to allow spending from unmixed accounts',
        help:
            'Spending unmixed funds can link your transactions and reduce your privacy. Type “$phrase” to continue.',
        field: 'Confirmation',
        validate: (text) =>
            text == phrase ? null : 'Type the phrase exactly as shown.',
      );
      if (confirmation == null || !mounted) return;
    }
    await _save('spendUnmixed', enabled: enabled, value: confirmation);
  }

  Future<void> _peer(bool enabled) async {
    String? value;
    if (enabled) {
      value = await _input(
        title: 'Connect to specific peer',
        field: 'IP address or hostname',
        initial: _settings?['peer'] as String? ?? '',
        help:
            'You can include a port. Separate multiple peers with semicolons.',
        validate: (text) => text.isEmpty ? 'Enter a peer address.' : null,
      );
      if (value == null || !mounted) return;
    } else if (!await _confirm(
          'Remove peer',
          'Remove the saved peers and reconnect using automatic discovery?',
          'Remove',
        ) ||
        !mounted) {
      return;
    }
    await _save('peer', enabled: enabled, value: value);
  }

  Future<void> _gapLimit() async {
    final text = await _input(
      title: 'Discover address usage',
      field: 'Gap limit',
      initial: _settings?['gapLimit'] as String? ?? '20',
      help:
          'Search for addresses missed by the default gap limit of 20. Values above 100 can take a long time.',
      numeric: true,
      action: 'Discover address usage',
      validate: (text) {
        final count = int.tryParse(text, radix: 10);
        return count == null || count < 1 || count > 1000
            ? 'Enter a number from 1 to 1000.'
            : null;
      },
    );
    if (text != null && mounted) {
      await _save('gapLimit', count: int.parse(text));
    }
  }

  void _securityInfo() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: const GioLabel('Security tools'),
      content: const Text(
        'Verify a signature against an address and message. Validate an address to check its format and network. Signing a message proves you control an address without sending funds.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const GioLabel('OK'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    final ready = settings != null && _loadError == null && !_isWorking;
    final dcr = widget.asset.toUpperCase() == 'DCR';
    final peer = settings?['peer'] as String? ?? '';
    final private = settings?['privacy'] == true;
    final rescanning = settings?['rescanning'] == true;
    final preview = PreviewScope.of(context) != null;
    final color = Theme.of(context).colorScheme;
    Widget action(String label, VoidCallback? onTap, {String? detail}) =>
        ListTile(
          title: GioLabel(label),
          subtitle: detail == null ? null : Text(detail),
          trailing: const Icon(Icons.chevron_right, size: 19),
          onTap: _isWorking ? null : onTap,
        );
    Widget section(String label, List<Widget> items, {VoidCallback? info}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Card(
            margin: EdgeInsets.zero,
            elevation: 0,
            color: color.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            child: ListTileTheme(
              data: ListTileThemeData(
                minTileHeight: 48,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                titleTextStyle: TextStyle(
                  fontFamily: 'Source Sans 3',
                  fontSize: 16,
                  color: color.onSurface,
                  letterSpacing: 0,
                ),
              ),
              child: Column(
                children: [
                  ListTile(
                    title: Text(
                      translate(context, label),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    trailing: info == null
                        ? null
                        : IconButton(
                            tooltip: 'About security tools',
                            icon: const Icon(Icons.info_outline, size: 20),
                            onPressed: info,
                          ),
                  ),
                  ...items,
                  const SizedBox(height: 4),
                ],
              ),
            ),
          ),
        );
    final content = <Widget>[
      if (_error != null) Text(_error!, style: TextStyle(color: color.error)),
      section('General', [
        if (!widget.watchOnly && usesWalletPasscode)
          action(
            'Switch to wallet passcode',
            _usePasscode,
            detail:
                'For a password-protected wallet. Changes this wallet only.',
          ),
        if (!widget.watchOnly)
          action(
            usesWalletPasscode
                ? 'Set a spending password'
                : 'Spending passphrase',
            _changePassphrase,
          ),
        action(
          'Rename wallet',
          _renameWallet,
          detail: widget.embedded ? null : _name,
        ),
        if (!widget.watchOnly &&
            widget.backup != null &&
            settings?['canExportSeed'] == true)
          action('Export wallet seed', widget.backup),
        if (dcr && !widget.watchOnly) ...[
          GioSwitchTile(
            title: const GioLabel('Allow spending unconfirmed funds'),
            value: settings?['spendUnconfirmed'] == true,
            onChanged: ready
                ? (value) => _save('spendUnconfirmed', enabled: value)
                : null,
          ),
          GioSwitchTile(
            title: const GioLabel('Allow spending from unmixed account'),
            value: settings?['spendUnmixed'] == true,
            onChanged: ready ? _unmixed : null,
          ),
        ],
        GioSwitchTile(
          title: const GioLabel('Connect to specific peer'),
          value: peer.isNotEmpty,
          onChanged: ready && !private && !rescanning ? _peer : null,
        ),
        if (peer.isNotEmpty && !private)
          action(
            'Peer',
            ready && !rescanning ? () => _peer(true) : null,
            detail: peer,
          ),
        if (!widget.watchOnly && !widget.locked)
          OutlinedButton.icon(
            onPressed: _isWorking ? null : _lockWallet,
            icon: const Icon(Icons.lock_outline),
            label: const Text('Lock wallet'),
          ),
        if (_loadError != null)
          ListTile(
            title: Text(_loadError!, style: TextStyle(color: color.error)),
            trailing: TextButton(onPressed: _load, child: const Text('Retry')),
          ),
      ]),
      section('Security tools', [
        for (final tool in [
          MessageTool.verify,
          MessageTool.validate,
          if (!widget.watchOnly) MessageTool.sign,
        ])
          action(
            tool.title,
            () => openPage(
              context,
              MessagePage(
                tool,
                backend: widget.backend,
                walletId: widget.walletId,
              ),
            ),
          ),
      ], info: _securityInfo),
      section('Debug', [
        valueRow('Database type', settings?['database'] as String? ?? '—'),
        action(
          rescanning ? 'Cancel rescan' : 'Rescan blockchain',
          ready ? () => _rescan(rescanning) : null,
        ),
        if (dcr)
          action('Set Gap Limit', ready && !rescanning ? _gapLimit : null),
        action(
          'View Log',
          () => openPage(
            context,
            preview
                ? const LogPage(title: 'Wallet log', log: 'Preview wallet')
                : DiagnosticLogPage(
                    backend: widget.backend,
                    walletId: widget.walletId,
                  ),
          ),
        ),
        action(
          'View Stats',
          () => openPage(
            context,
            preview
                ? widget.statistics ??
                      const PageList('Statistics', [Text('Preview wallet')])
                : WalletStatistics(
                    backend: widget.backend,
                    walletId: widget.walletId,
                  ),
          ),
        ),
      ]),
      section('Danger zone', [
        ListTile(
          key: const ValueKey('delete-wallet'),
          onTap: _isWorking ? null : _deleteWallet,
          textColor: color.error,
          title: const GioLabel('Remove wallet from device'),
          trailing: const Icon(Icons.chevron_right, size: 19),
        ),
      ]),
    ];
    if (!widget.embedded) return PageList('Wallet settings', content);
    return ListView(padding: const EdgeInsets.all(16), children: content);
  }
}

class WalletStatistics extends StatefulWidget {
  const WalletStatistics({
    super.key,
    required this.backend,
    required this.walletId,
  });
  final WalletBackend backend;
  final int walletId;

  @override
  State<WalletStatistics> createState() => _WalletStatisticsState();
}

class _WalletStatisticsState extends State<WalletStatistics> {
  Map<String, dynamic>? _data;
  String? _error;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      final next = await widget.backend.call('walletStats', {
        'walletId': widget.walletId,
      });
      if (!mounted) return;
      setState(() {
        _data = next;
        _error = null;
      });
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      _refreshing = false;
    }
  }

  String _duration(int seconds) {
    final duration = Duration(seconds: seconds);
    return duration.toString().split('.').first;
  }

  @override
  Widget build(BuildContext context) {
    const title = 'Statistics';
    final data = _data;
    if (_error != null) {
      return PageList(title, [
        _ScreenError(message: _error!, onRetry: _refresh),
      ]);
    }
    if (data == null) {
      return PageList(title, const [
        Center(child: CircularProgressIndicator()),
      ]);
    }
    final timestamp = data['timestamp'] as int? ?? 0;
    final blockTime = timestamp <= 0
        ? null
        : DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);
    final bytes = data['bytes'] as int?;
    final uptime = data['uptime'] as int?;
    const version = appVersion;
    const date = String.fromEnvironment('BUILD_DATE');
    final build = date.isEmpty ? version : '$version ($date)';
    return PageList(
      title,
      [
        Group('', [
          valueRow('Build', build),
          valueRow('Peers connected', data['peers']?.toString() ?? '—'),
          valueRow('Uptime', uptime == null ? '—' : _duration(uptime)),
          valueRow('Network', data['network']?.toString() ?? '—'),
          valueRow('Best block', data['height']?.toString() ?? '—'),
          if (blockTime != null) ...[
            ListTile(
              title: const Text('Best block timestamp'),
              subtitle: Text(blockTime.toString().split('.').first),
            ),
            valueRow(
              'Best block age',
              _duration(
                DateTime.now()
                    .difference(blockTime)
                    .inSeconds
                    .clamp(0, 1 << 40),
              ),
            ),
          ],
          ListTile(
            title: const Text('Wallet data directory'),
            subtitle: SelectableText(data['directory']?.toString() ?? '—'),
          ),
          valueRow(
            'Data size',
            bytes == null ? '—' : '${(bytes / 1000000).toStringAsFixed(2)} MB',
          ),
          valueRow('Transactions', data['transactions']?.toString() ?? '—'),
          valueRow('Accounts', data['accounts']?.toString() ?? '—'),
        ]),
      ],
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
    );
  }
}
