part of 'main.dart';

class ProfileAssets extends StatefulWidget {
  const ProfileAssets(this.backend, {super.key, this.home});
  final WalletBackend backend;
  final WalletHomeScreen? home;
  @override
  State<ProfileAssets> createState() => _ProfileAssetsState();
}

class _ProfileAssetsState extends State<ProfileAssets> {
  late Future<Map<String, dynamic>> data = widget.backend.call('profiles');
  final selected = <String>{};
  int? walletId;
  bool busy = false;
  String? error;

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

  Future<void> add(Map profile, bool mainnet) async {
    final confirm = mainnet && selected.contains('EVM');
    if (confirm &&
        !await confirmAction(
          context,
          'Enable mainnet EVM accounts?',
          'Ethereum, BNB Smart Chain and the other supported EVM networks will share this profile’s recovery phrase.',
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
        'assets': selected.toList(),
        'passphrase': pass,
        'confirmMainnet': confirm,
        'sync': true,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result['syncWarning'] as String? ??
                'Assets added to ${profile["name"]}',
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
                  onPressed: () =>
                      setState(() => data = widget.backend.call('profiles')),
                  child: const Text('Retry loading profiles'),
                );
              }
              if (!state.hasData) return const CircularProgressIndicator();
              final info = state.data!;
              final rows = (info['profiles'] as List).cast<Map>();
              if (rows.isEmpty) {
                return const Text('Create a multi-asset wallet first.');
              }
              final id = walletId ?? widget.home?.walletId;
              final profile =
                  rows.where((p) => p['walletId'] == id).firstOrNull ??
                  rows.first;
              final enabled = profile['assets'] as List;
              final verified = profile['verified'] == true;
              return ListView(
                padding: const EdgeInsets.all(20),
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
                        ? 'These assets share one recovery phrase. Adding an asset starts discovery when network access is available.'
                        : 'Back up this profile in Wallets before adding more assets.',
                  ),
                  for (final symbol in [
                    'BTC',
                    'LTC',
                    'DCR',
                    if (info['evm'] == true) 'EVM',
                  ])
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(switch (symbol) {
                        'BTC' => 'Bitcoin',
                        'LTC' => 'Litecoin',
                        'DCR' => 'Decred',
                        _ => 'EVM networks and tokens',
                      }),
                      subtitle: Text(
                        symbol == 'EVM' && profile['evmUnavailable'] == true
                            ? 'Unavailable. Keep the original files and check your backup.'
                            : enabled.contains(symbol)
                            ? 'Enabled'
                            : symbol == 'EVM'
                            ? 'Ethereum, BNB Smart Chain and more'
                            : symbol,
                      ),
                      value:
                          enabled.contains(symbol) || selected.contains(symbol),
                      onChanged: busy || !verified || enabled.contains(symbol)
                          ? null
                          : (checked) => setState(() {
                              if (checked == true) {
                                selected.add(symbol);
                              } else {
                                selected.remove(symbol);
                              }
                            }),
                    ),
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
                        : () => add(profile, info['mainnet'] == true),
                    child: Text(
                      busy ? 'Adding assets…' : 'Add selected assets',
                    ),
                  ),
                  TextButton(
                    onPressed: busy ? null : finish,
                    child: const Text('Done'),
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
