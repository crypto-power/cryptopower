part of 'live_trade.dart';

// DCR, BTC and LTC all use 10^8 atomic units. Convert exactly, including
// a price times a quantity that exceeds 64 bits before rescaling.
final _scale = BigInt.from(100000000);
int? _integer(BigInt value) =>
    value.isValidInt && value > BigInt.zero ? value.toInt() : null;
int? _atoms(String input) {
  final text = input.trim().replaceAll(',', '.');
  if (!RegExp(r'^\d{1,11}(\.\d{1,8})?$').hasMatch(text)) return null;
  final parts = text.split('.');
  return _integer(
    BigInt.parse(parts.first) * _scale +
        (parts.length == 1
            ? BigInt.zero
            : BigInt.parse(parts.last.padRight(8, '0'))),
  );
}

String _coins(int? value) {
  if (value == null) return '—';
  final fraction = (value % 100000000)
      .toString()
      .padLeft(8, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return '${value ~/ 100000000}${fraction.isEmpty ? '' : '.$fraction'}';
}

int? _total(int? quantity, int? rate) {
  if (quantity == null || rate == null) return null;
  return _integer(BigInt.from(quantity) * BigInt.from(rate) ~/ _scale);
}

String _fees(Map? fees, bool sell, String base, String quote) {
  if (fees == null) return '—';
  final outgoing = sell ? base : quote, incoming = sell ? quote : base;
  return "Max swap ${_coins(fees['swap']?['estimate']?['maxFees'])} $outgoing\nEstimated redemption ${_coins(fees['redeem']?['estimate']?['realisticBestCase'])} $incoming";
}

class _DexMarket extends StatefulWidget {
  const _DexMarket({required this.parent, required this.settings});
  final _TradeState parent;
  final ValueChanged<String> settings;
  @override
  State<_DexMarket> createState() => _DexMarketState();
}

class _DexMarketState extends State<_DexMarket> {
  _TradeState get parent => widget.parent;
  List<Map> get markets => (parent.data['markets'] as List).cast<Map>();
  List<Map> get pairs =>
      markets.where((m) => m['host'] == market['host']).toList();
  late final WalletBackend backend;
  int depth = 10;
  bool cumulative = false, loadingOrders = false;
  List<Map> historical = [];
  String? cursor, historyError;
  late Map market;
  late Map snapshot;
  Map book = {};
  Map? estimate;
  String? warning, feeError;
  bool sell = false,
      limit = true,
      immediate = false,
      history = false,
      updating = false,
      estimating = false;
  Timer? poll, debounce;
  int revision = 0;
  final price = TextEditingController(),
      lots = TextEditingController(),
      amount = TextEditingController(),
      total = TextEditingController();
  String get base => market['base'];
  String get quote => market['quote'];
  int get lot => market['lot'];
  int get step => market['step'];
  int? get balance => market[sell ? 'baseAvailable' : 'quoteAvailable'];
  int? get spot => market['spot']?['rate'];
  int? get rate => limit
      ? _atoms(price.text)
      : ((book['mid'] ?? 0) > 0 ? book['mid'] : spot);
  bool get budget => !limit && !sell;
  Map<String, Object?> get keyParams => {
    'host': market['host'],
    'market': market['market'],
  };
  @override
  void initState() {
    super.initState();
    backend = parent.backend;
    snapshot = parent.data;
    final preferred = markets.where((m) => m['host'] == parent.selectedHost);
    final available = preferred.isEmpty ? markets : preferred;
    select(
      available.firstWhere(
        (m) =>
            m['base'] == 'DCR' && m['quote'] == 'BTC' && m['connected'] == true,
        orElse: () => available.first,
      ),
    );
    poll = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (book["stream"] == null && timer.tick % 15 != 0) return;
      if (parent.foreground &&
          ModalRoute.of(context)?.isCurrent == true &&
          !parent.busy &&
          !estimating &&
          !updating) {
        refresh();
      }
    });
  }

  @override
  void didUpdateWidget(covariant _DexMarket oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(snapshot, parent.data)) return;
    snapshot = parent.data;
    final current = pairs
        .where((m) => m['market'] == market['market'])
        .firstOrNull;
    if (current == null || current['lot'] != lot || current['step'] != step) {
      select(current ?? markets.first);
    } else {
      market = current;
      refresh();
      if (history) loadOrders();
    }
  }

  @override
  void dispose() {
    poll?.cancel();
    unawaited(closeBook(book["stream"]));
    debounce?.cancel();
    for (final c in [price, lots, amount, total]) {
      c.dispose();
    }
    super.dispose();
  }

  void select(Map m) {
    market = m;
    historical = [];
    history = false;
    cursor = null;
    historyError = null;
    book = {};
    warning = null;
    price.text = step > 0 && spot != null && spot! >= step
        ? _coins(spot! ~/ step * step)
        : '';
    clear();
    refresh();
  }

  void clear() {
    for (final c in [lots, amount, total]) {
      c.clear();
    }
    estimate = null;
    feeError = null;
    debounce?.cancel();
    revision++;
  }

  Future<void> closeBook(int? id) async {
    if (id == null) return;
    try {
      await backend.call('dexBookClose', {'stream': id});
    } on Object {
      // The native lease also expires if the bridge is already shutting down.
    }
  }

  Future<void> refresh() async {
    if (updating) return;
    updating = true;
    final selection = {...keyParams, 'depth': depth};
    final stream = book['stream'];
    try {
      Map? response;
      if (stream != null) {
        response = await backend.call('dexBookUpdates', {
          ...selection,
          'stream': stream,
        });
        if (!mounted) return;
      }
      if (response == null || response['closed'] == true) {
        response = await backend.perform('dexBook', selection);
      }
      if (!mounted ||
          market['host'] != selection['host'] ||
          market['market'] != selection['market']) {
        unawaited(closeBook(response['stream']));
        return;
      }
      book = response;
      market = response['market'] ?? market;
      if (!limit) {
        if (budget) {
          fromTotal();
        } else {
          fromLots();
        }
      }
      warning = null;
    } on Object catch (e) {
      warning = e.toString();
    } finally {
      if (mounted) setState(() => updating = false);
    }
  }

  Future<void> maximum() async {
    debounce?.cancel();
    final token = ++revision;
    final result = await backend.perform('dexMax', {
      ...keyParams,
      'sell': sell,
      if (!sell) 'rate': rate,
    });
    if (!mounted || token != revision) return;
    change(() {
      lots.text = result['lots'].toString();
      fromLots();
    });
  }

  Future<void> loadOrders({bool more = false}) async {
    if (loadingOrders) return;
    final params = {...keyParams, if (more) 'orderID': cursor};
    loadingOrders = true;
    historyError = null;
    try {
      final response = await backend.perform('dexOrders', params);
      if (!mounted ||
          market['market'] != params['market'] ||
          market['host'] != params['host']) {
        return;
      }
      historical = [
        if (more) ...historical,
        ...(response['orders'] as List).cast<Map>(),
      ];
      cursor = response['next'];
    } on Object catch (e) {
      historyError = e.toString();
    } finally {
      if (mounted) setState(() => loadingOrders = false);
    }
  }

  String? get blocked {
    if (market['connected'] != true) return 'Server disconnected';
    if (market['viewOnly'] == true) {
      return 'View only · Set up trading in DCRDEX settings';
    }
    if ((market['tier'] ?? 0) < 1) {
      if ((market['pending'] ?? 0) > 0) {
        return 'Bond posting in progress\nEffective tier ${market['tier']}';
      }
      return 'Post a bond to trade\nEffective tier ${market['tier']}';
    }
    if (market['baseLinked'] != true || market['quoteLinked'] != true) {
      return 'Link both trading wallets in DCRDEX settings';
    }
    return null;
  }

  int? get count =>
      RegExp(r'^\d+$').hasMatch(lots.text) ? int.tryParse(lots.text) : null;
  int? get units =>
      count == null ? null : _integer(BigInt.from(count!) * BigInt.from(lot));
  String? get invalid {
    if (limit &&
        price.text.isNotEmpty &&
        (rate == null ||
            step <= 0 ||
            rate! % step != 0 ||
            rate! < (market['minRate'] ?? 0))) {
      return 'Use price steps of ${_coins(step)} $quote';
    }
    if (!budget &&
        amount.text.isNotEmpty &&
        (_atoms(amount.text) == null || _atoms(amount.text) != units)) {
      return 'Enter whole lots of ${_coins(lot)} $base';
    }
    final spend = sell ? units : _atoms(total.text);
    if (balance != null && spend != null && spend > balance!) {
      return 'Insufficient balance';
    }
    return null;
  }

  Map<String, Object?>? get request {
    if (blocked != null ||
        invalid != null ||
        balance == null ||
        balance! <= 0) {
      return null;
    }
    if (!budget && (units == null || units != _atoms(amount.text))) return null;
    if (limit && (rate == null || _total(units, rate) == null) ||
        budget && _atoms(total.text) == null) {
      return null;
    }
    return {
      ...keyParams,
      'sell': sell,
      'marketOrder': !limit,
      'immediate': limit && immediate,
      if (limit) 'rate': rate,
      if (budget) 'quoteBudget': _atoms(total.text) else 'lots': count,
    };
  }

  void fromLots() {
    amount.text = units == null ? '' : _coins(units);
    final value = _total(units, rate);
    total.text = value == null ? '' : _coins(value);
  }

  void fromAmount() {
    final n = _atoms(amount.text);
    lots.text = n == null || lot <= 0 || n % lot != 0 ? '' : '${n ~/ lot}';
    final value = _total(units, rate);
    total.text = value == null ? '' : _coins(value);
  }

  void fromTotal() {
    final cost = _atoms(total.text);
    final n = cost == null || rate == null || rate == 0 || lot <= 0
        ? null
        : _integer(
            BigInt.from(cost) *
                _scale ~/
                BigInt.from(rate!) ~/
                BigInt.from(lot),
          );
    lots.text = n == null ? '' : '$n';
    amount.text = units == null ? '' : _coins(units);
  }

  void change(VoidCallback update) {
    setState(() {
      update();
      estimate = null;
      feeError = null;
    });
    debounce?.cancel();
    final token = ++revision;
    final params = request;
    if (params == null) return;
    debounce = Timer(
      const Duration(milliseconds: 550),
      () => estimateFees(token, params),
    );
  }

  Future<void> estimateFees(int token, Map<String, Object?> params) async {
    if (!mounted || revision != token || parent.busy || !parent.foreground) {
      return;
    }
    if (updating || estimating) {
      debounce = Timer(
        const Duration(milliseconds: 400),
        () => estimateFees(token, params),
      );
      return;
    }
    setState(() => estimating = true);
    try {
      final response = await parent.backend.perform('dexEstimate', params);
      if (token == revision) estimate = response['estimate'];
    } on Object catch (e) {
      if (token == revision) feeError = e.toString();
    } finally {
      if (mounted) setState(() => estimating = false);
    }
  }

  Widget selector(
    String label,
    List<String> values,
    String current,
    ValueChanged<String> onChange, {
    Widget? icon,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 4),
      DropdownButtonFormField<String>(
        key: ValueKey((label, current)),
        initialValue: current,
        isExpanded: true,
        decoration: InputDecoration(
          isDense: true,
          prefixIcon: icon,
          prefixIconConstraints: const BoxConstraints(minWidth: 56),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 10,
          ),
          border: const OutlineInputBorder(),
        ),
        items: [
          for (final item in values)
            DropdownMenuItem(
              value: item,
              child: Text(item, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: updating || estimating
            ? null
            : (v) => setState(() => onChange(v!)),
      ),
    ],
  );
  Widget stats() {
    final data = market['spot'];
    final num? change = data?['change24'];
    final volume = book['volume']?['base'] ?? data?['vol24'];
    final quoteVolume = book['volume']?['quote'];
    Widget stat(String title, String value, [Color? color]) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(fontWeight: FontWeight.w600, color: color),
            ),
          ),
        ],
      ),
    );
    return _panel(context, [
      Row(
        children: [
          stat('Price', _coins(spot)),
          stat(
            '24h Change',
            change == null
                ? '—'
                : '${change > 0 ? '+' : ''}${(change * 100).toStringAsFixed(2)}%',
            change == null || change == 0
                ? null
                : change > 0
                ? _green
                : _red,
          ),
          stat('24h High', _coins(data?['high24'])),
        ],
      ),
      _gap,
      Row(
        children: [
          stat('24h Low', _coins(data?['low24'])),
          stat('24h Vol ($base)', _coins(volume)),
          stat('24h Vol ($quote)', _coins(quoteVolume)),
        ],
      ),
      if (quoteVolume != null)
        Text(
          "Volume through ${_date(book['volume']['end'] ~/ 1000)}",
          style: Theme.of(context).textTheme.bodySmall,
        ),
    ]);
  }

  static const _green = Color(0xff009c68), _red = Color(0xffdd5637);
  Widget input(
    String title,
    String asset,
    TextEditingController controller,
    VoidCallback? onEdit,
  ) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 3),
        TextField(
          controller: controller,
          key: ValueKey(title),
          readOnly: onEdit == null,
          keyboardType: TextInputType.numberWithOptions(
            decimal: controller != lots,
          ),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 11,
            ),
            border: const OutlineInputBorder(),
            hintText: controller == lots ? '0' : '0.00',
            suffixText: asset,
          ),
          onChanged: onEdit == null ? null : (_) => change(onEdit),
        ),
      ],
    ),
  );
  Widget form() {
    final reason = blocked;
    final params = request;
    final side = sell ? 'Sell' : 'Buy';
    final colors = Theme.of(context).colorScheme;
    final box = _panel(context, [
      Row(
        children: [
          for (final s in [false, true])
            Expanded(
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: sell == s ? Colors.white : colors.onSurface,
                  backgroundColor: sell == s
                      ? (s ? _red : _green)
                      : colors.surfaceContainerHighest,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: () => change(() {
                  sell = s;
                  clear();
                }),
                child: Text(s ? 'Sell' : 'Buy'),
              ),
            ),
          const SizedBox(width: 10),
          DropdownButton<bool>(
            value: limit,
            items: const [
              DropdownMenuItem(value: true, child: Text('Limit')),
              DropdownMenuItem(value: false, child: Text('Market')),
            ],
            onChanged: (v) => change(() {
              limit = v!;
              immediate = false;
              clear();
            }),
          ),
        ],
      ),
      if (limit)
        input('Price', quote, price, fromLots)
      else
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text('Market price   ${_coins(rate)} $quote'),
        ),
      input(
        sell ? "Lots I'll give" : "Lots I'll get",
        '',
        lots,
        budget ? null : fromLots,
      ),
      Text(
        '1 lot = ${_coins(lot)} $base',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      input(
        sell ? "Amount I'll give" : "Amount I'll get",
        base,
        amount,
        budget ? null : fromAmount,
      ),
      input(
        sell ? "Total I'll get" : "Total I'll give",
        quote,
        total,
        budget ? fromTotal : null,
      ),
      if (budget)
        const Text(
          'Estimated lots and amount. The total is your budget before fees.',
        ),
      _gap,
      Row(
        children: [
          Expanded(
            child: Text(
              'Available Balance   ${_coins(balance)} ${sell ? base : quote}',
            ),
          ),
          if (!budget)
            TextButton(
              onPressed:
                  blocked != null ||
                      updating ||
                      estimating ||
                      (!sell && rate == null)
                  ? null
                  : () => parent.run(maximum),
              child: const Text('Max'),
            ),
        ],
      ),
      Text(
        "Est. Fee   ${estimating ? '…' : _fees(estimate, sell, base, quote)}",
      ),
      if (limit)
        CheckboxListTile(
          value: immediate,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('Immediate'),
          onChanged: (v) => change(() => immediate = v!),
        ),
      if (invalid != null || feeError != null)
        Text(invalid ?? feeError!, style: TextStyle(color: colors.error)),
      _gap,
      FilledButton(
        style: FilledButton.styleFrom(backgroundColor: sell ? _red : _green),
        onPressed: params == null || estimating || updating
            ? null
            : () {
                debounce?.cancel();
                parent.run(() => parent.review(market, order: params));
              },
        child: Text('$side $base'),
      ),
    ]);
    if (reason == null) return box;
    return Stack(
      alignment: Alignment.center,
      children: [
        IgnorePointer(child: Opacity(opacity: .43, child: box)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(reason, style: _heading, textAlign: TextAlign.center),
              if ((market['pending'] ?? 0) == 0)
                TextButton(
                  onPressed: () => widget.settings(market['host']),
                  child: const Text('DCRDEX settings'),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget orderBook() {
    final rows = (book['orders'] as List? ?? []).cast<Map>();
    final asks = rows.where((o) => o['sell'] == true).toList().reversed;
    final bids = rows.where((o) => o['sell'] == false);
    Widget row(String a, String b, String c, [Color? color]) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Text(
              a,
              style: TextStyle(color: color, fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(flex: 4, child: Text(b, textAlign: TextAlign.center)),
          Expanded(flex: 3, child: Text(c, textAlign: TextAlign.right)),
        ],
      ),
    );
    Widget entry(Map o) => InkWell(
      onTap: blocked != null
          ? null
          : () => change(() {
              limit = true;
              price.text = _coins(o['rate']);
              fromLots();
            }),
      child: row(
        _coins(o['rate']),
        _coins(o[cumulative ? 'cumulative' : 'quantity']),
        o['epoch']?.toString() ?? '—',
        o['sell'] == true ? _red : _green,
      ),
    );
    return _panel(context, [
      Row(
        children: [
          const Expanded(child: Text('Order Books', style: _heading)),
          if (book['epoch'] != null) Text("Epoch ${book['epoch']}"),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh order book',
            onPressed: updating || estimating
                ? null
                : () => setState(() {
                    refresh();
                  }),
          ),
        ],
      ),
      if (warning != null)
        Text(
          warning!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      if (updating) const LinearProgressIndicator(),
      Row(
        children: [
          const Text('Depth '),
          DropdownButton<int>(
            value: depth,
            items: [
              for (final n in [10, 25, 50])
                DropdownMenuItem(value: n, child: Text('$n')),
            ],
            onChanged: updating
                ? null
                : (v) => setState(() {
                    depth = v!;
                    refresh();
                  }),
          ),
          const Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('Cumulative'),
              ),
            ),
          ),
          Checkbox(
            value: cumulative,
            onChanged: (x) => setState(() => cumulative = x == true),
          ),
        ],
      ),
      if ((book['queued'] ?? 0) > 0)
        Text("${book['queued']} orders in this epoch"),
      row(
        'Price ($quote)',
        cumulative ? 'Total ($base)' : 'Amount ($base)',
        'Epoch',
      ),
      if (asks.isEmpty) row('—', '—', '—'),
      for (final o in asks) entry(o),
      Row(
        children: [
          const Expanded(child: Divider()),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(
              "${_coins(book['mid'] ?? spot)} $quote",
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
          const Expanded(child: Divider()),
        ],
      ),
      for (final o in bids) entry(o),
      if (bids.isEmpty) row('—', '—', '—'),
    ]);
  }

  Widget orders() {
    final orders = history
        ? historical
        : (book['activeOrders'] as List? ??
              (parent.data['orders'] as List)
                  .where(
                    (o) =>
                        o['host'] == market['host'] &&
                        o['market'] == market['market'] &&
                        o['active'] == true,
                  )
                  .toList());
    return _panel(context, [
      GioSegments(
        const ['Open Orders', 'Trade History'],
        history ? 1 : 0,
        (i) => setState(() {
          history = i == 1;
          if (history) loadOrders();
        }),
      ),
      if (history && loadingOrders) const LinearProgressIndicator(),
      if (history && historyError != null) Text(historyError!),
      if (orders.isEmpty &&
          !(history && (loadingOrders || historyError != null)))
        const Center(child: Text('No orders')),
      for (final o in orders)
        ExpansionTile(
          key: ValueKey(o['id']),
          tilePadding: EdgeInsets.zero,
          title: Text(
            "${o['sell'] == true ? 'Sell' : 'Buy'} $base/$quote · ${o['type']}",
          ),
          subtitle: Text(
            "${o['status']} · ${_date((o['stamp'] ?? 0) ~/ 1000)}",
          ),
          children: [
            if (o['type'] == 'limit') ...[
              valueRow('Price', "${_coins(o['rate'])} $quote"),
              valueRow(
                'Duration',
                o['immediate'] == true ? 'Immediate' : 'Standing',
              ),
            ],
            valueRow(
              'Amount',
              "${_coins(o['quantity'])} ${o['type'] == 'market' && o['sell'] == false ? quote : base}",
            ),
            valueRow(
              'Filled',
              "${_coins(o['filled'])}  ${o['fillPercent'] ?? ''}",
            ),
            if (o['settled'] != null) valueRow('Settled', o['settled']),
            if (o['fees'] != null) ...[
              valueRow(
                'Funding fees',
                "${_coins(o['fees']['funding'])} ${o['sell'] ? base : quote}",
              ),
              valueRow(
                'Swap fees',
                "${_coins(o['fees']['swap'])} ${o['sell'] ? base : quote}",
              ),
              valueRow(
                'Redemption fees',
                "${_coins(o['fees']['redemption'])} ${o['sell'] ? quote : base}",
              ),
            ],
            SelectableText(o['id']),
            for (final match in o['matches'] ?? [])
              ExpansionTile(
                title: Text(
                  "${_coins(match['quantity'])} $base at ${_coins(match['rate'])} $quote",
                ),
                subtitle: Text(
                  "${match['status']}${match['revoked'] == true ? ' · Revoked' : ''}",
                ),
                children: [
                  SelectableText("Match ID\n${match['id']}"),
                  for (final key in ['swap', 'redeem', 'refund'])
                    if (match[key] != null)
                      SelectableText("$key\n${match[key]}"),
                ],
              ),
            if (o['canCancel'] == true)
              TextButton(
                onPressed: () => parent.run(() async {
                  if (!await confirmAction(
                        context,
                        'Cancel order?',
                        "${o['host']} · $base/$quote\n${o['id']}",
                      ) ||
                      !mounted ||
                      !parent.foreground) {
                    return;
                  }
                  await backend.perform('dexCancel', {'orderID': o['id']});
                  if (mounted) await parent.load();
                }),
                child: const Text('Cancel order'),
              ),
          ],
        ),
      if (history && cursor != null)
        OutlinedButton(
          onPressed: loadingOrders
              ? null
              : () => setState(() {
                  loadOrders(more: true);
                }),
          child: const Text('Load more orders'),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _panel(context, [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: selector(
                'DEX Server',
                markets.map<String>((m) => m['host']).toSet().toList(),
                market['host'],
                (v) => select(markets.firstWhere((m) => m['host'] == v)),
              ),
            ),
            IconButton(
              tooltip: 'DCRDEX settings',
              onPressed: updating || estimating
                  ? null
                  : () => widget.settings(market['host']),
              icon: const Icon(Icons.settings_outlined),
            ),
          ],
        ),
        _gap,
        selector(
          'Currency pair',
          [for (final p in pairs) "${p['base']}/${p['quote']}"],
          '$base/$quote',
          (v) => select(
            pairs.firstWhere((p) => "${p['base']}/${p['quote']}" == v),
          ),
          icon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [const SizedBox(width: 8), _coin(base), _coin(quote)],
          ),
        ),
      ]),
      stats(),
      ..._pendingBonds(market),
      LayoutBuilder(
        builder: (context, box) => box.maxWidth < 650
            ? Column(children: [form(), orderBook()])
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: form()),
                  const SizedBox(width: 12),
                  Expanded(child: orderBook()),
                ],
              ),
      ),
      orders(),
    ],
  );
}
