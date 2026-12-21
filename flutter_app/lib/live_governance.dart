part of 'main.dart';

class _LiveGovernance extends StatefulWidget {
  const _LiveGovernance(this.backend, this.wallets);
  final WalletBackend backend;
  final List<Params> wallets;
  @override
  State<_LiveGovernance> createState() => _LiveGovernanceState();
}

class _LiveGovernanceState extends State<_LiveGovernance> {
  int tab = 0;
  String filter = 'All';
  bool busy = false, browseOnly = false;
  bool? enabled;
  String? error;
  List<Params> rows = [];
  int get walletId => widget.wallets.first['id'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool sync = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final prefs = await widget.backend.call('settings');
      if (!mounted) return;
      enabled = prefs['privacy'] != true && prefs['Governance API(s)'] == true;
      if (!enabled!) {
        rows = [];
        return;
      }
      final params = {'walletId': walletId};
      final data = await widget.backend.call('governance', params);
      if (!mounted) return;
      browseOnly = data['browseOnly'] == true;
      rows = (data['proposals'] as List).cast<Params>();
      if (sync || (rows.isEmpty && !browseOnly)) {
        setState(() {});
        try {
          await widget.backend.perform('governanceSync', {
            ...params,
            if (browseOnly) 'choice': 'public',
          });
        } on Object catch (e) {
          // The agenda request can fail after proposals have already been saved.
          error = e.toString();
        }
        if (!mounted) return;
        final refreshed = await widget.backend.call('governance', params);
        rows = (refreshed['proposals'] as List).cast<Params>();
      }
    } on Object catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> settings() async {
    await openPage(context, AppSettings(backend: widget.backend));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (enabled == false) {
      return FeatureIntro(
        gioImage('ic_governance_active', 140),
        'How does Governance Work?',
        'Decred stakeholders can review proposals, vote on consensus changes and decide how the treasury is spent.',
        'Enable Governance API in settings',
        fillHeight: true,
        onPressed: settings,
        onInfo: settings,
      );
    }
    final results = rows
        .where((p) => filter == 'All' || p['status'] == filter)
        .toList();
    return Column(
      children: [
        GioSegments(
          const ['Proposals', 'Consensus Changes', 'Treasury Spending'],
          tab,
          (v) => setState(() => tab = v),
        ),
        Expanded(
          child: tab != 0 && enabled == true
              ? DecredServicePage(
                  widget.backend,
                  walletId,
                  'governance',
                  governanceTab: tab,
                  history: TransactionHistoryScreen(
                    backend: widget.backend,
                    walletId: walletId,
                    asset: 'DCR',
                    activity: WalletActivity.votes,
                  ),
                )
              : RefreshIndicator(
                  onRefresh: () => _load(sync: true),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    children: [
                      _ProposalFeed(
                        results,
                        settings,
                        onProposal: (p) => openPage(
                          context,
                          _ProposalPage(widget.backend, p, widget.wallets),
                        ),
                        header: Column(
                          children: [
                            Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    'Proposals',
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'About proposals',
                                  icon: const Icon(Icons.info, size: 17),
                                  onPressed: () => showDialog<void>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      title: const Text('Proposals'),
                                      content: const Text(
                                        'Read and discuss funding proposals on Politeia. Eligible ticket holders can vote while a proposal is active.',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () => Navigator.pop(ctx),
                                          child: const Text('OK'),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                if (busy) ...[
                                  const Text('Syncing…'),
                                  const SizedBox(width: 8),
                                  const SizedBox.square(
                                    dimension: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                ] else
                                  IconButton(
                                    tooltip: 'Sync proposals',
                                    icon: const Icon(Icons.refresh),
                                    onPressed: () => _load(sync: true),
                                  ),
                                if (!browseOnly)
                                  PopupMenuButton<String>(
                                    tooltip: 'Filter proposals',
                                    icon: const Icon(Icons.filter_alt),
                                    initialValue: filter,
                                    onSelected: (v) =>
                                        setState(() => filter = v),
                                    itemBuilder: (_) => [
                                      for (final label in [
                                        'All',
                                        'In Discussion',
                                        'Voting',
                                        'Approved',
                                        'Rejected',
                                        'Abandoned',
                                      ])
                                        CheckedPopupMenuItem(
                                          value: label,
                                          checked: label == filter,
                                          child: Text(label),
                                        ),
                                    ],
                                  ),
                              ],
                            ),
                            if (browseOnly) ...[
                              const Text(
                                'Testnet proposals are unavailable. You can read recent Mainnet proposals here. Voting is disabled for these records.',
                              ),
                              if (rows.isEmpty && !busy)
                                TextButton(
                                  onPressed: () => _load(sync: true),
                                  child: const Text('Browse Mainnet proposals'),
                                ),
                            ],
                            if (error != null)
                              Text(
                                error!,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            if (results.isEmpty &&
                                error == null &&
                                (!browseOnly || busy))
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 40,
                                ),
                                child: Text(
                                  busy
                                      ? 'Fetching proposals…'
                                      : 'No matching proposals',
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

class _ProposalPage extends StatefulWidget {
  const _ProposalPage(this.backend, this.row, this.wallets);
  final WalletBackend backend;
  final Params row;
  final List<Params> wallets;
  @override
  State<_ProposalPage> createState() => _ProposalPageState();
}

class _ProposalPageState extends State<_ProposalPage> {
  late int id = widget.wallets.first['id'];
  late Future<Params> body = fetch();
  Future<Params> fetch() => widget.backend.perform('proposalDescription', {
    'walletId': id,
    'token': widget.row['token'],
  });

  Future<void> _viewRecord() async {
    final url = Uri.https(
      'proposals.decred.org',
      '/record/${widget.row["token"]}',
    );
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } on Object {
      /* Offer the same link for manual opening. */
    }
    if (mounted) {
      await showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('View on Politeia'),
          content: SelectableText(url.toString()),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.row;
    final yes = p['yes'] as int? ?? 0, no = p['no'] as int? ?? 0;
    final total = yes + no;
    String date(int? t) => t == null || t == 0
        ? '—'
        : DateTime.fromMillisecondsSinceEpoch(
            t * 1000,
          ).toLocal().toString().split(' ').first;
    return Scaffold(
      appBar: AppBar(
        title: Text(p['name'], maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 10,
                      children: [
                        Text(
                          p['status'] ?? '',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        if ((p['timestamp'] ?? 0) > 0)
                          Text('${_ago(p["timestamp"])} ago'),
                      ],
                    ),
                    if (p['readOnly'] != true)
                      if (widget.wallets.length == 1)
                        Text(
                          widget.wallets.single['name'],
                          overflow: TextOverflow.ellipsis,
                        )
                      else
                        DropdownButton<int>(
                          value: id,
                          isExpanded: true,
                          items: [
                            for (final wallet in widget.wallets)
                              DropdownMenuItem(
                                value: wallet['id'] as int,
                                child: Row(
                                  children: [
                                    Image.asset(_assetLogo('DCR'), width: 24),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        wallet['name'],
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => id = v);
                          },
                        ),
                    const SizedBox(height: 16),
                    if (total > 0) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [Text('Yes  $yes'), Text('No  $no')],
                      ),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: yes / total,
                        minHeight: 16,
                        color: const Color(0xff68bd60),
                        backgroundColor: const Color(0xffe47350),
                      ),
                    ],
                    if (p['readOnly'] != true)
                      valueRow('Total votes', '$total'),
                    if (p['readOnly'] != true)
                      valueRow('Quorum requirement', '${p["quorum"] ?? 0}%'),
                    valueRow('Discussions', '${p["comments"] ?? 0}'),
                    valueRow('Published', date(p['published'])),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Token',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    SelectableText(p['token']),
                    if (p['active'] == true)
                      FilledButton(
                        onPressed: () => openPage(
                          context,
                          DecredServicePage(
                            widget.backend,
                            id,
                            'governance',
                            initialProposal: p,
                          ),
                        ),
                        child: const Text('Review eligible tickets'),
                      ),
                  ],
                ),
              ),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p['name'],
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(p['author'] ?? ''),
                    valueRow('Published', date(p['published'])),
                    valueRow('Version', '${p["version"]}'),
                    valueRow('Updated', date(p['timestamp'])),
                    TextButton.icon(
                      onPressed: _viewRecord,
                      icon: const Icon(Icons.open_in_new, size: 16),
                      label: const Text('View on Politeia'),
                    ),
                    const Divider(),
                    FutureBuilder<Params>(
                      future: body,
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return TextButton(
                            onPressed: () => setState(() => body = fetch()),
                            child: const Text(
                              'Could not load proposal. Try again',
                            ),
                          );
                        }
                        if (!snapshot.hasData) {
                          return const LinearProgressIndicator();
                        }
                        return MarkdownBody(
                          data: snapshot.data!['body'] ?? '',
                          selectable: true,
                          // Never load third-party tracking pixels from proposal text.
                          imageBuilder: (_, _, alt) => Text(alt ?? 'Image'),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
