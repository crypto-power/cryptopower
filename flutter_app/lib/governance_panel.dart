part of 'wallet_services.dart';

class _GovernancePanel extends StatefulWidget {
  const _GovernancePanel(this.service, this.page);
  final _DecredServiceState service;
  final DecredServicePage page;
  @override
  State<_GovernancePanel> createState() => _GovernancePanelState();
}

class _GovernancePanelState extends State<_GovernancePanel> {
  _DecredServiceState get service => widget.service;
  DecredServicePage get page => widget.page;
  bool get treasury => page.governanceTab == 2;
  String get title => treasury ? 'Treasury Spending' : 'Consensus Changes';
  ColorScheme get colors => Theme.of(context).colorScheme;
  final drafts = <String, String>{};
  final loadedAt = DateTime.now();
  String filter = 'All';
  static const bold = TextStyle(
    fontSize: 15.5,
    fontWeight: FontWeight.bold,
    height: 1.2,
  );
  static const body = TextStyle(fontSize: 13.5, height: 1.25);
  static const accent = Color(0xff406cff);

  Future<void> link() async {
    final test = service.data['browseOnly'] == true;
    final uri = Uri.parse(
      treasury
          ? 'https://github.com/decred/dcrd/blob/master/chaincfg/${test ? "testnetparams.go" : "mainnetparams.go"}'
          : 'https://voting.decred.org${test ? "/testnet" : ""}',
    );
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on Object {
      // Allow copying the address on devices without a browser.
    }
    if (mounted) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: SelectableText(uri.toString()),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    }
  }

  void info() => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Text(title),
      content: Text(
        treasury
            ? 'Choose how your tickets vote on treasury spending signed by each Pi key. Verify the key before changing your policy.'
            : 'Select a consensus change to review its voting options and set a preference for your tickets.',
      ),
      actions: [
        if (page.history != null)
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              openPage(context, page.history!);
            },
            child: const Text('Vote transactions'),
          ),
        TextButton(
          onPressed: () {
            Navigator.pop(ctx);
            service.settings();
          },
          child: const Text('Network Privacy'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Got it'),
        ),
      ],
    ),
  );

  Widget header() {
    final heading = InkWell(
      onTap: info,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 17,
                fontWeight: treasury ? FontWeight.w400 : FontWeight.bold,
              ),
            ),
          ),
          Icon(Icons.info, size: 19, color: colors.onSurfaceVariant),
        ],
      ),
    );
    final external = InkWell(
      onTap: service.data.isEmpty ? null : link,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.open_in_new, size: 15),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                treasury ? 'Verify Governance Keys' : 'Voting Dashboard',
                style: body,
              ),
            ),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [heading, external],
        ),
        if (!treasury)
          Align(
            alignment: Alignment.centerRight,
            child: InkWell(
              onTap: () => service.execute('governanceSync', {}),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: StreamBuilder<int>(
                      stream: Stream.periodic(
                        const Duration(seconds: 1),
                        (i) => i,
                      ),
                      builder: (_, _) {
                        final seconds = DateTime.now()
                            .difference(service.lastSync ?? loadedAt)
                            .inSeconds;
                        return Text(
                          '${service.lastSync == null ? "Loaded" : "Updated"} $seconds second${seconds == 1 ? "" : "s"} ago',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.refresh,
                    semanticLabel: 'Refresh agenda status',
                    color: colors.onSurfaceVariant,
                    size: 17,
                  ),
                ],
              ),
            ),
          ),
        SizedBox(height: treasury ? 8 : 4),
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 144),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      isExpanded: true,
                      value: page.id,
                      icon: Icon(
                        Icons.arrow_drop_down,
                        color: colors.onSurfaceVariant,
                        size: 20,
                      ),
                      items: [
                        for (final w in page.wallets)
                          DropdownMenuItem(
                            value: w['id'] as int,
                            child: Row(
                              children: [
                                const SizedBox(width: 8),
                                Image.asset('assets/logo_dcr.png', width: 24),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    w['name'] ?? 'DCR',
                                    style: bold.copyWith(fontSize: 14),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                      onChanged: (id) {
                        if (id != null) page.onWalletChanged?.call(id);
                      },
                    ),
                  ),
                ),
              ),
            ),
            if (!treasury)
              PopupMenuButton<String>(
                tooltip: 'Filter consensus changes',
                initialValue: filter,
                padding: EdgeInsets.zero,
                onSelected: (v) => setState(() => filter = v),
                itemBuilder: (_) => [
                  for (final label in {
                    'All',
                    for (final a in agendas) status(a),
                  })
                    CheckedPopupMenuItem(
                      value: label,
                      checked: filter == label,
                      child: Text(label),
                    ),
                ],
                child: Padding(
                  padding: const EdgeInsets.only(left: 12, top: 8, bottom: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (filter != 'All') Text(filter, style: body),
                      Icon(
                        Icons.filter_alt,
                        size: 17,
                        color: colors.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        if (treasury)
          const Padding(
            padding: EdgeInsets.only(top: 14),
            child: Divider(height: 1, thickness: 0.5, color: Color(0xffc5cbd3)),
          ),
      ],
    );
  }

  List get agendas => service.data['agendas'] as List? ?? [];
  String status(Map a) =>
      (a['status'] ?? '').toString().isEmpty ? 'unknown' : a['status'];
  Future<void> choose(Map agenda) async {
    final id = agenda['agenda_id'];
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(id, style: bold),
              StatefulBuilder(
                builder: (context, update) => service.selector(
                  'Account',
                  service.account,
                  (v) => update(() => service.account = v),
                ),
              ),
              for (final c in agenda['choices'] ?? [])
                ListTile(
                  title: Text(c['Id'] ?? c['id']),
                  subtitle: Text(c['Description'] ?? c['description'] ?? ''),
                  onTap: service.account == null
                      ? null
                      : () => Navigator.pop(ctx, c['Id'] ?? c['id']),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    await service.execute('agendaVote', {
      'account': service.account,
      'token': id,
      'choice': choice,
    }, review: 'Set $id to $choice for ${service.name(service.account)}?');
  }

  Widget agendaRow(Map a) {
    final id = a['agenda_id'];
    final state = status(a);
    final done = state == 'finished';
    final color = done
        ? const Color(0xff63bd59)
        : state == 'failed'
        ? colors.error
        : colors.onSurfaceVariant;
    final preference =
        service.data['choices']?[id] ?? a['voting_preference'] ?? '';
    return InkWell(
      onTap: ['finished', 'failed', 'locked in'].contains(state)
          ? null
          : () => choose(a),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 18, 12, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(id, style: bold.copyWith(fontSize: 17))),
                Container(
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .13),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (done) ...[
                        Icon(Icons.check, size: 16, color: color),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        state,
                        style: body.copyWith(color: color, fontSize: 14),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 11),
            Text(a['description'] ?? '', style: body),
            const SizedBox(height: 12),
            Text.rich(
              TextSpan(
                children: [
                  const TextSpan(
                    text: 'Voting Preference: ',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  TextSpan(text: preference == '' ? '-' : preference),
                ],
              ),
              style: body,
            ),
          ],
        ),
      ),
    );
  }

  Widget policyRow(Map key) {
    final id = key['key'] as String;
    final current = key['policy'];
    final selected = drafts[id] ?? current;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 35, 10, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 4, right: 7),
                child: Text('Pi key', style: bold),
              ),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 4,
                    horizontal: 8,
                  ),
                  decoration: BoxDecoration(
                    color: colors.secondaryContainer,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: SelectableText(
                    id,
                    style: body.copyWith(fontSize: 13.25),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 40),
          const Text('Set vote choice', style: bold),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              RadioGroup<String>(
                groupValue: selected,
                onChanged: (v) {
                  if (v != null) setState(() => drafts[id] = v);
                },
                child: Wrap(
                  spacing: 4,
                  children: [
                    for (final v in ['yes', 'no', 'abstain'])
                      InkWell(
                        onTap: () => setState(() => drafts[id] = v),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Transform.scale(
                              scale: 1.2,
                              child: Radio<String>(
                                value: v,
                                fillColor: const WidgetStatePropertyAll(accent),
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                            Text(v, style: body),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  disabledBackgroundColor: const Color(0xffc5cbd3),
                  disabledForegroundColor: Colors.white,
                  minimumSize: const Size(100, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  textStyle: body.copyWith(fontFamily: 'Source Sans 3'),
                ),
                onPressed: selected == current
                    ? null
                    : () async {
                        await service.execute(
                          'treasuryVote',
                          {'token': id, 'choice': selected},
                          review:
                              'Set treasury policy to $selected for key $id?',
                        );
                        if (mounted &&
                            service.data['keys']?.any(
                                  (k) =>
                                      k['key'] == id && k['policy'] == selected,
                                ) ==
                                true) {
                          setState(() => drafts.remove(id));
                        }
                      },
                child: const Text('Set Choice'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = treasury
        ? service.data['keys'] as List? ?? []
        : agendas.where((a) => filter == 'All' || status(a) == filter).toList();
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 0),
        child: AbsorbPointer(
          absorbing: service.busy,
          child: Column(
            children: [
              if (service.busy) const LinearProgressIndicator(),
              Expanded(
                child: Scrollbar(
                  child: ListView(
                    key: ValueKey(treasury),
                    padding: EdgeInsets.zero,
                    primary: false,
                    children: [
                      header(),
                      if (service.error != null) ...[
                        SelectableText(
                          service.error!,
                          style: TextStyle(color: colors.error),
                        ),
                        TextButton(
                          onPressed: service.load,
                          child: const Text('Retry'),
                        ),
                      ],
                      if (service.message != null) Text(service.message!),
                      if (rows.isEmpty &&
                          !service.busy &&
                          service.error == null)
                        Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(
                            treasury
                                ? 'No treasury keys available'
                                : 'No matching consensus changes',
                          ),
                        ),
                      for (final row in rows)
                        treasury ? policyRow(row) : agendaRow(row),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
