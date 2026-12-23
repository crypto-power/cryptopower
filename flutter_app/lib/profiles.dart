part of 'main.dart';

class ProfileAssets extends StatefulWidget {
  const ProfileAssets(this.backend, {super.key, this.home, this.initialAsset});
  final String? initialAsset;
  final WalletBackend backend;
  final WalletHomeScreen? home;
  @override
  State<ProfileAssets> createState() => _ProfileAssetsState();
}

class _ProfileAssetsState extends State<ProfileAssets> {
  late Future<Map<String, dynamic>> data = loadProfiles();

  Future<Map<String, dynamic>> loadProfiles() async {
    final info = await widget.backend.call('profiles');
    final asset = widget.initialAsset;
    if ((asset == 'SOL' || asset == 'TRX') &&
        (info['mainnet'] == true || info['network'] == 'testnet')) {
      final profiles = (info['profiles'] as List).cast<Map>();
      final eligible = profiles
          .where(
            (p) =>
                (widget.home == null ||
                    p['walletId'] == widget.home!.walletId) &&
                p['verified'] == true &&
                !(p['assets'] as List).contains(asset),
          )
          .firstOrNull;
      if (eligible != null) {
        walletId = eligible['walletId'] as int;
        selected.add(asset!);
      }
    }
    return info;
  }

  final selected = <String>{};
  int? walletId;
  bool busy = false;
  String? error;

  Widget setupProfile(bool testnet) {
    final asset = widget.initialAsset;
    final name = asset == null ? null : chainName(asset, testnet: testnet);
    void start({required bool restore}) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => WalletSetupScreen(
            backend: widget.backend,
            profile: true,
            restore: restore,
            requestedProfileAsset: restore ? null : asset,
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: asset == null
                ? const Icon(Icons.account_balance_wallet_outlined, size: 44)
                : AssetBadge(asset, size: 44),
          ),
          const SizedBox(height: 16),
          Text(
            name == null ? 'Set up a multi-asset wallet' : 'Enable $name',
            style: Theme.of(context).textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          const Text(
            'Your existing wallets keep their addresses, balances and recovery phrases.',
          ),
          const SizedBox(height: 12),
          Text(
            'Start a separate wallet with Bitcoin, Litecoin or Decred. Back up its new 24-word phrase, then ${name == null ? "choose the assets to add" : "review and enable $name"}.',
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => start(restore: false),
            child: const Text('Create multi-asset wallet'),
          ),
          const SizedBox(height: 16),
          const Text(
            'Already have a multi-asset wallet? Restore it with its own 24-word phrase. Keep your standalone wallet phrases separate.',
          ),
          TextButton(
            onPressed: () => start(restore: true),
            child: const Text('Restore multi-asset wallet'),
          ),
        ],
      ),
    );
  }

  void finish() {
    final home = widget.home;
    if (home == null) {
      Navigator.of(context).pop();
      return;
    }
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute<void>(builder: (_) => home));
  }

  Future<void> add(
    Map profile,
    bool mainnet,
    List<String>? networks,
    Map<String, bool> tokens,
  ) async {
    final confirm = mainnet && (networks != null || tokens.isNotEmpty);
    if (confirm &&
        !await confirmAction(
          context,
          'Update mainnet assets?',
          'The selected networks will share this profile’s recovery phrase. Mainnet transfers use real funds.',
        )) {
      return;
    }
    if (!mounted) return;
    final pass = await passwordFor(context, 'Unlock ${profile["name"]}');
    if (pass == null || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.backend.call('addProfileAssets', {
        'walletId': profile['walletId'],
        'assets': [
          for (final coin in ['BTC', 'LTC', 'DCR', 'SOL', 'TRX'])
            if (selected.contains(coin)) coin,
          if (networks != null && !(profile['assets'] as List).contains('EVM'))
            'EVM',
        ],
        'evmAssets': ?networks,
        if (tokens.isNotEmpty) 'usdt': tokens,
        'passphrase': pass,
        'confirmMainnet': confirm,
        'sync': true,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result['syncWarning'] as String? ??
                'Assets updated for ${profile["name"]}',
          ),
        ),
      );
      finish();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error = e.toString();
        selected.clear();
        data = widget.backend.call('profiles');
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Add assets')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: FutureBuilder(
            future: data,
            builder: (context, state) {
              if (state.hasError) {
                return TextButton(
                  onPressed: () => setState(() => data = loadProfiles()),
                  child: const Text('Retry loading profiles'),
                );
              }
              if (!state.hasData) return const CircularProgressIndicator();
              final info = state.data!;
              final rows = (info['profiles'] as List).cast<Map>();
              if (rows.isEmpty) {
                return setupProfile(info['network'] == 'testnet');
              }
              final id = walletId ?? widget.home?.walletId;
              final profile =
                  rows.where((p) => p['walletId'] == id).firstOrNull ??
                  rows.first;
              final enabled = profile['assets'] as List;
              final verified = profile['verified'] == true;
              final networks = (info['networks'] as List? ?? []).cast<Map>();
              final previous = (profile['evmAssets'] as List?)?.toSet();
              final active = <String>{...enabled.cast<String>()};
              final ids = <String>[];
              for (final net in networks) {
                final key = net['chainId'].toString();
                ids.add(key);
                for (final token in net['tokens'] as List? ?? []) {
                  ids.add('$key/${token["contract"]}');
                }
              }
              if (enabled.contains('EVM')) {
                active.addAll(
                  ids.where((id) => previous?.contains(id) ?? true),
                );
              }
              for (final coin in ['SOL', 'TRX']) {
                if (enabled.contains(coin) && profile['usdt']?[coin] != false) {
                  active.add('$coin/USDT');
                }
              }
              bool on(String id) =>
                  active.contains(id) != selected.contains(id);
              void change(String id, bool value) {
                if (active.contains(id) == value) {
                  selected.remove(id);
                } else {
                  selected.add(id);
                }
              }

              Widget tile(
                String id,
                String title,
                String subtitle,
                String symbol, {
                int? chainId,
                bool locked = false,
              }) {
                return Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  elevation: 0,
                  color: Theme.of(context).colorScheme.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: SwitchListTile(
                    key: ValueKey(id),
                    secondary: const {'BTC', 'LTC', 'DCR'}.contains(symbol)
                        ? Image.asset(_assetLogo(symbol), width: 32)
                        : AssetBadge(symbol, chainId: chainId, size: 32),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    visualDensity: VisualDensity.compact,
                    title: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Text(
                      subtitle,
                      style: const TextStyle(fontSize: 13),
                    ),
                    value: on(id),
                    onChanged: busy || !verified || locked
                        ? null
                        : (value) => setState(() {
                            change(id, value);
                            if (value && id.contains('/')) {
                              change(id.split('/').first, true);
                            }
                            if (!value) {
                              for (final child in ids.where(
                                (key) => key.startsWith('$id/'),
                              )) {
                                change(child, false);
                              }
                              if (id == 'SOL' || id == 'TRX') {
                                change('$id/USDT', false);
                              }
                            }
                          }),
                  ),
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                      children: [
                        DropdownButtonFormField<int>(
                          initialValue: profile['walletId'] as int,
                          decoration: const InputDecoration(
                            labelText: 'Wallet profile',
                          ),
                          items: [
                            for (final row in rows)
                              DropdownMenuItem(
                                value: row['walletId'] as int,
                                child: Text(row['name'] as String),
                              ),
                          ],
                          onChanged: busy
                              ? null
                              : (value) => setState(() {
                                  walletId = value;
                                  selected.clear();
                                  error = null;
                                }),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          verified
                              ? 'Choose assets for this recovery phrase. Tokens also enable their network for fees. Switching off a token or network hides it without deleting funds.'
                              : 'Back up this profile in Wallets before adding more assets.',
                        ),
                        const SizedBox(height: 12),
                        for (final coin in {
                          'BTC': 'Bitcoin',
                          'LTC': 'Litecoin',
                          'DCR': 'Decred',
                          for (final id in ['SOL', 'TRX'])
                            if (info['mainnet'] == true ||
                                info['network'] == 'testnet')
                              id: chainName(
                                id,
                                testnet: info['network'] == 'testnet',
                              ),
                        }.entries) ...[
                          tile(
                            coin.key,
                            coin.value,
                            coin.key,
                            coin.key,
                            locked: enabled.contains(coin.key),
                          ),
                          if (coin.key == 'SOL' || coin.key == 'TRX')
                            tile(
                              '${coin.key}/USDT',
                              'USDT',
                              '${coin.value} · ${coin.key == "SOL" ? "SPL" : "TRC-20"}',
                              'USDT',
                            ),
                        ],
                        if (profile['evmUnavailable'] == true)
                          const Text(
                            'EVM account unavailable. Keep the original files and check your backup.',
                          )
                        else
                          for (final net in networks) ...[
                            tile(
                              '${net["chainId"]}',
                              net['name'],
                              net['symbol'],
                              net['symbol'],
                              chainId: net['chainId'],
                            ),
                            for (final token in net['tokens'] as List? ?? [])
                              tile(
                                '${net["chainId"]}/${token["contract"]}',
                                token['symbol'],
                                net['name'],
                                token['symbol'],
                              ),
                          ],
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (error != null)
                          Text(
                            error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        FilledButton(
                          onPressed: busy || selected.isEmpty
                              ? null
                              : () => add(
                                  profile,
                                  info['mainnet'] == true,
                                  ids.any(selected.contains)
                                      ? ids.where(on).toList()
                                      : null,
                                  {
                                    for (final coin in ['SOL', 'TRX'])
                                      if (selected.contains(coin) ||
                                          selected.contains('$coin/USDT'))
                                        coin: on('$coin/USDT'),
                                  },
                                ),
                          child: Text(
                            busy
                                ? 'Saving…'
                                : selected.any(active.contains)
                                ? 'Save changes'
                                : 'Add selected assets',
                          ),
                        ),
                        TextButton(
                          onPressed: busy ? null : finish,
                          child: const Text('Done'),
                        ),
                      ],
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
