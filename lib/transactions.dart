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
  required bool staking,
}) async {
  final response = await backend.call('transactions', {
    'walletId': wallet['id'],
    'offset': offset,
    'limit': limit,
    'newestFirst': newest,
    if (staking) 'staking': true,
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

// Read only cached transactions here. Remote refresh stays in the individual
// wallet, where the user can see which provider receives the public address.
Future<List<_Transaction>> _networkHistory(
  WalletBackend backend, {
  List<String>? failures,
}) async {
  final rows = <_Transaction>[];
  void add(Map row, String source, String name, String network, String symbol) {
    final label = row['label'] ?? symbol;
    rows.add({
      ...row,
      'source': source,
      'walletName': '$network · $name',
      'asset': symbol,
      'network': network,
      'type': network,
      'timestamp': row['time'] ?? 0,
      'amount': label,
      'flow': row['direction'],
      'direction': switch (row['direction']) {
        'Sent' => 0,
        'Received' => 1,
        'Self' => 2,
        _ => null,
      },
    });
  }

  final status = await backend.call('status');
  for (final chain in status['profileNetworks'] as List? ?? []) {
    final coin = chain['chain'];
    try {
      final info = await backend.call('chainLocal', {
        'walletId': chain['walletId'],
        'chain': coin,
      });
      for (final row in info['transfers'] as List? ?? []) {
        add(
          row,
          '$coin/${chain["walletId"]}',
          chain['name'],
          chainName(coin, testnet: status['network'] == 'testnet'),
          coin,
        );
      }
    } on WalletBackendException {
      failures?.add('$coin history unavailable');
    }
  }
  if (status['evmAvailable'] != true) return rows;
  try {
    final root = await backend.call('evmWallets');
    for (final p in [
      if (root['exists'] == true) {'name': 'Standalone EVM'},
      ...(root['profiles'] as List? ?? []).cast<Map>(),
    ]) {
      if (p['unavailable'] == true) {
        failures?.add('${p["name"]} unavailable');
        continue;
      }
      try {
        final info = await evmProfile(backend, p['id']).call('evmStatus');
        if (info['verified'] != true || info['exists'] != true) continue;
        if (info['historyError'] == true) {
          failures?.add('${p["name"]} history unavailable');
        }
        final nets = {
          for (final n in info['networks'] as List) n['chainId']: n,
        };
        for (final row in info['transfers'] as List? ?? []) {
          final id = row['chainId'];
          final n = nets[id];
          final contract = row['contract'] as String?;
          final token = (n?['tokens'] as List? ?? [])
              .cast<Map>()
              .where(
                (t) =>
                    t['custom'] != true &&
                    contract != null &&
                    contract.isNotEmpty &&
                    t['contract']?.toString().toLowerCase() ==
                        contract.toLowerCase(),
              )
              .firstOrNull;
          add(
            row,
            'evm/${p["id"]}/$id',
            p['name'],
            n?['name'] ?? 'Chain $id',
            token?['symbol'] ?? n?['symbol'] ?? 'EVM',
          );
        }
      } on WalletBackendException {
        failures?.add('${p["name"]} history unavailable');
      }
    }
  } on WalletBackendException {
    failures?.add('EVM history unavailable');
  }
  return rows;
}

class _NetworkTransactionTile extends StatelessWidget {
  const _NetworkTransactionTile(this.tx);
  final _Transaction tx;
  @override
  Widget build(BuildContext context) {
    final label = [if (tx['flow'] != null) tx['flow'], tx['label']].join(' ');
    final date = tx['timestamp'] == 0 ? '' : transactionDate(tx['timestamp']);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: AssetBadge(
        tx['asset'],
        chainId: tx['contract'] == null ? tx['chainId'] : null,
      ),
      title: Text(label),
      subtitle: Text(
        [tx['walletName'], tx['state'], if (date.isNotEmpty) date].join(' · '),
      ),
      onTap: () => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(label),
          content: SelectableText(
            [
              tx['walletName'],
              tx['state'],
              date,
              for (final field in ['from', 'to', 'contract', 'fee', 'hash'])
                if ((tx[field] ?? '').toString().isNotEmpty)
                  '${field[0].toUpperCase()}${field.substring(1)}\n${tx[field]}',
            ].join('\n\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }
}

class _TransactionHistoryScreenState extends State<TransactionHistoryScreen> {
  static const _limit = 50;
  final _rows = <_Transaction>[];
  // Negative IDs are UI-only filters and never reach a native wallet call.
  final _sources = <String, int>{};
  List<_Transaction> get _networkWallets => {
    for (final row in _rows)
      if (row['source'] != null)
        row['source']: {
          'id': row['walletId'],
          'name': row['walletName'],
          'asset': row['asset'],
          'network': true,
        },
  }.values.cast<_Transaction>().toList();
  final _nextOffset = <int, int>{};
  String _search = '';
  bool get _startsOnStaking => widget.activity == null
      ? widget.initialStaking
      : _stakingTypes.contains(widget.activity);
  late bool _staking = _startsOnStaking;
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

  List<Map<String, dynamic>> get _categoryWallets => _staking
      ? _wallets.where((wallet) => wallet['asset'] == 'DCR').toList()
      : _wallets;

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
    if (_staking && _categoryWallets.isEmpty && widget.activity == null) {
      _staking = false;
    }
    _load(refresh: true);
  }

  @override
  void didUpdateWidget(TransactionHistoryScreen old) {
    super.didUpdateWidget(old);
    final categoryChanged =
        widget.initialStaking != old.initialStaking ||
        widget.activity != old.activity;
    if (categoryChanged ||
        widget.backend != old.backend ||
        widget.walletId != old.walletId ||
        widget.asset != old.asset ||
        _walletRevision(widget.wallets) != _walletRevision(old.wallets)) {
      if (categoryChanged) _staking = _startsOnStaking;
      if (_staking && _categoryWallets.isEmpty && widget.activity == null) {
        _staking = false;
      }
      if (!_categoryWallets.any((w) => w['id'] == _walletId)) _walletId = null;
      _load(refresh: true);
    }
  }

  Future<void> _load({bool refresh = false}) async {
    if (_loading && !refresh) return;
    final revision = ++_revision;
    final wallets = _categoryWallets;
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
          staking: _staking,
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
    if (refresh && _global && !_staking) {
      try {
        final extra = await _networkHistory(widget.backend, failures: failures);
        if (!mounted || revision != _revision) return;
        for (final tx in extra) {
          tx['walletId'] = _sources.putIfAbsent(
            tx['source'],
            () => -2 - _sources.length,
          );
          _rows.add(tx);
        }
      } on WalletBackendException {
        if (!mounted || revision != _revision) return;
        failures.add('Network history unavailable');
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
      await setWalletSync(
        context,
        widget.backend,
        widget.walletId,
        enabled: true,
        name: _wallets.firstOrNull?['name'],
      );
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
    final wallets = _categoryWallets
        .where((wallet) => _walletId == null || wallet['id'] == _walletId)
        .toList();
    final extra = _rows
        .where(
          (tx) =>
              tx['source'] != null &&
              (_walletId == null || tx['walletId'] == _walletId),
        )
        .toList();
    if (wallets.isEmpty && extra.isEmpty) return;
    final scope = extra.isNotEmpty
        ? 'the selected wallets, including locally available network activity'
        : wallets.length == 1
        ? wallets.first['name'] ?? wallets.first['asset']
        : 'all ${wallets.length} open ${_staking ? 'DCR ' : ''}wallets';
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
      for (final tx in extra) {
        csv.add(tx);
      }
      for (final wallet in wallets) {
        final regular = <String>{};
        for (final staking in [false, if (wallet['asset'] == 'DCR') true]) {
          final seen = staking ? <String>{} : regular;
          while (true) {
            final page = await _transactionPage(
              widget.backend,
              wallet,
              offset: seen.length,
              limit: 100,
              newest: true,
              staking: staking,
            );
            if (!mounted) return;
            for (final tx in page.rows) {
              final hash = tx['hash'] as String;
              if (!seen.add(hash)) {
                // A new transaction can shift the next page during export.
                notify('Transaction history changed. Please export again.');
                return;
              }
              // Older backends can return the same rows for both filters.
              if (!staking || !regular.contains(hash)) csv.add(tx);
            }
            if (!page.more) break;
          }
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
    final wallets = [all, ..._categoryWallets, ..._networkWallets];
    final selected = _walletId ?? -1;
    Widget label(Map<String, dynamic> wallet, {bool menu = false}) => Row(
      children: [
        if (wallet['asset'] case final String asset) ...[
          if (wallet['network'] == true)
            AssetBadge(asset, size: 23)
          else
            Image.asset(_assetLogo(asset), width: 23, height: 23),
          const SizedBox(width: 9),
        ] else ...[
          gioImage('ic_wallet', 22),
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
          _walletId = id == -1 ? null : id;
        }),
        itemBuilder: (context) => [
          for (final wallet in wallets)
            PopupMenuItem(
              value: wallet['id'] as int,
              child: label(wallet, menu: true),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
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
    icon: Icon(
      Icons.filter_alt,
      size: 21,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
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
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 16),
        children: [
          if (tabs)
            GioSegments(
              const ['Regular Transactions', 'Staking Transactions'],
              _staking ? 1 : 0,
              (i) {
                if (_staking == (i == 1)) return;
                _staking = i == 1;
                _direction = null;
                if (!_categoryWallets.any((w) => w['id'] == _walletId)) {
                  _walletId = null;
                }
                _load(refresh: true);
              },
            ),
          Padding(
            padding: const EdgeInsets.only(left: 8, bottom: 6),
            child: Row(
              children: [
                if (_global &&
                    (_categoryWallets.length > 1 ||
                        _networkWallets.isNotEmpty)) ...[
                  Flexible(flex: 3, child: _walletPicker(context)),
                  const Spacer(flex: 2),
                ] else
                  Expanded(
                    child: Text(
                      widget.activity?.title ??
                          _categoryWallets.firstOrNull?['name'] ??
                          widget.walletName ??
                          'Transactions',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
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
          ),
          if (_showSearch)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: TextField(
                onChanged: (value) =>
                    setState(() => _search = value.trim().toLowerCase()),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search',
                ),
              ),
            ),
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
          if (rows.isNotEmpty)
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                child: Column(
                  children: _transactionTiles(widget.backend, rows),
                ),
              ),
            ),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (hasMore)
            OutlinedButton(
              onPressed: _load,
              child: Text(_error == null ? 'Load more' : 'Try again'),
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
    '${w["id"]}/${w["asset"]}/${w["name"]}/${w["opened"]}/${w["synced"]}/${w["revision"]}/${w["transactionEvents"]}',
].join(',');

class RecentTransactionsCard extends StatefulWidget {
  const RecentTransactionsCard({
    super.key,
    required this.backend,
    required this.wallets,
    required this.onViewAll,
    this.staking = false,
  });
  final WalletBackend backend;
  final List<Map<String, dynamic>> wallets;
  final VoidCallback onViewAll;
  final bool staking;

  @override
  State<RecentTransactionsCard> createState() => _RecentTransactionsCardState();
}

class _RecentTransactionsCardState extends State<RecentTransactionsCard> {
  late Future<List<_Transaction>> _recent = _load();

  @override
  void didUpdateWidget(RecentTransactionsCard old) {
    super.didUpdateWidget(old);
    if (widget.backend != old.backend ||
        widget.staking != old.staking ||
        _walletRevision(widget.wallets) != _walletRevision(old.wallets)) {
      _recent = _load();
    }
  }

  Future<List<_Transaction>> _load() async {
    final staking = widget.staking;
    final backend = widget.backend;
    Future<List<_Transaction>> read(Map<String, dynamic> wallet) async {
      try {
        final page = await _transactionPage(
          backend,
          wallet,
          offset: 0,
          limit: staking ? 6 : 3,
          newest: true,
          staking: staking,
        );
        return page.rows;
      } on WalletBackendException {
        // A wallet may close between the dashboard snapshot and this read.
        // Other wallets can still have valid activity.
        return const [];
      }
    }

    final pages = (await Future.wait([
      for (final wallet in widget.wallets)
        if (wallet['opened'] != false && (!staking || wallet['asset'] == 'DCR'))
          read(wallet),
    ])).toList();
    if (!staking) {
      try {
        pages.add(await _networkHistory(backend));
      } on WalletBackendException {
        // Recent native activity remains usable while the catalog is unavailable.
      }
    }
    final rows = pages.expand((page) => page).where((tx) {
      if (!staking) return !_isStakingTransaction(tx);
      // Gio samples the latest six staking transactions, then omits votes
      // from the overview. The full staking history still includes votes.
      final type = tx['type']?.toString().toLowerCase();
      return WalletActivity.tickets.types.contains(type) ||
          WalletActivity.revocations.types.contains(type);
    }).toList()..sort(_compareTransactions);
    return rows.take(3).toList();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<_Transaction>>(
    future: _recent,
    builder: (context, snapshot) {
      final rows = snapshot.data;
      if (snapshot.connectionState != ConnectionState.done ||
          rows == null ||
          rows.isEmpty) {
        return const SizedBox.shrink();
      }
      return Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.staking
                          ? 'Staking Activities'
                          : 'Recent transactions',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 18,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: widget.onViewAll,
                    child: const Text('View All'),
                  ),
                ],
              ),
              ..._transactionTiles(widget.backend, rows),
            ],
          ),
        ),
      );
    },
  );
}

List<Widget> _transactionTiles(
  WalletBackend backend,
  List<_Transaction> rows,
) => [
  for (final tx in rows) ...[
    if (tx != rows.first) const Divider(height: 1),
    if (tx['source'] != null)
      _NetworkTransactionTile(tx)
    else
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
      onTap: () => GioShell.showDetail(
        context,
        TransactionDetailsScreen(
          transaction: transaction,
          asset: asset,
          backend: backend,
          walletId: walletId,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            TransactionGlyph(transaction),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TransactionAmount(transaction, asset),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Image.asset(_assetLogo(asset), width: 14, height: 14),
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
                        Text(status.label, style: caption),
                        const SizedBox(width: 5),
                        Icon(
                          status.complete
                              ? Icons.check_circle_outline
                              : Icons.schedule,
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
