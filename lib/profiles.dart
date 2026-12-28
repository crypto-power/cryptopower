part of 'main.dart';

class ProfileAssets extends StatefulWidget {
  const ProfileAssets(
    this.backend, {
    super.key,
    this.home,
    this.initialAsset,
    this.newProfile = false,
    this.restore = false,
  });
  final bool newProfile, restore;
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
    final profiles = (info['profiles'] as List).cast<Map>();
    if (asset != null) {
      final eligible = profiles
          .where(
            (p) =>
                (widget.home == null ||
                    p['walletId'] == widget.home!.walletId) &&
                p['verified'] == true &&
                !(p['assets'] as List).contains(asset) &&
                !(p['evmAssets'] as List? ?? []).contains(asset),
          )
          .firstOrNull;
      if (eligible != null) walletId = eligible['walletId'] as int;
      if (profiles.isEmpty || eligible != null || widget.newProfile) {
        selected.add(asset);
      }
    }
    return info;
  }

  final selected = <String>{};
  int? walletId;
  late bool newProfile = widget.newProfile;
  late bool restoring = widget.restore;
  bool busy = false;
  bool instant = false;
  String? error;

  Future<void> startProfile(
    Map<String, Object?> choices,
    bool mainnet,
    bool restore,
  ) async {
    if (mainnet &&
        !await confirmAction(
          context,
          'Enable selected assets?',
          'Only the selected assets will be enabled on mainnet. They share one recovery phrase. Mainnet transfers use real funds.',
        )) {
      return;
    }
    if (!mounted) return;
    final previous = (await data)['profiles'] as List;
    if (!mounted) return;
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => WalletSetupScreen(
          backend: widget.backend,
          profile: true,
          restore: restore,
          profileChoices: {...choices, 'confirmMainnet': mainnet},
        ),
      ),
    );
    if (!mounted) return;
    if (done == true) {
      finish();
      return;
    }
    setState(() {
      data = widget.backend.call('profiles').then((info) {
        final added = (info['profiles'] as List)
            .cast<Map>()
            .where(
              (row) => !previous.any((p) => p['walletId'] == row['walletId']),
            )
            .firstOrNull;
        if (added != null) {
          newProfile = false;
          walletId = added['walletId'] as int;
          if (added['verified'] == true) selected.clear();
        }
        return info;
      });
    });
  }

  Future<void> resumeBackup(int id) async {
    final nav = Navigator.of(context);
    await nav.push<void>(
      MaterialPageRoute(
        builder: (_) => SeedBackupScreen(
          backend: widget.backend,
          walletId: id,
          successLabel: 'Choose assets',
          onDone: () => nav.pop(),
        ),
      ),
    );
    if (mounted) {
      setState(() {
        data = widget.backend.call('profiles');
      });
    }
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
    final enabled = profile['assets'] as List;
    final hide = [
      for (final coin in ['SOL', 'TRX'])
        if (selected.contains(coin) && enabled.contains(coin)) coin,
    ];
    final choices = <String, Object?>{
      if (hide.isNotEmpty) 'hideChains': hide,
      'assets': [
        for (final coin in ['BTC', 'LTC', 'DCR', 'SOL', 'TRX'])
          if (selected.contains(coin) && !enabled.contains(coin)) coin,
        if (networks != null && !(profile['assets'] as List).contains('EVM'))
          'EVM',
      ],
      'evmAssets': ?networks,
      if (tokens.isNotEmpty) 'usdt': tokens,
      'sync': true,
      if (instant && selected.any(const {'BTC', 'LTC', 'DCR'}.contains))
        'instant': true,
    };
    if (profile['walletId'] == null) {
      return startProfile(choices, mainnet, restoring);
    }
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
        ...choices,
        'passphrase': pass,
        'confirmMainnet': confirm,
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
              final creating = rows.isEmpty || newProfile;
              final standalone = (info['standalone'] as List? ?? []).toSet();
              final id = walletId ?? widget.home?.walletId;
              final profile = creating
                  ? <String, dynamic>{'assets': <String>[], 'verified': true}
                  : rows.where((p) => p['walletId'] == id).firstOrNull ??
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
                        if (!creating)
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
                        if (creating) ...[
                          Text(
                            restoring
                                ? 'Choose assets to restore'
                                : 'Choose your assets',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            restoring
                                ? 'Use your multi-asset wallet’s 24-word phrase. Only selected assets will be restored.'
                                : 'One new 24-word phrase will protect the assets you select. Your existing wallets and their recovery phrases stay separate.',
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Selecting a token also enables its network for fees.',
                          ),
                        ] else ...[
                          const SizedBox(height: 16),
                          Text(
                            !verified && (profile['walletId'] as int) < 0
                                ? 'Finish backing up this phrase to enable assets.'
                                : verified
                                ? 'Choose assets for this recovery phrase. Tokens also enable their network for fees. Switching off a token or network hides it without deleting funds.'
                                : 'Back up this profile in Wallets before adding more assets.',
                          ),
                          if (!verified && (profile['walletId'] as int) < 0)
                            FilledButton(
                              onPressed: () =>
                                  resumeBackup(profile['walletId']),
                              child: const Text('Finish backup'),
                            ),
                        ],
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
                            standalone.contains(coin.key) &&
                                    !enabled.contains(coin.key)
                                ? 'Already in Wallets · Add another'
                                : coin.key,
                            coin.key,
                            locked:
                                enabled.contains(coin.key) &&
                                const {'BTC', 'LTC', 'DCR'}.contains(coin.key),
                          ),
                          if (coin.key == 'SOL' || coin.key == 'TRX')
                            tile(
                              '${coin.key}/USDT',
                              'USDT',
                              '${coin.value} · ${coin.key == "SOL" ? "SPL" : "TRC-20"}',
                              'USDT',
                            ),
                        ],
                        if (info['mainnet'] == true &&
                            selected.any(const {'BTC', 'LTC', 'DCR'}.contains))
                          _WalletMode(
                            instant: instant,
                            onChanged: busy
                                ? null
                                : (v) => setState(() => instant = v),
                          ),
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
                          onPressed: busy || !verified || selected.isEmpty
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
                                : creating
                                ? (restoring
                                      ? 'Restore selected assets'
                                      : 'Continue (${selected.length})')
                                : selected.any(active.contains)
                                ? 'Save changes'
                                : 'Add selected assets',
                          ),
                        ),
                        if (creating)
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => setState(() => restoring = !restoring),
                            child: Text(
                              restoring
                                  ? 'Create multi-asset wallet'
                                  : 'Restore multi-asset wallet',
                            ),
                          )
                        else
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
