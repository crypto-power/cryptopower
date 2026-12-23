part of 'wallet_screens.dart';

/// A profile may hold the same symbol on several networks. Keep the routing
/// data with the row so a symbol or display name never selects an address.
class _NetworkDestination {
  const _NetworkDestination({
    required this.profile,
    required this.symbol,
    required this.network,
    this.walletId,
    this.chain,
    this.profileId,
    this.chainId,
    this.contract,
    this.usdtEnabled = true,
    this.custom = false,
    this.mainnet = true,
  });
  final String profile, symbol, network;
  final int? walletId, chainId;
  final String? chain, profileId, contract;
  final bool custom, mainnet, usdtEnabled;

  String get label => custom ? '$symbol · Custom' : symbol;
  String get route => [
    network,
    if (!mainnet) 'Test network',
    if (custom && contract != null)
      '${contract!.substring(0, 6)}…${contract!.substring(contract!.length - 4)}',
  ].join(' · ');

  bool matches(String query) => _matchesDestination(
    query,
    '$profile $label ${_coinNames[symbol] ?? ""} $network ${contract ?? ""} ${chain ?? ""} ${chainId == 1 ? "ERC20" : ""} ${chainId == 56 ? "BSC" : ""}',
  );

  Future<String?> address(BuildContext context, WalletBackend backend) async {
    if (chain != null) {
      return chainPublicAddress(context, backend, walletId!, chain!);
    }
    final info = await backend.call('evmStatus', {
      if (profileId != null) 'profileId': profileId,
    });
    final net = (info['networks'] as List? ?? [])
        .cast<Map>()
        .where((n) => n['chainId'] == chainId)
        .firstOrNull;
    if (info['verified'] != true ||
        info['exists'] != true ||
        net == null ||
        (info['mainnet'] == true) != mainnet ||
        (contract == null
            ? net['symbol'] != symbol
            : !(net['tokens'] as List? ?? []).cast<Map>().any(
                (t) => t['contract'] == contract && t['symbol'] == symbol,
              ))) {
      throw const WalletBackendException(
        'This destination is unavailable. Reopen Receive to refresh your wallets.',
      );
    }
    return info['address'] as String?;
  }
}

bool _matchesDestination(String query, String text) {
  String normalize(String s) => s.toLowerCase().replaceAll('-', '');
  final names = normalize(text);
  return normalize(query).trim().split(RegExp(r'\s+')).every(names.contains);
}

const _coinNames = {
  'SOL': 'Solana',
  'TRX': 'TRON',
  'BTC': 'Bitcoin',
  'DCR': 'Decred',
  'LTC': 'Litecoin',
  'USDT': 'Tether',
  'USDC': 'USD Coin',
  'ETH': 'Ethereum',
  'AVAX': 'Avalanche',
  'POL': 'Polygon',
};

/// Uses local wallet metadata only. No RPC, password or address request
/// until the user actually chooses a network.
Future<({List<_NetworkDestination> rows, bool partial})> _networkCatalog(
  WalletBackend backend, {
  bool sending = false,
}) async {
  final rows = <_NetworkDestination>[];
  final status = await backend.call('status');
  for (final item in (status['profileNetworks'] as List? ?? []).cast<Map>()) {
    final chain = item['chain'];
    if (chain != 'SOL' && chain != 'TRX') continue;
    for (final symbol in [chain, if (item['usdtEnabled'] != false) 'USDT']) {
      final testnet = status['network'] == 'testnet';
      final network = chainName(chain, testnet: testnet);
      final standard = chain == 'SOL' ? 'SPL' : 'TRC-20';
      rows.add(
        _NetworkDestination(
          profile: item['name'],
          walletId: item['walletId'],
          chain: chain,
          mainnet: !testnet,
          usdtEnabled: item['usdtEnabled'] != false,
          symbol: symbol,
          network: symbol == 'USDT' ? '$network ($standard)' : network,
        ),
      );
    }
  }
  var partial = false;
  void addEvm(Map info, String name, String? id) {
    if (info['exists'] != true ||
        info['verified'] != true ||
        info['unavailable'] == true) {
      return;
    }
    for (final net in (info['networks'] as List? ?? []).cast<Map>()) {
      if (sending && net['readOnly'] == true) continue;
      void add(String symbol, [String? contract, bool custom = false]) {
        rows.add(
          _NetworkDestination(
            profile: name,
            profileId: id,
            network: net['name'],
            chainId: net['chainId'],
            symbol: symbol,
            contract: contract,
            custom: custom,
            mainnet: info['mainnet'] == true,
          ),
        );
      }

      add(net['symbol']);
      for (final token in (net['tokens'] as List? ?? []).cast<Map>()) {
        final contract = token['contract'];
        if (contract is String && contract.length >= 10) {
          add(token['symbol'], contract, token['custom'] == true);
        }
      }
    }
  }

  if (status['evmAvailable'] == true) {
    try {
      final root = await backend.call('evmWallets');
      addEvm(root, 'Standalone EVM', null);
      for (final profile in (root['profiles'] as List? ?? []).cast<Map>()) {
        if (profile['unavailable'] == true) continue;
        try {
          final info = await backend.call('evmWallets', {
            'profileId': profile['id'],
          });
          addEvm(info, profile['name'], profile['id']);
        } on WalletBackendException {
          partial = true;
        }
      }
    } on WalletBackendException {
      partial = true;
    }
  }
  return (rows: rows, partial: partial);
}

// A catalog symbol is a display group only. An imported token is identified
// by its network and contract even if it copies a catalog ticker.
typedef _RouteId = (String?, int?, bool);

extension on _NetworkDestination {
  _RouteId get routeId => (chain, chainId, mainnet);
  Object get assetId => custom ? (routeId, contract) : symbol;
}

class _ReceiveAsset {
  _ReceiveAsset(this.example);
  final _NetworkDestination example;
  final routes = <_RouteId, List<_NetworkDestination>>{};
  bool matches(String query) =>
      routes.values.expand((items) => items).any((n) => n.matches(query));
  String get subtitle =>
      routes.length == 1 ? example.route : '${routes.length} networks';
}

List<_ReceiveAsset> _receiveAssets(List<_NetworkDestination> rows) {
  final groups = <Object, _ReceiveAsset>{};
  for (final row in rows) {
    final asset = groups.putIfAbsent(row.assetId, () => _ReceiveAsset(row));
    (asset.routes[row.routeId] ??= []).add(row);
  }
  return groups.values.toList();
}

class _ReceiveMenu extends StatefulWidget {
  const _ReceiveMenu({
    required this.wallets,
    required this.networks,
    required this.active,
    required this.current,
    required this.chooseNative,
    required this.chooseAsset,
    required this.close,
    required this.retry,
    required this.addAssets,
    required this.partial,
    required this.loading,
  });
  final List<_WalletData> wallets;
  final List<_ReceiveAsset> networks;
  final int active;
  final _ReceiveAsset? current;
  final ValueChanged<int> chooseNative;
  final ValueChanged<_ReceiveAsset> chooseAsset;
  final VoidCallback close, retry;
  final VoidCallback? addAssets;
  final bool partial, loading;
  @override
  State<_ReceiveMenu> createState() => _ReceiveMenuState();
}

class _ReceiveMenuState extends State<_ReceiveMenu> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final native = widget.wallets
        .where(
          (w) => _matchesDestination(
            query,
            '${w["name"]} ${w["asset"]} ${_coinNames[w["asset"]] ?? ""}',
          ),
        )
        .toList();
    final networks = widget.networks.where((n) => n.matches(query)).toList();
    final space =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    final count = native.length + networks.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          key: const ValueKey('receive-search'),
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            hintText: 'Search wallets or assets',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: IconButton(
              tooltip: 'Close search',
              onPressed: widget.close,
              icon: const Icon(Icons.close),
            ),
          ),
          onChanged: (text) => setState(() => query = text),
        ),
        if (widget.loading) const LinearProgressIndicator(),
        if (widget.partial)
          TextButton(
            onPressed: widget.retry,
            child: const Text('Retry loading network wallets'),
          ),
        if (count == 0 && !widget.loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Text(
              'No matching wallets. Check enabled assets in Wallets.',
            ),
          ),
        if (count > 0)
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: (space - 270).clamp(132.0, 340.0),
            ),
            child: Material(
              elevation: 3,
              borderRadius: BorderRadius.circular(8),
              clipBehavior: Clip.antiAlias,
              child: ListView.builder(
                key: ValueKey(query),
                primary: false,
                shrinkWrap: true,
                itemCount: count,
                itemBuilder: (context, index) {
                  final wallet = index < native.length ? native[index] : null;
                  final network = wallet == null
                      ? networks[index - native.length]
                      : null;
                  final checked = network != null
                      ? widget.current?.example.assetId ==
                            network.example.assetId
                      : widget.current == null &&
                            widget.active == wallet!['id'];
                  return InkWell(
                    onTap: () => network != null
                        ? widget.chooseAsset(network)
                        : widget.chooseNative(wallet!['id']),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 10,
                      ),
                      child: _ReceiveRow(
                        wallet: wallet,
                        network: network,
                        menu: true,
                        checked: checked,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        if (widget.addAssets != null)
          TextButton.icon(
            onPressed: widget.addAssets,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add assets to a profile'),
          ),
      ],
    );
  }
}

class _ReceiveRow extends StatelessWidget {
  const _ReceiveRow({
    this.wallet,
    this.network,
    this.menu = false,
    this.checked = false,
  });
  final _WalletData? wallet;
  final _ReceiveAsset? network;
  final bool menu, checked;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final n = network?.example;
    final coin = n?.symbol ?? wallet!['asset'] as String;
    final subtle = TextStyle(fontSize: 13, color: colors.onSurfaceVariant);
    const bold = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
    Widget amount(String key, TextStyle style) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        wallet![key] == null ? '—' : formatWalletAmount(wallet![key], coin),
        style: style,
      ),
    );
    return Row(
      children: [
        if (n == null)
          Image.asset(switch (coin) {
            'BTC' => 'assets/go_logo_btc.png',
            'LTC' => 'assets/go_logo_ltc.png',
            _ => 'assets/logo_dcr_blue.png',
          }, width: 25)
        else
          AssetBadge(n.custom ? '?' : coin, size: 26),
        const SizedBox(width: 8),
        Expanded(
          flex: 3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                n == null ? wallet!['name'] ?? coin : n.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: bold,
              ),
              Text(
                network?.subtitle ?? 'Spendable',
                style: subtle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        if (n == null)
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [amount('total', bold), amount('spendable', subtle)],
            ),
          ),
        const SizedBox(width: 4),
        if (!menu)
          const Icon(Icons.arrow_drop_down)
        else
          SizedBox(
            width: 22,
            child: checked ? Icon(Icons.check, color: colors.primary) : null,
          ),
      ],
    );
  }
}
