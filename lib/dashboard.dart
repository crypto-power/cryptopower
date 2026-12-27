part of 'main.dart';

String _age(int seconds, {bool short = false}) {
  for (final (unit, label, abbr) in const [
    (2592000, "month", "Mo"),
    (604800, "week", "Week"),
    (86400, 'day', 'Day'),
    (3600, 'hour', 'Hour'),
    (60, 'minute', 'Min'),
    (1, 'second', 'Sec'),
  ]) {
    if (short && unit > 86400) continue;
    if (seconds >= unit || unit == 1) {
      final n = seconds ~/ unit;
      return '$n ${short ? abbr : label}${n == 1 ? '' : 's'}';
    }
  }
  return '';
}

String _ago(int timestamp) => _age(
  (DateTime.now().millisecondsSinceEpoch ~/ 1000 - timestamp).clamp(0, 1 << 40),
);

num? _walletUsd(String balance, String? price) {
  final value = num.tryParse(balance.split(' ').first.replaceAll(',', ''));
  if (value == 0) return 0;
  final rate = num.tryParse(price?.replaceAll(RegExp(r'[^0-9.]'), '') ?? '');
  return value == null || rate == null ? null : value * rate;
}

String _usd(num? value) {
  if (value == null || !value.isFinite) return r'$ --';
  final parts = value.toStringAsFixed(2).split('.');
  final dollars = parts.first.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]},',
  );
  return '\$$dollars.${parts.last}';
}

String _assetLogo(String asset) => switch (asset) {
  'BTC' => 'assets/go_logo_btc.png',
  'LTC' => 'assets/go_logo_ltc.png',
  _ => 'assets/logo_dcr_blue.png',
};

class WalletSyncProgress extends StatelessWidget {
  const WalletSyncProgress(this.activity, {super.key, this.asset = 'DCR'});
  final Map<String, dynamic> activity;
  final String asset;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final units =
        (activity['syncProgressUnits'] as int? ??
                (activity['progress'] as int? ?? 0) * 1000)
            .clamp(0, 99999);
    final percent = units ~/ 1000;
    final seconds = activity['syncRemainingSeconds'] as int? ?? 0;
    final recovering = activity['syncStage'] == 'recovery';
    final stage = !recovering && activity['rescanning'] == true
        ? 'rescan'
        : activity['syncStage'];
    final backgroundMessage = switch (activity['backgroundSync']) {
      'active' => 'Background sync active',
      'pending' => 'Waiting for iOS to start background sync',
      'failed' =>
        'Couldn’t start background sync. Keep the app open to finish.',
      _ => null,
    };
    final steps = asset == 'DCR' ? 3 : 2;
    final (step, phase, counter) = switch (stage) {
      'recovery' => (steps, 'Scanning wallet addresses', 'Blocks scanned'),
      'discovery' => (2, 'Discovering addresses', ''),
      'rescan' => (steps, 'Rescanning blocks', 'Blocks rescanned'),
      'filters' => (1, 'Fetching compact filters', 'Filters fetched'),
      _ => (1, 'Fetching block headers', 'Block header fetched'),
    };
    final height =
        activity['syncHeight'] as int? ?? activity['blockHeight'] as int? ?? 0;
    final target = activity['syncTarget'] as int? ?? 0;
    final checking =
        asset == 'BTC' &&
        (stage == 'headers' || stage == null || stage == '') &&
        target > 0 &&
        height >= target &&
        units == 0;
    final current = recovering || stage == 'filters' || stage == 'rescan'
        ? activity['syncCurrent'] ?? 0
        : height;
    final timestamp = activity['blockTimestamp'] as int? ?? 0;
    final elapsed = (DateTime.now().millisecondsSinceEpoch ~/ 1000 - timestamp)
        .clamp(0, 1 << 40);
    Widget line(String title, String value, {bool heading = false}) =>
        _GoStatusLine(label: title, value: value, heading: heading);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  LinearProgressIndicator(
                    value: checking ? null : units / 100000,
                    minHeight: 16,
                    borderRadius: BorderRadius.circular(4),
                    color: const Color(0xff63bd59),
                    backgroundColor: colors.outlineVariant,
                    semanticsLabel: 'Wallet sync',
                    semanticsValue: checking ? 'Checking wallet' : '$percent%',
                  ),
                  if (!checking)
                    ExcludeSemantics(
                      child: Text(
                        '$percent%',
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 20),
            const Icon(Icons.sync, size: 21, color: Color(0xff63bd59)),
          ],
        ),
        const SizedBox(height: 22),
        line(
          'Step $step/$steps',
          checking ? 'Checking wallet' : phase,
          heading: true,
        ),
        line(
          'Latest block',
          timestamp > 0 ? '$height (${_age(elapsed)} ago)' : '$height',
        ),
        if (counter.isNotEmpty)
          line(counter, target > 0 ? '$current of $target' : 'Loading...'),
        line(
          recovering ? 'Blocks remaining' : 'Syncing progress',
          recovering
              ? '${target - (current as int)}'
              : checking
              ? 'Headers up to date'
              : timestamp > 0
              ? '${_age(elapsed, short: true)} behind'
              : 'Loading...',
        ),
        line(
          'Est. sync completion time',
          seconds > 0 && activity['peers'] != 0
              ? '${_age(seconds, short: true)} left'
              : recovering
              ? 'Estimating…'
              : 'Loading...',
        ),
        if (backgroundMessage != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              backgroundMessage,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

class _Pager extends StatelessWidget {
  const _Pager(this.index, this.count, this.select, {this.overlay = false});
  final int index, count;
  final ValueChanged<int> select;
  final bool overlay;
  @override
  Widget build(BuildContext context) {
    final start = (index - 3).clamp(0, (count - 7).clamp(0, count));
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: overlay ? const Color(0xfffafafa) : const Color(0xffbcbcc1),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              for (int i = start; i < count && i < start + 7; i++)
                Padding(
                  padding: EdgeInsets.only(left: i == start ? 0 : 10),
                  child: GestureDetector(
                    onTap: () => select(i),
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i == index
                            ? (overlay ? Colors.white : _navy)
                            : Colors.black.withValues(alpha: .2),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: const Color(0xfffafafa),
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              for (final dir in [-1, 1])
                InkWell(
                  onTap: () => select((index + dir) % count),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: Icon(
                      dir < 0 ? Icons.chevron_left : Icons.chevron_right,
                      semanticLabel: dir < 0 ? 'Previous' : 'Next',
                      size: 20,
                      color: const Color(0xff405875),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SyncCard extends StatelessWidget {
  const _SyncCard({
    required this.wallet,
    required this.activity,
    required this.toggle,
    this.open,
    this.pager,
    this.backup,
  });
  final Map<String, dynamic> wallet, activity;
  final ValueChanged<bool>? toggle;
  final VoidCallback? open, backup;
  final Widget? pager;
  @override
  Widget build(BuildContext context) {
    final asset = wallet['asset'] as String;
    final colors = Theme.of(context).colorScheme;
    final peers = activity['peers'] as int? ?? wallet['peers'] as int? ?? 0;
    final enabled = wallet['autoSync'] == true;
    final busy =
        activity['rescanning'] == true ||
        (wallet['syncing'] == true && wallet['synced'] != true);
    final online = peers > 0 || busy;
    final name = Text(
      (wallet['name'] as String).toUpperCase(),
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontWeight: FontWeight.bold,
        fontSize: 16,
        letterSpacing: 0,
      ),
    );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 32, 16, 16),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, bounds) => Row(
                      children: [
                        if (open != null) ...[
                          Image.asset(_assetLogo(asset), width: 16, height: 16),
                          const SizedBox(width: 10),
                        ],
                        Flexible(child: name),
                        if (wallet['watchOnly'] == true)
                          const Flexible(
                            child: Text(
                              '  Watch-only',
                              style: TextStyle(fontSize: 12),
                            ),
                          )
                        else if (wallet['backupNeeded'] == true) ...[
                          const SizedBox(width: 10),
                          Image.asset(
                            'assets/go_ic_alert.png',
                            width: 18,
                            height: 18,
                          ),
                          const SizedBox(width: 10),
                          InkWell(
                            onTap: backup,
                            child: Container(
                              constraints: BoxConstraints(
                                maxWidth: (bounds.maxWidth * .53).clamp(0, 156),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xffed7047),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                'Wallet backup needed',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  height: 1.28,
                                  letterSpacing: 0,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (open != null) ...[
                  const SizedBox(width: 6),
                  InkWell(
                    onTap: open,
                    child: Icon(
                      Icons.arrow_forward,
                      semanticLabel: 'Wallet info',
                      size: 20,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            if (wallet['instant'] == true)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.bolt_outlined),
                title: const Text('Instant wallet'),
                subtitle: Text('Open to refresh, send or receive $asset'),
                onTap: open,
              )
            else ...[
              Row(
                children: [
                  Icon(
                    Icons.circle,
                    size: 14,
                    color: online
                        ? const Color(0xff41bf53)
                        : colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      online
                          ? 'Online, connected to $peers ${peers == 1 ? 'peer' : 'peers'}'
                          : 'Offline, no connected peers.',
                      style: const TextStyle(fontSize: 14, letterSpacing: 0),
                    ),
                  ),
                  GioSwitch(value: enabled, onChanged: toggle),
                  const SizedBox(width: 7),
                  const Text('Sync', style: TextStyle(fontSize: 14)),
                ],
              ),
              const SizedBox(height: 14),
              if (enabled && wallet['discoveryPasswordRequired'] == true)
                OutlinedButton(
                  onPressed: toggle == null ? null : () => toggle!(true),
                  child: const Text('Resume account discovery'),
                )
              else if (busy)
                WalletSyncProgress({...wallet, ...activity}, asset: asset)
              else ...[
                _GoStatusLine(
                  label: 'Latest block',
                  value: '${wallet['blockHeight'] ?? 0}',
                ),
                _GoStatusLine(
                  label: 'Syncing progress',
                  value: wallet['synced'] == true ? 'Complete' : 'Not Synced',
                ),
              ],
            ],
            if (pager != null) ...[
              const SizedBox(height: 5),
              pager!,
            ] else if (busy)
              const SizedBox(height: 25),
          ],
        ),
      ),
    );
  }
}

class _Portfolio {
  _Portfolio(
    List<Map<String, dynamic>> wallets,
    Map<String, ({String price, String change})> quotes,
    Map<String, List<String>> networks,
  ) {
    for (final w in wallets) {
      if (w['opened'] != true) continue;
      final symbol = w['asset'] as String;
      final balance = double.tryParse(
        (w['total'] as String? ?? '').split(' ').first,
      );
      if (balance == null) {
        if (w['instant'] == true) partial = true;
        continue;
      }
      amounts[symbol] = (amounts[symbol] ?? 0) + balance;
    }
    // Keep the native wallet carousel separate from network holdings.
    final holdings = {...amounts};
    for (final entry in networks.entries) {
      final known = entry.value.where((amount) => amount.isNotEmpty).toList();
      if (known.length != entry.value.length) partial = true;
      final amount = double.tryParse(combinedBalance(known) ?? '');
      if (amount == null || !amount.isFinite) {
        partial = true;
        continue;
      }
      holdings[entry.key] = (holdings[entry.key] ?? 0) + amount;
    }
    for (final e in holdings.entries) {
      final price = double.tryParse(
        quotes[e.key == 'tBNB' ? 'BNB' : e.key]?.price.replaceAll(
              RegExp(r'[^0-9.]'),
              '',
            ) ??
            '',
      );
      values[e.key] = e.value == 0
          ? 0
          : price == null
          ? null
          : price * e.value;
    }
  }
  bool partial = false;
  final amounts = <String, double>{};
  final values = <String, double?>{};
  String get total => values.isEmpty || values.containsValue(null)
      ? r'$ --'
      : partial && values.values.every((value) => value == 0)
      ? r'$ --'
      : _usd(values.values.fold<double>(0, (a, b) => a + b!));
  String amount(String symbol) {
    final n = amounts[symbol];
    if (n == null) return partial ? 'Refresh wallet' : 'Locked';
    return '${n.toStringAsFixed(8).replaceFirst(RegExp(r'\.?0+$'), '')} $symbol';
  }
}

class _AssetSlide extends StatelessWidget {
  const _AssetSlide(this.portfolio, this.symbol, this.select, this.hidden);
  final _Portfolio portfolio;
  final String symbol;
  final ValueChanged<String> select;
  final bool hidden;
  @override
  Widget build(BuildContext context) {
    final assets = portfolio.amounts.keys.toList();
    final index = assets.indexOf(symbol);
    void change(int i) => select(assets[i]);
    return GestureDetector(
      onHorizontalDragEnd: assets.length < 2
          ? null
          : (d) {
              if (d.primaryVelocity != 0) {
                change(
                  (index + (d.primaryVelocity! < 0 ? 1 : -1)) % assets.length,
                );
              }
            },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: SizedBox(
          height: 198,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.asset(
                'assets/go_bg_${symbol.toLowerCase()}.png',
                fit: BoxFit.cover,
                alignment: Alignment.centerLeft,
              ),
              Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: DefaultTextStyle(
                    style: const TextStyle(
                      fontFamily: 'Source Sans 3',
                      color: Colors.white,
                      fontSize: 16,
                      letterSpacing: 0,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(switch (symbol) {
                          'BTC' => 'BITCOIN',
                          'LTC' => 'LITECOIN',
                          _ => 'DECRED',
                        }),
                        const SizedBox(height: 10),
                        Image.asset(
                          symbol == 'DCR'
                              ? 'assets/go_logo_dcr_slide.png'
                              : _assetLogo(symbol),
                          width: 61,
                          height: 61,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          hidden ? '••••' : portfolio.amount(symbol),
                          key: const ValueKey('wallet-total-balance'),
                          style: const TextStyle(fontSize: 19),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0x33000000),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            hidden ? '••••' : _usd(portfolio.values[symbol]),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (assets.length > 1)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: _Pager(index, assets.length, change, overlay: true),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProposalFeed extends StatelessWidget {
  const _ProposalFeed(this.items, this.open, {this.header, this.onProposal});
  final Widget? header;
  final ValueChanged<Params>? onProposal;
  final List<Map<String, dynamic>> items;
  final VoidCallback open;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          children: [
            header ??
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Flexible(
                      child: Text(
                        'Recent Proposals',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        textStyle: const TextStyle(
                          fontFamily: 'Source Sans 3',
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: open,
                      child: const Text('View All'),
                    ),
                  ],
                ),
            if (header == null && items.firstOrNull?['readOnly'] == true)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Mainnet · Read only',
                  style: TextStyle(color: c.onSurfaceVariant),
                ),
              ),
            for (final p in items)
              Builder(
                builder: (context) {
                  final y = p['yes'] as int? ?? 0,
                      n = p['no'] as int? ?? 0,
                      total = y + n;
                  final status = p['status'] as String? ?? '';
                  final stamp = p['timestamp'] as int? ?? 0;
                  const green = Color(0xff68bd60), red = Color(0xffe47350);
                  return InkWell(
                    onTap: onProposal == null ? open : () => onProposal!(p),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    p['name'] as String,
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                      height: 1.2,
                                    ),
                                  ),
                                  Text(
                                    [
                                      if ((p['author'] ?? '') != '')
                                        p['author'],
                                      if ((p['version'] ?? '') != '')
                                        'Version ${p["version"]}',
                                    ].join('  •  '),
                                    style: TextStyle(color: c.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth:
                                    MediaQuery.sizeOf(context).width * .39,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                          text: status,
                                          style: TextStyle(
                                            color: status == 'Approved'
                                                ? green
                                                : status == 'Rejected'
                                                ? red
                                                : c.onSurfaceVariant,
                                          ),
                                        ),
                                        if (stamp > 0 && total > 0)
                                          TextSpan(
                                            text: '   •   ${_ago(stamp)} ago',
                                            style: TextStyle(
                                              color: c.onSurfaceVariant,
                                            ),
                                          ),
                                      ],
                                    ),
                                    textAlign: TextAlign.end,
                                  ),
                                  if (stamp > 0 && total == 0)
                                    Text(
                                      '${_ago(stamp)} ago',
                                      style: TextStyle(
                                        color: c.onSurfaceVariant,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        _ProposalVoteBar(p),
                        if (p != items.last) const Divider(height: 26),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _RunningMixer extends StatelessWidget {
  const _RunningMixer({
    required this.wallet,
    required this.hidden,
    required this.preview,
    required this.onTap,
  });

  final Params wallet;
  final bool hidden, preview;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final data = preview
        ? const {'unmixedBalance': '0.25 DCR', 'progress': .75}
        : wallet['mixer'] as Map;
    final progress = (data['progress'] as num?)?.toDouble().clamp(0.0, 1.0);
    final colors = Theme.of(context).colorScheme;
    final balance = data['unmixedBalance'];
    return Card(
      key: ValueKey(('runningMixer', wallet['id'])),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  gioImage('ic_mixer', 24),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Mixer running',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                  ),
                  Tooltip(
                    message: wallet['asset'] == 'BTC'
                        ? 'Experimental Bitcoin mixing on Simnet.'
                        : 'StakeShuffle mixes eligible funds from the unmixed account into the mixed account.',
                    child: const Icon(Icons.info_outline, size: 18),
                  ),
                  const SizedBox(width: 12),
                  Icon(
                    Icons.arrow_forward,
                    semanticLabel: 'View mixer',
                    color: colors.onSurfaceVariant,
                    size: 20,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Keep Dreacot Wallet open while mixing.',
                        style: TextStyle(
                          fontSize: 14,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                wallet['name'],
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              if (data['phase'] case final String phase) Text(phase),
              if (balance != null) ...[
                const SizedBox(height: 4),
                Wrap(
                  spacing: 12,
                  children: [
                    Text(
                      'Unmixed balance',
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                    Text(hidden ? '••••' : balance),
                  ],
                ),
              ],
              if (progress != null && !hidden) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: LinearProgressIndicator(
                        value: progress,
                        semanticsLabel: 'Mixed share of mixer account balances',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text('${(progress * 100).floor()}% mixed'),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ProposalVoteBar extends StatelessWidget {
  const _ProposalVoteBar(this.proposal, {this.details = false});

  final Map<String, dynamic> proposal;
  final bool details;

  @override
  Widget build(BuildContext context) {
    final yes = proposal['yes'] as int?, no = proposal['no'] as int?;
    if (yes == null || no == null || yes < 0 || no < 0) {
      return const SizedBox.shrink();
    }
    final total = yes + no;
    if (total == 0 &&
        !const {
          'Voting',
          'Approved',
          'Rejected',
        }.contains(proposal['status'])) {
      return const SizedBox.shrink();
    }

    final pass = proposal['pass'] as int? ?? 0;
    final eligible = proposal['eligible'] as int? ?? 0;
    final quorum = proposal['quorum'] as int? ?? 0;
    final target = (eligible * quorum / 100).ceil();
    // Before quorum, leave uncast votes grey. After quorum use the vote split.
    final remaining = target > total ? target - total : 0;
    const green = Color(0xff68bd60), red = Color(0xffe47350);
    final colors = Theme.of(context).colorScheme;
    Widget count(String label, int votes, Color color) {
      final percent = total == 0 ? 0.0 : 100 * votes / total;
      return Text.rich(
        TextSpan(
          children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Icon(Icons.circle, color: color, size: 10),
            ),
            TextSpan(
              text: ' $label: ',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            TextSpan(text: '$votes (${percent.toStringAsFixed(1)}%)'),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [count('Yes', yes, green), count('No', no, red)],
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 26,
            child: Stack(
              alignment: Alignment.center,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: SizedBox(
                    key: ValueKey('vote-bar-${proposal["token"]}'),
                    height: 17,
                    width: double.infinity,
                    child: ColoredBox(
                      color: colors.surfaceContainerHighest,
                      child: Row(
                        textDirection: TextDirection.ltr,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (yes > 0)
                            Expanded(
                              flex: yes,
                              child: const ColoredBox(color: green),
                            ),
                          if (no > 0)
                            Expanded(
                              flex: no,
                              child: const ColoredBox(color: red),
                            ),
                          if (remaining > 0) Spacer(flex: remaining),
                        ],
                      ),
                    ),
                  ),
                ),
                if (pass > 0 && pass <= 100)
                  Tooltip(
                    message: 'Pass threshold $pass%',
                    child: Align(
                      alignment: Alignment(pass / 50 - 1, 0),
                      child: Container(
                        width: 2,
                        height: 24,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              if (target > 0)
                Text(
                  'Quorum $target',
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              if (!details)
                Text(
                  '$total votes',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              if (details && pass > 0) Text('Pass threshold $pass%'),
            ],
          ),
        ],
      ),
    );
  }
}
