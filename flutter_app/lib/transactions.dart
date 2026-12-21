part of 'main.dart';

enum WalletActivity {
  tickets('Ticket purchases', {'ticket', 'sstx'}),
  votes('Vote transactions', {'vote', 'ssgen'}),
  revocations('Revocations', {'revocation', 'ssrtx'}),
  mixed('Mixed transactions', {'mixed'});

  const WalletActivity(this.title, this.types);
  final String title;
  final Set<String> types;
}

class TransactionHistoryScreen extends StatefulWidget {
  const TransactionHistoryScreen({
    super.key,
    required this.backend,
    required this.walletId,
    required this.asset,
    this.initialStaking = false,
    this.activity,
    this.wallets = const [],
    this.walletName,
    this.embedded = false,
  });

  final WalletBackend backend;
  final int walletId;
  final String asset;
  final bool initialStaking;
  final WalletActivity? activity;
  final String? walletName;
  final bool embedded;
  final List<Map<String, dynamic>> wallets;

  @override
  State<TransactionHistoryScreen> createState() =>
      _TransactionHistoryScreenState();
}

typedef _Transaction = Map<String, dynamic>;

// The bridge paginates each wallet separately. Carry the source through every
// filter and sort so opening an item always queries the wallet that owns it.
Future<({List<_Transaction> rows, bool more})> _transactionPage(
  WalletBackend backend,
  Map<String, dynamic> wallet, {
  required int offset,
  required int limit,
  required bool newest,
}) async {
  final response = await backend.call('transactions', {
    'walletId': wallet['id'],
    'offset': offset,
    'limit': limit,
    'newestFirst': newest,
  });
  final rows = [
    for (final tx in response['transactions'] as List)
      <String, dynamic>{
        ...Map<String, dynamic>.from(tx),
        'walletId': wallet['id'],
        'walletName': wallet['name'],
        'asset': wallet['asset'],
        'requiredConfirmations': response['requiredConfirmations'],
        'bestHeight':
            response['bestHeight'] ??
            wallet['syncHeight'] ??
            wallet['blockHeight'],
      },
  ];
  return (rows: rows, more: response['hasMore'] == true && rows.isNotEmpty);
}

int _compareTransactions(_Transaction a, _Transaction b) {
  final order = ((b['timestamp'] as int?) ?? 0).compareTo(a['timestamp'] ?? 0);
  if (order != 0) return order;
  return '${a['walletId']}:${a['hash']}'.compareTo(
    '${b['walletId']}:${b['hash']}',
  );
}

class _TransactionHistoryScreenState extends State<TransactionHistoryScreen> {
  static const _limit = 50;
  final _rows = <_Transaction>[];
  final _nextOffset = <int, int>{};
  String _search = '';
  late bool _staking = widget.initialStaking;
  bool _newestFirst = true, _loading = false, _starting = false;
  int _revision = 0;
  int? _walletId;
  String? _error;
  int? _direction;
  bool _showSearch = false;

  bool get _global =>
      !widget.embedded && widget.wallets.isNotEmpty && widget.activity == null;
  List<Map<String, dynamic>> get _wallets => [
    if (widget.wallets.isEmpty)
      {'id': widget.walletId, 'name': widget.walletName, 'asset': widget.asset}
    else
      for (final wallet in widget.wallets)
        if (wallet['opened'] != false &&
            (_global || wallet['id'] == widget.walletId))
          wallet,
  ];

  bool _matches(_Transaction tx) {
    if (_walletId != null && tx['walletId'] != _walletId) return false;
    if (_direction != null && _direction != tx['direction']) return false;
    final activity = widget.activity;
    if (activity != null) {
      if (!activity.types.contains(tx['type']?.toString().toLowerCase())) {
        return false;
      }
    } else if (_staking != _isStakingTransaction(tx)) {
      return false;
    }
    return _search.isEmpty ||
        ['label', 'hash', 'type', 'amount', 'walletName', 'asset'].any(
          (key) => tx[key]?.toString().toLowerCase().contains(_search) ?? false,
        );
  }

  @override
  void initState() {
    super.initState();
    _load(refresh: true);
  }

  @override
  void didUpdateWidget(TransactionHistoryScreen old) {
    super.didUpdateWidget(old);
    if (widget.backend != old.backend ||
        widget.walletId != old.walletId ||
        _walletRevision(widget.wallets) != _walletRevision(old.wallets)) {
      if (!_wallets.any((w) => w['id'] == _walletId)) _walletId = null;
      _load(refresh: true);
    }
  }

  Future<void> _load({bool refresh = false}) async {
    if (_loading && !refresh) return;
    final revision = ++_revision;
    final wallets = _wallets;
    setState(() {
      _loading = true;
      _error = null;
      if (refresh) {
        _rows.clear();
        _nextOffset.clear();
        for (final w in wallets) {
          _nextOffset[w['id'] as int] = 0;
        }
      }
    });
    final failures = <String>[];
    for (final wallet in wallets) {
      final id = wallet['id'] as int;
      final offset = _nextOffset[id];
      if (offset == null ||
          (!refresh && _walletId != null && _walletId != id)) {
        continue;
      }
      try {
        final page = await _transactionPage(
          widget.backend,
          wallet,
          offset: offset,
          limit: _limit,
          newest: _newestFirst,
        );
        if (!mounted || revision != _revision) return;
        _rows.addAll(page.rows);
        if (page.more) {
          _nextOffset[id] = offset + page.rows.length;
        } else {
          _nextOffset.remove(id);
        }
      } on Object catch (error) {
        if (!mounted || revision != _revision) return;
        failures.add('${wallet["name"] ?? wallet["asset"]}: $error');
      }
    }
    setState(() {
      _loading = false;
      _error = failures.isEmpty ? null : failures.join('\n');
      _rows.sort(
        (a, b) => _newestFirst
            ? _compareTransactions(a, b)
            : _compareTransactions(b, a),
      );
    });
  }

  Future<void> _startSync() async {
    setState(() => _starting = true);
    try {
      await widget.backend.call('setWalletAutoSync', {
        'walletId': widget.walletId,
        'enabled': true,
      });
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  bool _exporting = false;

  Future<void> _export() async {
    if (_exporting) return;
    final wallets = _wallets
        .where((wallet) => _walletId == null || wallet['id'] == _walletId)
        .toList();
    if (wallets.isEmpty) return;
    final scope = wallets.length == 1
        ? wallets.first['name'] ?? wallets.first['asset']
        : 'all ${wallets.length} open wallets';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Export transactions'),
        content: Text(
          'Save the complete history of $scope as a CSV file? '
          'This includes all transaction types, dates and directions, '
          'regardless of search and filters. Keep the file private.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Export'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _exporting = true);
    void notify(String message) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    }

    try {
      final csv = TransactionCsv();
      for (final wallet in wallets) {
        final seen = <String>{};
        while (true) {
          final page = await _transactionPage(
            widget.backend,
            wallet,
            offset: seen.length,
            limit: 100,
            newest: true,
          );
          if (!mounted) return;
          for (final tx in page.rows) {
            if (!seen.add(tx['hash'] as String)) {
              // A new transaction can shift the next page during export.
              notify('Transaction history changed. Please export again.');
              return;
            }
            csv.add(tx);
          }
          if (!page.more) break;
        }
      }
      if (csv.count == 0) {
        notify('No transactions to export.');
      } else if (await csv.save()) {
        notify(
          'Saved ${csv.count} ${csv.count == 1 ? "transaction" : "transactions"} to CSV.',
        );
      }
    } on Object catch (error) {
      notify('Could not export transactions. $error');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Widget _walletPicker(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final all = {'id': -1, 'name': 'All Wallets'};
    final wallets = [all, ..._wallets];
    final selected = _walletId ?? -1;
    Widget label(Map<String, dynamic> wallet, {bool menu = false}) => Row(
      children: [
        if (wallet['asset'] case final String asset) ...[
          Image.asset(_assetLogo(asset), width: 23, height: 23),
          const SizedBox(width: 9),
        ],
        Expanded(
          child: Text(
            wallet['name'] ?? wallet['asset'],
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (!menu)
          const Icon(Icons.arrow_drop_down)
        else if (wallet['id'] == selected)
          Icon(Icons.check, color: colors.primary),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) => PopupMenuButton<int>(
        key: const ValueKey('transaction-wallet'),
        tooltip: 'Filter by wallet',
        color: colors.surface,
        position: PopupMenuPosition.under,
        constraints: BoxConstraints.tightFor(width: constraints.maxWidth),
        onSelected: (id) => setState(() {
          _walletId = id < 0 ? null : id;
          if (!_wallets.any((w) => w['id'] == id && w['asset'] == 'DCR') &&
              id >= 0) {
            _staking = false;
          }
        }),
        itemBuilder: (context) => [
          for (final wallet in wallets)
            PopupMenuItem(
              value: wallet['id'] as int,
              child: label(wallet, menu: true),
            ),
        ],
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            border: Border.all(color: colors.outlineVariant, width: 1.5),
            borderRadius: BorderRadius.circular(8),
          ),
          child: label(
            wallets.firstWhere((w) => w['id'] == selected, orElse: () => all),
          ),
        ),
      ),
    );
  }

  Widget _filter() => PopupMenuButton<String>(
    tooltip: 'Filter',
    enabled: !_loading && !_exporting,
    icon: const Icon(Icons.filter_list),
    onSelected: (action) {
      switch (action) {
        case 'Newest' || 'Oldest':
          _newestFirst = action == 'Newest';
          _load(refresh: true);
        case 'Search':
          setState(() {
            _showSearch = !_showSearch;
            _search = '';
          });
        case 'Export transactions':
          _export();
        case 'Refresh transactions':
          _load(refresh: true);
        default:
          setState(() => _direction = int.tryParse(action));
      }
    },
    itemBuilder: (context) => [
      for (final label in ['Newest', 'Oldest'])
        CheckedPopupMenuItem(
          value: label,
          checked: _newestFirst == (label == 'Newest'),
          child: GioLabel(label),
        ),
      const PopupMenuDivider(),
      for (final (value, label) in const [
        (null, 'All directions'),
        (0, 'Sent'),
        (1, 'Received'),
        (2, 'Transferred'),
      ])
        CheckedPopupMenuItem(
          value: '$value',
          checked: _direction == value,
          child: Text(label),
        ),
      const PopupMenuDivider(),
      if (widget.wallets.isNotEmpty)
        CheckedPopupMenuItem(
          value: 'Search',
          checked: _showSearch,
          child: const Text('Search'),
        ),
      for (final action in ['Refresh transactions', 'Export transactions'])
        PopupMenuItem(value: action, child: Text(action)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tabs =
        widget.activity == null && _wallets.any((w) => w['asset'] == 'DCR');
    final rows = _rows.where(_matches).toList();
    final hasMore = _walletId == null
        ? _nextOffset.isNotEmpty
        : _nextOffset.containsKey(_walletId);
    final inShell = context.findAncestorWidgetOfExactType<GioShell>() != null;
    final list = RefreshIndicator(
      onRefresh: () => _load(refresh: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (tabs)
                    Row(
                      children: [
                        for (final (staking, title) in const [
                          (false, 'Regular Transactions'),
                          (true, 'Staking Transactions'),
                        ])
                          Expanded(
                            child: InkWell(
                              onTap: () => setState(() {
                                _staking = staking;
                                if (staking &&
                                    !_wallets.any(
                                      (w) =>
                                          w['id'] == _walletId &&
                                          w['asset'] == 'DCR',
                                    )) {
                                  _walletId = null;
                                }
                              }),
                              child: Container(
                                alignment: Alignment.center,
                                padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
                                decoration: BoxDecoration(
                                  border: Border(
                                    bottom: BorderSide(
                                      color: _staking == staking
                                          ? colors.primary
                                          : colors.outlineVariant,
                                      width: 2,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  title,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: _staking == staking
                                        ? colors.primary
                                        : colors.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (_global)
                        Expanded(child: _walletPicker(context))
                      else
                        Expanded(
                          child: Text(
                            widget.activity?.title ?? 'Transactions',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      if (_exporting)
                        const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      else
                        _filter(),
                    ],
                  ),
                  if (_showSearch || widget.wallets.isEmpty)
                    TextField(
                      onChanged: (value) =>
                          setState(() => _search = value.trim().toLowerCase()),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search',
                      ),
                    ),
                  const SizedBox(height: 10),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        'Could not load transactions: $_error',
                        style: TextStyle(color: colors.error),
                      ),
                    ),
                  if (!_loading && rows.isEmpty && _error == null)
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        _rows.isEmpty
                            ? 'No transactions yet.'
                            : 'No matching transactions',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ..._transactionTiles(widget.backend, rows),
                  if (_loading)
                    const Center(child: CircularProgressIndicator())
                  else if (hasMore)
                    OutlinedButton(
                      onPressed: _load,
                      child: Text(_error == null ? 'Load more' : 'Try again'),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    final content = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: list,
      ),
    );
    if (widget.embedded && _wallets.isNotEmpty) {
      return WalletSyncOverlay(
        wallet: _wallets.first,
        onStart: _starting ? null : _startSync,
        child: content,
      );
    }
    if (inShell) return content;
    return Scaffold(
      appBar: Navigator.canPop(context)
          ? AppBar(title: const GioLabel('Transactions'))
          : null,
      body: SafeArea(child: content),
    );
  }
}

String _walletRevision(List<Map<String, dynamic>> wallets) => [
  for (final w in wallets)
    '${w["id"]}/${w["opened"]}/${w["synced"]}/${w["revision"]}',
].join(',');

class RecentTransactionsCard extends StatefulWidget {
  const RecentTransactionsCard({
    super.key,
    required this.backend,
    required this.wallets,
    required this.onViewAll,
  });
  final WalletBackend backend;
  final List<Map<String, dynamic>> wallets;
  final VoidCallback onViewAll;
  @override
  State<RecentTransactionsCard> createState() => _RecentTransactionsCardState();
}

class _RecentTransactionsCardState extends State<RecentTransactionsCard> {
  late Future<List<_Transaction>> _recent = _load();

  @override
  void didUpdateWidget(RecentTransactionsCard old) {
    super.didUpdateWidget(old);
    if (widget.backend != old.backend ||
        _walletRevision(widget.wallets) != _walletRevision(old.wallets)) {
      _recent = _load();
    }
  }

  Future<List<_Transaction>> _load() async {
    final pages = await Future.wait([
      for (final wallet in widget.wallets)
        if (wallet['opened'] != false)
          _transactionPage(
            widget.backend,
            wallet,
            offset: 0,
            limit: 3,
            newest: true,
          ),
    ]);
    final rows = pages.expand((page) => page.rows).toList()
      ..sort(_compareTransactions);
    return rows.take(3).toList();
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Recent transactions',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
                ),
              ),
              TextButton(
                onPressed: widget.onViewAll,
                child: const Text('View All'),
              ),
            ],
          ),
          FutureBuilder<List<_Transaction>>(
            future: _recent,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return TextButton(
                  onPressed: () => setState(() => _recent = _load()),
                  child: const Text('Could not load transactions. Try again'),
                );
              }
              if (!snapshot.hasData) return const LinearProgressIndicator();
              if (snapshot.data!.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('No transactions'),
                );
              }
              return Column(
                children: _transactionTiles(widget.backend, snapshot.data!),
              );
            },
          ),
        ],
      ),
    ),
  );
}

List<Widget> _transactionTiles(
  WalletBackend backend,
  List<_Transaction> rows,
) => [
  for (final tx in rows) ...[
    if (tx != rows.first) const Divider(height: 1),
    _TransactionTile(
      backend: backend,
      transaction: tx,
      walletId: tx['walletId'],
      asset: tx['asset'],
    ),
  ],
];

class _TransactionTile extends StatelessWidget {
  const _TransactionTile({
    required this.transaction,
    required this.asset,
    required this.backend,
    required this.walletId,
  });
  final _Transaction transaction;
  final String asset;
  final WalletBackend backend;
  final int walletId;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final status = transactionStatus(transaction);
    final date = transactionDate(transaction['timestamp']);
    final label = transaction['label'] as String? ?? '';
    final name = transaction['walletName'] ?? transactionDirection(transaction);
    final caption = TextStyle(fontSize: 14, color: colors.onSurfaceVariant);
    return InkWell(
      key: ValueKey('transaction-${transaction["hash"]}'),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => TransactionDetailsScreen(
            transaction: transaction,
            asset: asset,
            backend: backend,
            walletId: walletId,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            TransactionGlyph(transaction),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TransactionAmount(transaction, asset),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Image.asset(_assetLogo(asset), width: 16, height: 16),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          name,
                          overflow: TextOverflow.ellipsis,
                          style: caption,
                        ),
                      ),
                    ],
                  ),
                  if (label.isNotEmpty)
                    Text(
                      label,
                      style: caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  if (_isStakingTransaction(transaction))
                    Text(transaction['type'], style: caption),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      children: [
                        Text(
                          status.label,
                          style: caption.copyWith(fontSize: 16),
                        ),
                        const SizedBox(width: 5),
                        Icon(
                          status.complete ? Icons.check_circle : Icons.schedule,
                          size: 15,
                          color: status.complete
                              ? const Color(0xff00a05f)
                              : colors.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                  if (date.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(date, style: caption),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
