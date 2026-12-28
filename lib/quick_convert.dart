part of 'wallet_screens.dart';

class _ConvertAccount {
  const _ConvertAccount(
    this.symbol,
    this.network,
    this.name,
    this.params, {
    this.spendable,
    this.canSpend = true,
  });
  final String symbol, network, name;
  final String? spendable;
  final bool canSpend;
  final Map<String, Object?> params;
  String get label => '$symbol · $network · $name';
}

/// Provider orders and their funding transactions are separate approvals.
class QuickConvert extends StatefulWidget {
  const QuickConvert(this.backend, {super.key, this.hidden = false});
  final WalletBackend backend;
  final bool hidden;
  @override
  State<QuickConvert> createState() => _QuickConvertState();
}

class _QuickConvertState extends State<QuickConvert>
    with WidgetsBindingObserver {
  final amount = TextEditingController();
  final accounts = <_ConvertAccount>[];
  _ConvertAccount? from, to;
  bool busy = false, enabled = false, partial = false, submitted = false;
  String? error, receipt;
  Map<String, dynamic>? order;
  int session = 0;
  WalletBackend get backend => widget.backend;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    run(load);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) session++;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    amount.dispose();
    super.dispose();
  }

  bool current(int generation) =>
      mounted &&
      generation == session &&
      ModalRoute.isCurrentOf(context) == true;

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } on Object catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load() async {
    final info = await backend.call('exchangeHistory');
    enabled = info['enabled'] == true;
    accounts.clear();
    from = to = null;
    partial = false;
    if (!enabled) return;
    final status = await backend.call('status');
    for (final w in status['wallets'] as List) {
      if (w['opened'] != true) continue;
      final symbol = w['asset'] as String;
      try {
        final reply = await backend.call('accounts', {'walletId': w['id']});
        for (final a in reply['accounts'] as List) {
          if (a['canSendReceive'] != true) continue;
          accounts.add(
            _ConvertAccount(
              symbol,
              _coinNames[symbol] ?? symbol,
              '${w["name"]} / ${a["name"]}',
              {'walletId': w['id'], 'account': a['number'], 'symbol': symbol},
              canSpend: w['watchOnly'] != true && a['canSend'] != false,
              spendable: a['spendable'],
            ),
          );
        }
      } on WalletBackendException {
        partial = true;
      }
    }
    if ((info['servers'] as List).contains('trocador')) {
      final catalog = await _networkCatalog(backend, sending: true);
      partial = partial || catalog.partial;
      for (final a in catalog.rows) {
        if (!a.mainnet || a.custom) continue;
        if (a.chainId != null &&
            !const {1, 56, 137, 43114, 8453, 42161, 10}.contains(a.chainId)) {
          continue;
        }
        accounts.add(
          _ConvertAccount(a.symbol, a.network, a.profile, {
            'walletId': ?a.walletId,
            'chain': ?a.chain,
            'chainId': ?a.chainId,
            'profileId': ?a.profileId,
            'contract': ?a.contract,
            'symbol': a.symbol,
          }),
        );
      }
    }
    from = accounts.where((a) => a.canSpend).firstOrNull;
    to = accounts.where((a) => a.symbol != from?.symbol).firstOrNull;
  }

  void pair(_ConvertAccount? source, _ConvertAccount? destination) {
    setState(() {
      from = source;
      to = destination?.symbol == source?.symbol
          ? accounts.where((a) => a.symbol != source?.symbol).firstOrNull
          : destination;
      amount.clear();
      error = null;
    });
  }

  Future<void> maximum() async {
    final reply = await backend.call('convertMax', {'from': from!.params});
    if (mounted) amount.text = reply['amount'] as String;
  }

  Future<void> preview() async {
    final generation = session;
    final src = from!, dst = to!;
    final value = amount.text.trim().replaceAll(',', '.');
    if (!RegExp(r'^\d{1,11}(\.\d{1,8})?$').hasMatch(value) ||
        !RegExp('[1-9]').hasMatch(value)) {
      throw const WalletBackendException(
        'Enter a positive amount with up to 8 decimal places.',
      );
    }
    final q = await backend.perform('convertPreview', {
      'from': src.params,
      'to': dst.params,
      'amount': value,
    });
    if (!mounted || !current(generation)) return;
    final offers = (q['offers'] as List).cast<Map>();
    final limits = (q['limits'] as List).cast<Map>();
    String range(Map r) =>
        'Min ${r["min"]}${r["max"] == 0 ? "" : " · Max ${r["max"]}"} ${src.symbol}';
    if (offers.isEmpty) {
      error = [
        'No provider quoted this amount and network pair.',
        for (final r in limits) '${r["server"]} · ${range(r)}',
      ].join('\n');
      return;
    }
    final best = offers.first;
    final approved = await confirmAction(
      context,
      'Create conversion order?',
      [
        'Send $value ${src.label}',
        'Estimated receipt ${best["receive"]} ${dst.label}',
        '',
        'Best estimate · ${best["server"]}',
        '1 ${src.symbol} ≈ ${best["rate"]} ${dst.symbol}',
        range(best),
        for (final r in offers.skip(1))
          '${r["server"]} · ${r["receive"]} ${dst.symbol}',
        '',
        'Receive at ${q["destination"]}',
        'Refund to ${q["refund"]}',
        '',
        'Dreacot conversion fee · 0%',
        'The provider receives both addresses and may require identity verification. Rates can change. Review transfer fees separately before funding.',
      ].join('\n'),
    );
    if (!approved || !current(generation)) return;
    if (DateTime.now().millisecondsSinceEpoch >= (q['expires'] as int) * 1000) {
      error = 'Quote expired. Preview again.';
      return;
    }
    order = await backend.perform('convertCreate', {'quote': q['quote']});
  }

  Future<void> fund() async {
    final generation = session;
    final src = from!, o = order!;
    final p = src.params;
    final latest = await backend.perform('exchangeRefresh', {'uuid': o['id']});
    if (!mounted || !current(generation)) return;
    if (latest['awaitingDeposit'] != true ||
        latest['id'] != o['id'] ||
        latest['address'] != o['address'] ||
        latest['amount'] != o['amount'] ||
        latest['destination'] != o['destination'] ||
        latest['server'] != o['server']) {
      throw const WalletBackendException(
        'Deposit unavailable. Check conversion history before sending.',
      );
    }
    final checked = Stopwatch()..start();
    final deposit = o['address'] as String;
    final value = amount.text.trim().replaceAll(',', '.');
    final isEvm = p['chainId'] != null, isChain = p['chain'] != null;
    final tx = <String, Object?>{
      'walletId': ?p['walletId'],
      'amount': value,
      if (isEvm || isChain) ...{
        'recipient': deposit,
        'asset': p['contract'] ?? src.symbol,
        'chain': ?p['chain'],
        'profileId': ?p['profileId'],
        'chainId': ?p['chainId'],
        if (isEvm) 'speed': 'standard',
        if (isChain) 'address': o['refund'],
      } else ...{
        'address': deposit,
        'accountNumber': p['account'],
      },
    };
    final review = await backend.perform(
      isEvm
          ? 'evmReview'
          : isChain
          ? 'chainReview'
          : 'sendPrepare',
      tx,
    );
    if (!mounted || !current(generation)) return;
    final fee = isEvm
        ? '${review["maxFee"]} ${review["network"]["symbol"]}'
        : review['fee'];
    if (!await confirmAction(
          context,
          'Send deposit on ${src.network}?',
          [
            '$value ${src.label}',
            'Order ${o["id"]} · ${o["server"]}',
            'Deposit address\n$deposit',
            'Network fee · $fee',
            if (review['serviceFee'] != null)
              'Send processing fee · ${review["serviceFee"]}\n${review["serviceFeeAddress"]}',
            'Verify the provider’s deposit deadline. This transfer cannot be reversed.',
          ].join('\n\n'),
        ) ||
        !mounted ||
        !current(generation)) {
      return;
    }
    final pass = await spendingPrompt(context, 'Authorize deposit');
    if (pass == null || !current(generation)) return;
    if (checked.elapsed >= const Duration(minutes: 1)) {
      throw const WalletBackendException(
        'Review the deposit again to refresh the order status.',
      );
    }
    // Never automatically submit a second deposit after an ambiguous response.
    submitted = true;
    final result = await backend.perform(
      isEvm
          ? 'evmSend'
          : isChain
          ? 'chainSend'
          : 'sendBroadcast',
      {
        ...tx,
        'passphrase': pass,
        if (isEvm || isChain) ...{
          'confirmMainnet': true,
          'reviewId': isEvm ? review['reviewId'] : review['id'],
        } else ...{
          'draft': review['draft'],
          'serviceFee': ?review['serviceFee'],
          'serviceFeeAddress': ?review['serviceFeeAddress'],
        },
      },
    );
    receipt = '${result["state"] ?? "Submitted"} · ${result["hash"]}';
  }

  Widget picker(bool source) {
    final selected = source ? from : to;
    return DropdownButtonFormField<_ConvertAccount>(
      key: ValueKey((source, selected)),
      isExpanded: true,
      initialValue: selected,
      decoration: InputDecoration(
        labelText: source ? 'From' : 'To',
        border: const OutlineInputBorder(),
      ),
      items: [
        for (final a in accounts)
          if (source ? a.canSpend : a.symbol != from?.symbol)
            DropdownMenuItem(
              value: a,
              child: Text(a.label, overflow: TextOverflow.ellipsis),
            ),
      ],
      onChanged: busy
          ? null
          : (a) => source
                ? pair(a, to)
                : setState(() {
                    to = a;
                    error = null;
                  }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final o = order;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Quick Convert'),
        actions: [
          IconButton(
            tooltip: 'Conversion history',
            icon: const Icon(Icons.history),
            onPressed: busy
                ? null
                : () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => Scaffold(
                        appBar: AppBar(title: const Text('Conversion history')),
                        body: SafeArea(
                          child: LiveTrade(
                            backend,
                            embedded: true,
                            history: true,
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (busy && ModalRoute.isCurrentOf(context) == true)
                  const LinearProgressIndicator(),
                if (error != null)
                  SelectableText(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (o != null) ...[
                  Text(
                    'Order created · ${o["server"]}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  SelectableText(
                    'Order ID\n${o["id"]}\n\nDeposit ${o["amount"]} ${from!.label}\n${o["address"]}\n\nExpected ${o["ordered"]} ${to!.label}\n${o["destination"]}',
                  ),
                  if (submitted)
                    SelectableText(
                      receipt ?? 'Check transaction history before retrying.',
                    )
                  else ...[
                    const Text(
                      'No funds sent yet. Check the provider’s deposit deadline before sending.',
                    ),
                    FilledButton(
                      onPressed: busy ? null : () => run(fund),
                      child: const Text('Review deposit and fees'),
                    ),
                  ],
                ] else if (!enabled && !busy) ...[
                  const Text(
                    'Use mainnet and enable Exchange API in Network Privacy to compare quotes.',
                  ),
                  OutlinedButton(
                    onPressed: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => AppSettings(backend: backend),
                        ),
                      );
                      if (mounted) run(load);
                    },
                    child: const Text('Network Privacy'),
                  ),
                ] else if (from != null && to != null) ...[
                  if (partial) const Text('Some wallets could not be loaded.'),
                  const SizedBox(height: 12),
                  picker(true),
                  if (!widget.hidden && from!.spendable != null)
                    Text('Spendable · ${from!.spendable}'),
                  TextField(
                    controller: amount,
                    enabled: !busy,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Amount',
                      suffixText: from!.symbol,
                      suffixIcon:
                          from!.params.containsKey('account') && !widget.hidden
                          ? TextButton(
                              onPressed: busy ? null : () => run(maximum),
                              child: const Text('Max'),
                            )
                          : null,
                    ),
                  ),
                  Center(
                    child: IconButton.filledTonal(
                      tooltip: 'Reverse conversion',
                      onPressed: busy || !to!.canSpend
                          ? null
                          : () => pair(to, from),
                      icon: const Icon(Icons.swap_vert),
                    ),
                  ),
                  picker(false),
                  const SizedBox(height: 20),
                  const Text(
                    'Preview compares provider estimates for this amount. Only supported assets and networks are listed. Custom tokens are excluded.',
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: busy ? null : () => run(preview),
                    child: const Text('Preview conversion'),
                  ),
                ] else if (!busy)
                  const Text(
                    'Open two different supported assets, including a spendable account. Network tokens require a provider with explicit network support.',
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
