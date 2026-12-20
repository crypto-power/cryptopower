import 'ui_session.dart';
import 'gio_preferences.dart';
import 'gio_details.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'gio_shell.dart';

Future<void> openPage(BuildContext context, Widget page) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

class PageList extends StatelessWidget {
  const PageList(this.title, this.children, {super.key});
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(translate(context, title))),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: children,
          ),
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

class AppSettings extends StatelessWidget {
  const AppSettings({super.key, this.onContinue});
  final VoidCallback? onContinue;
  @override
  Widget build(BuildContext context) {
    final session = PreviewScope.of(context);
    Widget toggle(String label) => SessionToggle(
      label,
      warning: label == 'Startup Password'
          ? 'Change startup protection for the sample wallet?'
          : null,
    );
    return PageList(onContinue == null ? 'Settings' : 'Advanced', [
      Group('General', [
        const SessionChoice('Network', ['Mainnet', 'Testnet']),
        ListTile(
          title: Text(translate(context, 'Language')),
          trailing: const LanguageMenu(),
        ),
        toggle('Transaction Notification'),
      ]),
      Group('Network Privacy', [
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
      if (Theme.of(context).platform != TargetPlatform.iOS)
        Group('DEX', [
          ListTile(
            title: const Text('Backup DEX Seed'),
            onTap: session == null
                ? null
                : () => reviewPreview(
                    context,
                    'Backup DEX Seed',
                    'Sample seed hidden. No real seed is available.',
                    action: 'Got it',
                  ),
          ),
          ListTile(
            title: const Text('Reset DEX data'),
            onTap: session == null
                ? null
                : () async {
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
      Group('Security', [toggle('Startup Password')]),
      Group('Info', [
        link(context, 'Help', const HelpPage()),
        link(context, 'About', const AboutPage()),
      ]),
      Group('Debug', [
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
          LogPage(log: session == null ? null : '[INF] Preview wallet opened'),
        ),
      ]),
      if (onContinue != null)
        FilledButton(onPressed: onContinue, child: const GioLabel('Continue')),
    ]);
  }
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
  Widget build(BuildContext context) => PageList('Help', [
    const Text(
      'For more information, click and please visit the Decred documentation.',
    ),
    Group('', [
      for (final (name, icon, url) in resources)
        ListTile(
          leading: gioImage(icon),
          title: Text(name),
          trailing: const Icon(Icons.open_in_new),
          onTap: () => showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(name),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [const GioLabel('Web URL'), SelectableText(url)],
              ),
              actions: [
                TextButton(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: url));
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
    ]),
  ]);
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});
  @override
  Widget build(BuildContext context) => PageList('About', [
    Image.asset('assets/appicon.png', height: 96),
    const SizedBox(height: 16),
    Group('Cryptopower', [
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
        PreviewScope.of(context)?.read('/Network', 'Mainnet') ?? 'Mainnet',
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
      builder: (context, s) => SelectableText(s.data ?? '…'),
    ),
  ]);
}
