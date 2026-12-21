import 'dart:async';
import 'package:flutter/material.dart';
import 'backend/wallet_backend.dart';
import 'backend/operations.dart';
import 'gio_settings.dart';
import 'wallet_services.dart';
import 'gio_preferences.dart';
import 'exchange_wallets.dart';

part 'live_market.dart';
part 'live_exchange.dart';

/// Only the visible tab owns a native operation, book timer or schedule.
class LiveTradeTabs extends StatefulWidget {
  const LiveTradeTabs({
    super.key,
    required this.backend,
    this.estimates,
    this.showHistory = false,
  });
  final bool showHistory;
  final WalletBackend backend;
  final ValueNotifier<List<String>>? estimates;
  @override
  State<LiveTradeTabs> createState() => _LiveTradeTabsState();
}

class _LiveTradeTabsState extends State<LiveTradeTabs> {
  late int tab = widget.showHistory ? 2 : 0;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      GioSegments(
        const ['DCRDEX', 'Centralized Exchange', 'Trade History'],
        tab,
        (i) => setState(() => tab = i),
      ),
      Expanded(
        child: LiveTrade(
          widget.backend,
          key: ValueKey(tab),
          dex: tab == 0,
          embedded: true,
          history: tab == 2,
          estimates: widget.estimates,
          viewAll: () => setState(() => tab = 2),
        ),
      ),
    ],
  );
}

class GioSegments extends StatelessWidget {
  const GioSegments(this.items, this.selected, this.onChange, {super.key});
  final List<String> items;
  final int selected;
  final ValueChanged<int> onChange;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: dark ? colors.surfaceContainerHigh : const Color(0xffe8ebef),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          for (final (i, title) in items.indexed)
            Expanded(
              flex: 6 + translate(context, title).length,
              child: Semantics(
                selected: i == selected,
                button: true,
                child: Material(
                  color: i == selected ? colors.surface : Colors.transparent,
                  borderRadius: BorderRadius.circular(11),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(11),
                    onTap: () => onChange(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 9,
                        horizontal: 3,
                      ),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            translate(context, title),
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: i == selected
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: i == selected
                                  ? colors.onSurface
                                  : colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Widget _coin(String symbol) => Image.asset(
  symbol == 'DCR'
      ? 'assets/logo_dcr_blue.png'
      : 'assets/go_logo_${symbol.toLowerCase()}.png',
  width: 20,
  height: 20,
  errorBuilder: (_, _, _) => const Icon(Icons.currency_exchange, size: 18),
);
Widget _panel(BuildContext context, List<Widget> children) => Container(
  margin: const EdgeInsets.only(bottom: 12),
  padding: const EdgeInsets.all(14),
  decoration: BoxDecoration(
    color: Theme.of(context).colorScheme.surface,
    borderRadius: BorderRadius.circular(12),
    border: Border.all(
      color: Theme.of(context).dividerColor.withValues(alpha: .25),
    ),
  ),
  child: Material(
    type: MaterialType.transparency,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  ),
);
const _heading = TextStyle(fontSize: 17, fontWeight: FontWeight.w600);
const _gap = SizedBox(height: 12);
String _decimal(num? value) => value == null
    ? '—'
    : value.toStringAsFixed(8).replaceFirst(RegExp(r'\.?0+$'), '');
String _date(int? seconds) => seconds == null || seconds == 0
    ? '—'
    : DateTime.fromMillisecondsSinceEpoch(
        seconds * 1000,
      ).toLocal().toString().substring(0, 16);

/// Reuse the same review and native operation handling for both trade routes.
class LiveTrade extends StatefulWidget {
  const LiveTrade(
    this.backend, {
    super.key,
    this.dex = false,
    this.from,
    this.to,
    this.embedded = false,
    this.history = false,
    this.estimates,
    this.viewAll,
  });
  final WalletBackend backend;
  final bool dex, embedded, history;
  final ValueNotifier<List<String>>? estimates;
  final VoidCallback? viewAll;
  final int? from, to;
  @override
  State<LiveTrade> createState() => _TradeState();
}

class _TradeState extends State<LiveTrade> with WidgetsBindingObserver {
  int intervalHours = 0;
  Timer? timer;
  int generation = 0, seedGeneration = 0;
  bool foreground = true;
  String? schedule;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    super.dispose();
  }

  void cancelSchedule() => setState(() => stopSchedule('Schedule stopped.'));
  void stopSchedule([String? reason]) {
    generation++;
    timer?.cancel();
    timer = null;
    schedule = null;
    intervalHours = 0;
    if (reason != null) message = reason;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (!foreground) seedGeneration++;
    if (!foreground && intervalHours > 0) {
      setState(
        () =>
            stopSchedule('Schedule stopped when the app left the foreground.'),
      );
    }
  }

  bool active(int token) =>
      mounted &&
      foreground &&
      generation == token &&
      ModalRoute.of(context)?.isCurrent == true;

  void repeat(
    Map<String, Object?> params,
    Map approved,
    String previous,
    int token,
    int remaining,
  ) {
    final wait = Duration(hours: intervalHours);
    schedule =
        'Next order check at ${TimeOfDay.fromDateTime(DateTime.now().add(wait)).format(context)} · $remaining remaining';
    timer = Timer(wait, () {
      if (!mounted) return;
      if (!active(token) || busy) {
        setState(
          () => stopSchedule(
            'Schedule stopped. Check the last order before restarting.',
          ),
        );
        return;
      }
      run(() async {
        try {
          final last = await backend.perform('exchangeRefresh', {
            'uuid': previous,
          });
          if (!active(token)) return;
          if (last['completed'] != true) {
            stopSchedule('Schedule stopped. Previous order incomplete.');
            return;
          }
          final fresh = await backend.perform('exchangeQuote', params);
          if (!active(token)) return;
          if (!matchesApproval(approved, fresh)) {
            stopSchedule('Schedule stopped. Quote or wallet details changed.');
            return;
          }
          final order = await backend.perform('exchangeCreate', {
            'quote': fresh['quote'],
          });
          if (!mounted) return;
          message = "Order ${order['id']} created. No funds sent.";
          await load();
          if (active(token) && remaining > 1) {
            repeat(params, approved, order['id'], token, remaining - 1);
          } else {
            stopSchedule();
          }
        } finally {
          if (mounted && token == generation && timer?.isActive != true) {
            stopSchedule();
          }
        }
      });
    });
  }

  bool busy = false, setup = false;
  Map data = {}, server = {};
  List accounts = [], targets = [], wallets = [];
  int? source, destination, wallet;
  String? provider, error, message;
  String host = '', certificate = '', amount = '', bondLots = '1';
  WalletBackend get backend => widget.backend;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    run(load);
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
      error = null;
    });
    try {
      await task();
    } on Object catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<List> eligible(int id, {bool spending = false}) async =>
      ((await backend.call('accounts', {'walletId': id}))['accounts'] as List)
          .where(
            (a) =>
                a['canSendReceive'] == true &&
                (!spending || a['canSend'] != false),
          )
          .toList();
  // Switching tabs can overlap the previous tab's final order-book request.
  // Retry only read operations rejected before a native job could start.
  Future<Map> _snapshot(String method) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await backend.perform(method);
      } on WalletBackendException catch (error) {
        if (!mounted ||
            attempt >= 12 ||
            error.message != 'a wallet operation is in progress') {
          rethrow;
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (!mounted) rethrow;
      }
    }
  }

  Future<void> load() async {
    if (!mounted) return;
    if (widget.dex) {
      data = await _snapshot('dexOpen');
      if (!mounted) return;
      wallets = ((await backend.call('status'))['wallets'] as List)
          .where((w) => w['opened'] == true && w['watchOnly'] != true)
          .toList();
    } else {
      data = await _snapshot('exchangeHistory');
      if (!mounted) return;
      if (widget.embedded && !widget.history) {
        final status = await backend.call('status');
        wallets = (status['wallets'] as List)
            .where((w) => w['opened'] == true)
            .toList();
      }
      if (widget.from != null) {
        accounts = await eligible(widget.from!, spending: true);
        targets = await eligible(widget.to!);
        source = accounts.firstOrNull?['number'];
        destination = targets.firstOrNull?['number'];
      }
    }
  }

  Future<void> quote([Map<String, Object?>? chosen]) async {
    final token = generation;
    final params =
        chosen ??
        <String, Object?>{
          'walletId': widget.from,
          'destinationId': widget.to,
          'account': source,
          'destinationAccount': destination,
          'server': provider,
          'amount': amount,
        };
    final q = await backend.perform('exchangeQuote', params);
    final note = intervalHours == 0
        ? ''
        : '\n\nAuthorize up to two more orders every $intervalHours hour(s) with the same accounts, addresses, amount and provider. Each requires the previous order to complete and an estimate at least as high as this one. Keep this screen open. Funding each order is manual.';
    if (!mounted ||
        !await confirmAction(
          context,
          'Create exchange order',
          "${q['server']}\n${q['amount']} ${q['from']} → ${q['receive']} ${q['to']} (estimated)\nRate ${q['rate']}\n\nReceive at ${q['destination']}\n\nRefund to ${q['refund']}\n\nThe provider will receive both addresses. Funding requires a separate send.$note",
        )) {
      return;
    }
    if (!active(token)) return;
    final order = await backend.perform('exchangeCreate', {
      'quote': q['quote'],
    });
    message = "Order ${order['id']} created. No funds sent.";
    await load();
    if (intervalHours > 0 && active(token)) {
      repeat(params, q, order['id'], token, 2);
    }
  }

  Widget accountSelector(
    List rows,
    int? selected,
    String title,
    ValueChanged<int?> select,
  ) => DropdownButtonFormField<int>(
    key: ValueKey((title, selected)),
    isExpanded: true,
    decoration: InputDecoration(labelText: title),
    initialValue: selected,
    items: [
      for (final a in rows)
        DropdownMenuItem(
          value: a['number'] as int,
          child: Text(a['name'], overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) => setState(() => select(v)),
  );
  Widget field(
    String label,
    ValueChanged<String> change, {
    String initial = '',
    bool number = false,
  }) => TextFormField(
    key: ValueKey(label),
    initialValue: initial,
    keyboardType: number
        ? const TextInputType.numberWithOptions(decimal: true)
        : TextInputType.text,
    autocorrect: false,
    decoration: InputDecoration(labelText: label),
    onChanged: (v) => change(v.trim()),
  );
  List<Widget> exchange() => [
    if (data['enabled'] != true) ...[
      const Text('Live quotes require mainnet and Exchange API permission.'),
      OutlinedButton(
        onPressed: () async {
          await openPage(context, AppSettings(backend: backend));
          if (mounted) run(load);
        },
        child: const Text('Network Privacy'),
      ),
    ] else if (schedule != null) ...[
      Text(schedule!),
      OutlinedButton(
        onPressed: () => setState(() => stopSchedule('Schedule stopped.')),
        child: const Text('Stop schedule'),
      ),
    ] else if (widget.from != null) ...[
      accountSelector(accounts, source, 'Source account', (v) => source = v),
      accountSelector(
        targets,
        destination,
        'Destination account',
        (v) => destination = v,
      ),
      DropdownButtonFormField<String>(
        initialValue: provider,
        decoration: const InputDecoration(labelText: 'Exchange provider'),
        items: [
          for (final s in data['servers'])
            DropdownMenuItem(value: s as String, child: Text(s)),
        ],
        onChanged: (v) => setState(() => provider = v),
      ),
      field('Amount to exchange', (v) => amount = v, number: true),
      FilledButton(
        onPressed: provider == null || source == null || destination == null
            ? null
            : () => run(quote),
        child: const Text('Request quote'),
      ),
      DropdownButtonFormField<int>(
        key: ValueKey(intervalHours),
        initialValue: intervalHours,
        decoration: const InputDecoration(labelText: 'Order schedule'),
        items: [
          for (final h in [0, 1, 6, 24])
            DropdownMenuItem(
              value: h,
              child: Text(h == 0 ? 'Once' : '3 orders · every $h h'),
            ),
        ],
        onChanged: (h) => setState(() => intervalHours = h ?? 0),
      ),
    ],
    Group('Exchange orders', [
      if ((data['orders'] as List).isEmpty)
        const ListTile(title: Text('No orders')),
      for (final o in data['orders'])
        ExpansionTile(
          title: Text(
            "${o['amount']} ${o['from']} → ${o['receive']} ${o['to']}",
          ),
          subtitle: Text("${o['server']} · ${o['status']}"),
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: SelectableText(
                "Order ${o['id']}\nDeposit address\n${o['address']}\nExtra ID ${o['extraID']}\nReceive address\n${o['destination']}\n\nCheck the current order status and deposit deadline with the provider before sending.",
              ),
            ),
            if (data['enabled'] == true)
              TextButton(
                onPressed: () => run(() async {
                  await backend.perform('exchangeRefresh', {'uuid': o['id']});
                  await load();
                }),
                child: const Text('Refresh status'),
              ),
          ],
        ),
    ]),
  ];
  Future<String?> dexPassword() =>
      passwordFor(context, 'DCRDEX', label: 'Trading password');
  Future<void> login({bool restore = false}) async {
    String? seed;
    if (restore) {
      seed = await passwordFor(
        context,
        'Restore DCRDEX',
        label: 'DEX restoration seed',
      );
      if (seed == null || !mounted) return;
    }
    final pw = await dexPassword();
    if (pw == null || !mounted) return;
    final init = data['initialized'] != true;
    if (init) {
      final repeated = await passwordFor(
        context,
        'Confirm trading password',
        label: 'Trading password',
      );
      if (repeated == null) return;
      if (repeated != pw) {
        throw const WalletBackendException('Passwords do not match.');
      }
    }
    data = await backend.perform(init ? 'dexInit' : 'dexLogin', {
      'password': pw,
      if (seed != null) 'seed': seed.trim(),
    });
  }

  Future<void> linkWallet() async {
    if (!await confirmAction(
          context,
          'Link DEX wallet',
          "${wallets.firstWhere((w) => w['id'] == wallet)['name']} · ${accounts.firstWhere((a) => a['number'] == source)['name']}",
        ) ||
        !mounted) {
      return;
    }
    final pw = await dexPassword();
    if (pw == null || !mounted) return;
    final spending = await passwordFor(context, 'Unlock trading wallet');
    if (spending == null) return;
    await backend.perform('dexWallet', {
      'walletId': wallet,
      'account': source,
      'password': pw,
      'walletPassword': spending,
    });
    message = 'Wallet linked.';
    await load();
  }

  Future<void> review(Map row, {Map<String, Object?>? order}) async {
    final bond = order == null;
    final result = await backend.perform(
      bond ? 'dexBondReview' : 'dexReview',
      order ??
          {
            'host': host,
            'certificate': certificate,
            'asset': row['asset'],
            'lots': int.tryParse(bondLots),
          },
    );
    final market = result['marketOrder'] == true;
    final sell = result['sell'] == true;
    final side = sell ? 'Sell' : 'Buy';
    final qty = _coins(result['quantity']);
    final base = row['base'], quote = row['quote'];
    final amount = market && !sell
        ? 'Spend up to $qty $quote'
        : '$side $qty $base';
    final duration = result['immediate'] == true
        ? 'Any unmatched quantity will be canceled immediately.'
        : 'This order stays open until filled or canceled.';
    final summary = bond
        ? "${result['host']}\nLock ${_coins(result['amount'])} ${result['asset']} as a fidelity bond.\nFee buffer ${_coins(result['buffer'])} ${result['asset']}. Automatic renewal is off."
        : "${result['host']} · $base/$quote\n$amount ${market ? 'at market. There is no price limit. The execution price can differ from the estimate.' : 'at ${_coins(result['rate'])} $quote per $base.\n$duration'}\n\n${_fees(result['estimate'], sell, base, quote)}";
    if (!mounted ||
        !await confirmAction(
          context,
          bond
              ? 'Post bond'
              : market
              ? 'Submit market order'
              : 'Submit limit order',
          summary,
        ) ||
        !mounted) {
      return;
    }
    final pw = await dexPassword();
    if (pw == null || !mounted || !foreground) return;
    final placed = await backend.perform('dexConfirm', {
      'review': result['review'],
      'password': pw,
    });
    message = 'Submitted · ${placed["id"]}';
    await load();
  }

  Future<void> backup() async {
    final token = seedGeneration;
    final pw = await dexPassword();
    if (pw == null || !mounted || token != seedGeneration || !foreground) {
      return;
    }
    final res = await backend.perform('dexSeed', {'password': pw});
    if (!mounted || token != seedGeneration || !foreground) return;
    await showDexSeed(context, res['seed']);
  }

  List<Widget> dex() => [
    if (data['loggedIn'] != true) ...[
      const SizedBox(height: 28),
      Image.asset('assets/gio/logo_dcrdex.png', height: 94),
      const Center(
        child: Text(
          'DCRDEX',
          style: TextStyle(fontSize: 25, fontWeight: FontWeight.w600),
        ),
      ),
      const Text(
        'Use a separate trading password for your DCRDEX account.',
        textAlign: TextAlign.center,
      ),
      if (data['initialized'] != true)
        OutlinedButton(
          onPressed: () => run(() => login(restore: true)),
          child: const Text('Restore with DEX seed'),
        ),
      FilledButton(
        onPressed: () => run(login),
        child: Text(
          data['initialized'] == true ? 'Sign in' : 'Set trading password',
        ),
      ),
    ] else if ((data['markets'] as List).isNotEmpty && !setup) ...[
      _DexMarket(parent: this, settings: () => setState(() => setup = true)),
    ] else ...[
      if ((data['markets'] as List).isNotEmpty)
        TextButton.icon(
          onPressed: () => setState(() => setup = false),
          icon: const Icon(Icons.arrow_back),
          label: const Text('Back to market'),
        ),
      const Text('DCRDEX settings', style: _heading),
      OutlinedButton(
        onPressed: () => run(backup),
        child: const Text('Backup DEX seed'),
      ),
      DropdownButtonFormField<int>(
        decoration: const InputDecoration(labelText: 'Trading wallet'),
        initialValue: wallet,
        items: [
          for (final w in wallets)
            DropdownMenuItem(
              value: w['id'] as int,
              child: Text("${w['name']} · ${w['asset']}"),
            ),
        ],
        onChanged: (v) => run(() async {
          wallet = v;
          accounts = [];
          source = null;
          accounts = await eligible(v!, spending: true);
          source = accounts.firstOrNull?['number'];
        }),
      ),
      if (wallet != null)
        accountSelector(accounts, source, 'Trading account', (v) => source = v),
      OutlinedButton(
        onPressed: source == null ? null : () => run(linkWallet),
        child: const Text('Link wallet'),
      ),
      field(
        'DEX server (host:port)',
        (v) => setState(() {
          host = v;
          server = {};
        }),
      ),
      field(
        'Certificate PEM (optional)',
        (v) => setState(() {
          certificate = v;
          server = {};
        }),
      ),
      OutlinedButton(
        onPressed: host.isEmpty
            ? null
            : () => run(() async {
                server = await backend.perform('dexServer', {
                  'host': host,
                  'certificate': certificate,
                });
              }),
        child: const Text('Get server configuration'),
      ),
      if (server.isNotEmpty) ...[
        field('Bond strength', (v) => bondLots = v, initial: '1', number: true),
        for (final row in server['bonds'])
          OutlinedButton(
            onPressed: () => run(() => review(row)),
            child: Text(
              "Review ${row['symbol']} bond · ${row['amount']} atoms per tier",
            ),
          ),
      ],
    ],
  ];

  @override
  Widget build(BuildContext context) {
    final content = <Widget>[
      if (busy) const LinearProgressIndicator(),
      if (error != null) ...[
        SelectableText(
          error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
        OutlinedButton(
          onPressed: busy ? null : () => run(load),
          child: const Text('Retry'),
        ),
        if (widget.dex && error!.contains('privacy'))
          TextButton(
            onPressed: () async {
              await openPage(context, AppSettings(backend: backend));
              if (mounted) run(load);
            },
            child: const Text('Network Privacy'),
          ),
      ],
      if (message != null) SelectableText(message!),
      if (data.isNotEmpty)
        AbsorbPointer(
          key: const ValueKey('trade-content'),
          absorbing: busy,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.embedded && !widget.dex)
                if (widget.history) _History(this) else _Exchange(this)
              else
                for (final w in widget.dex ? dex() : exchange())
                  Padding(padding: const EdgeInsets.only(top: 12), child: w),
            ],
          ),
        ),
    ];
    if (widget.embedded) {
      return RefreshIndicator(
        onRefresh: () => run(load),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
          children: content,
        ),
      );
    }
    return PageList(
      widget.dex ? 'DCRDEX' : 'Centralized Exchange',
      content,
      actions: [
        IconButton(
          onPressed: busy ? null : () => run(load),
          tooltip: 'Refresh',
          icon: const Icon(Icons.refresh),
        ),
      ],
    );
  }
}

@visibleForTesting
bool matchesApproval(Map approved, Map current) {
  final min = approved['receive'], next = current['receive'];
  if (min is! num ||
      next is! num ||
      !min.isFinite ||
      !next.isFinite ||
      min <= 0 ||
      next < min ||
      current['quote'] == null) {
    return false;
  }
  return ['amount', 'from', 'to', 'server', 'destination', 'refund'].every(
    (k) =>
        approved[k] is String &&
        approved[k].isNotEmpty &&
        approved[k] == current[k],
  );
}
