import 'trade_views.dart';
import 'ui_session.dart';
import 'governance_views.dart';
import 'gio_preferences.dart';
// Views for optional wallet services. Keep actions disabled until the Go
// service can supply and validate the corresponding transaction or vote.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'gio_settings.dart';
import 'gio_shell.dart';

class LogPage extends StatelessWidget {
  const LogPage({super.key, this.log, this.title = 'Application log'});
  final String? log;
  final String title;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      actions: [
        IconButton(
          tooltip: 'Copy',
          onPressed: log == null
              ? null
              : () => Clipboard.setData(ClipboardData(text: log!)),
          icon: const Icon(Icons.copy),
        ),
      ],
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(15),
              child: SelectableText(log ?? 'Log unavailable.'),
            ),
          ),
        ],
      ),
    ),
  );
}

class MigrationPage extends StatelessWidget {
  const MigrationPage(this.names, {super.key});
  final List<String> names;
  @override
  Widget build(BuildContext context) => PageList('Migrate Wallet', [
    Group('Will Migrate', [
      for (final name in names)
        ListTile(
          leading: gioImage('ic_wallet'),
          title: Text(name),
          trailing: const Icon(Icons.lock_outline),
        ),
    ]),
    FilledButton(
      onPressed: PreviewScope.of(context) == null
          ? null
          : () async {
              if (await reviewPreview(
                    context,
                    'Migrate Wallet',
                    names.join('\n'),
                    action: 'Migrate',
                  ) &&
                  context.mounted) {
                Navigator.maybePop(context);
              }
            },
      child: const Text('Migrate'),
    ),
    OutlinedButton(
      onPressed: () => Navigator.maybePop(context),
      child: const Text('Do It later!'),
    ),
  ]);
}

class CoinSelection extends StatefulWidget {
  const CoinSelection({
    super.key,
    this.outputs = const [],
    this.returnAmount = false,
  });
  final bool returnAmount;
  final List<
    ({
      String account,
      String address,
      String amount,
      int confirmations,
      String date,
    })
  >
  outputs;
  @override
  State<CoinSelection> createState() => _CoinSelectionState();
}

class _CoinSelectionState extends State<CoinSelection> {
  final selected = <int>{};
  String get total {
    if (selected.isEmpty) return '—';
    final amounts = [
      for (final index in selected) widget.outputs[index].amount.split(' '),
    ];
    final assets = amounts.map((a) => a.last).toSet();
    if (assets.length != 1) return '—';
    final sum = amounts.fold<double>(0, (n, a) => n + double.parse(a.first));
    return '${sum.toStringAsFixed(8)} ${assets.single}';
  }

  @override
  Widget build(BuildContext context) => PageList('Coin selection', [
    Group('Summary', [
      valueRow('Selected UTXO', selected.length.toString()),
      valueRow('Transaction size'),
      valueRow('Total amount', total),
    ]),
    Group('Account List', [
      if (widget.outputs.isEmpty)
        const ListTile(title: Text('Coin selection unavailable.')),
      for (final (index, output) in widget.outputs.indexed)
        CheckboxListTile(
          value: selected.contains(index),
          onChanged: (v) => setState(() {
            if (v == true) {
              selected.add(index);
            } else {
              selected.remove(index);
            }
          }),
          title: Text('${output.account} · ${output.amount}'),
          subtitle: Text(
            '${output.address}\n${output.date} · ${output.confirmations} confirmations',
          ),
        ),
    ]),
    Wrap(
      alignment: WrapAlignment.end,
      children: [
        TextButton(
          onPressed: selected.isEmpty ? null : () => setState(selected.clear),
          child: const Text('Clear selection'),
        ),
        FilledButton(
          onPressed: selected.isEmpty
              ? null
              : () {
                  if (widget.returnAmount) {
                    Navigator.pop(context, total);
                  } else {
                    Navigator.maybePop(context);
                  }
                },
          child: const GioLabel('Done'),
        ),
      ],
    ),
  ]);
}

class AccountMixer extends StatelessWidget {
  const AccountMixer({
    super.key,
    required this.mixed,
    required this.unmixed,
    required this.progress,
    required this.mixedAccount,
    required this.unmixedAccount,
  });
  final String mixed, unmixed, mixedAccount, unmixedAccount;
  final double progress;
  @override
  Widget build(BuildContext context) => PageList('Mixer', [
    Group('Balance', [
      valueRow('Mixed', mixed),
      valueRow('Unmixed', unmixed),
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            LinearProgressIndicator(value: progress),
            Text('${(100 * progress).round()}% mixed'),
          ],
        ),
      ),
      const SessionToggle(
        'Mix',
        warning: 'Change mixer status for these accounts?',
      ),
    ]),
    Group('Settings', [
      valueRow(
        'Mixed account',
        PreviewScope.of(context)?.read('mixed', mixedAccount) ?? mixedAccount,
      ),
      valueRow(
        'Unmixed account',
        PreviewScope.of(context)?.read('unmixed', unmixedAccount) ??
            unmixedAccount,
      ),
    ]),
  ]);
}

class DexMarket extends StatelessWidget {
  const DexMarket({super.key, required this.server, required this.pair});
  final String server, pair;
  @override
  Widget build(BuildContext context) => PreviewScope.of(context) != null
      ? ExchangeForm(dex: true, server: server)
      : PageList('DCRDEX', [
          Group('', [
            valueRow('Server', server),
            valueRow('Currency pair', pair),
            valueRow('Price'),
            valueRow('Volume'),
          ]),
          LayoutBuilder(
            builder: (context, box) {
              final form = Group('', [
                const _Options(['Buy', 'Sell']),
                const _Options(['Market', 'Limit']),
                for (final field in ['Price', 'Lots', 'Amount', 'Total'])
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: TextField(
                      enabled: false,
                      decoration: InputDecoration(labelText: field),
                    ),
                  ),
                const CheckboxListTile(
                  title: GioLabel('Immediate'),
                  value: false,
                  onChanged: null,
                ),
                valueRow('Available balance'),
                valueRow('Estimated fee'),
                const FilledButton(onPressed: null, child: GioLabel('Login')),
              ]);
              final book = Group('Order books', [
                valueRow('Price', 'Amount'),
                valueRow('Epoch'),
              ]);
              if (box.maxWidth < 600) return Column(children: [form, book]);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: form),
                  const SizedBox(width: 16),
                  Expanded(child: book),
                ],
              );
            },
          ),
          Group('Open orders', [valueRow('Pair', 'Status')]),
          Group('Trade History', [valueRow('Type', 'Settled')]),
        ]);
}

class _Options extends StatefulWidget {
  const _Options(this.labels);
  final List<String> labels;
  @override
  State<_Options> createState() => _OptionsState();
}

class _OptionsState extends State<_Options> {
  int index = 0;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(8),
    child: SegmentedButton<int>(
      showSelectedIcon: false,
      segments: [
        for (final (i, label) in widget.labels.indexed)
          ButtonSegment(value: i, label: Text(label)),
      ],
      selected: {index},
      onSelectionChanged: (s) => setState(() => index = s.first),
    ),
  );
}

class ProposalDetails extends StatelessWidget {
  const ProposalDetails({
    super.key,
    required this.title,
    required this.version,
    required this.published,
    required this.token,
    required this.yes,
    required this.no,
    required this.quorum,
    required this.discussions,
    this.canVote = true,
  });
  final String title, version, published, token, quorum;
  final int yes, no, discussions;
  final bool canVote;
  @override
  Widget build(BuildContext context) => PageList('Proposals', [
    Text(title, style: Theme.of(context).textTheme.titleLarge),
    Text('Version $version · Published $published'),
    Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            LinearProgressIndicator(
              value: yes + no == 0 ? 0 : yes / (yes + no),
              color: const Color(0xff41bf53),
              backgroundColor: const Color(0xffed6d47),
            ),
            valueRow('Yes $yes', 'No $no'),
            valueRow('Total votes', '${yes + no}'),
            valueRow('Quorum required', quorum),
            valueRow('Discussions', '$discussions'),
            valueRow('Published', published),
            ListTile(
              title: const GioLabel('Token'),
              subtitle: SelectableText(token),
            ),
          ],
        ),
      ),
    ),
    OutlinedButton(
      onPressed: () => Clipboard.setData(
        ClipboardData(text: 'https://proposals.decred.org/record/$token'),
      ),
      child: const Text('Copy Politeia link'),
    ),
    if (canVote)
      FilledButton(
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => PreviewScope.of(context) == null
              ? const VoteDialog()
              : BallotDialog(title, Ballot.proposal),
        ),
        child: Text(
          PreviewScope.of(context)?.read('vote/$title', 'Vote') ?? 'Vote',
        ),
      ),
  ]);
}

class VoteDialog extends StatelessWidget {
  const VoteDialog({super.key, this.agenda = false});
  final bool agenda;
  @override
  Widget build(BuildContext context) => ActionDialog('Vote', 'Vote', [
    valueRow('Voting wallet'),
    if (agenda)
      valueRow('Settings')
    else ...[
      const _Options(['Yes', 'No']),
      valueRow('Number of votes'),
    ],
  ]);
}

class ActionDialog extends StatelessWidget {
  const ActionDialog(this.title, this.action, this.children, {super.key});
  final String title, action;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(title),
    content: SizedBox(
      width: 400,
      child: Column(mainAxisSize: MainAxisSize.min, children: children),
    ),
    actions: [
      OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: const GioLabel('Cancel'),
      ),
      FilledButton(onPressed: null, child: Text(action)),
    ],
  );
}

class OrderDetails extends StatelessWidget {
  const OrderDetails({
    super.key,
    required this.sending,
    required this.receiving,
    required this.status,
    required this.expires,
  });
  final String sending, receiving, status, expires;
  @override
  Widget build(BuildContext context) => PageList('Order details', [
    Group(status, [
      ListTile(
        title: const GioLabel('Sending'),
        subtitle: Text(sending),
        leading: Image.asset('assets/go_ic_send.png', width: 24),
      ),
      ListTile(
        title: const GioLabel('Receiving'),
        subtitle: Text(receiving),
        leading: Image.asset('assets/go_ic_receive.png', width: 24),
      ),
      valueRow('Expires in', expires),
    ]),
    FilledButton(
      onPressed: PreviewScope.of(context) == null
          ? null
          : () => Navigator.pushReplacement<void, void>(
              context,
              MaterialPageRoute(
                builder: (_) => ExchangeForm(dex: status.startsWith('DCRDEX')),
              ),
            ),
      child: const Text('Create new order'),
    ),
  ]);
}

class OrderDialogs {
  static Widget settings() => ActionDialog('Settings', 'Save', [
    valueRow('Source'),
    valueRow('Source account'),
    valueRow('Destination'),
    valueRow('Destination account'),
  ]);
  static Widget scheduler() => ActionDialog('Order scheduler', 'Start', [
    valueRow('Exchange rate'),
    DropdownButtonFormField<String>(
      decoration: const InputDecoration(labelText: 'Frequency'),
      initialValue: 'Fastest',
      items: [
        for (final value in [
          'Fastest',
          '1x/3 hr',
          '1x/6 hr',
          '1x/12 hr',
          '1x/day',
        ])
          DropdownMenuItem(value: value, child: Text(value)),
      ],
      onChanged: (_) {},
    ),
    const TextField(
      enabled: false,
      decoration: InputDecoration(labelText: 'Balance to maintain'),
    ),
    const TextField(
      enabled: false,
      obscureText: true,
      decoration: InputDecoration(labelText: 'Spending password'),
    ),
  ]);
  static Widget tickets() => ActionDialog('Auto ticket purchase', 'Save', [
    valueRow('Select VSP'),
    const TextField(
      enabled: false,
      decoration: InputDecoration(labelText: 'Balance to maintain'),
    ),
  ]);
}
