part of 'main.dart';

class _WalletList extends StatefulWidget {
  const _WalletList(this.home, this.overview, this.details);
  final WalletHomeScreen home;
  final Map<String, dynamic> overview;
  final Widget details;
  @override
  State<_WalletList> createState() => _WalletListState();
}

class _WalletListState extends State<_WalletList> {
  bool details = false;
  late Future<Map<String, dynamic>> status = widget.home.backend.call('status');
  void reload() {
    if (mounted) setState(() => status = widget.home.backend.call('status'));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: status,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Center(
          child: OutlinedButton(
            onPressed: reload,
            child: const Text('Try again'),
          ),
        );
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      if (details) {
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (popped, result) {
            if (!popped) setState(() => details = false);
          },
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: BackButton(
                  onPressed: () => setState(() => details = false),
                ),
              ),
              Expanded(child: widget.details),
            ],
          ),
        );
      }
      final wallets = (snapshot.data!['wallets'] as List).cast<Map>();
      final home = widget.home;
      final current = {
        ...widget.overview,
        'id': home.walletId,
        'asset': home.asset,
        'name': widget.overview['name'] ?? home.name,
      };
      final all = [current, ...wallets.where((w) => w['id'] != home.walletId)];
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final (ticker, name, image) in const [
            ('DCR', 'Decred', 'logo_dcr_blue'),
            ('BTC', 'Bitcoin', 'go_logo_btc'),
            ('LTC', 'Litecoin', 'go_logo_ltc'),
          ])
            Group(name, [
              for (final item in all.where((w) => w['asset'] == ticker))
                ListTile(
                  leading: Image.asset(
                    'assets/$image.png',
                    width: 32,
                    height: 32,
                  ),
                  title: Text(item['name'] as String),
                  subtitle: Text(
                    [
                      if (item['watchOnly'] == true) 'Watch-only',
                      if (item['locked'] == true)
                        'Locked'
                      else if (item['opened'] == false)
                        'Closed'
                      else if (item['synced'] == true)
                        'Synced'
                      else if (item['syncing'] == true)
                        'Syncing'
                      else
                        ticker,
                    ].join(' · '),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    if (item['id'] == home.walletId) {
                      setState(() => details = true);
                      return;
                    } else {
                      await _openWallet(
                        context,
                        home.backend,
                        Map<String, dynamic>.from(item),
                      );
                    }
                    reload();
                  },
                ),
              ListTile(
                leading: const Icon(Icons.add, color: _primary),
                title: const Text(
                  'Add wallet',
                  style: TextStyle(color: _primary),
                ),
                onTap: () async {
                  await openPage(
                    context,
                    WalletSelectionScreen(
                      backend: home.backend,
                      initialAsset: ticker,
                    ),
                  );
                  reload();
                },
              ),
            ]),
        ],
      );
    },
  );
}

class _RecentTransactions extends StatefulWidget {
  const _RecentTransactions(this.home, {super.key});
  final WalletHomeScreen home;
  @override
  State<_RecentTransactions> createState() => _RecentTransactionsState();
}

class _RecentTransactionsState extends State<_RecentTransactions> {
  late final data = widget.home.backend.call('transactions', {
    'walletId': widget.home.walletId,
    'limit': 3,
    'offset': 0,
    'newestFirst': true,
  });
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: data,
    builder: (context, snapshot) {
      if (snapshot.hasError) return const Text('Could not load transactions.');
      if (!snapshot.hasData) return const LinearProgressIndicator();
      final transactions = snapshot.data!['transactions'] as List;
      if (transactions.isEmpty) {
        return const Center(child: Text('No transactions'));
      }
      return Column(
        children: [
          for (final item in transactions.take(3))
            _TransactionTile(
              transaction: Map<String, dynamic>.from(item),
              asset: widget.home.asset,
              backend: widget.home.backend,
              walletId: widget.home.walletId,
            ),
        ],
      );
    },
  );
}

Future<void> _openWallet(
  BuildContext context,
  WalletBackend backend,
  Map<String, dynamic> wallet,
) async {
  final opened = await Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      builder: (_) => WalletUnlockScreen(
        backend: backend,
        walletId: wallet['id'] as int,
        name: wallet['name'] as String? ?? 'Wallet',
        asset: wallet['asset'] as String? ?? '',
        watchOnly: wallet['watchOnly'] as bool? ?? false,
        requiresPassphrase:
            wallet['watchOnly'] != true &&
            (wallet['opened'] != true || wallet['locked'] == true),
      ),
    ),
  );
  if (!context.mounted || opened != true) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => WalletHomeScreen(
        backend: backend,
        walletId: wallet['id'] as int,
        name: wallet['name'] as String? ?? 'Wallet',
        asset: wallet['asset'] as String? ?? '',
      ),
    ),
  );
}
