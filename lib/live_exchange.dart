part of 'live_trade.dart';

String _server(String id) =>
    const {
      'trocador': 'Trocador',
      'changenow': 'ChangeNOW',
      'godex': 'Godex',
      'flypme': 'Flypme',
    }[id] ??
    id;

class _Exchange extends StatefulWidget {
  const _Exchange(this.parent);
  final _TradeState parent;
  @override
  State<_Exchange> createState() => _ExchangeState();
}

class _ExchangeState extends State<_Exchange> {
  _TradeState get parent => widget.parent;
  final input = TextEditingController();
  Map? from, to, rate;
  List<Map> sources = [], targets = [];
  String? provider, problem;
  bool fetching = false;
  int hours = 0;
  List<Map> get wallets => parent.wallets.cast<Map>();
  List<String> get servers => (parent.data['servers'] as List).cast<String>();
  bool get enabled => parent.data['enabled'] == true;
  bool get ready => from != null && to != null;
  bool get canChooseSource => sources.length > 1;
  bool get canChooseDestination =>
      targets.where((w) => w['asset'] != from?['asset']).length > 1;
  Map<String, Object?> get params => {
    'walletId': from?['id'],
    'account': from?['number'],
    'destinationId': to?['id'],
    'destinationAccount': to?['number'],
    'server': provider,
  };
  @override
  void initState() {
    super.initState();
    loadAccounts();
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> loadAccounts() async {
    final spend = <Map>[], receive = <Map>[];
    try {
      for (final wallet in wallets) {
        final list = await parent.eligible(wallet['id']);
        if (!mounted) return;
        for (final a in list) {
          final row = {...wallet, 'number': a['number'], 'account': a['name']};
          receive.add(row);
          if (wallet['watchOnly'] != true && a['canSend'] != false) {
            spend.add(row);
          }
        }
      }
      Map? first(List<Map> list, String preferred) =>
          list.where((w) => w['asset'] == preferred).firstOrNull ??
          list.firstOrNull;
      if (!mounted) return;
      setState(() {
        sources = spend;
        targets = receive;
        from = first(spend, 'DCR');
        to = first(
          receive.where((w) => w['asset'] != from?['asset']).toList(),
          'BTC',
        );
      });
    } on Object catch (e) {
      if (mounted) setState(() => problem = e.toString());
    }
  }

  Future<void> fetchRate() async {
    if (!ready || provider == null || !enabled) return;
    setState(() {
      rate = null;
      problem = null;
      fetching = true;
    });
    try {
      final reply = await parent.backend.perform('exchangeRate', params);
      if (mounted) rate = reply;
    } on Object catch (e) {
      problem = e.toString();
    } finally {
      if (mounted) setState(() => fetching = false);
    }
  }

  Future<void> accounts() async {
    Map? source = from, destination = to;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final valid = targets
              .where((w) => w['asset'] != source?['asset'])
              .toList();
          Widget picker(
            String title,
            List<Map> list,
            Map? selected,
            ValueChanged<Map?> onSelect,
          ) => list.length < 2
              ? FixedTradeSelection(
                  title,
                  selected == null
                      ? 'No eligible accounts'
                      : "${selected['name']}[${selected['account']}] · ${selected['asset']}",
                )
              : DropdownButtonFormField<Map>(
                  key: ValueKey((title, selected)),
                  isExpanded: true,
                  initialValue: selected,
                  decoration: InputDecoration(labelText: title),
                  items: [
                    for (final a in list)
                      DropdownMenuItem(
                        value: a,
                        child: Text(
                          "${a['name']}[${a['account']}] · ${a['asset']}",
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: onSelect,
                );
          return AlertDialog(
            title: const Text('Exchange settings'),
            scrollable: true,
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  picker(
                    'Source',
                    sources,
                    source,
                    (w) => update(() {
                      source = w;
                      if (destination?['asset'] == w?['asset']) {
                        destination = targets
                            .where((r) => r['asset'] != w?['asset'])
                            .firstOrNull;
                      }
                    }),
                  ),
                  _gap,
                  picker(
                    'Destination',
                    valid,
                    destination,
                    (w) => update(() => destination = w),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: source == null || destination == null
                    ? null
                    : () => Navigator.pop(ctx, true),
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );
    if (accepted != true || !mounted) return;
    updatePair(source!, destination!);
  }

  void updatePair(Map src, Map dst) {
    setState(() {
      from = src;
      to = dst;
      rate = null;
      input.clear();
    });
    fetchRate();
  }

  Widget amount(bool source) {
    final w = source ? from : to;
    final canChoose = source ? canChooseSource : canChooseDestination;
    final n = double.tryParse(input.text.replaceAll(',', '.'));
    final estimate = rate == null || n == null || !n.isFinite || n <= 0
        ? null
        : n * (rate!['rate'] as num);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: fetching || !canChoose ? null : accounts,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 6, top: 6),
            child: Text(
              "${source ? 'Source' : 'Destination'}: ${w == null ? '—' : "${w['name']}[${w['account']}]"}",
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: source
                  ? TextField(
                      controller: input,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        hintText: '0.00',
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    )
                  : InputDecorator(
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      child: Text(
                        estimate == null ? '0.00' : _decimal(estimate),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
            ),
            const SizedBox(width: 10),
            if (w != null)
              if (canChoose)
                TextButton(
                  onPressed: fetching ? null : accounts,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _coin(w['asset']),
                      const SizedBox(width: 5),
                      Text(w['asset']),
                      const Icon(Icons.expand_more, size: 16),
                    ],
                  ),
                )
              else ...[
                _coin(w['asset']),
                const SizedBox(width: 5),
                Text(w['asset']),
              ],
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final n = double.tryParse(input.text.replaceAll(',', '.'));
    final min = rate?['min'] ?? 0, max = rate?['max'] ?? 0;
    final valid =
        ready &&
        enabled &&
        provider != null &&
        !fetching &&
        rate != null &&
        _atoms(input.text) != null &&
        n != null &&
        n >= min &&
        (max == 0 || n <= max);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (parent.schedule != null) ...[
          Text(parent.schedule!),
          OutlinedButton(
            onPressed: () => parent.cancelSchedule(),
            child: const Text('Stop schedule'),
          ),
        ] else
          _panel(context, [
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    decoration: const InputDecoration(
                      labelText: 'Select Server',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    isExpanded: true,
                    initialValue: provider,
                    items: [
                      for (final s in servers)
                        DropdownMenuItem(value: s, child: Text(_server(s))),
                    ],
                    onChanged: fetching || !enabled
                        ? null
                        : (s) {
                            setState(() => provider = s);
                            fetchRate();
                          },
                  ),
                ),
                if (canChooseSource || canChooseDestination)
                  IconButton(
                    tooltip: 'Exchange settings',
                    onPressed: fetching || sources.isEmpty ? null : accounts,
                    icon: const Icon(Icons.settings_outlined),
                  ),
              ],
            ),
            Row(
              children: [
                Switch(
                  value: hours != 0,
                  onChanged: (active) => setState(() => hours = active ? 1 : 0),
                ),
                const Text('Scheduler'),
                const Tooltip(
                  triggerMode: TooltipTriggerMode.tap,
                  message:
                      'Create up to three orders while this tab stays open. Fund each order manually. A repeat requires completion and an equivalent or better quote.',
                  child: Padding(
                    padding: EdgeInsets.all(8),
                    child: Icon(Icons.info_outline, size: 17),
                  ),
                ),
                if (hours != 0)
                  Expanded(
                    child: DropdownButton<int>(
                      isExpanded: true,
                      value: hours,
                      items: [
                        for (final h in [1, 3, 6, 12, 24])
                          DropdownMenuItem(
                            value: h,
                            child: Text(
                              'Every $h h',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(() => hours = v!),
                    ),
                  ),
              ],
            ),
            if (!enabled) ...[
              const Text(
                'Live quotes require mainnet and Exchange API permission.',
              ),
              OutlinedButton(
                onPressed: () async {
                  await openPage(context, AppSettings(backend: parent.backend));
                  if (mounted) parent.run(parent.load);
                },
                child: const Text('Network Privacy'),
              ),
            ],
            if (!ready)
              const Text(
                'Open eligible accounts on two different chains to exchange.',
              ),
            amount(true),
            if (ready && sources.contains(to))
              Center(
                child: IconButton.filledTonal(
                  tooltip: 'Swap wallets',
                  icon: const Icon(Icons.swap_vert),
                  onPressed: fetching ? null : () => updatePair(to!, from!),
                ),
              ),
            amount(false),
            _gap,
            if (fetching) const LinearProgressIndicator(),
            if (problem != null)
              Text(
                problem!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    "Min: ${_decimal(rate?['min'])}    Max: ${rate == null
                        ? '—'
                        : max == 0
                        ? 'Unlimited'
                        : _decimal(max)} ${from?['asset'] ?? ''}",
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh exchange rate',
                  onPressed: !enabled || fetching || provider == null || !ready
                      ? null
                      : fetchRate,
                  icon: const Icon(Icons.refresh, size: 19),
                ),
              ],
            ),
            if (rate != null)
              Text(
                "1 ${from!['asset']} ≈ ${_decimal(rate!['rate'])} ${to!['asset']}",
              ),
            _gap,
            FilledButton(
              onPressed: !valid
                  ? null
                  : () {
                      parent.intervalHours = hours;
                      parent.run(
                        () => parent.quote({
                          ...params,
                          'amount': input.text.trim().replaceAll(',', '.'),
                        }),
                      );
                    },
              child: const Text('Create order'),
            ),
          ]),
        _History(parent, recent: true),
        TextButton.icon(
          icon: const Icon(Icons.calculate_outlined),
          label: const Text('Manual estimate'),
          onPressed: () => openPage(
            context,
            PageList('Estimate exchange', [
              ExchangeWallets(
                backend: parent.backend,
                onSave: parent.widget.estimates == null
                    ? null
                    : (value) {
                        final list = widget.parent.widget.estimates!;
                        list.value = [value, ...list.value];
                      },
              ),
            ]),
          ),
        ),
      ],
    );
  }
}

String _orderAmounts(Map order) {
  final received = (order['receive'] ?? 0) > 0
      ? order['receive']
      : order['ordered'];
  return "${_decimal(order['amount'])} ${order['from']} → ${_decimal(received)} ${order['to']}";
}

String _orderStatus(Map order) =>
    "${_server(order['server'])} · ${order['status']}\n${_date(order['created'])}";

/// Read the local order cache without starting an exchange sync.
class RecentTrades extends StatefulWidget {
  const RecentTrades({
    super.key,
    required this.backend,
    required this.onViewAll,
  });
  final WalletBackend backend;
  final VoidCallback onViewAll;

  @override
  State<RecentTrades> createState() => _RecentTradesState();
}

class _RecentTradesState extends State<RecentTrades> {
  Future<Map<String, dynamic>>? _history;
  bool _visible = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The dashboard remounts after switching tabs. A pushed trade screen
    // leaves it mounted, so reread the local cache when that route closes.
    final visible = ModalRoute.isCurrentOf(context) ?? true;
    if (visible && !_visible) _history = widget.backend.call('exchangeHistory');
    _visible = visible;
  }

  @override
  void didUpdateWidget(RecentTrades oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_visible && oldWidget.backend != widget.backend) {
      _history = widget.backend.call('exchangeHistory');
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _history,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done ||
          !snapshot.hasData) {
        return const SizedBox.shrink();
      }
      final orders = (snapshot.data?['orders'] as List? ?? [])
          .whereType<Map>()
          .take(3);
      if (orders.isEmpty) return const SizedBox.shrink();
      return Card(
        child: Column(
          children: [
            ListTile(
              title: const GioLabel('Recent Trades'),
              trailing: TextButton(
                onPressed: widget.onViewAll,
                child: const Text('View all'),
              ),
            ),
            for (final order in orders)
              ListTile(
                leading: _coin(order['from']),
                title: Text(_orderAmounts(order)),
                subtitle: Text(_orderStatus(order)),
                onTap: widget.onViewAll,
              ),
          ],
        ),
      );
    },
  );
}

Widget _providerName(String id) {
  final logo = switch (id) {
    'changenow' || 'trocador' || 'godex' => 'ic_$id',
    'flypme' => 'logo_flypme',
    _ => null,
  };
  if (logo == null) return Text(id.isEmpty ? 'All servers' : _server(id));
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Image.asset('assets/gio/$logo.png', width: 24, height: 24),
      const SizedBox(width: 8),
      Flexible(child: Text(_server(id))),
    ],
  );
}

class _History extends StatefulWidget {
  const _History(this.parent, {this.recent = false});
  final _TradeState parent;
  final bool recent;
  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  String? filter, status;
  bool oldest = false;
  _TradeState get parent => widget.parent;
  Future<void> more() async {
    final list = parent.data['orders'] as List;
    final result = await parent.backend.call('exchangeHistory', {
      'offset': list.length,
    });
    parent.data = {
      ...result,
      'orders': [...list, ...result['orders'] as List],
    };
  }

  Widget order(Map o) {
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      leading: _coin(o['from']),
      title: Text(_orderAmounts(o)),
      subtitle: Text(_orderStatus(o)),
      children: [
        for (final (label, key) in const [
          ('Order ID', 'id'),
          ('Deposit network', 'fromNetwork'),
          ('Receive network', 'toNetwork'),
          ('Deposit address', 'address'),
          ('Extra ID', 'extraID'),
          ('Destination address', 'destination'),
          ('Refund address', 'refund'),
          ('Transaction ID', 'txid'),
          ('Confirmations', 'confirmations'),
          ('Provider expiry (seconds)', 'expiry'),
          ('Exchange rate', 'rate'),
          ('Fee', 'fee'),
        ])
          if (o[key] != null && o[key] != '')
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: SelectableText("$label\n${o[key]}"),
              ),
            ),
        const Text(
          'Check the order status and deposit deadline with the provider before sending.',
        ),
        if (parent.data['enabled'] == true)
          TextButton(
            onPressed: () => parent.run(() async {
              await parent.backend.perform('exchangeRefresh', {
                'uuid': o['id'],
              });
              await parent.load();
            }),
            child: const Text('Refresh status'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = parent.data;
    final orders = (data['orders'] as List).cast<Map>();
    final servers = {
      ...(data['servers'] as List).cast<String>(),
      for (final o in orders) o['server'] as String,
    }.toList();
    final rows = (oldest ? orders.reversed : orders).where(
      (o) =>
          (filter == null || o['server'] == filter) &&
          (status == null || o['status'] == status),
    );
    final estimates = parent.widget.estimates;
    final recent = widget.recent;
    return _panel(context, [
      Row(
        children: [
          if (recent)
            const Expanded(child: Text('Recent orders', style: _heading))
          else
            const Expanded(child: Text('Trade History', style: _heading)),
          Flexible(
            child: Text(
              (data['lastSynced'] ?? 0) == 0
                  ? 'Never Synced'
                  : _date(data['lastSynced']),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          IconButton(
            tooltip: 'Sync orders',
            icon: const Icon(Icons.refresh, size: 20),
            onPressed: data['enabled'] != true
                ? null
                : () => parent.run(() async {
                    await parent.backend.perform('exchangeSync');
                    await parent.load();
                  }),
          ),
        ],
      ),
      if (!recent)
        Row(
          children: [
            Expanded(
              child: PopupMenuButton<String>(
                tooltip: 'Filter by server',
                onSelected: (s) =>
                    setState(() => filter = s.isEmpty ? null : s),
                itemBuilder: (_) => [
                  for (final s in ['', ...servers])
                    CheckedPopupMenuItem(
                      value: s,
                      checked: (filter ?? '') == s,
                      child: _providerName(s),
                    ),
                ],
                child: InputDecorator(
                  decoration: const InputDecoration(
                    isDense: true,
                    border: OutlineInputBorder(),
                    suffixIcon: Icon(Icons.arrow_drop_down),
                  ),
                  child: _providerName(filter ?? ''),
                ),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Filter orders',
              icon: const Icon(Icons.filter_alt_outlined),
              onSelected: (v) => setState(() {
                if (v == '@sort') {
                  oldest = !oldest;
                } else {
                  status = v.isEmpty ? null : v;
                }
              }),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: '@sort',
                  child: Text(oldest ? 'Newest first' : 'Oldest first'),
                ),
                for (final s in {
                  '',
                  for (final o in orders) o['status'] as String,
                })
                  CheckedPopupMenuItem(
                    value: s,
                    checked: (status ?? '') == s,
                    child: Text(s.isEmpty ? 'All statuses' : s),
                  ),
              ],
            ),
          ],
        ),
      if (status != null)
        Align(
          alignment: Alignment.centerLeft,
          child: InputChip(
            label: Text(status!),
            onDeleted: () => setState(() => status = null),
          ),
        ),
      if (rows.isEmpty)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: Text('Your trade history will be shown here.')),
        ),
      for (final o in recent ? rows.take(3) : rows) order(o),
      if (recent)
        TextButton(
          onPressed: parent.widget.viewAll,
          child: const Text('View all orders'),
        )
      else if (data['hasMore'] == true)
        TextButton(
          onPressed: () => parent.run(more),
          child: const Text('Load more orders'),
        ),
      if (!recent && estimates != null)
        ValueListenableBuilder<List<String>>(
          valueListenable: estimates,
          builder: (_, list, _) => Column(
            children: [
              if (list.isNotEmpty)
                const Text('Saved estimates · this session only'),
              for (final (i, entry) in list.indexed)
                ListTile(
                  title: Text(entry),
                  trailing: IconButton(
                    tooltip: 'Delete estimate',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () =>
                        estimates.value = List.of(list)..removeAt(i),
                  ),
                ),
            ],
          ),
        ),
    ]);
  }
}
