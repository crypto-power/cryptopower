import 'gio_preferences.dart';
import 'package:flutter/material.dart';

enum Section {
  overview('Overview', 'ic_overview', 'ic_overview_inactive'),
  transactions('Transactions', 'ic_transactions', 'ic_tx_inactive'),
  wallets('Wallets', 'ic_wallet', 'ic_wallet_inactive'),
  trade('Trade', 'ic_trade_active', 'ic_trade_inactive'),
  governance('Governance', 'ic_governance_active', 'ic_governance_inactive');

  const Section(this.label, this.active, this.inactive);
  final String label, active, inactive;
}

Widget gioImage(String name, [double size = 24]) => Image.asset(
  'assets/gio/$name.png',
  width: size,
  height: size,
  excludeFromSemantics: true,
);

class GioShell extends StatelessWidget {
  const GioShell({
    super.key,
    required this.section,
    required this.select,
    required this.body,
    required this.settings,
    required this.actions,
    this.total,
    this.visibility,
  });
  final Section section;
  final ValueChanged<Section> select;
  final Widget body, actions;
  final String? total;
  final Widget? visibility;
  final VoidCallback settings;

  @override
  Widget build(BuildContext context) {
    final mobile = MediaQuery.sizeOf(context).width < 600;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tabs = Section.values.where(
      (item) =>
          item != Section.trade ||
          Theme.of(context).platform != TargetPlatform.iOS,
    );
    Widget nav(Section item) {
      final selected = section == item;
      final color = selected
          ? Theme.of(context).colorScheme.primary
          : Theme.of(context).colorScheme.onSurfaceVariant;
      final asset = selected ? item.active : item.inactive;
      final icon = gioImage(
        dark && item != Section.trade
            ? asset.replaceFirst('ic_', 'dm_')
            : asset,
      );
      final title = Text(
        translate(context, item.label),
        style: TextStyle(fontSize: mobile ? 12 : 16, color: color),
      );
      return Semantics(
        selected: selected,
        button: true,
        child: InkWell(
          onTap: () => select(item),
          child: mobile
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      height: 4,
                      width: 44,
                      decoration: BoxDecoration(
                        color: selected ? color : null,
                        borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    icon,
                    Padding(
                      padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
                      child: FittedBox(fit: BoxFit.scaleDown, child: title),
                    ),
                  ],
                )
              : Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      icon,
                      const SizedBox(width: 12),
                      Flexible(child: title),
                    ],
                  ),
                ),
        ),
      );
    }

    final header = mobile && total != null
        ? Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'Total USD Value',
                      style: TextStyle(fontSize: 14),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: 'About Total USD Value',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 26,
                        height: 26,
                      ),
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: Icon(
                        Icons.info,
                        size: 16,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          scrollable: true,
                          title: const Text(
                            'Total USD Value',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 20,
                            ),
                          ),
                          content: const Text(
                            'Total value is the valuation of all the wallets you have at the USD market price.\n\n'
                            'Your total balance may not be up to date due to some wallets not being fully synced. To obtain a more accurate balance, please proceed to the specific wallet page.\n\n'
                            'You can enable/disable rate fetching from the app settings.',
                          ),
                          actionsAlignment: MainAxisAlignment.center,
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('OK'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Settings',
                      padding: EdgeInsets.zero,
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      constraints: const BoxConstraints.tightFor(
                        height: 23,
                        width: 28,
                      ),
                      onPressed: settings,
                      icon: gioImage(dark ? 'dm_settings' : 'ic_settings', 20),
                    ),
                  ],
                ),
                SizedBox(
                  height: 37,
                  child: Row(
                    children: [
                      Flexible(
                        child: FittedBox(
                          child: Text(
                            total!,
                            style: const TextStyle(fontSize: 28, height: 1.2),
                          ),
                        ),
                      ),
                      ?visibility,
                    ],
                  ),
                ),
                FittedBox(fit: BoxFit.scaleDown, child: actions),
              ],
            ),
          )
        : Material(
            color: Theme.of(context).colorScheme.surface,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  if (mobile)
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(fit: BoxFit.scaleDown, child: actions),
                      ),
                    )
                  else
                    const Spacer(),
                  IconButton(
                    tooltip: 'Settings',
                    onPressed: settings,
                    icon: gioImage(dark ? 'dm_settings' : 'ic_settings'),
                  ),
                ],
              ),
            ),
          );
    final content = Column(
      children: [
        header,
        const Divider(height: 1),
        Expanded(child: body),
      ],
    );
    return Scaffold(
      body: SafeArea(
        child: mobile
            ? Column(
                children: [
                  Expanded(child: content),
                  Material(
                    color: Theme.of(context).colorScheme.surface,
                    child: Row(
                      children: [
                        for (final tab in tabs) Expanded(child: nav(tab)),
                      ],
                    ),
                  ),
                ],
              )
            : Row(
                children: [
                  SizedBox(
                    width: 174,
                    child: Material(
                      color: Theme.of(context).colorScheme.surface,
                      child: ListView(
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(18),
                            child: Image.asset(
                              'assets/appicon.png',
                              height: 56,
                            ),
                          ),
                          for (final tab in tabs) nav(tab),
                          const Divider(),
                          FittedBox(fit: BoxFit.scaleDown, child: actions),
                        ],
                      ),
                    ),
                  ),
                  Expanded(child: content),
                ],
              ),
      ),
    );
  }
}
