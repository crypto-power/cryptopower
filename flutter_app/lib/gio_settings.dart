import 'backend/wallet_backend.dart';
import 'ui_session.dart';
import 'gio_preferences.dart';
import 'gio_details.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'gio_shell.dart';

Future<void> openPage(BuildContext context, Widget page) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

class PageList extends StatelessWidget {
  const PageList(
    this.title,
    this.children, {
    super.key,
    this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 16),
  });
  final EdgeInsets padding;
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: const BackButton(),
      titleSpacing: 0,
      toolbarHeight: 56,
      title: Text(
        translate(context, title),
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      ),
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(padding: padding, children: children),
        ),
      ),
    ),
  );
}

class Group extends StatelessWidget {
  const Group(this.title, this.items, {super.key});
  final String title;
  final List<Widget> items;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              translate(context, title),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
          ),
        Card(
          child: Column(
            children: ListTile.divideTiles(
              context: context,
              tiles: items,
            ).toList(),
          ),
        ),
      ],
    ),
  );
}

Widget link(BuildContext context, String label, Widget page, {Widget? icon}) =>
    ListTile(
      leading: icon,
      title: Text(translate(context, label)),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => openPage(context, page),
    );
Widget valueRow(String title, [String value = '—']) => Builder(
  builder: (context) => ListTile(
    title: Text(translate(context, title)),
    trailing: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * .4,
      ),
      child: Text(
        value,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 14,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ),
  ),
);

class AppSettings extends StatefulWidget {
  const AppSettings({super.key, this.onContinue, this.backend});
  final WalletBackend? backend;
  final VoidCallback? onContinue;
  @override
  State<AppSettings> createState() => _AppSettingsState();
}

class _AppSettingsState extends State<AppSettings> {
  late final status = widget.backend?.call('status');
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: status,
    builder: (context, snapshot) {
      final session = PreviewScope.of(context);
      final data = snapshot.data;
      final network = data?['network'] as String?;
      final display = network == null || network.isEmpty
          ? widget.backend == null
                ? 'Mainnet'
                : '—'
          : network[0].toUpperCase() + network.substring(1);
      final onContinue = widget.onContinue;
      Widget group(String title, List<Widget> tiles) => Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 17, 16, 6),
            child: ListTileTheme(
              data: Theme.of(context).listTileTheme.copyWith(
                contentPadding: EdgeInsets.zero,
                minTileHeight: 41,
                titleTextStyle: TextStyle(
                  fontFamily: 'Source Sans 3',
                  fontSize: 16,
                  letterSpacing: 0,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
                minVerticalPadding: 0,
                visualDensity: VisualDensity.compact,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            translate(context, title),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        if (title == 'General')
                          IconButton(
                            style: IconButton.styleFrom(
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            constraints: const BoxConstraints.tightFor(
                              width: 28,
                              height: 28,
                            ),
                            padding: EdgeInsets.zero,
                            tooltip: 'Switch theme',
                            onPressed: DisplayPreferences.of(context) == null
                                ? null
                                : () => DisplayPreferences.of(context)?.setDark(
                                    Theme.of(context).brightness !=
                                        Brightness.dark,
                                  ),
                            icon: Icon(
                              Theme.of(context).brightness == Brightness.dark
                                  ? Icons.light_mode
                                  : Icons.dark_mode,
                              size: 22,
                            ),
                          ),
                        if (title == 'Network Privacy' || title == 'Security')
                          IconButton(
                            style: IconButton.styleFrom(
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            constraints: const BoxConstraints.tightFor(
                              width: 28,
                              height: 28,
                            ),
                            padding: EdgeInsets.zero,
                            tooltip: 'About $title',
                            icon: const Icon(Icons.info, size: 18),
                            onPressed: () => showDialog<void>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text(title),
                                content: Text(
                                  title == 'Security'
                                      ? 'A startup password protects access to the app.'
                                      : 'Network services can share your IP address with third parties.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx),
                                    child: const GioLabel('Got it'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  ...tiles,
                ],
              ),
            ),
          ),
        ),
      );
      Widget toggle(String label) => SessionToggle(
        label,
        warning: label == 'Startup Password'
            ? 'Change startup protection for the sample wallet?'
            : null,
      );
      return PageList(onContinue == null ? 'Settings' : 'Advanced', [
        group('General', [
          if (snapshot.hasError) const Text('Wallet status unavailable.'),
          if (session == null)
            valueRow('Network', display)
          else
            const SessionChoice('Network', ['Mainnet', 'Testnet']),
          ListTile(
            title: Text(translate(context, 'Language')),
            trailing: const SizedBox(width: 112, child: LanguageMenu()),
          ),
          toggle('Transaction Notification'),
        ]),
        group('Network Privacy', [
          if (session == null)
            valueRow('Fetch Exchange Rate')
          else
            const SessionChoice('Fetch Exchange Rate', ['Disabled', 'Enabled']),
          for (final name in [
            'Governance API(s)',
            'Exchange API',
            'Fee Rates API',
            'VSP API',
            'Check for Update API',
          ])
            toggle(name),
        ]),
        if (session != null &&
            session.read('server').isNotEmpty &&
            Theme.of(context).platform != TargetPlatform.iOS)
          group('DEX', [
            ListTile(
              title: const Text('Backup DEX Seed'),
              onTap: () => reviewPreview(
                context,
                'Backup DEX Seed',
                'Sample seed hidden. No real seed is available.',
                action: 'Got it',
              ),
            ),
            ListTile(
              title: const Text('Reset DEX data'),
              onTap: () async {
                if (await reviewPreview(
                      context,
                      'Reset DEX data',
                      'Reset the sample server selection?',
                      action: 'Reset',
                    ) &&
                    context.mounted) {
                  session.set('server', '');
                }
              },
            ),
          ]),
        group('Security', [
          if (session != null)
            toggle('Startup Password')
          else if (data?['startupSecuritySet'] case final bool enabled)
            SwitchListTile(
              title: const Text('Startup Password'),
              value: enabled,
              onChanged: null,
            )
          else
            valueRow('Startup Password'),
        ]),
        group('Info', [
          link(context, 'Help', const HelpPage()),
          link(context, 'About', AboutPage(network: display)),
        ]),
        group('Debug', [
          if (session == null)
            valueRow('Log Level')
          else
            const SessionChoice('Log Level', [
              'Info',
              'Trace',
              'Debug',
              'Warn',
              'Error',
              'Critical',
            ]),
          link(
            context,
            'View Application Log',
            LogPage(
              log: session == null ? null : '[INF] Preview wallet opened',
            ),
          ),
        ]),
        if (onContinue != null)
          FilledButton(
            onPressed: onContinue,
            child: const GioLabel('Continue'),
          ),
      ], padding: const EdgeInsets.fromLTRB(10, 7, 10, 16));
    },
  );
}

class HelpPage extends StatelessWidget {
  const HelpPage({super.key});
  static const resources = [
    ('Documentation', 'ic_document', 'https://docs.decred.org'),
    ('Matrix', 'ic_matrix', 'https://matrix.to/#/#cryptopower:decred.org'),
    ('Twitter', 'logo_twitter', 'https://twitter.com/cryptopowerwlt'),
    ('Telegram', 'ic_telegram', 'https://t.me/cryptopowerwallet'),
    ('Website', 'ic_www', 'https://cryptopower.dev'),
  ];
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.only(top: 24),
            children: [
              Row(
                children: [
                  const SizedBox(width: 34, child: BackButton()),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Help',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'For more information, click and please visit the Decred documentation.',
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.2,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 30),
              for (final (name, icon, url) in resources)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 36,
                    vertical: 5,
                  ),
                  child: Card(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(
                        height: 75,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            gioImage(icon),
                            Text(name, style: const TextStyle(fontSize: 16)),
                          ],
                        ),
                      ),
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: Text(name),
                          content: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const GioLabel('Web URL'),
                              SelectableText(url),
                            ],
                          ),
                          actions: [
                            TextButton(
                              onPressed: () async {
                                await Clipboard.setData(
                                  ClipboardData(text: url),
                                );
                                if (context.mounted) Navigator.pop(context);
                              },
                              child: const Text('Copy link'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(context),
                              child: const GioLabel('Got it'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key, this.network = 'Mainnet'});
  final String network;
  @override
  Widget build(BuildContext context) => PageList('About', [
    Group('', [
      valueRow(
        'Version',
        const String.fromEnvironment('APP_VERSION', defaultValue: '—'),
      ),
      valueRow(
        'Build date',
        const String.fromEnvironment('BUILD_DATE', defaultValue: '—'),
      ),
      valueRow(
        'Network',
        PreviewScope.of(context)?.read('/Network', network) ?? network,
      ),
      link(context, 'License', const AppLicense()),
    ]),
  ]);
}

class AppLicense extends StatelessWidget {
  const AppLicense({super.key});
  @override
  Widget build(BuildContext context) => PageList('License', [
    FutureBuilder<String>(
      future: rootBundle.loadString('assets/gio/LICENSE.txt'),
      builder: (context, s) => Card(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: SelectableText(
            s.data ?? '…',
            style: TextStyle(
              fontSize: 16,
              height: 1.23,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    ),
  ]);
}
