import 'dart:async';
import 'package:flutter/material.dart';
import 'backend/operations.dart';
import 'backend/wallet_backend.dart';
import 'gio_settings.dart';
import 'seed_backup.dart';

typedef Params = Map<String, dynamic>;

Future<bool> confirmAction(
  BuildContext context,
  String title,
  String summary,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: SelectableText(summary),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    ) ??
    false;

Future<String?> passwordFor(
  BuildContext context,
  String title, {
  String label = 'Spending password',
}) => showDialog<String>(
  context: context,
  builder: (_) => BackupPassword(title: title, label: label),
);

class DecredServicePage extends StatefulWidget {
  const DecredServicePage(
    this.backend,
    this.id,
    this.feature, {
    super.key,
    this.history,
    this.governanceTab,
    this.initialProposal,
  });
  final WalletBackend backend;
  final int id;
  final String feature;
  final Widget? history;
  final int? governanceTab;
  final Params? initialProposal;
  @override
  State<DecredServicePage> createState() => _DecredServiceState();
}

class _DecredServiceState extends State<DecredServicePage> {
  List accounts = [];
  Map data = {};
  int? account, other;
  String? host, error, message;
  bool busy = false;
  String count = '1', reserve = '', filter = '';
  final search = TextEditingController();
  Params get base => {'walletId': widget.id};
  String get title => widget.feature == 'mixer' && data['configured'] == true
      ? 'Mixer'
      : const {
          'mixer': 'Mixer Setup',
          'staking': 'Tickets',
          'governance': 'Governance',
        }[widget.feature]!;
  @override
  void initState() {
    super.initState();
    if (widget.feature == 'mixer') {
      mixerTimer = Timer.periodic(
        const Duration(seconds: 8),
        (_) => readMixer(silent: true),
      );
    }
    load().then((_) {
      if (mounted && error == null && widget.initialProposal != null) {
        ballot(widget.initialProposal!);
      }
    });
  }

  @override
  void dispose() {
    mixerTimer?.cancel();
    search.dispose();
    super.dispose();
  }

  Future<void> load({bool refreshProviders = true}) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (widget.feature == 'mixer') {
        await readMixer();
        return;
      }
      final rows =
          (await widget.backend.call('accounts', base))['accounts'] as List;
      final result = await widget.backend.call(widget.feature, base);
      if (!mounted) return;
      accounts = rows.where((a) => a['number'] != 2147483647).toList();
      if (!accounts.any((r) => r['number'] == account)) {
        account = accounts.firstOrNull?['number'];
      }
      if (!accounts.any((r) => r['number'] == other)) {
        other = accounts.lastOrNull?['number'];
      }
      data = result;
      if (widget.feature == 'staking' &&
          refreshProviders &&
          data['vspEnabled'] == true &&
          data['watchOnly'] != true &&
          data['auto'] != true &&
          (data['vsps'] as List? ?? []).isEmpty) {
        setState(() {});
        await widget.backend.perform('vspRefresh', base);
        if (!mounted) return;
        data = await widget.backend.call('staking', base);
        if (!mounted) return;
      }
      if (!(data['vsps'] as List? ?? []).any((v) => v['host'] == host)) {
        host = null;
      }
    } on Object catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> execute(
    String method,
    Params params, {
    String? review,
    bool password = true,
  }) async {
    if (busy) return;
    setState(() {
      error = null;
      message = null;
      busy = true;
    });
    try {
      if (review != null) {
        if (!await confirmAction(context, title, review) || !mounted) return;
        if (password) {
          final pass = await passwordFor(context, title);
          if (pass == null || !mounted) return;
          params['passphrase'] = pass;
        }
      }
      final result = await widget.backend.perform(method, {...base, ...params});
      if (!mounted) return;
      message = result['hashes'] != null
          ? 'Purchased tickets\n${(result["hashes"] as List).join("\n")}'
          : review != null
          ? 'Request completed.'
          : null;
      await load(refreshProviders: false);
    } on Object catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String name(int? n) =>
      accounts.where((r) => r['number'] == n).firstOrNull?['name'] ?? '';
  Widget selector(String label, int? current, ValueChanged<int?> change) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: DropdownButtonFormField<int>(
          key: ValueKey((label, current)),
          isExpanded: true,
          initialValue: current,
          decoration: InputDecoration(labelText: label),
          items: [
            for (final a in accounts)
              if (widget.feature != 'mixer' || a['number'] > 0)
                DropdownMenuItem(
                  value: a['number'] as int,
                  child: Text(a['name'], overflow: TextOverflow.ellipsis),
                ),
          ],
          onChanged: (v) => setState(() => change(v)),
        ),
      );
  Widget get accountField => selector('Account', account, (v) => account = v);
  Timer? mixerTimer;
  bool checkingMixer = false;
  int mixerRead = 0;

  Future<void> readMixer({bool silent = false}) async {
    if (silent &&
        (busy ||
            checkingMixer ||
            data['configured'] != true ||
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed ||
            ModalRoute.of(context)?.isCurrent != true)) {
      return;
    }
    final request = ++mixerRead;
    checkingMixer = true;
    try {
      final result = await widget.backend.call('mixer', base);
      if (!mounted || request != mixerRead || silent && busy) return;
      final rows =
          result['accounts'] as List? ??
          (await widget.backend.call('accounts', base))['accounts'] as List;
      if (!mounted || request != mixerRead || silent && busy) return;
      setState(() {
        data = result;
        accounts = rows
            .where((a) => a['number'] >= 0 && a['number'] != 2147483647)
            .toList();
        final candidates = accounts.where((a) => a['number'] > 0);
        account = candidates.firstOrNull?['number'];
        other = candidates.lastOrNull?['number'];
      });
    } on Object {
      if (!silent) rethrow;
      // Another wallet operation may own the bridge. The next tick retries.
    } finally {
      if (request == mixerRead) checkingMixer = false;
    }
  }

  Future<void> changeMixerAccounts() async {
    final originalMixed = data['mixed'] as int;
    final originalUnmixed = data['unmixed'] as int;
    final choices = accounts.where((a) => a['number'] > 0);
    int? existing(int n) => choices.any((a) => a['number'] == n) ? n : null;
    int? mixed = existing(originalMixed), unmixed = existing(originalUnmixed);
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          Widget picker(
            String label,
            int? selected,
            int excluded,
            ValueChanged<int?> onSelect,
          ) => DropdownButtonFormField<int>(
            initialValue: selected,
            isExpanded: true,
            decoration: InputDecoration(labelText: label),
            items: [
              for (final row in choices)
                if (row['number'] != excluded)
                  DropdownMenuItem(
                    value: row['number'] as int,
                    child: Text(row['name'], overflow: TextOverflow.ellipsis),
                  ),
            ],
            onChanged: (n) => update(() => onSelect(n)),
          );
          final valid =
              mixed != null &&
              unmixed != null &&
              mixed != unmixed &&
              (mixed != originalMixed || unmixed != originalUnmixed);
          return AlertDialog(
            scrollable: true,
            title: const Text('Change mixer accounts'),
            content: SizedBox(
              width: 340,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Use dedicated accounts. Only select an empty account or one that already holds mixed funds as the mixed account.',
                  ),
                  const SizedBox(height: 14),
                  picker(
                    'Mixed account',
                    mixed,
                    originalUnmixed,
                    (n) => mixed = n,
                  ),
                  const SizedBox(height: 14),
                  picker(
                    'Unmixed account',
                    unmixed,
                    originalMixed,
                    (n) => unmixed = n,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: valid ? () => Navigator.pop(ctx, true) : null,
                child: const Text('Review'),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || approved != true) return;
    await execute(
      'mixerSetup',
      {
        'choice': 'reassign',
        'value': '$originalMixed/$originalUnmixed',
        'account': mixed,
        'other': unmixed,
      },
      review:
          'Mixed account   ${name(originalMixed)} → ${name(mixed)}\nUnmixed account   ${name(originalUnmixed)} → ${name(unmixed)}\n\nThis changes which accounts the mixer uses. No funds move now. Spending unmixed funds will be turned off.',
    );
  }

  List<Widget> mixer() {
    final configured = data['configured'] == true;
    final active = data['active'] == true;
    final watch = data['watchOnly'] == true;
    final ready = data['ready'] != false && data['synced'] != false && !watch;
    final fraction = (data['progress'] as num? ?? 0).clamp(0, 1).toDouble();
    final status = active
        ? 'Mixing'
        : watch
        ? 'Watch-only wallet'
        : data['synced'] == false
        ? 'Waiting for wallet sync'
        : !ready
        ? 'No mixable outputs'
        : 'Ready to mix';
    return [
      if (configured) ...[
        Group('', [
          SwitchListTile(
            title: Text(active ? 'Stop mixer' : 'Start mixer'),
            subtitle: Text(status),
            value: active,
            onChanged: busy || (!active && !ready)
                ? null
                : (_) => execute(
                    active ? 'mixerStop' : 'mixerStart',
                    {},
                    review: active
                        ? 'Stop mixing this wallet?'
                        : 'Start mixing funds from ${name(data["unmixed"])} into ${name(data["mixed"])}?',
                    password: !active,
                  ),
          ),
          valueRow('Balance', data['walletBalance'] ?? '—'),
          for (final (key, label, color) in const [
            ('mixed', 'Mixed', Color(0xff26a269)),
            ('unmixed', 'Unmixed', Color(0xff788799)),
          ])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  ColoredBox(
                    color: color,
                    child: const SizedBox.square(dimension: 12),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label),
                        if (name(data[key]).isNotEmpty &&
                            name(data[key]) != label)
                          Text(
                            name(data[key]),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      data['${key}Balance'] ?? '—',
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: LinearProgressIndicator(
                    value: fraction,
                    minHeight: 7,
                    borderRadius: BorderRadius.circular(4),
                    color: const Color(0xff26a269),
                    semanticsLabel: 'Mixed share of mixer account balances',
                  ),
                ),
                const SizedBox(width: 12),
                Text('${(fraction * 100).floor()}% mixed'),
              ],
            ),
          ),
          if (!watch && data['canReassign'] == true && !active)
            ExpansionTile(
              title: const Text('Settings'),
              children: [
                ListTile(
                  onTap: changeMixerAccounts,
                  title: const Text('Change mixer accounts'),
                  trailing: const Icon(Icons.chevron_right),
                ),
              ],
            ),
        ]),
      ] else if (watch)
        const Text('A watch-only wallet cannot mix funds.')
      else
        Group('', [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'StakeShuffle uses two dedicated accounts.\n\n• Mixed holds funds for spending.\n\n• Unmixed receives funds for mixing.',
            ),
          ),
          ListTile(
            title: const Text('Auto Setup'),
            subtitle: const Text('Create and configure both accounts.'),
            trailing: const Icon(Icons.arrow_forward),
            onTap: () => execute('mixerSetup', {
              'name': 'automatic',
            }, review: 'Create Mixed and Unmixed accounts in this wallet?'),
          ),
          ExpansionTile(
            title: const Text('Manual Setup'),
            subtitle: const Text(
              'Use existing accounts from a previous setup.',
            ),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              if (accounts.where((a) => a['number'] > 0).length < 2)
                const Text(
                  'Manual setup requires two accounts in addition to the default account.',
                ),
              selector('Mixed account', account, (v) => account = v),
              selector('Unmixed account', other, (v) => other = v),
              const Text(
                'For previously configured wallets, select the original accounts to preserve privacy.',
              ),
              FilledButton(
                onPressed: account == null || other == null || account == other
                    ? null
                    : () => execute(
                        'mixerSetup',
                        {'account': account, 'other': other},
                        review:
                            'Mixed account  ${name(account)}\nUnmixed account  ${name(other)}',
                      ),
                child: const Text('Set up'),
              ),
            ],
          ),
        ]),
    ];
  }

  List<Widget> staking() {
    final summary = data['summary'] as Map? ?? {};
    final vsps = data['vsps'] as List? ?? [];
    final vsp = vsps.where((v) => v['host'] == host).firstOrNull;
    final ready =
        vsp != null &&
        account != null &&
        data['price'] != null &&
        data['synced'] != false &&
        data['mixerConfigured'] != false &&
        data['vspEnabled'] != false &&
        data['watchOnly'] != true;
    return [
      Group('Ticket status', [
        for (final r in summary.entries) valueRow(r.key, r.value.toString()),
        valueRow('Ticket price', data['formatted'] ?? 'Sync required'),
      ]),
      if (data['auto'] == true)
        FilledButton(
          onPressed: () => execute(
            'stopBuyer',
            {},
            review: 'Stop automatic purchases?',
            password: false,
          ),
          child: const Text('Stop auto ticket purchase'),
        )
      else if (data['watchOnly'] == true)
        const Text('A spending wallet is required to buy tickets.')
      else ...[
        if (data['mixerConfigured'] == false)
          ListTile(
            title: const Text('Set up mixing accounts'),
            subtitle: const Text(
              'Ticket purchases use a mixed split. Set up the two accounts before buying.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await openPage(
                context,
                DecredServicePage(widget.backend, widget.id, 'mixer'),
              );
              if (mounted) await load();
            },
          ),
        if (data['vspEnabled'] == false)
          ListTile(
            title: const Text('Enable VSP API'),
            subtitle: const Text(
              'Choose Network Privacy to allow voting provider requests.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: settings,
          )
        else ...[
          accountField,
          OutlinedButton(
            onPressed: () => execute('vspRefresh', {}),
            child: const Text('Refresh VSP list'),
          ),
          DropdownButtonFormField<String>(
            key: ValueKey(host),
            initialValue: host,
            decoration: const InputDecoration(
              labelText: 'Voting Service Provider',
            ),
            isExpanded: true,
            items: [
              for (final v in vsps)
                DropdownMenuItem(
                  value: v['host'] as String,
                  child: Text(
                    "${v['host']} · ${v['fee']}%",
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (v) => setState(() => host = v),
          ),
          const SizedBox(height: 12),
          TextFormField(
            initialValue: count,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Number of tickets'),
            onChanged: (v) => setState(() => count = v),
          ),
          FilledButton(
            onPressed:
                !ready ||
                    (int.tryParse(count) ?? 0) < 1 ||
                    (int.tryParse(count) ?? 0) > 64
                ? null
                : () => execute(
                    'purchase',
                    {
                      'account': account,
                      'host': host,
                      'price': data['price'],
                      'count': int.parse(count),
                    },
                    review:
                        'Purchase $count ticket(s) from ${name(account)} at ${data["formatted"]} each?\n\nVSP $host · ${vsp["fee"]}%\nAdditional network fees apply.',
                  ),
            child: const Text('Purchase tickets'),
          ),
          const SizedBox(height: 16),
          TextFormField(
            initialValue: reserve,
            decoration: const InputDecoration(
              labelText: 'Balance to maintain (DCR)',
            ),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (v) => setState(() => reserve = v),
          ),
          OutlinedButton(
            onPressed: !ready || reserve.isEmpty
                ? null
                : () => execute(
                    'autoBuyer',
                    {'account': account, 'host': host, 'value': reserve},
                    review:
                        'Allow repeated ticket purchases from ${name(account)} until stopped, maintaining $reserve DCR?\n\nVSP $host · ${vsp["fee"]}%\nTicket prices and network fees vary.',
                  ),
            child: const Text('Start auto ticket purchase'),
          ),
        ],
      ],
    ];
  }

  Future<void> ballot(Map row) async {
    setState(() => busy = true);
    try {
      final info = await widget.backend.perform('proposalDetails', {
        ...base,
        'token': row['token'],
      });
      if (!mounted) return;
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(row['name']),
          content: Text(
            'Eligible tickets  ${info["eligible"]}\nAlready voted yes  ${info["yes"]}\nAlready voted no  ${info["no"]}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            if (info['eligible'] > 0)
              for (final vote in ['yes', 'no'])
                TextButton(
                  onPressed: () => Navigator.pop(ctx, vote),
                  child: Text(vote.toUpperCase()),
                ),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      busy = false;
      await execute(
        'proposalVote',
        {'token': row['token'], 'choice': choice, 'count': info['eligible']},
        review:
            'Vote $choice on ${row["name"]} with all ${info["eligible"]} eligible tickets?\n${row["token"]}',
      );
    } on Object catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> settings() async {
    await openPage(context, AppSettings(backend: widget.backend));
    if (mounted) await load();
  }

  List<Widget> governance() {
    final proposals = (data['proposals'] as List? ?? []).where(
      (p) => p['name'].toString().toLowerCase().contains(filter.toLowerCase()),
    );
    return [
      if (widget.governanceTab != 2)
        FilledButton(
          onPressed: () => execute('governanceSync', {}),
          child: Text(
            data['browseOnly'] == true
                ? 'Refresh agenda status'
                : 'Sync proposals and agendas',
          ),
        ),
      if (widget.governanceTab == null)
        TextField(
          controller: search,
          decoration: const InputDecoration(labelText: 'Search proposals'),
          onChanged: (v) => setState(() => filter = v),
        ),
      if (widget.governanceTab == null)
        Group('Proposals', [
          if (proposals.isEmpty)
            const ListTile(title: Text('No matching proposals')),
          for (final p in proposals)
            ExpansionTile(
              title: Text(p['name']),
              subtitle: Text(p['author']),
              children: [
                SelectableText(
                  'https://proposals.decred.org/record/${p["token"]}',
                ),
                if (p['active'] == true)
                  TextButton(
                    onPressed: () => ballot(p),
                    child: const Text('Review eligible tickets'),
                  ),
              ],
            ),
        ]),
      if (widget.governanceTab != 2) accountField,
      if (widget.governanceTab != 2)
        Group('Consensus changes', [
          for (final a in data['agendas'] ?? [])
            ExpansionTile(
              title: Text(a['agenda_id']),
              subtitle: Text(
                '${(a["status"] ?? "").toString().isEmpty ? "Status unavailable" : a["status"]} · ${data["choices"]?[a["agenda_id"]] ?? "abstain"}',
              ),
              children: [
                Text(a['description']),
                for (final c in a['choices'] ?? [])
                  ListTile(
                    title: Text(c['Id'] ?? c['id']),
                    subtitle: Text(c['Description'] ?? c['description'] ?? ''),
                    onTap: account == null
                        ? null
                        : () => execute(
                            'agendaVote',
                            {
                              'account': account,
                              'token': a['agenda_id'],
                              'choice': c['Id'] ?? c['id'],
                            },
                            review:
                                'Set ${a["agenda_id"]} to ${c["Id"] ?? c["id"]} for ${name(account)}?',
                          ),
                  ),
              ],
            ),
        ]),
      if (widget.governanceTab != 1)
        Group('Treasury spending', [
          for (final key in data['keys'] ?? [])
            ExpansionTile(
              title: Text(key['key']),
              subtitle: Text(key['policy']),
              children: [
                for (final v in ['yes', 'no', 'abstain'])
                  ListTile(
                    title: Text(v),
                    onTap: () => execute(
                      'treasuryVote',
                      {'token': key['key'], 'choice': v},
                      review:
                          'Set treasury policy to $v for key ${key["key"]}?',
                    ),
                  ),
              ],
            ),
        ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[
      if (busy) const LinearProgressIndicator(),
      if (error != null)
        SelectableText(
          error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      if (message != null) SelectableText(message!),
      if (data.isNotEmpty)
        AbsorbPointer(
          absorbing: busy,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: switch (widget.feature) {
              'staking' => staking(),
              'mixer' => mixer(),
              _ => governance(),
            },
          ),
        ),
      if (widget.history != null)
        TextButton(
          onPressed: () => openPage(context, widget.history!),
          child: Text(
            widget.feature == 'mixer'
                ? 'Mixed transactions'
                : 'Vote transactions',
          ),
        ),
      TextButton(
        onPressed: busy ? null : settings,
        child: const Text('Network Privacy'),
      ),
    ];
    if (widget.governanceTab != null) {
      return ListView(padding: const EdgeInsets.all(12), children: children);
    }
    return PageList(
      title,
      children,
      actions: [
        IconButton(
          onPressed: busy ? null : load,
          icon: const Icon(Icons.refresh),
          tooltip: 'Refresh',
        ),
      ],
    );
  }
}
