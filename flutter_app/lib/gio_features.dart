import 'trade_views.dart';
import 'setup_views.dart';
import 'ui_session.dart';
import 'governance_views.dart';
import 'gio_preferences.dart';
import 'gio_details.dart';
import 'backend/wallet_backend.dart';
import 'seed_backup.dart';
import 'package:flutter/material.dart';
import 'gio_shell.dart';
import 'gio_settings.dart';

class FeatureIntro extends StatelessWidget {
  const FeatureIntro(
    this.image,
    this.title,
    this.text,
    this.action, {
    super.key,
    this.onPressed,
  });
  final Widget image;
  final String title, text, action;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                image,
                const SizedBox(height: 24),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  text,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton(onPressed: onPressed, child: Text(action)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class FeatureTabs extends StatelessWidget {
  const FeatureTabs(this.pages, {super.key});
  final Map<String, Widget> pages;
  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: pages.length,
    child: Column(
      children: [
        Material(
          color: Theme.of(context).colorScheme.surface,
          child: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              for (final title in pages.keys)
                Tab(text: translate(context, title)),
            ],
          ),
        ),
        Expanded(child: TabBarView(children: pages.values.toList())),
      ],
    ),
  );
}

class Governance extends StatelessWidget {
  const Governance({super.key});
  @override
  Widget build(BuildContext context) => FeatureIntro(
    gioImage('ic_governance_active', 150),
    'How does Governance Work?',
    'The Decred community can participate in proposal discussions for new initiatives and request funding for these initiatives. Decred stakeholders can vote if these proposals should be approved and paid for by the Decred Treasury.\n\nWould you like to fetch and view the proposals?',
    'Fetch proposals',
    onPressed: () => openPage(
      context,
      const Scaffold(appBar: null, body: SafeArea(child: GovernanceTabs())),
    ),
  );
}

class GovernanceTabs extends StatelessWidget {
  const GovernanceTabs({super.key});
  @override
  Widget build(BuildContext context) => PreviewScope.of(context) != null
      ? const Column(
          children: [
            Align(alignment: Alignment.centerLeft, child: BackButton()),
            Expanded(
              child: FeatureTabs({
                'Proposals': BallotList(Ballot.proposal),
                'Consensus Changes': BallotList(Ballot.consensus),
                'Treasury Spending': BallotList(Ballot.treasury),
              }),
            ),
          ],
        )
      : const Column(
          children: [
            Align(alignment: Alignment.centerLeft, child: BackButton()),
            Expanded(
              child: FeatureTabs({
                'Proposals': FilteredList([
                  'All',
                  'Under Review',
                  'Approved',
                  'Rejected',
                  'Abandoned',
                ]),
                'Consensus Changes': FilteredList([
                  'All',
                  'Upcoming',
                  'In Progress',
                  'Failed',
                  'Locked In',
                  'Finished',
                ]),
                'Treasury Spending': Center(
                  child: ApiSettingsButton('Governance'),
                ),
              }),
            ),
          ],
        );
}

class ApiSettingsButton extends StatelessWidget {
  const ApiSettingsButton(this.api, {super.key});
  final String api;
  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: () => openPage(context, const AppSettings()),
    child: Text('Enable $api API in settings'),
  );
}

class FilteredList extends StatelessWidget {
  const FilteredList(this.filters, {super.key, this.message});
  final List<String> filters;
  final String? message;
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      if (message == null)
        const TextField(
          decoration: InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Search',
          ),
        ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(flex: 3, child: choice(filters)),
          const SizedBox(width: 8),
          Expanded(flex: 2, child: choice(['Newest', 'Oldest'])),
        ],
      ),
      const SizedBox(height: 48),
      if (message != null)
        Center(child: Text(message!))
      else
        const Center(child: ApiSettingsButton('Governance')),
    ],
  );
}

Widget choice(List<String> values) => DropdownButtonFormField<String>(
  initialValue: values.first,
  isExpanded: true,
  items: [
    for (final value in values)
      DropdownMenuItem(
        value: value,
        child: Text(value, overflow: TextOverflow.ellipsis),
      ),
  ],
  onChanged: (_) {},
);

class Trade extends StatelessWidget {
  const Trade({super.key});
  @override
  Widget build(BuildContext context) => FeatureTabs({
    'DCRDEX': FeatureIntro(
      gioImage('logo_dcrdex', 100),
      'What is Decred Decentralized Exchange?',
      'The Decred Decentralized Exchange (DEX) is a system that enables exchange of different types of blockchain assets via a familiar market-based API. DEX uses atomic swap technology to match trading parties and facilitates price discovery while communicating swap details.',
      'Start trading',
      onPressed: () {
        final server = PreviewScope.of(context)?.read('server') ?? '';
        openPage(
          context,
          server.isEmpty
              ? const DexSetup()
              : DexMarket(server: server, pair: 'DCR/BTC'),
        );
      },
    ),
    'Centralized Exchange': FeatureIntro(
      gioImage('ic_trade_exchange', 100),
      'What is Centralized Exchange?',
      'The Centralized Exchange(CEX) is a system that enables exchange of currency using secure third-party providers. This system of exchange is simple, quick, and secure.\n\nWould you like to trade on CEX?',
      'Start trading',
      onPressed: () => openPage(context, const ExchangeOrder()),
    ),
    'Trade History': PreviewScope.of(context) != null
        ? const TradeHistory()
        : const FilteredList([
            'All servers',
          ], message: 'Orders you create will be shown here.'),
  });
}

class DexSetup extends StatelessWidget {
  const DexSetup({super.key});
  @override
  Widget build(BuildContext context) => PreviewScope.of(context) != null
      ? const DexWizard()
      : Scaffold(
          appBar: AppBar(title: const Text('DCRDEX')),
          body: SafeArea(
            child: FeatureTabs({
              'Set Password': ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  gioImage('logo_dcrdex', 100),
                  const Text(
                    'Welcome to DCR Decentralized Exchange!',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22),
                  ),
                  const Text(
                    'Please set a trading password to start.',
                    textAlign: TextAlign.center,
                  ),
                  for (final label in [
                    'New Password',
                    'Confirm Password',
                    'Restoration Seed (optional)',
                  ])
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: TextField(
                        enabled: false,
                        obscureText: true,
                        decoration: InputDecoration(labelText: label),
                      ),
                    ),
                  const FilledButton(onPressed: null, child: GioLabel('Next')),
                ],
              ),
              'Select Server': ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  const Text(
                    'Please select a server or add a DEX server you would like to trade in.',
                  ),
                  valueRow('Server'),
                  OutlinedButton(
                    onPressed: () => openPage(
                      context,
                      const PageList('Add server', [
                        TextField(
                          decoration: InputDecoration(labelText: 'Server URL'),
                        ),
                        SizedBox(height: 12),
                        TextField(
                          maxLines: 4,
                          decoration: InputDecoration(
                            labelText: 'Certificate (Optional)',
                          ),
                        ),
                        FilledButton(onPressed: null, child: GioLabel('Add')),
                      ]),
                    ),
                    child: const Text('Add server'),
                  ),
                ],
              ),
              'Post Bond': ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  const Text(
                    'Posting bonds help you increase your trading account Tier. In order to trade, you need to have a minimum of 1 Tier.',
                  ),
                  Group('Payment details', [
                    for (final field in [
                      'Account',
                      'Bond Strength',
                      'Current Tier',
                      'New Tier',
                      'Currency',
                      'Total Cost',
                    ])
                      valueRow(field),
                  ]),
                  const FilledButton(
                    onPressed: null,
                    child: GioLabel('Post Bond'),
                  ),
                ],
              ),
            }),
          ),
        );
}

class ExchangeOrder extends StatelessWidget {
  const ExchangeOrder({super.key});
  @override
  Widget build(BuildContext context) => PreviewScope.of(context) != null
      ? const ExchangeForm()
      : PageList('Centralized Exchange', [
          Group('Create order', [
            valueRow('Exchange'),
            for (final label in ['From', 'To'])
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                  enabled: false,
                  decoration: InputDecoration(
                    labelText: label,
                    hintText: '0.00',
                  ),
                ),
              ),
            valueRow('Exchange rate'),
          ]),
          Group('', [
            for (final (name, dialog) in [
              ('Settings', OrderDialogs.settings),
              ('Order scheduler', OrderDialogs.scheduler),
            ])
              ListTile(
                title: Text(name),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => dialog(),
                ),
              ),
          ]),
          const ApiSettingsButton('Exchange'),
        ]);
}

class MixerIntro extends StatelessWidget {
  const MixerIntro({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('StakeShuffle')),
    body: FeatureIntro(
      FittedBox(
        child: Row(
          children: [
            gioImage('ic_tx_fingerprint', 72),
            gioImage('ic_arrow_fwd'),
            gioImage('ic_mixer', 120),
            gioImage('ic_arrow_fwd'),
            gioImage('ic_transactions', 72),
          ],
        ),
      ),
      'How does StakeShuffle++ mixer enhance your privacy?',
      'The Shuffle++ mixer can mix your DCR through CoinJoin transactions.\n\nUsing mixed DCR protects you from exposing your financial activities to the public (e.g. how much you own, who pays you).',
      'Set up mixer for this wallet',
      onPressed: () => openPage(context, const MixerSetup()),
    ),
  );
}

class MixerSetup extends StatelessWidget {
  const MixerSetup({super.key});
  @override
  Widget build(BuildContext context) => PageList('Mixer Setup', [
    const Text(
      'Two dedicated accounts will be set up to use the mixer:\n • Mixed account will be the outbound spending account.\n • Unmixed account will be the inbound receiving.',
    ),
    const SizedBox(height: 20),
    Group('', [
      ListTile(
        title: const GioLabel('Auto Setup'),
        subtitle: const GioLabel(
          'Create and setup the needed accounts for you.',
        ),
        onTap: PreviewScope.of(context) == null
            ? null
            : () => setupMixer(context, 'Mixed', 'Unmixed'),
      ),
      ListTile(
        title: const GioLabel('Manual Setup'),
        subtitle: const GioLabel(
          'For wallets that have enabled privacy before.',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openPage(
          context,
          PreviewScope.of(context) != null
              ? const ManualMixer()
              : PageList('Manual Setup', [
                  Group('', [
                    valueRow('Mixed account'),
                    valueRow('Unmixed account'),
                  ]),
                  const Text(
                    'Account Selection Warning',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Color(0xffd34a21),
                    ),
                  ),
                  const Text(
                    'Make sure to select the corresponding accounts to the previous setup. Failing to do so could damage wallet privacy.',
                  ),
                  const FilledButton(
                    onPressed: null,
                    child: GioLabel('Set up'),
                  ),
                ]),
        ),
      ),
    ]),
  ]);
}

class Staking extends StatelessWidget {
  const Staking({super.key, this.editTickets, this.ticketSummary});
  final VoidCallback? editTickets;
  final String? ticketSummary;
  @override
  Widget build(BuildContext context) => PageList('Staking', [
    Group('Staking Info', [
      for (final key in [
        'Ticket Price',
        'Live Tickets',
        'Time Left',
        'Can Buy',
      ])
        valueRow(
          key,
          editTickets == null
              ? '—'
              : const {
                  'Ticket Price': '125 DCR',
                  'Live Tickets': '2',
                  'Time Left': '3h 20m',
                  'Can Buy': '1',
                }[key]!,
        ),
      if (editTickets == null)
        const ApiSettingsButton('VSP')
      else ...[
        valueRow('Staked', '250 DCR'),
        valueRow('Spendable', '130 DCR'),
      ],
    ]),
    Group('Statistics', [
      for (final (label, icon) in const [
        ('Total Reward', 'stakey'),
        ('Revoked', 'ticket_revoked'),
        ('Unmined', 'ticket_unmined'),
        ('Voted', 'ticket_voted'),
        ('Immature', 'ticket_immature'),
        ('Expired', 'ticket_expired'),
      ])
        ListTile(
          leading: gioImage('ic_$icon'),
          title: Text(label),
          trailing: Text(
            editTickets == null
                ? '—'
                : const {
                        'Total Reward': '2.45 DCR',
                        'Voted': '3',
                        'Immature': '1',
                      }[label] ??
                      '0',
          ),
        ),
    ]),
    Group('Tickets', [
      ListTile(
        title: const GioLabel('Auto ticket purchase'),
        subtitle: ticketSummary == null ? null : Text(ticketSummary!),
        trailing: const Icon(Icons.settings_outlined),
        onTap:
            editTickets ??
            () => showDialog<void>(
              context: context,
              builder: (_) => OrderDialogs.tickets(),
            ),
      ),
      if (editTickets != null)
        for (final (status, date) in const [
          ('Live', 'Today'),
          ('Live', 'Yesterday'),
          ('Immature', 'Yesterday'),
          ('Voted', 'June 12'),
        ])
          ListTile(
            title: Text(status),
            subtitle: Text(date),
            trailing: const Text('125 DCR'),
            onTap: () => openPage(
              context,
              PageList('Ticket details', [
                Group('Ticket', [
                  valueRow('Status', status),
                  valueRow('Date', date),
                  valueRow('Amount', '125 DCR'),
                  valueRow('Account', 'Default'),
                  valueRow('VSP', 'vsp1.example'),
                ]),
              ]),
            ),
          ),
    ]),
  ]);
}

enum MessageTool {
  sign('Sign message', 'Enter an address and message to sign:', [
    'Address',
    'Message',
  ]),
  verify(
    'Verify message',
    'Enter the address, signature, and message to verify:',
    ['Address', 'Signature', 'Message'],
  ),
  validate('Validate address', 'Enter an address to validate:', ['Address']);

  const MessageTool(this.title, this.note, this.fields);
  final String title, note;
  final List<String> fields;
}

class MessagePage extends StatefulWidget {
  const MessagePage(this.tool, {super.key, this.backend, this.walletId});
  final MessageTool tool;
  final WalletBackend? backend;
  final int? walletId;
  @override
  State<MessagePage> createState() => _MessageState();
}

class _MessageState extends State<MessagePage> {
  final fields = <String, String>{};
  String? result;
  bool busy = false;
  Future<void> submit() async {
    final tool = widget.tool;
    final params = <String, dynamic>{'walletId': widget.walletId, ...fields};
    if (tool == MessageTool.sign) {
      final password = await showDialog<String>(
        context: context,
        builder: (_) => const BackupPassword(title: 'Confirm to sign'),
      );
      if (!mounted || password == null) return;
      params['passphrase'] = password;
    }
    setState(() {
      busy = true;
      result = null;
    });
    try {
      final response = await widget.backend!.call(switch (tool) {
        MessageTool.sign => 'signMessage',
        MessageTool.verify => 'verifyMessage',
        MessageTool.validate => 'validateAddress',
      }, params);
      result = switch (tool) {
        MessageTool.sign => response['signature'] as String,
        MessageTool.verify =>
          response['valid'] == true ? 'Valid signature' : 'Invalid signature',
        MessageTool.validate =>
          response['owned'] == true
              ? 'Valid address · Owned'
              : 'Valid address · Not owned',
      };
    } on Object catch (error) {
      result = error.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tool = widget.tool;
    return Form(
      child: Builder(
        builder: (context) => PageList(tool.title, [
          Text(tool.note),
          for (final field in tool.fields)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: TextFormField(
                enabled: !busy,
                maxLines: field == 'Message' ? 4 : 1,
                autocorrect: false,
                decoration: InputDecoration(labelText: field),
                onChanged: (value) => setState(() {
                  result = null;
                  fields[field.toLowerCase()] = value;
                }),
              ),
            ),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 12,
            children: [
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () {
                        Form.of(context).reset();
                        setState(() {
                          fields.clear();
                          result = null;
                        });
                      },
                child: Text(
                  tool == MessageTool.validate ? 'Clear' : 'Clear all',
                ),
              ),
              FilledButton(
                onPressed:
                    busy ||
                        widget.backend == null ||
                        tool.fields.any(
                          (name) =>
                              (fields[name.toLowerCase()] ?? '').trim().isEmpty,
                        )
                    ? null
                    : submit,
                child: Text(
                  tool == MessageTool.validate ? 'Validate' : tool.title,
                ),
              ),
            ],
          ),
          if (result != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: SelectableText(result!),
              ),
            ),
        ]),
      ),
    );
  }
}
