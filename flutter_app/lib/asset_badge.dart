import 'package:flutter/material.dart';

class AssetBadge extends StatelessWidget {
  const AssetBadge(this.symbol, {super.key, this.size = 34, this.chainId});
  final String symbol;
  final int? chainId;
  final double size;
  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (chainId) {
      8453 || 84532 => ('B', 0xff0052ff),
      10 || 11155420 => ('OP', 0xffe32835),
      42161 || 421614 => ('ARB', 0xff17486e),
      130 || 1301 => ('UNI', 0xffd00070),
      480 || 4801 => ('W', 0xff20242a),
      _ => switch (symbol) {
        'ETH' => ('Ξ', 0xff526acd),
        'tBNB' || 'BNB' => ('BNB', 0xfff0b90b),
        'AVAX' => ('A', 0xffdb3136),
        'POL' => ('P', 0xff7d3ee8),
        'USDT' => ('₮', 0xff138870),
        'USDC' => ('\$', 0xff2775ca),
        _ => ('?', 0xff617389),
      },
    };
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
