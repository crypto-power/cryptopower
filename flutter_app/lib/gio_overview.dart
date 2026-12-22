import 'asset_badge.dart';
import 'gio_preferences.dart';
import 'package:flutter/material.dart';

/// The overview keeps balances and wallet sync separate from the market feed.
class MarketOverview extends StatelessWidget {
  const MarketOverview({
    super.key,
    this.quotes = const {},
    this.updated,
    this.refresh,
  });
  final String? updated;
  final VoidCallback? refresh;
  final Map<String, ({String price, String change})> quotes;
  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    final assets = [
      ('DCR', 'Decred', 'logo_dcr_blue'),
      ('BTC', 'Bitcoin', 'go_logo_btc'),
      ('LTC', 'Litecoin', 'go_logo_ltc'),
      for (final pair in const [
        ('ETH', 'Ethereum'),
        ('BNB', 'BNB'),
        ('POL', 'Polygon'),
        ('AVAX', 'Avalanche'),
        ('USDC', 'USD Coin'),
        ('USDT', 'Tether'),
      ])
        if (quotes.containsKey(pair.$1)) (pair.$1, pair.$2, ''),
    ];
    final heading = Text(
      translate(context, 'Market Overview'),
      style: const TextStyle(fontSize: 18),
    );
    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: FittedBox(
                  alignment: Alignment.centerLeft,
                  fit: BoxFit.scaleDown,
                  child: heading,
                ),
              ),
              if (updated != null)
                Text(
                  'Updated $updated ago',
                  style: TextStyle(
                    fontSize: 14,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              IconButton(
                tooltip: 'Refresh prices',
                onPressed: refresh,
                icon: const Icon(Icons.refresh, size: 17),
                padding: EdgeInsets.zero,
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                constraints: const BoxConstraints.tightFor(
                  width: 30,
                  height: 26,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (ticker, name, image) in assets)
                  if (quotes[ticker] case final quote?)
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Card(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: SizedBox(
                          width: 150,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 12,
                              horizontal: 8,
                            ),
                            child: Column(
                              children: [
                                if (image.isEmpty)
                                  AssetBadge(ticker, size: 48)
                                else
                                  Image.asset(
                                    'assets/$image.png',
                                    width: 48,
                                    height: 48,
                                  ),
                                const SizedBox(height: 8),
                                Text.rich(
                                  TextSpan(
                                    text: '$name ',
                                    style: const TextStyle(fontSize: 16),
                                    children: [
                                      TextSpan(
                                        text: ticker,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xff8997a5),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(
                                  width: 50,
                                  child: Divider(height: 20),
                                ),
                                Text(
                                  quote.price,
                                  style: const TextStyle(fontSize: 16),
                                ),
                                const SizedBox(height: 8),
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: quote.change.startsWith('-')
                                        ? const Color(0x22ed6d47)
                                        : const Color(0x2241bf53),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 3,
                                      horizontal: 12,
                                    ),
                                    child: Text(
                                      quote.change,
                                      style: TextStyle(
                                        color: quote.change.startsWith('-')
                                            ? const Color(0xffed6d47)
                                            : const Color(0xff00a05f),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            heading,
            const SizedBox(height: 12),
            const Row(
              children: [
                Expanded(child: GioLabel('Name')),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: GioLabel('Price'),
                  ),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: GioLabel('24h Change'),
                  ),
                ),
              ],
            ),
            for (final (ticker, name, image) in assets)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Row(
                        children: [
                          if (image.isEmpty)
                            AssetBadge(ticker, size: 28)
                          else
                            Image.asset(
                              'assets/$image.png',
                              width: 28,
                              height: 28,
                            ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(name),
                                Text(
                                  ticker,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        quotes[ticker]?.price ?? '—',
                        textAlign: TextAlign.end,
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        quotes[ticker]?.change ?? '—',
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          color: quotes[ticker] == null
                              ? null
                              : quotes[ticker]!.change.startsWith('-')
                              ? const Color(0xffed6d47)
                              : const Color(0xff00a05f),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class TransactionFilters extends StatelessWidget {
  const TransactionFilters({
    super.key,
    required this.showStaking,
    required this.onSearch,
    required this.onCategory,
    required this.staking,
  });
  final bool showStaking, staking;
  final ValueChanged<String> onSearch;
  final ValueChanged<bool> onCategory;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (showStaking)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (category, label) in const [
                (false, 'Regular Transactions'),
                (true, 'Staking Transactions'),
              ])
                TextButton(
                  onPressed: () => onCategory(category),
                  style: TextButton.styleFrom(
                    foregroundColor: category == staking
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.onSurface,
                  ),
                  child: Text(label),
                ),
            ],
          ),
        ),
      TextField(
        onChanged: onSearch,
        decoration: const InputDecoration(
          prefixIcon: Icon(Icons.search),
          hintText: 'Search',
        ),
      ),
      const SizedBox(height: 12),
    ],
  );
}
