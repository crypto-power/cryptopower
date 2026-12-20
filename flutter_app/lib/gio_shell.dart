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
  });
  final Section section;
  final ValueChanged<Section> select;
  final Widget body, actions;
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

    final header = Material(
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
