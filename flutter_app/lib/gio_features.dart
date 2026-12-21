import 'live_trade.dart';
import 'wallet_services.dart';
import 'exchange_wallets.dart';
import 'trade_views.dart';
import 'setup_views.dart';
import 'ui_session.dart';
import 'governance_views.dart';
import 'gio_preferences.dart';
import 'gio_details.dart';
import 'backend/wallet_backend.dart';
import 'seed_backup.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    this.centered = false,
    this.fillHeight = false,
    this.onInfo,
  });
  final Widget image;
  final bool centered, fillHeight;
  final String title, text, action;
  final VoidCallback? onPressed, onInfo;
  @override
  Widget build(BuildContext context) {
    final align = centered ? TextAlign.center : TextAlign.start;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          alignment: Alignment.topCenter,
          children: [
            Center(child: image),
            if (fillHeight)
              Positioned(
                right: 0,
                top: 0,
                child: IconButton(
                  tooltip: 'About governance',
                  alignment: Alignment.topRight,
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.info, size: 16),
                  onPressed: onInfo,
                ),
              ),
          ],
        ),
        SizedBox(height: centered ? 27 : 31),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: fillHeight ? 27 : 5),
          child: Text(
            title,
            textAlign: align,
            style: TextStyle(
              fontSize: centered ? 20 : 24,
              height: 1.2,
              fontWeight: FontWeight.w600,
              letterSpacing: .32,
            ),
          ),
        ),
        SizedBox(
          height: fillHeight
              ? 17
              : centered
              ? 24
              : 28,
        ),
        Text(
          text,
          textAlign: fillHeight ? align : TextAlign.center,
          style: TextStyle(
            fontSize: fillHeight ? 14 : 16,
            fontWeight: FontWeight.normal,
            height: fillHeight ? 17.5 / 14 : 19 / 16,
            letterSpacing: fillHeight ? .08 : -.04,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    final button = SizedBox(
      height: 41,
      width: double.infinity,
      child: FilledButton(
        style: FilledButton.styleFrom(
          textStyle: const TextStyle(
            fontFamily: "Source Sans 3",
            fontSize: 16,
            fontWeight: FontWeight.normal,
          ),
        ),
        onPressed: onPressed,
        child: Text(action),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 560,
              minHeight: fillHeight ? box.maxHeight : 0,
            ),
            child: Card(
              margin: EdgeInsets.fromLTRB(
                fillHeight ? 24 : 0,
                fillHeight ? 5 : 0,
                fillHeight ? 24 : 10,
                fillHeight ? 24 : 0,
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  fillHeight ? 24 : 28,
                  fillHeight
                      ? 24
                      : centered
                      ? 50
                      : 54,
                  fillHeight ? 24 : 28,
                  fillHeight ? 24 : 30,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    content,
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        fillHeight ? 0 : 11,
                        centered ? 34 : 51,
                        fillHeight ? 16 : 11,
                        0,
                      ),
                      child: button,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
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

class Governance extends StatefulWidget {
  const Governance({super.key, this.backend, this.votes, this.walletId});
  final int? walletId;
  final Widget? votes;
  final WalletBackend? backend;

  @override
  State<Governance> createState() => _GovernanceState();
}

class _GovernanceState extends State<Governance> {
  bool? apiEnabled;
  int request = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    readPrivacy();
  }

  @override
  void didUpdateWidget(Governance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.backend != oldWidget.backend ||
        widget.walletId != oldWidget.walletId) {
      readPrivacy();
    }
  }

  Future<void> readPrivacy() async {
    final generation = ++request;
    final backend = widget.backend;
    if (backend == null ||
        widget.walletId == null ||
        PreviewScope.of(context) != null) {
      return;
    }
    bool? enabled;
    try {
      final settings = await backend.call('settings');
      if (settings['Governance API(s)'] case final bool allowed) {
        enabled = allowed && settings['privacy'] != true;
      }
    } on Object {
      // Keep the existing details route available when settings cannot be read.
    }
    if (mounted && generation == request && enabled != apiEnabled) {
      setState(() => apiEnabled = enabled);
    }
  }

  Future<void> showSettings() async {
    await openPage(context, AppSettings(backend: widget.backend));
    if (mounted) await readPrivacy();
  }

  void details(BuildContext context) {
    final backend = widget.backend;
    final walletId = widget.walletId;
    final votes = widget.votes;
    if (walletId != null &&
        backend != null &&
        PreviewScope.of(context) == null) {
      openPage(
        context,
        DecredServicePage(backend, walletId, 'governance', history: votes),
      );
      return;
    }
    const link = 'https://proposals.decred.org';
    openPage(
      context,
      PageList('Governance', [
        Group('Politeia', [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Read public proposals on Politeia. Open a Decred wallet for proposal and voting controls.',
            ),
          ),
          ListTile(
            title: const SelectableText(link),
            trailing: IconButton(
              tooltip: 'Copy link',
              icon: const Icon(Icons.copy),
              onPressed: () async {
                await Clipboard.setData(const ClipboardData(text: link));
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('Link copied')));
                }
              },
            ),
          ),
        ]),
        if (votes != null)
          Group('On-chain voting', [
            ListTile(
              title: const Text('Vote transactions'),
              subtitle: const Text(
                'Stake votes from this Decred wallet are separate from Politeia ballots.',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openPage(context, votes),
            ),
          ]),
        OutlinedButton(
          onPressed: () => openPage(context, AppSettings(backend: backend)),
          child: const Text('Network Privacy'),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => FeatureIntro(
    gioImage('ic_governance_active', 150),
    'How does Governance Work?',
    'The Decred community can participate in proposal discussions for new initiatives and request funding for these initiatives. Decred stakeholders can vote if these proposals should be approved and paid for by the Decred Treasury.\n\nWould you like to fetch and view the proposals?',
    PreviewScope.of(context) == null
        ? apiEnabled == false
              ? 'Enable Governance API in settings'
              : 'Governance and network settings'
        : 'Fetch proposals',
    fillHeight: true,
    onInfo: () => details(context),
    onPressed: PreviewScope.of(context) == null
        ? apiEnabled == false
              ? showSettings
              : () => details(context)
        : () => openPage(
            context,
            const Scaffold(
              appBar: null,
              body: SafeArea(child: GovernanceTabs()),
            ),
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
  const Trade({super.key, this.backend, this.estimates});
  final ValueNotifier<List<String>>? estimates;
  void save(String value) {
    final history = estimates;
    if (history != null) history.value = [value, ...history.value];
  }

  final WalletBackend? backend;
  @override
  Widget build(BuildContext context) => FeatureTabs({
    'DCRDEX': dex(
      context,
      backend: backend,
      onSave: estimates == null ? null : save,
    ),
    'Centralized Exchange': centralized(
      context,
      backend: backend,
      onSave: estimates == null ? null : save,
    ),
    'Trade History': PreviewScope.of(context) != null
        ? const TradeHistory()
        : estimates == null
        ? const Center(child: Text('No saved estimates'))
        : ValueListenableBuilder<List<String>>(
            valueListenable: estimates!,
            builder: (context, items, _) => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (backend != null)
                  ListTile(
                    title: const Text('Exchange orders'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => openPage(context, LiveTrade(backend!)),
                  ),
                const Text('Saved estimates · this session only'),
                const Text(
                  'Estimates are local calculations. No orders have been submitted.',
                ),
                if (items.isEmpty)
                  const ListTile(title: Text('No saved estimates')),
                for (final (index, item) in items.indexed)
                  Card(
                    child: ListTile(
                      title: Text(item),
                      trailing: IconButton(
                        tooltip: 'Delete estimate',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () =>
                            estimates!.value = List.of(items)..removeAt(index),
                      ),
                    ),
                  ),
              ],
            ),
          ),
  });

  static Widget dex(
    BuildContext context, {
    WalletBackend? backend,
    ValueChanged<String>? onSave,
  }) => FeatureIntro(
    gioImage('logo_dcrdex', 100),
    'What is Decred Decentralized Exchange?',
    'The Decred Decentralized Exchange (DEX) is a system that enables exchange of different types of blockchain assets via a familiar market-based API. DEX uses atomic swap technology to match trading parties and facilitates price discovery while communicating swap details.',
    'Start Trading',
    onPressed: () {
      final server = PreviewScope.of(context)?.read('server') ?? '';
      openPage(
        context,
        server.isEmpty
            ? (backend != null && PreviewScope.of(context) == null
                  ? LiveTrade(backend, dex: true)
                  : DexSetup(backend: backend, onSave: onSave))
            : DexMarket(server: server, pair: 'DCR/BTC'),
      );
    },
  );
  static Widget centralized(
    BuildContext context, {
    ValueChanged<String>? onSave,
    WalletBackend? backend,
  }) => FeatureIntro(
    gioImage('ic_trade_exchange', 100),
    'What is Centralized Exchange?',
    'The Centralized Exchange(CEX) is a system that enables exchange of currency using secure third-party providers. This system of exchange is simple, quick, and secure.\n\nWould you like to trade on CEX?',
    'Start Trading',
    centered: true,
    onPressed: () =>
        openPage(context, ExchangeOrder(backend: backend, onSave: onSave)),
  );
}

class DexSetup extends StatefulWidget {
  const DexSetup({super.key, this.backend, this.onSave});
  final WalletBackend? backend;
  final ValueChanged<String>? onSave;
  @override
  State<DexSetup> createState() => _DexSetupState();
}

class _DexSetupState extends State<DexSetup> {
  final servers = <String>{};
  String? selected;
  Future<void> addServer() async {
    final server = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const _ServerDraft()));
    if (!mounted || server == null) return;
    setState(() {
      servers.add(server);
      selected = server;
    });
  }

  @override
  Widget build(BuildContext context) => PreviewScope.of(context) != null
      ? const DexWizard()
      : Scaffold(
          appBar: AppBar(
            title: const Text('DCRDEX'),
            actions: [
              if (widget.backend != null)
                IconButton(
                  tooltip: 'Estimate exchange',
                  icon: const Icon(Icons.calculate_outlined),
                  onPressed: () => openPage(
                    context,
                    ExchangeOrder(
                      backend: widget.backend,
                      onSave: widget.onSave,
                      dex: true,
                    ),
                  ),
                ),
            ],
          ),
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
                    'Start the DEX client to manage your trading account, servers and orders.',
                    textAlign: TextAlign.center,
                  ),
                  if (widget.backend != null)
                    FilledButton(
                      onPressed: () => openPage(
                        context,
                        LiveTrade(widget.backend!, dex: true),
                      ),
                      child: const Text('Open DCRDEX'),
                    )
                  else ...[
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
                    const FilledButton(
                      onPressed: null,
                      child: GioLabel('Next'),
                    ),
                  ],
                ],
              ),
              'Select Server': ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  const Text(
                    'Server drafts stay on this screen. No connection is made.',
                  ),
                  if (servers.isEmpty)
                    valueRow('Server')
                  else
                    RadioGroup<String>(
                      groupValue: selected,
                      onChanged: (v) => setState(() => selected = v),
                      child: Column(
                        children: [
                          for (final server in servers)
                            RadioListTile<String>(
                              value: server,
                              title: Text(server),
                              secondary: IconButton(
                                tooltip: 'Remove server',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => setState(() {
                                  servers.remove(server);
                                  if (selected == server) {
                                    selected = servers.firstOrNull;
                                  }
                                }),
                              ),
                            ),
                        ],
                      ),
                    ),
                  OutlinedButton(
                    onPressed: addServer,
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
                    if (selected != null) valueRow('Server draft', selected!),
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
  const ExchangeOrder({super.key, this.backend, this.onSave, this.dex = false});
  final bool dex;
  final ValueChanged<String>? onSave;
  final WalletBackend? backend;
  @override
  Widget build(BuildContext context) => PreviewScope.of(context) != null
      ? const ExchangeForm()
      : PageList(dex ? 'DCRDEX' : 'Centralized Exchange', [
          Group('Estimate exchange', [
            if (backend != null)
              ExchangeWallets(backend: backend!, onSave: onSave)
            else
              const ListTile(
                title: Text('Open a wallet to estimate an exchange.'),
              ),
          ]),
        ]);
}

class MixerIntro extends StatelessWidget {
  const MixerIntro({super.key, this.backend, this.walletId, this.history});
  final Widget? history;
  final WalletBackend? backend;
  final int? walletId;
  @override
  Widget build(BuildContext context) {
    final mobile = MediaQuery.sizeOf(context).width <= 600;
    final gap = SizedBox(height: mobile ? 31 : 24);
    final scale = mobile ? 0.8 : 1.0;
    return _MixerSurface(
      title: 'StakeShuffle',
      children: [
        gap,
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              gioImage('ic_tx_fingerprint', 48 * scale),
              const SizedBox(width: 5),
              gioImage('ic_arrow_fwd', 24 * scale),
              gioImage('ic_mixer', 120 * scale),
              gioImage('ic_arrow_fwd', 24 * scale),
              const SizedBox(width: 5),
              gioImage('ic_transactions', 48 * scale),
            ],
          ),
        ),
        gap,
        Text(
          'How does StakeShuffle++ mixer enhance your privacy?',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontWeight: FontWeight.normal,
            fontSize: mobile ? 12 : 20,
            letterSpacing: 0,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'The Shuffle++ mixer can mix your DCR through CoinJoin transactions.\nUsing mixed DCR protects you from exposing your financial activities to the public (e.g. how much you own, who pays you).',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: mobile ? 12 : 16,
            height: 1.2,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            letterSpacing: 0,
          ),
        ),
        SizedBox(height: mobile ? 34 : 24),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(80, 38),
            textStyle: const TextStyle(
              fontFamily: "Source Sans 3",
              fontSize: 14,
              fontWeight: FontWeight.normal,
            ),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: () => openPage(
            context,
            backend != null &&
                    walletId != null &&
                    PreviewScope.of(context) == null
                ? DecredServicePage(backend!, walletId!, 'mixer')
                : MixerSetup(backend: backend, walletId: walletId),
          ),
          child: const Text('Set up mixer for this wallet'),
        ),
        if (history != null)
          TextButton(
            onPressed: () => openPage(context, history!),
            child: const Text('Mixed transactions'),
          ),
      ],
    );
  }
}

class _MixerSurface extends StatelessWidget {
  const _MixerSurface({
    required this.title,
    required this.children,
    this.top = 15,
    this.bottom = 32,
  });
  final double top, bottom;
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: SingleChildScrollView(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, top, 16, bottom),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.normal,
                            ),
                          ),
                        ),
                        if (Navigator.canPop(context))
                          const SizedBox(
                            height: 24,
                            width: 24,
                            child: CloseButton(),
                          ),
                      ],
                    ),
                    ...children,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class MixerSetup extends StatelessWidget {
  const MixerSetup({super.key, this.backend, this.walletId});
  final WalletBackend? backend;
  final int? walletId;
  @override
  Widget build(BuildContext context) => _MixerSurface(
    title: 'Mixer Setup',
    top: 22,
    bottom: 12,
    children: [
      for (final note in const [
        'Two dedicated accounts will be set up to use the mixer:',
        '• Mixed account will be the outbound spending account.',
        '• Unmixed account will be the inbound receiving.',
      ])
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Text(
            note,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 14,
              height: 18 / 14,
              letterSpacing: 0,
            ),
          ),
        ),
      const SizedBox(height: 40),
      const Divider(height: 1),
      const SizedBox(height: 12),
      ListTile(
        minTileHeight: 67,
        subtitleTextStyle: TextStyle(
          fontFamily: "Source Sans 3",
          fontSize: 14,
          letterSpacing: 0,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        contentPadding: EdgeInsets.zero,
        trailing: const Icon(Icons.arrow_forward),
        title: const GioLabel('Auto Setup'),
        subtitle: const GioLabel(
          'Create and setup the needed accounts for you.',
        ),
        onTap: PreviewScope.of(context) == null
            ? null
            : () => setupMixer(context, 'Mixed', 'Unmixed'),
      ),
      ListTile(
        minTileHeight: 67,
        subtitleTextStyle: TextStyle(
          fontFamily: "Source Sans 3",
          fontSize: 14,
          letterSpacing: 0,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        title: const GioLabel('Manual Setup'),
        subtitle: const GioLabel(
          'For wallets that have enabled privacy before.',
        ),
        contentPadding: EdgeInsets.zero,
        trailing: const Icon(Icons.arrow_forward),
        onTap: () => openPage(
          context,
          PreviewScope.of(context) != null
              ? const ManualMixer()
              : WalletMixerAccounts(backend: backend, walletId: walletId),
        ),
      ),
    ],
  );
}

class WalletMixerAccounts extends StatefulWidget {
  const WalletMixerAccounts({
    super.key,
    required this.backend,
    required this.walletId,
  });
  final WalletBackend? backend;
  final int? walletId;
  @override
  State<WalletMixerAccounts> createState() => _WalletMixerAccountsState();
}

class _WalletMixerAccountsState extends State<WalletMixerAccounts> {
  late final response = widget.backend?.call('accounts', {
    'walletId': widget.walletId,
  });
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: response,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      if (!snapshot.hasData) {
        return const PageList('Manual Setup', [
          Text('Wallet accounts unavailable.'),
        ]);
      }
      final accounts = (snapshot.data!['accounts'] as List)
          .cast<Map<String, dynamic>>();
      final names = [
        for (final entry in accounts)
          if (entry['canSendReceive'] == true) entry['name'] as String,
      ];
      if (names.length < 2) {
        return const PageList('Manual Setup', [
          Text('Two different accounts are required.'),
        ]);
      }
      return ManualMixer(accounts: names);
    },
  );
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
    final signing = tool == MessageTool.sign;
    final validating = tool == MessageTool.validate;
    final colors = Theme.of(context).colorScheme;
    final incomplete = tool.fields.any(
      (name) => (fields[name.toLowerCase()] ?? '').trim().isEmpty,
    );
    final actionStyle = FilledButton.styleFrom(
      minimumSize: const Size(88, 41),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      disabledBackgroundColor: const Color(0xffc4cbd2),
      disabledForegroundColor: Colors.white,
    );
    return Form(
      child: Builder(
        builder: (context) => PageList(
          tool.title,
          [
            Card(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, validating ? 21 : 16, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      tool.note,
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        letterSpacing: 0,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 11),
                    for (final field in tool.fields)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: TextFormField(
                          enabled: !busy,
                          validator: (v) => (v ?? '').trim().isEmpty
                              ? '$field is required'
                              : null,
                          maxLines: field == 'Message' ? null : 1,
                          minLines: 1,
                          autocorrect: false,
                          decoration: InputDecoration(
                            hintText: field,
                            hintStyle: TextStyle(
                              color: colors.onSurfaceVariant.withValues(
                                alpha: .75,
                              ),
                              letterSpacing: 0,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(
                                width: 2,
                                color: colors.outlineVariant,
                              ),
                            ),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                          ),
                          onChanged: (value) => setState(() {
                            result = null;
                            fields[field.toLowerCase()] = value;
                          }),
                        ),
                      ),
                    const SizedBox(height: 7),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 6,
                      children: [
                        FilledButton(
                          style: signing
                              ? actionStyle
                              : actionStyle.copyWith(
                                  backgroundColor: const WidgetStatePropertyAll(
                                    Colors.transparent,
                                  ),
                                  foregroundColor: WidgetStatePropertyAll(
                                    colors.primary,
                                  ),
                                ),
                          onPressed: busy || (signing && fields.isEmpty)
                              ? null
                              : () {
                                  Form.of(context).reset();
                                  setState(() {
                                    fields.clear();
                                    result = null;
                                  });
                                },
                          child: Text(
                            tool == MessageTool.validate
                                ? 'Clear'
                                : 'Clear all',
                          ),
                        ),
                        FilledButton(
                          style: actionStyle,
                          onPressed:
                              busy ||
                                  (signing &&
                                      (incomplete || widget.backend == null))
                              ? null
                              : () {
                                  if (!Form.of(context).validate()) return;
                                  if (widget.backend == null) {
                                    setState(
                                      () => result =
                                          'Open a wallet to use this tool.',
                                    );
                                    return;
                                  }
                                  submit();
                                },
                          child: Text(
                            tool == MessageTool.validate
                                ? 'Validate'
                                : tool.title,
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
                  ],
                ),
              ),
            ),
          ],
          padding: const EdgeInsets.fromLTRB(10, 0, 20, 16),
          actions: [
            if (!validating)
              IconButton(
                tooltip: 'About ${tool.title}',
                icon: Icon(
                  Icons.info,
                  color: colors.onSurfaceVariant,
                  size: 16,
                ),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(tool.title),
                    content: Text(
                      signing
                          ? 'Choose an address owned by this wallet. Check the complete message before signing it.'
                          : 'Enter the original message exactly as signed, including spaces and line breaks, along with the address and signature.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Got it'),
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

class _ServerDraft extends StatelessWidget {
  const _ServerDraft();
  @override
  Widget build(BuildContext context) {
    String address = '';
    return Form(
      child: Builder(
        builder: (context) => PageList('Add server', [
          TextFormField(
            decoration: const InputDecoration(
              labelText: 'Server URL',
              hintText: 'host:port',
            ),
            keyboardType: TextInputType.url,
            autocorrect: false,
            onSaved: (v) => address = v!.trim(),
            validator: (value) {
              final text = value?.trim() ?? '';
              final uri = Uri.tryParse(
                text.contains('://') ? text : 'https://$text',
              );
              if (uri == null ||
                  uri.scheme != 'https' ||
                  uri.host.isEmpty ||
                  uri.userInfo.isNotEmpty ||
                  uri.hasQuery ||
                  uri.hasFragment ||
                  (uri.path.isNotEmpty && uri.path != '/') ||
                  RegExp(r'[\s@%\\]').hasMatch(text) ||
                  uri.port < 1 ||
                  uri.port > 65535) {
                return 'Enter a host with an optional port.';
              }
              return null;
            },
          ),
          const SizedBox(height: 12),
          const Text(
            'This draft does not connect to the server or check its certificate.',
          ),
          FilledButton(
            onPressed: () {
              final form = Form.of(context);
              if (!form.validate()) return;
              form.save();
              Navigator.pop(context, address);
            },
            child: const Text('Add'),
          ),
        ]),
      ),
    );
  }
}
