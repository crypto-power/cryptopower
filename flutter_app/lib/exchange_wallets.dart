import 'live_trade.dart';
import 'gio_settings.dart';
import 'package:flutter/material.dart';
import 'backend/wallet_backend.dart';

/// Read-only wallet or account value when there is no other choice.
class FixedTradeSelection extends StatelessWidget {
  const FixedTradeSelection(this.label, this.value, {super.key});
  final String label, value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 4),
      Text(value, style: Theme.of(context).textTheme.bodyLarge),
    ],
  );
}

/// From and To use only open wallets. Changing them never requests a quote,
/// creates an address or submits an order.
class ExchangeWallets extends StatefulWidget {
  const ExchangeWallets({super.key, required this.backend, this.onSave});
  final ValueChanged<String>? onSave;
  final WalletBackend backend;
  @override
  State<ExchangeWallets> createState() => _ExchangeWalletsState();
}

typedef _Wallet = ({int id, String name, String asset, bool watchOnly});

class _ExchangeWalletsState extends State<ExchangeWallets> {
  late Future<List<_Wallet>> wallets = load();
  int? source, destination;
  Future<List<_Wallet>> load() async {
    final status = await widget.backend.call('status');
    return [
      for (final row in (status['wallets'] as List).cast<Map>())
        if (row['opened'] == true)
          (
            id: row['id'] as int,
            name: row['name'] as String,
            asset: row['asset'] as String,
            watchOnly: row['watchOnly'] == true,
          ),
    ];
  }

  Widget selector(
    String label,
    List<_Wallet> choices,
    int id,
    ValueChanged<int> select,
  ) => Padding(
    padding: const EdgeInsets.all(12),
    child: choices.length == 1
        ? Align(
            alignment: Alignment.centerLeft,
            child: FixedTradeSelection(
              label,
              '${choices.single.name} · ${choices.single.asset}',
            ),
          )
        : DropdownButtonFormField<int>(
            key: ValueKey((label, id)),
            initialValue: id,
            isExpanded: true,
            decoration: InputDecoration(labelText: label),
            items: [
              for (final w in choices)
                DropdownMenuItem(
                  value: w.id,
                  child: Text(
                    '${w.name} · ${w.asset}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (value) {
              if (value != null) select(value);
            },
          ),
  );
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: wallets,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return OutlinedButton(
          onPressed: () => setState(() => wallets = load()),
          child: const Text('Retry loading wallets'),
        );
      }
      if (!snapshot.hasData) return const LinearProgressIndicator();
      final all = snapshot.data!;
      final sources = all.where((w) => !w.watchOnly).toList();
      if (sources.isEmpty) {
        return const ListTile(
          title: Text('Open a spending wallet to select a source.'),
        );
      }
      final from = sources.firstWhere(
        (w) => w.id == source,
        orElse: () => sources.first,
      );
      final destinations = all.where((w) => w.asset != from.asset).toList();
      return Column(
        children: [
          selector(
            'From',
            sources,
            from.id,
            (id) => setState(() {
              source = id;
              destination = null;
            }),
          ),
          if (destinations.isEmpty)
            const ListTile(
              title: Text(
                'Open a wallet for a different asset to select a destination.',
              ),
            )
          else ...[
            selector(
              'To',
              destinations,
              destination ?? destinations.first.id,
              (id) => setState(() => destination = id),
            ),
            FilledButton(
              onPressed: () => openPage(
                context,
                LiveTrade(
                  widget.backend,
                  from: from.id,
                  to: destination ?? destinations.first.id,
                ),
              ),
              child: const Text('Live exchange'),
            ),
            _Estimate(
              key: ValueKey((from.id, destination)),
              from: from,
              to: destinations.firstWhere(
                (w) => w.id == destination,
                orElse: () => destinations.first,
              ),
              onSave: widget.onSave,
            ),
          ],
        ],
      );
    },
  );
}

/// Manual conversion in units of 10^-8. Round down only the final product.
class _Estimate extends StatefulWidget {
  const _Estimate({
    super.key,
    required this.from,
    required this.to,
    this.onSave,
  });
  final _Wallet from, to;
  final ValueChanged<String>? onSave;
  @override
  State<_Estimate> createState() => _EstimateState();
}

class _EstimateState extends State<_Estimate> {
  String amount = '', rate = '';
  bool saved = false;
  static final scale = BigInt.from(100000000);
  static BigInt? units(String input) {
    if (!RegExp(r'^[0-9]{1,16}([.,][0-9]{1,8})?$').hasMatch(input)) return null;
    final parts = input.split(RegExp('[.,]'));
    final result =
        BigInt.parse(parts.first, radix: 10) * scale +
        (parts.length == 1
            ? BigInt.zero
            : BigInt.parse(parts.last.padRight(8, '0'), radix: 10));
    return result > BigInt.zero ? result : null;
  }

  Widget field(String label, ValueChanged<String> change) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextFormField(
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: (value) => units(value?.trim() ?? '') == null
          ? 'Enter a positive amount with up to 8 decimals.'
          : null,
      onChanged: (v) => setState(() {
        change(v.trim());
        saved = false;
      }),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final a = units(amount), r = units(rate);
    final value = a == null || r == null ? null : a * r ~/ scale;
    final from = widget.from.asset, to = widget.to.asset;
    final result = value == null
        ? null
        : "${value ~/ scale}.${(value % scale).toString().padLeft(8, '0')} $to";
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          field('Amount ($from)', (v) => amount = v),
          field('Manual rate ($to per $from)', (v) => rate = v),
          if (value == BigInt.zero)
            const Text('Below the smallest destination unit.')
          else if (result != null)
            SelectableText('Estimated amount · $result'),
          const Text(
            'Manual estimate only. Fees are excluded. No order will be placed.',
          ),
          if (widget.onSave != null)
            OutlinedButton(
              onPressed: result == null || value == BigInt.zero || saved
                  ? null
                  : () {
                      widget.onSave!(
                        '$amount $from → $result\n${widget.from.name} → ${widget.to.name} · Rate $rate',
                      );
                      setState(() => saved = true);
                    },
              child: Text(saved ? 'Saved in Trade History' : 'Save estimate'),
            ),
        ],
      ),
    );
  }
}
