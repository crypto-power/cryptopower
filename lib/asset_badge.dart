import 'package:flutter/material.dart';

class AssetBadge extends StatelessWidget {
  const AssetBadge(this.symbol, {super.key, this.size = 34, this.chainId});
  final String symbol;
  final int? chainId;
  final double size;
  (String, int) get style => switch (chainId) {
    8453 || 84532 => ('B', 0xff0052ff),
    10 || 11155420 => ('OP', 0xffe32835),
    42161 || 421614 => ('ARB', 0xff17486e),
    130 || 1301 => ('UNI', 0xffd00070),
    480 || 4801 => ('W', 0xff20242a),
    _ => switch (symbol) {
      'SOL' => ('SOL', 0xff6246c9),
      'TRX' => ('TRX', 0xffcc2434),
      'ETH' => ('Ξ', 0xff526acd),
      'tBNB' || 'BNB' => ('BNB', 0xfff0b90b),
      'AVAX' => ('A', 0xffdb3136),
      'POL' => ('P', 0xff7d3ee8),
      'USDT' => ('₮', 0xff138870),
      'USDC' => ('\$', 0xff2775ca),
      _ => ('?', 0xff617389),
    },
  };
  @override
  Widget build(BuildContext context) {
    final (label, color) = style;
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: Color(color),
      foregroundColor: label == 'BNB' ? const Color(0xff272420) : Colors.white,
      child: Text(
        label,
        style: TextStyle(
          fontSize: size * (label.length == 1 ? .62 : .34),
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

typedef AssetQuotes = Map<String, ({String price, String change})>;

String assetValue(String? amount, String? price) {
  final n = double.tryParse(amount ?? '');
  final rate = double.tryParse(price?.replaceAll(RegExp(r'[^0-9.]'), '') ?? '');
  if (n == null || !n.isFinite || n < 0) return '—';
  if (n == 0) return r'$0.00';
  if (rate == null || rate <= 0 || !(n * rate).isFinite) return '—';
  final value = n * rate;
  if (value < .01) return r'<$0.01';
  return '\$${value.toStringAsFixed(2).replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+\.)'), (m) => '${m[1]},')}';
}

// Never turn missing network data into a zero or round away small tokens.
String? combinedBalance(Iterable<String?> values) {
  var sum = BigInt.zero;
  int places = 0;
  for (final value in values) {
    if (value == null || !RegExp(r'^\d+(\.\d+)?$').hasMatch(value)) return null;
    final parts = value.split('.');
    final digits = parts.length == 1 ? 0 : parts.last.length;
    if (digits > places) {
      sum *= BigInt.from(10).pow(digits - places);
      places = digits;
    }
    sum += BigInt.parse(parts.join()) * BigInt.from(10).pow(places - digits);
  }
  if (places == 0) return sum.toString();
  final text = sum.toString().padLeft(places + 1, '0');
  final i = text.length - places;
  return '${text.substring(0, i)}.${text.substring(i)}'.replaceFirst(
    RegExp(r'\.?0+$'),
    '',
  );
}

/// Keep the end of the balance column fixed even on rows without an action.
class WalletActionSlot extends StatelessWidget {
  const WalletActionSlot({super.key, this.child});
  final Widget? child;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: kMinInteractiveDimension,
    child: Center(heightFactor: 1, child: child),
  );
}

class AssetAmounts extends StatelessWidget {
  const AssetAmounts(
    this.symbol,
    this.amount,
    this.price,
    this.hidden, {
    super.key,
    this.action,
  });
  final Widget? action;
  final String symbol;
  final String? amount, price;
  final bool hidden;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * .29,
        ),
        child: FittedBox(
          alignment: Alignment.centerRight,
          fit: BoxFit.scaleDown,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                hidden ? '••••' : '${amount ?? "—"} $symbol',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontWeight: FontWeight.w600,
                  fontSize: 16,
                ),
              ),
              Text(
                hidden ? '••••' : assetValue(amount, price),
                style: TextStyle(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
      WalletActionSlot(child: action),
    ],
  );
}

class AssetHeader extends StatelessWidget {
  const AssetHeader({
    super.key,
    required this.symbol,
    required this.network,
    required this.amount,
    required this.hidden,
    this.price,
    this.custom = false,
  });
  final String symbol, network;
  final String? amount, price;
  final bool hidden, custom;
  @override
  Widget build(BuildContext context) {
    final badge = AssetBadge(custom ? '?' : symbol, size: 44);
    final color = Color(badge.style.$2);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(const Color(0x40000000), color),
            Color.alphaBlend(const Color(0x99000000), color),
          ],
        ),
      ),
      child: DefaultTextStyle(
        style: const TextStyle(
          fontFamily: 'Source Sans 3',
          color: Colors.white,
          fontSize: 16,
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: Colors.white,
              child: badge,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(network),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${hidden ? "••••" : amount ?? "—"} $symbol',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 25,
                      ),
                    ),
                  ),
                  Text(
                    hidden ? '••••' : assetValue(amount, custom ? null : price),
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
