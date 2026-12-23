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

class GioShell extends StatefulWidget {
  const GioShell({
    super.key,
    required this.section,
    required this.select,
    required this.body,
    required this.settings,
    required this.actions,
    this.total,
    this.testnet = false,
    this.partial = false,
    this.visibility,
  });
  final Section section;
  final ValueChanged<Section> select;
  final Widget body, actions;
  final String? total;
  final bool testnet, partial;
  final Widget? visibility;
  final VoidCallback settings;

  // Keep the live portfolio controls and navigation in place while inspecting
  // a transaction. Standalone wallet pages still use the normal route stack.
  static void showDetail(BuildContext context, Widget detail) {
    final shell = context.findAncestorStateOfType<_GioShellState>();
    if (shell == null) {
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => detail));
      return;
    }
    shell._showDetail(detail);
  }

  @override
  State<GioShell> createState() => _GioShellState();
}

class _GioShellState extends State<GioShell> {
  Widget? _detail;
  LocalHistoryEntry? _entry;

  void _showDetail(Widget detail) {
    _entry?.remove();
    final entry = LocalHistoryEntry(
      onRemove: () {
        if (_entry == null) return;
        setState(() {
          _entry = null;
          _detail = null;
        });
      },
    );
    ModalRoute.of(context)!.addLocalHistoryEntry(entry);
    setState(() {
      _entry = entry;
      _detail = detail;
    });
  }

  @override
  void dispose() {
    final entry = _entry;
    _entry = null;
    entry?.remove();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final actions = widget.actions;
    final settings = widget.settings;
    final total = widget.total;
    final visibility = widget.visibility;
    final mobile = MediaQuery.sizeOf(context).width < 600;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tabs = Section.values.where(
      (item) =>
          item != Section.trade ||
          Theme.of(context).platform != TargetPlatform.iOS,
    );
    Widget nav(Section item) {
      final selected = _detail == null && widget.section == item;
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
          onTap: () {
            _entry?.remove();
            widget.select(item);
          },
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
            padding: const EdgeInsets.fromLTRB(20, 6, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          const Flexible(
                            child: Text(
                              'Total USD Value',
                              style: TextStyle(fontSize: 14),
                            ),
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
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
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
                                content: Text(
                                  '${widget.testnet ? "Testnet balances are simulated and have no cash value.\n\n" : ""}'
                                  'The USD valuation of all the wallets includes enabled coins and supported tokens.\n\n'
                                  '${widget.partial ? "This total excludes balances that are still unavailable.\n\n" : ""}'
                                  'For the latest balances, open Wallets and tap Refresh EVM balances and history, or refresh an individual wallet.\n\n'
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
                        ],
                      ),
                    ),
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
                  height: 36,
                  child: Row(
                    children: [
                      Flexible(
                        child: FittedBox(
                          child: Text(
                            total,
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
        Expanded(
          child: IndexedStack(
            index: _detail == null ? 0 : 1,
            sizing: StackFit.expand,
            children: [widget.body, ?_detail],
          ),
        ),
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
