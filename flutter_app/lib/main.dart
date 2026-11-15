import 'package:flutter/material.dart';

import 'backend/wallet_backend.dart';

const _pageBackground = Color(0xFFF4F6F9);
const _navy = Color(0xFF091440);
const _primary = Color(0xFF2970FF);

void main() {
  runApp(CryptopowerApp());
}

class CryptopowerApp extends StatelessWidget {
  CryptopowerApp({super.key, WalletBackend? backend})
    : backend = backend ?? WalletBackend.platform();

  final WalletBackend backend;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Cryptopower',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: _primary,
          surface: _pageBackground,
        ),
        scaffoldBackgroundColor: _pageBackground,
        appBarTheme: const AppBarTheme(
          backgroundColor: _pageBackground,
          foregroundColor: _navy,
          elevation: 0,
        ),
        useMaterial3: true,
      ),
      home: WelcomeScreen(backend: backend),
    );
  }
}

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, required this.backend});

  final WalletBackend backend;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  String _network = 'Connecting…';
  String? _backendError;

  @override
  void initState() {
    super.initState();
    _initializeBackend();
  }

  @override
  void dispose() {
    widget.backend.close();
    super.dispose();
  }

  Future<void> _initializeBackend() async {
    try {
      final status = await widget.backend.initialize('mainnet');
      if (!mounted) return;
      setState(() {
        final network = status['network'] as String?;
        _network = network == null || network.isEmpty
            ? 'Mainnet'
            : '${network[0].toUpperCase()}${network.substring(1)}';
        _backendError = null;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _network = 'Mainnet';
        _backendError = error.toString();
      });
    }
  }

  Future<void> _showWalletOptions(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Add wallet',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: _navy,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              for (final action in const [
                'Create a new wallet',
                'Restore an existing wallet',
                'Import a watch-only wallet',
              ])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(action),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => WalletSetupScreen(
                          backend: widget.backend,
                          restore: action == 'Restore an existing wallet',
                          watchOnly: action == 'Import a watch-only wallet',
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          onPressed: () => Navigator.maybePop(context),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - 36,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 120,
                          height: 120,
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x26000000),
                                blurRadius: 4,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.asset(
                              'assets/appicon.png',
                              semanticLabel: 'Cryptopower logo',
                            ),
                          ),
                        ),
                        const SizedBox(height: 36),
                        Text(
                          'CRYPTOPOWER',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineMedium
                              ?.copyWith(
                                color: _navy,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.2,
                              ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _network,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                color: _navy,
                                fontWeight: FontWeight.w500,
                              ),
                        ),
                        if (_backendError != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            'Wallet backend unavailable: $_backendError',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                        const SizedBox(height: 24),
                        Text(
                          'Welcome to Cryptopower Wallet.',
                          textAlign: TextAlign.center,
                          style: Theme.of(
                            context,
                          ).textTheme.titleMedium?.copyWith(color: _navy),
                        ),
                        const SizedBox(height: 36),
                        SizedBox(
                          width: double.infinity,
                          height: 52,
                          child: FilledButton(
                            onPressed: () => _showWalletOptions(context),
                            child: const Text('Add Wallet'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class WalletSetupScreen extends StatefulWidget {
  const WalletSetupScreen({
    super.key,
    required this.backend,
    this.restore = false,
    this.watchOnly = false,
  });

  final WalletBackend backend;
  final bool restore;
  final bool watchOnly;

  @override
  State<WalletSetupScreen> createState() => _WalletSetupScreenState();
}

class _WalletSetupScreenState extends State<WalletSetupScreen> {
  final _nameController = TextEditingController();
  final _passphraseController = TextEditingController();
  final _confirmationController = TextEditingController();
  final _seedController = TextEditingController();
  final _xpubController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  String _asset = 'DCR';
  int _seedWordCount = 12;
  bool _submitting = false;
  Map<String, dynamic>? _createdWallet;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _passphraseController.dispose();
    _confirmationController.dispose();
    _seedController.dispose();
    _xpubController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final params = <String, Object?>{
        'asset': _asset,
        'name': _nameController.text.trim(),
      };
      if (widget.watchOnly) {
        params['extendedPublicKey'] = _xpubController.text.trim();
      } else {
        params['passphrase'] = _passphraseController.text;
        params['seedWordCount'] = widget.restore
            ? _seedController.text.trim().split(RegExp(r'\s+')).length
            : _seedWordCount;
      }
      final wallet = await widget.backend.call(
        widget.watchOnly
            ? 'importWatchOnly'
            : widget.restore
            ? 'restoreWallet'
            : 'createWallet',
        widget.restore
            ? {...params, 'seed': _seedController.text.trim()}
            : params,
      );
      if (!mounted) return;

      if (widget.restore || widget.watchOnly) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => WalletHomeScreen(
              name: wallet['name'] as String? ?? _nameController.text.trim(),
              asset: wallet['asset'] as String? ?? _asset,
            ),
          ),
        );
        return;
      }

      _createdWallet = wallet;
      await _showRecoveryPhrase();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _submitting = false;
      });
    }
  }

  Future<void> _showRecoveryPhrase() async {
    final wallet = _createdWallet;
    if (wallet == null) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final seedResponse = await widget.backend.call('getSeed', {
        'walletId': wallet['id'],
        'passphrase': _passphraseController.text,
      });
      if (!mounted) return;
      final seed = seedResponse['value'] as String?;
      if (seed == null || seed.trim().isEmpty) {
        throw const WalletBackendException(
          'Wallet was created but the recovery phrase could not be retrieved.',
        );
      }
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => SeedBackupScreen(
            name: wallet['name'] as String? ?? _nameController.text.trim(),
            asset: wallet['asset'] as String? ?? _asset,
            seed: seed,
          ),
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.watchOnly
        ? 'Import watch-only wallet'
        : widget.restore
        ? 'Restore wallet'
        : 'Create wallet';
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: _createdWallet == null
            ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Form(
                    key: _formKey,
                    child: ListView(
                      padding: const EdgeInsets.all(24),
                      children: [
                        DropdownButtonFormField<String>(
                          key: const ValueKey('wallet-asset'),
                          initialValue: _asset,
                          decoration: const InputDecoration(labelText: 'Asset'),
                          items: const [
                            DropdownMenuItem(
                              value: 'DCR',
                              child: Text('Decred (DCR)'),
                            ),
                            DropdownMenuItem(
                              value: 'BTC',
                              child: Text('Bitcoin (BTC)'),
                            ),
                            DropdownMenuItem(
                              value: 'LTC',
                              child: Text('Litecoin (LTC)'),
                            ),
                          ],
                          onChanged: _submitting
                              ? null
                              : (value) {
                                  if (value != null) {
                                    setState(() => _asset = value);
                                  }
                                },
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          key: const ValueKey('wallet-name'),
                          controller: _nameController,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            labelText: 'Wallet name',
                          ),
                          validator: (value) =>
                              value == null || value.trim().isEmpty
                              ? 'Enter a wallet name.'
                              : null,
                        ),
                        if (widget.restore) ...[
                          const SizedBox(height: 16),
                          TextFormField(
                            key: const ValueKey('wallet-seed'),
                            controller: _seedController,
                            minLines: 3,
                            maxLines: 5,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: const InputDecoration(
                              labelText: 'Recovery phrase',
                              alignLabelWithHint: true,
                            ),
                            validator: (value) =>
                                value == null ||
                                    !const {12, 24, 33}.contains(
                                      value.trim().split(RegExp(r'\s+')).length,
                                    )
                                ? 'Enter the recovery phrase.'
                                : null,
                          ),
                        ],
                        if (widget.watchOnly) ...[
                          const SizedBox(height: 16),
                          TextFormField(
                            key: const ValueKey('wallet-xpub'),
                            controller: _xpubController,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: const InputDecoration(
                              labelText: 'Extended public key',
                            ),
                            validator: (value) =>
                                value == null || value.trim().isEmpty
                                ? 'Enter an extended public key.'
                                : null,
                          ),
                        ],
                        if (!widget.restore && !widget.watchOnly) ...[
                          const SizedBox(height: 16),
                          DropdownButtonFormField<int>(
                            key: const ValueKey('wallet-seed-length'),
                            initialValue: _seedWordCount,
                            decoration: const InputDecoration(
                              labelText: 'Recovery phrase length',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 12,
                                child: Text('12 words'),
                              ),
                              DropdownMenuItem(
                                value: 24,
                                child: Text('24 words'),
                              ),
                              DropdownMenuItem(
                                value: 33,
                                child: Text('33 words'),
                              ),
                            ],
                            onChanged: _submitting
                                ? null
                                : (value) {
                                    if (value != null) {
                                      setState(() => _seedWordCount = value);
                                    }
                                  },
                          ),
                        ],
                        const SizedBox(height: 16),
                        if (!widget.watchOnly) ...[
                          TextFormField(
                            key: const ValueKey('wallet-passphrase'),
                            controller: _passphraseController,
                            obscureText: true,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: const InputDecoration(
                              labelText: 'Spending passphrase',
                            ),
                            validator: (value) => value == null || value.isEmpty
                                ? 'Enter a spending passphrase.'
                                : null,
                          ),
                        ],
                        if (!widget.restore && !widget.watchOnly) ...[
                          const SizedBox(height: 16),
                          TextFormField(
                            key: const ValueKey('wallet-passphrase-confirm'),
                            controller: _confirmationController,
                            obscureText: true,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: const InputDecoration(
                              labelText: 'Confirm spending passphrase',
                            ),
                            validator: (value) =>
                                value != _passphraseController.text
                                ? 'Passphrases do not match.'
                                : null,
                          ),
                        ],
                        if (_error != null) ...[
                          const SizedBox(height: 16),
                          Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                        const SizedBox(height: 24),
                        FilledButton(
                          onPressed: _submitting ? null : _submit,
                          child: _submitting
                              ? const SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(
                                  widget.watchOnly
                                      ? 'Import wallet'
                                      : widget.restore
                                      ? 'Restore wallet'
                                      : 'Continue',
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: ListView(
                    padding: const EdgeInsets.all(24),
                    shrinkWrap: true,
                    children: [
                      Text(
                        'Wallet created',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'The wallet was created. Retrieve and back up its '
                        'recovery phrase before continuing.',
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 16),
                        Text(
                          _error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: _submitting ? null : _showRecoveryPhrase,
                        child: _submitting
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Show recovery phrase'),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

class SeedBackupScreen extends StatefulWidget {
  const SeedBackupScreen({
    super.key,
    required this.name,
    required this.asset,
    required this.seed,
  });

  final String name;
  final String asset;
  final String seed;

  @override
  State<SeedBackupScreen> createState() => _SeedBackupScreenState();
}

class _SeedBackupScreenState extends State<SeedBackupScreen> {
  bool _backedUp = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Back up recovery phrase')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text(
                  'Write down these words and keep them somewhere safe. '
                  'Anyone with this phrase can access your wallet.',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                const SizedBox(height: 24),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFD8DEE8)),
                  ),
                  child: SelectableText(
                    widget.seed,
                    key: const ValueKey('recovery-phrase'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: _navy,
                      height: 1.8,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _backedUp,
                  onChanged: (value) =>
                      setState(() => _backedUp = value ?? false),
                  title: const Text('I have written down my recovery phrase.'),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _backedUp
                      ? () => Navigator.of(context).pushReplacement(
                          MaterialPageRoute<void>(
                            builder: (_) => WalletHomeScreen(
                              name: widget.name,
                              asset: widget.asset,
                            ),
                          ),
                        )
                      : null,
                  child: const Text('Continue to wallet'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class WalletHomeScreen extends StatelessWidget {
  const WalletHomeScreen({super.key, required this.name, required this.asset});

  final String name;
  final String asset;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Wallet')),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(name, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text(asset),
          ],
        ),
      ),
    );
  }
}
