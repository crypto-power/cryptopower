import 'package:flutter/material.dart';
import 'backend/wallet_backend.dart';

/// From and To use only open wallets. Changing them never requests a quote,
/// creates an address or submits an order.
class ExchangeWallets extends StatefulWidget {
  const ExchangeWallets({super.key, required this.backend});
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
    child: DropdownButtonFormField<int>(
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
          else
            selector(
              'To',
              destinations,
              destination ?? destinations.first.id,
              (id) => setState(() => destination = id),
            ),
        ],
      );
    },
  );
}
