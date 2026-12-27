part of 'main.dart';

class _WalletList extends StatefulWidget {
  const _WalletList(
    this.home,
    this.wallets,
    this.portfolio,
    this.quotes,
    this.ratesEnabled,
    this.balanceRevision,
    this.hidden,
    this.details,
    this.refresh,
  );
  final WalletHomeScreen home;
  final List<Map<String, dynamic>> wallets;
  final _Portfolio portfolio;
  final Map<String, ({String price, String change})> quotes;
  final bool ratesEnabled;
  final int? balanceRevision;
  final bool hidden;
  final VoidCallback details;
  final Future<void> Function() refresh;

  @override
  State<_WalletList> createState() => _WalletListState();
}

class _WalletListState extends State<_WalletList> {
  String? expanded;
  late Future<Map<String, dynamic>> status = widget.home.backend.call('status');

  @override
  void didUpdateWidget(_WalletList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.balanceRevision != widget.balanceRevision) {
      status = widget.home.backend.call('status');
    }
  }

  Future<void> reload() async {
    if (!mounted) return;
    setState(() {
      status = widget.home.backend.call('status');
    });
    await widget.refresh();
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
      final home = widget.home;
      final colors = Theme.of(context).colorScheme;
      final all = <int, Map<String, dynamic>>{
        for (final w in snapshot.data!['wallets'] as List? ?? [])
          w['id'] as int: Map<String, dynamic>.from(w as Map),
        for (final w in widget.wallets) w['id'] as int: w,
      };

      Widget amounts(String? amount, String? usd) => Expanded(
        child: FittedBox(
          alignment: Alignment.centerRight,
          fit: BoxFit.scaleDown,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                widget.hidden ? '••••' : amount ?? 'Locked',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 16,
                ),
              ),
              if (usd != null)
                Text(
                  widget.hidden ? '••••' : usd,
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
            ],
          ),
        ),
      );

      Widget group(String ticker, String label) {
        final wallets = all.values.where((w) => w['asset'] == ticker).toList();
        final single = wallets.length == 1;
        final open = !single && expanded == ticker;
        Future<void> select(Map<String, dynamic> w) async {
          if (w['id'] == home.walletId) {
            if (w['opened'] != true) {
              if (!await _ensureOpen(context, home.backend, w) || !mounted) {
                return;
              }
              await reload();
              if (!mounted) return;
            }
            widget.details();
          } else {
            await _openWallet(context, home.backend, w);
            if (mounted) await reload();
          }
        }

        Future<void> addWallet() async {
          await openPage(
            context,
            WalletSelectionScreen(
              backend: home.backend,
              initialAsset: ticker,
              existingWallets: true,
            ),
          );
          if (mounted) await reload();
        }

        final total = widget.portfolio.amounts.containsKey(ticker);
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Column(
            children: [
              Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: single
                      ? () => select(wallets.single)
                      : () => setState(() => expanded = open ? null : ticker),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    child: Row(
                      children: [
                        Image.asset(_assetLogo(ticker), width: 32),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                label,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                              Text(
                                single && wallets.single['instant'] == true
                                    ? '$ticker · Instant'
                                    : single &&
                                          wallets.single['watchOnly'] == true
                                    ? '$ticker · Watch-only'
                                    : ticker,
                                style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (single && wallets.single['locked'] == true)
                          const Icon(Icons.lock_outline, size: 15),
                        amounts(
                          total
                              ? widget.portfolio.amount(ticker)
                              : wallets.any((w) => w['instant'] == true)
                              ? 'Refresh'
                              : wallets.isEmpty
                              ? '0 $ticker'
                              : null,
                          total
                              ? _usd(widget.portfolio.values[ticker])
                              : wallets.isEmpty
                              ? _usd(0)
                              : null,
                        ),
                        WalletActionSlot(
                          child: single
                              ? IconButton(
                                  tooltip: 'Add $ticker wallet',
                                  onPressed: addWallet,
                                  icon: const Icon(Icons.add, size: 20),
                                )
                              : Icon(
                                  open
                                      ? Icons.keyboard_arrow_up
                                      : Icons.keyboard_arrow_down,
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (open) ...[
                for (final w in wallets)
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => select(w),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    w['name'] ?? 'Wallet',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Wrap(
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    spacing: 5,
                                    children: [
                                      if (w['synced'] == true)
                                        const Icon(
                                          Icons.check_circle,
                                          color: Color(0xff63bd59),
                                          size: 16,
                                        )
                                      else if (w['syncing'] == true)
                                        const Icon(
                                          Icons.sync,
                                          color: Color(0xff63bd59),
                                          size: 16,
                                        ),
                                      Text(
                                        w['instant'] == true
                                            ? 'Instant'
                                            : w['synced'] == true
                                            ? 'Synced'
                                            : w['syncing'] == true
                                            ? 'Syncing'
                                            : w['opened'] == false
                                            ? 'Closed'
                                            : 'Offline',
                                      ),
                                      if (w['watchOnly'] == true)
                                        const Text('Watch-only'),
                                      if (w['locked'] == true)
                                        const Icon(
                                          Icons.lock_outline,
                                          size: 15,
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            amounts(
                              w['instant'] == true && w['total'] == ''
                                  ? 'Refresh'
                                  : w['total'] == null
                                  ? null
                                  : formatWalletAmount(w['total'], ticker),
                              w['total'] == null
                                  ? null
                                  : _usd(
                                      _walletUsd(
                                        w['total'],
                                        widget.quotes[ticker]?.price,
                                      ),
                                    ),
                            ),
                            const WalletActionSlot(),
                          ],
                        ),
                      ),
                    ),
                  ),
                TextButton.icon(
                  onPressed: addWallet,
                  icon: const Icon(Icons.add),
                  label: const GioLabel('Add wallet'),
                ),
              ],
            ],
          ),
        );
      }

      Future<void> manage([String? asset]) async {
        await openPage(
          context,
          ProfileAssets(home.backend, initialAsset: asset),
        );
        await reload();
      }

      final chains = (snapshot.data!['profileNetworks'] as List? ?? [])
          .cast<Map>();
      return RefreshIndicator(
        onRefresh: reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => manage(),
                icon: const Icon(Icons.tune, size: 18),
                label: const Text('Manage assets'),
              ),
            ),
            group('DCR', 'Decred'),
            group('BTC', 'Bitcoin'),
            group('LTC', 'Litecoin'),
            if (const {
              'mainnet',
              'testnet',
            }.contains(snapshot.data!['network']))
              for (final coin in const ['SOL', 'TRX'])
                if (!chains.any((row) => row['chain'] == coin))
                  Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      dense: true,
                      minTileHeight: 56,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                      ),
                      leading: AssetBadge(coin),
                      title: Text(
                        chainName(
                          coin,
                          testnet: snapshot.data!['network'] == 'testnet',
                        ),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      subtitle: Text(coin),
                      trailing: Text(
                        'Enable',
                        style: TextStyle(color: colors.primary),
                      ),
                      onTap: () => manage(coin),
                    ),
                  ),
            if (snapshot.data!['evmAvailable'] == true)
              EvmEntry(
                home.backend,
                key: ObjectKey(status),
                enableNetwork: manage,
                hidden: widget.hidden,
                chains: chains,
                quotes: widget.quotes,
                ratesEnabled: widget.ratesEnabled,
                refreshWallets: reload,
              )
            else
              for (final row in chains)
                ChainEntry(
                  backend: home.backend,
                  profile: row,
                  hidden: widget.hidden,
                  quotes: widget.quotes,
                  refreshWallets: reload,
                ),
          ],
        ),
      );
    },
  );
}

Future<void> _openWallet(
  BuildContext context,
  WalletBackend backend,
  Map<String, dynamic> wallet, {
  bool showInfo = true,
}) async {
  if (!await _ensureOpen(context, backend, wallet) || !context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => WalletHomeScreen(
        showInfo: showInfo,
        backend: backend,
        walletId: wallet['id'] as int,
        name: wallet['name'] as String? ?? 'Wallet',
        asset: wallet['asset'] as String? ?? '',
      ),
    ),
  );
}

Future<bool> _ensureOpen(
  BuildContext context,
  WalletBackend backend,
  Params wallet,
) async {
  if (wallet['opened'] == true) return true;
  try {
    await backend.call('openWallet', {'walletId': wallet['id']});
    return true;
  } on Object catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not open wallet: $e')));
    }
    return false;
  }
}
