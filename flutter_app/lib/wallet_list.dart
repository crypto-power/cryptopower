part of 'main.dart';

class _WalletList extends StatefulWidget {
  const _WalletList(
    this.home,
    this.wallets,
    this.portfolio,
    this.quotes,
    this.hidden,
    this.details,
    this.refresh,
  );
  final WalletHomeScreen home;
  final List<Map<String, dynamic>> wallets;
  final _Portfolio portfolio;
  final Map<String, ({String price, String change})> quotes;
  final bool hidden;
  final VoidCallback details;
  final Future<void> Function() refresh;

  @override
  State<_WalletList> createState() => _WalletListState();
}

class _WalletListState extends State<_WalletList> {
  String? expanded;
  late Future<Map<String, dynamic>> status = widget.home.backend.call('status');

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
        final open = single || expanded == ticker;
        final total = widget.portfolio.amounts.containsKey(ticker);
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            children: [
              Card(
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: single
                      ? null
                      : () => setState(() => expanded = open ? null : ticker),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 16,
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
                                  fontSize: 18,
                                ),
                              ),
                              Text(
                                ticker,
                                style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        amounts(
                          total
                              ? widget.portfolio.amount(ticker)
                              : wallets.isEmpty
                              ? '0 $ticker'
                              : null,
                          total
                              ? _usd(widget.portfolio.values[ticker])
                              : wallets.isEmpty
                              ? _usd(0)
                              : null,
                        ),
                        if (!single) const SizedBox(width: 8),
                        if (!single)
                          Icon(
                            open
                                ? Icons.keyboard_arrow_up
                                : Icons.keyboard_arrow_down,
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
                      onTap: () async {
                        if (w['id'] == home.walletId) {
                          if (w['opened'] != true) {
                            if (!await _ensureOpen(context, home.backend, w) ||
                                !mounted) {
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
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(16),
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
                                      fontSize: 17,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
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
                                        w['synced'] == true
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
                              w['total'] == null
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
                          ],
                        ),
                      ),
                    ),
                  ),
                TextButton.icon(
                  onPressed: () async {
                    await openPage(
                      context,
                      WalletSelectionScreen(
                        backend: home.backend,
                        initialAsset: ticker,
                      ),
                    );
                    if (mounted) await reload();
                  },
                  icon: const Icon(Icons.add),
                  label: const GioLabel('Add wallet'),
                ),
              ],
            ],
          ),
        );
      }

      return RefreshIndicator(
        onRefresh: reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            group('DCR', 'Decred'),
            group('BTC', 'Bitcoin'),
            group('LTC', 'Litecoin'),
            if (snapshot.data!['evmAvailable'] == true)
              EvmEntry(home.backend, hidden: widget.hidden),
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
