import 'package:flutter/material.dart';
import 'backend/wallet_backend.dart';
import 'backend/operations.dart';
import 'gio_settings.dart';
import 'wallet_services.dart';

/// Reuse the same review and native operation handling for both trade routes.
class LiveTrade extends StatefulWidget {
  const LiveTrade(
    this.backend, {
    super.key,
    this.dex = false,
    this.from,
    this.to,
  });
  final WalletBackend backend;
  final bool dex;
  final int? from, to;
  @override
  State<LiveTrade> createState() => _TradeState();
}

class _TradeState extends State<LiveTrade> {
  bool busy = false, sell = true;
  Map data = {}, server = {}, book = {};
  List accounts = [], targets = [], wallets = [];
  int? source, destination, wallet;
  String? provider, error, message;
  String host = '',
      certificate = '',
      amount = '',
      bondLots = '1',
      lots = '1',
      rate = '';
  Map? market;
  WalletBackend get backend => widget.backend;
  @override
  void initState() {
    super.initState();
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

  Future<List> eligible(int id) async =>
      ((await backend.call('accounts', {'walletId': id}))['accounts'] as List)
          .where((a) => a['canSendReceive'] == true)
          .toList();
  Future<void> load() async {
    if (widget.dex) {
      data = await backend.perform('dexOpen');
      wallets = ((await backend.call('status'))['wallets'] as List)
          .where((w) => w['opened'] == true && w['watchOnly'] != true)
          .toList();
    } else {
      data = await backend.call('exchangeHistory');
      if (widget.from != null) {
        accounts = await eligible(widget.from!);
        targets = await eligible(widget.to!);
        source = accounts.firstOrNull?['number'];
        destination = targets.firstOrNull?['number'];
      }
    }
  }

  Future<void> quote() async {
    final q = await backend.perform('exchangeQuote', {
      'walletId': widget.from,
      'destinationId': widget.to,
      'account': source,
      'destinationAccount': destination,
      'server': provider,
      'amount': amount,
    });
    if (!mounted ||
        !await confirmAction(
          context,
          'Create exchange order',
          "${q['server']}\n${q['amount']} ${q['from']} → ${q['receive']} ${q['to']} (estimated)\nRate ${q['rate']}\n\nReceive at ${q['destination']}\n\nRefund to ${q['refund']}\n\nThe provider will receive both addresses. Funding requires a separate send.",
        )) {
      return;
    }
    final order = await backend.perform('exchangeCreate', {
      'quote': q['quote'],
    });
    message = "Order ${order['id']} created. No funds sent.";
    await load();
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
  Future<void> login() async {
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
  }

  Future<void> review(Map row, {bool bond = false}) async {
    final result = await backend.perform(bond ? 'dexBondReview' : 'dexReview', {
      'host': bond ? host : row['host'],
      'certificate': certificate,
      'asset': row['asset'],
      'lots': int.tryParse(bond ? bondLots : lots),
      'rate': int.tryParse(rate),
      'sell': sell,
      'market': row['market'],
    });
    final summary = bond
        ? "${result['host']}\nLock ${result['amount']} atomic units of ${result['asset']} as a fidelity bond.\nFee buffer ${result['buffer']} atomic units. Automatic renewal is off."
        : "${result['host']} · ${result['market']}\n${result['sell'] == true ? 'Sell' : 'Buy'} ${result['quantity']} base atomic units\nLimit rate ${result['rate']} (× 10⁻⁸)\nMaximum swap fees ${result['estimate']?['swap']?['estimate']?['maxFees']} atomic units. Redemption fees also apply.\nThis order stays open until filled or canceled.";
    if (!mounted ||
        !await confirmAction(
          context,
          bond ? 'Post bond' : 'Submit limit order',
          summary,
        ) ||
        !mounted) {
      return;
    }
    final pw = await dexPassword();
    if (pw == null) return;
    final placed = await backend.perform('dexConfirm', {
      'review': result['review'],
      'password': pw,
    });
    message = 'Submitted · ${placed["id"]}';
    await load();
  }

  Future<void> backup() async {
    final pw = await dexPassword();
    if (pw == null) return;
    final res = await backend.perform('dexSeed', {'password': pw});
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Backup DEX seed'),
        content: Text(
          'Write this down privately and store it offline.\n\n${res["seed"]}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  List<Widget> dex() => [
    if (data['loggedIn'] != true) ...[
      const Text('Use a separate trading password for your DCRDEX account.'),
      FilledButton(
        onPressed: () => run(login),
        child: Text(
          data['initialized'] == true ? 'Sign in' : 'Set trading password',
        ),
      ),
    ] else ...[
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
          accounts = await eligible(v!);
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
            onPressed: () => run(() => review(row, bond: true)),
            child: Text(
              "Review ${row['symbol']} bond · ${row['amount']} atoms per tier",
            ),
          ),
      ],
      Group('Markets', [
        if ((data['markets'] as List).isEmpty)
          const ListTile(title: Text('No connected markets')),
        for (final row in data['markets'])
          ListTile(
            title: Text(row['market']),
            subtitle: Text(row['host']),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => run(() async {
              book = await backend.perform('dexBook', {
                'host': row['host'],
                'market': row['market'],
              });
              market = row;
            }),
          ),
      ]),
      if (market != null) ...[
        Group("${market!['market']} · Order book", [
          for (final o in book['orders'])
            valueRow(
              "${o['sell'] == true ? 'Ask' : 'Bid'} ${o['quantity']}",
              o['rate'].toString(),
            ),
        ]),
        Text(
          "Lot size ${market!['lot']} base atoms · Rate step ${market!['step']}",
        ),
        SwitchListTile(
          title: Text(sell ? 'Sell' : 'Buy'),
          value: sell,
          onChanged: (v) => setState(() => sell = v),
        ),
        field('Lots', (v) => lots = v, initial: '1', number: true),
        field('Limit rate (price × 100000000)', (v) => rate = v, number: true),
        FilledButton(
          onPressed: () => run(() => review(market!)),
          child: const Text('Review limit order'),
        ),
      ],
      Group('Orders', [
        for (final order in data['orders'])
          ExpansionTile(
            title: Text("${order['market']} · ${order['status']}"),
            subtitle: Text(
              "${order['host']} · ${order['filled']}/${order['quantity']}",
            ),
            children: [
              SelectableText(order['id']),
              if (order['active'] == true)
                TextButton(
                  onPressed: () => run(() async {
                    if (await confirmAction(
                      context,
                      'Cancel order?',
                      order['id'],
                    )) {
                      await backend.perform('dexCancel', {
                        'orderID': order['id'],
                      });
                      await load();
                    }
                  }),
                  child: const Text('Cancel order'),
                ),
            ],
          ),
      ]),
    ],
  ];
  @override
  Widget build(BuildContext context) => PageList(
    widget.dex ? 'DCRDEX' : 'Centralized Exchange',
    [
      if (busy) const LinearProgressIndicator(),
      if (error != null)
        SelectableText(
          error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      if (message != null) SelectableText(message!),
      if (data.isNotEmpty)
        AbsorbPointer(
          absorbing: busy,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final w in widget.dex ? dex() : exchange())
                Padding(padding: const EdgeInsets.only(top: 12), child: w),
            ],
          ),
        ),
    ],
    actions: [
      IconButton(
        onPressed: busy ? null : () => run(load),
        tooltip: 'Refresh',
        icon: const Icon(Icons.refresh),
      ),
    ],
  );
}
