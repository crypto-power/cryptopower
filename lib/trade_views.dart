import 'package:flutter/material.dart';
import 'gio_details.dart';
import 'gio_settings.dart';
import 'ui_session.dart';

class TradeHistory extends StatefulWidget {
  const TradeHistory({super.key});
  @override
  State<TradeHistory> createState() => _TradeHistoryState();
}

class _TradeHistoryState extends State<TradeHistory> {
  String filter = 'All servers', sort = 'Newest';
  @override
  Widget build(BuildContext context) {
    final orders = PreviewScope.of(context)!.orders;
    final rows = (sort == 'Newest' ? orders : orders.reversed).where(
      (o) => filter == 'All servers' || o.status.startsWith(filter),
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: picker(
                'Server',
                ['All servers', 'DCRDEX', 'Exchange'],
                filter,
                (v) => setState(() => filter = v),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: picker(
                'Sort',
                ['Newest', 'Oldest'],
                sort,
                (v) => setState(() => sort = v),
              ),
            ),
          ],
        ),
        if (rows.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('Orders you create will be shown here.'),
          ),
        for (final o in rows) orderTile(context, o),
      ],
    );
  }
}

Widget orderTile(
  BuildContext context,
  ({String from, String to, String status}) o,
) => ListTile(
  leading: const Icon(Icons.swap_horiz),
  title: Text('${o.from} → ${o.to}'),
  subtitle: Text(o.status),
  trailing: const Icon(Icons.chevron_right),
  onTap: () => openPage(
    context,
    OrderDetails(
      sending: o.from,
      receiving: o.to,
      status: o.status,
      expires: '10m',
    ),
  ),
);

class ExchangeForm extends StatefulWidget {
  const ExchangeForm({
    super.key,
    this.dex = false,
    this.server = 'dex.example',
  });
  final bool dex;
  final String server;
  @override
  State<ExchangeForm> createState() => _ExchangeFormState();
}

class _ExchangeFormState extends State<ExchangeForm> {
  bool buy = true, limit = false, immediate = false;
  String quantity = '', price = '0.00025', currency = 'LTC';
  static const prices = {'BTC': .00025, 'LTC': .2};
  double? number(String input) =>
      RegExp(r'^\d{1,8}(\.\d{1,8})?$').hasMatch(input)
      ? double.tryParse(input)
      : null;
  Widget field(String label, String value, ValueChanged<String> changed) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: TextFormField(
          key: ValueKey(label),
          initialValue: value,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: label,
            hintText: '0.00',
            errorText: value.isNotEmpty && (number(value) ?? 0) <= 0
                ? 'Invalid amount'
                : null,
          ),
          onChanged: (v) => setState(() => changed(v.trim())),
        ),
      );
  @override
  Widget build(BuildContext context) {
    final session = PreviewScope.of(context)!;
    final dex = widget.dex;
    final quote = dex ? 'BTC' : currency;
    final rate = limit ? number(price) ?? 0 : prices[quote]!;
    final units = number(quantity) ?? 0;
    final amount = dex && limit ? units * .1 : units;
    final total = amount * rate;
    final dcr = '${amount.toStringAsFixed(8)} DCR';
    final other = '${total.toStringAsFixed(8)} $quote';
    final from = dex && buy ? other : dcr;
    final to = dex && buy ? dcr : other;
    final sufficient = !dex || (buy ? total <= .05 : amount <= 4);
    final valid =
        sufficient &&
        total >= .000000005 &&
        (!dex || !limit || units == units.truncate());
    final form = Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (dex) ...[
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: true, label: Text('Buy')),
                  ButtonSegment(value: false, label: Text('Sell')),
                ],
                selected: {buy},
                onSelectionChanged: (v) => setState(() => buy = v.first),
              ),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Market')),
                  ButtonSegment(value: true, label: Text('Limit')),
                ],
                selected: {limit},
                onSelectionChanged: (v) => setState(() {
                  limit = v.first;
                  quantity = '';
                }),
              ),
              if (limit) ...[
                field('Price (BTC)', price, (v) => price = v),
                const Text('Lot size 0.1 DCR'),
              ],
            ] else ...[
              const Text(
                'Create order',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 20),
              ),
              const SizedBox(height: 8),
              const Text('Sample exchange'),
              picker(
                'Destination',
                ['LTC', 'BTC'],
                currency,
                (v) => setState(() => currency = v),
              ),
            ],
            field(
              limit
                  ? 'Lots'
                  : dex
                  ? 'Amount (DCR)'
                  : 'From (DCR)',
              quantity,
              (v) => quantity = v,
            ),
            if (limit) ...[
              if (units != units.truncate())
                Text(
                  'Enter whole lots',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              Text('Amount  $dcr'),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Immediate'),
                value: immediate,
                onChanged: (v) => setState(() => immediate = v!),
              ),
            ],
            Text(
              dex ? 'Total  $other' : 'To  $other',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text('1 DCR = $rate $quote'),
            if (dex) ...[
              Text(
                buy
                    ? 'Available balance  0.05 BTC'
                    : 'Available balance  4 DCR',
              ),
              const Text('Estimated fee  0.00001 DCR'),
              if (!sufficient)
                Text(
                  'Insufficient balance',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: !valid
                  ? null
                  : () async {
                      final accepted = await reviewPreview(
                        context,
                        'Confirm your order',
                        'I will give  $from\nI will get  $to${limit && immediate ? '\nImmediate order' : ''}',
                        action: 'Confirm order',
                      );
                      if (!context.mounted || !accepted) return;
                      final status = dex
                          ? 'DCRDEX · Open'
                          : 'Exchange · Pending';
                      session.order(from, to, status);
                      await openPage(
                        context,
                        OrderDetails(
                          sending: from,
                          receiving: to,
                          status: status,
                          expires: '10m',
                        ),
                      );
                    },
              child: Text(
                dex ? (buy ? 'Buy DCR' : 'Sell DCR') : 'Create order',
              ),
            ),
          ],
        ),
      ),
    );
    final book = Group('Order books', [
      valueRow('Price (BTC)', 'Amount (DCR)'),
      for (final (p, a) in const [
        ('0.000253', '1.8'),
        ('0.000251', '0.4'),
        ('0.000249', '2.5'),
        ('0.000247', '3.1'),
      ])
        ListTile(
          dense: true,
          title: Text(
            p,
            style: TextStyle(
              color: double.parse(p) > .00025
                  ? const Color(0xffed6d47)
                  : const Color(0xff00a05f),
            ),
          ),
          trailing: Text(a),
        ),
      valueRow('Epoch', '24'),
    ]);
    final rows = session.orders.where(
      (o) => o.status.startsWith(dex ? 'DCRDEX' : 'Exchange'),
    );
    return PageList(dex ? 'DCRDEX' : 'Centralized Exchange', [
      if (dex)
        Group('', [
          valueRow('Server', widget.server),
          valueRow('Currency pair', 'DCR/BTC'),
        ]),
      if (dex)
        LayoutBuilder(
          builder: (_, box) => box.maxWidth < 600
              ? Column(children: [form, book])
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: form),
                    const SizedBox(width: 16),
                    Expanded(child: book),
                  ],
                ),
        )
      else ...[
        form,
        Group('', [
          for (final name in ['Settings', 'Order scheduler'])
            ListTile(
              title: Text(name),
              subtitle:
                  name == 'Order scheduler' && session.enabled('scheduler')
                  ? Text(session.read('Frequency', 'Fastest'))
                  : null,
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) =>
                    ExchangePreferences(schedule: name == 'Order scheduler'),
              ),
            ),
        ]),
      ],
      Group(dex ? 'Open orders' : 'Recent orders', [
        if (rows.isEmpty) const ListTile(title: Text('No orders')),
        for (final o in rows) orderTile(context, o),
      ]),
      link(
        context,
        'Trade History',
        Scaffold(
          appBar: AppBar(title: const Text('Trade History')),
          body: const TradeHistory(),
        ),
      ),
    ]);
  }
}

class ExchangePreferences extends StatefulWidget {
  const ExchangePreferences({super.key, this.schedule = false});
  final bool schedule;
  @override
  State<ExchangePreferences> createState() => _ExchangePreferencesState();
}

class _ExchangePreferencesState extends State<ExchangePreferences> {
  final changes = <String, String>{};
  @override
  Widget build(BuildContext context) {
    final session = PreviewScope.of(context)!;
    final active = session.enabled('scheduler');
    String get(String key, String fallback) =>
        changes[key] ?? session.read(key, fallback);
    Widget choose(String label, List<String> items) => picker(
      label,
      items,
      get(label, items.first),
      (v) => setState(() => changes[label] = v),
    );
    return AlertDialog(
      scrollable: true,
      title: Text(widget.schedule ? 'Order scheduler' : 'Settings'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.schedule) ...[
              choose('Frequency', [
                'Fastest',
                '1x/3 hr',
                '1x/6 hr',
                '1x/12 hr',
                '1x/day',
              ]),
              TextFormField(
                initialValue: get('reserve', '0'),
                decoration: const InputDecoration(
                  labelText: 'Balance to maintain',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (v) => setState(() => changes['reserve'] = v),
              ),
              const Text('Preview only. No orders will be scheduled.'),
            ] else ...[
              valueRow('Source', 'Sample DCR'),
              choose('Source account', ['Default', 'Savings']),
              choose('Destination account', ['Default', 'Savings']),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed:
              widget.schedule &&
                  !active &&
                  !RegExp(r'^\d+(\.\d{1,8})?$').hasMatch(get('reserve', '0'))
              ? null
              : () {
                  changes.forEach(session.set);
                  if (widget.schedule) {
                    session.set('scheduler', active ? 'off' : 'on');
                  }
                  Navigator.pop(context);
                },
          child: Text(widget.schedule ? (active ? 'Stop' : 'Start') : 'Save'),
        ),
      ],
    );
  }
}
