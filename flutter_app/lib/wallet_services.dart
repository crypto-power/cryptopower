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
  });
  final WalletBackend backend;
  final int id;
  final String feature;
  final Widget? history;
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
  String get title => const {
    'mixer': 'Mixer Setup',
    'staking': 'Tickets',
    'governance': 'Governance',
  }[widget.feature]!;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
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
      await load();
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
              DropdownMenuItem(
                value: a['number'] as int,
                child: Text(a['name'], overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => setState(() => change(v)),
        ),
      );
  Widget get accountField => selector('Account', account, (v) => account = v);
  List<Widget> mixer() {
    final configured = data['configured'] == true;
    final active = data['active'] == true;
    return [
      if (configured) ...[
        Group('Accounts', [
          valueRow('Mixed', name(data['mixed'])),
          valueRow('Unmixed', name(data['unmixed'])),
        ]),
        FilledButton(
          onPressed: () => execute(
            active ? 'mixerStop' : 'mixerStart',
            {},
            review: active
                ? 'Stop mixing this wallet?'
                : 'Start mixing funds from ${name(data["unmixed"])} into ${name(data["mixed"])}?',
            password: !active,
          ),
          child: Text(active ? 'Stop mixer' : 'Start mixer'),
        ),
      ] else ...[
        const Text(
          'Use dedicated accounts for mixed and unmixed funds. Automatic setup creates two new accounts.',
        ),
        FilledButton(
          onPressed: () => execute('mixerSetup', {
            'name': 'automatic',
          }, review: 'Create Mixed and Unmixed accounts in this wallet?'),
          child: const Text('Auto Setup'),
        ),
        const Divider(),
        const Text(
          'Manual Setup',
          style: TextStyle(fontWeight: FontWeight.bold),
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
    ];
  }

  List<Widget> staking() {
    final summary = data['summary'] as Map? ?? {};
    final vsps = data['vsps'] as List? ?? [];
    final vsp = vsps.where((v) => v['host'] == host).firstOrNull;
    final ready = vsp != null && account != null && data['price'] != null;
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
          onPressed: !ready || (int.tryParse(count) ?? 0) < 1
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

  List<Widget> governance() {
    final proposals = (data['proposals'] as List? ?? []).where(
      (p) => p['name'].toString().toLowerCase().contains(filter.toLowerCase()),
    );
    return [
      FilledButton(
        onPressed: () => execute('governanceSync', {}),
        child: const Text('Sync proposals and agendas'),
      ),
      TextField(
        controller: search,
        decoration: const InputDecoration(labelText: 'Search proposals'),
        onChanged: (v) => setState(() => filter = v),
      ),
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
      accountField,
      Group('Consensus changes', [
        for (final a in data['agendas'] ?? [])
          ExpansionTile(
            title: Text(a['agenda_id']),
            subtitle: Text(
              '${a["status"]} · ${data["choices"]?[a["agenda_id"]] ?? "abstain"}',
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
                    review: 'Set treasury policy to $v for key ${key["key"]}?',
                  ),
                ),
            ],
          ),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) => PageList(
    title,
    [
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
          child: const Text('Vote transactions'),
        ),
      TextButton(
        onPressed: busy
            ? null
            : () => openPage(context, AppSettings(backend: widget.backend)),
        child: const Text('Network Privacy'),
      ),
    ],
    actions: [
      IconButton(
        onPressed: busy ? null : load,
        icon: const Icon(Icons.refresh),
        tooltip: 'Refresh',
      ),
    ],
  );
}
