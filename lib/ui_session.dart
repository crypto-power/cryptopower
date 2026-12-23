import 'dart:math';
import 'package:flutter/material.dart';
import 'gio_preferences.dart';

/// Only the standalone preview installs this scope, above its Navigator.
/// Values disappear when the preview closes and never reach a wallet.
class PreviewScope extends InheritedNotifier<UiSession> {
  const PreviewScope({
    super.key,
    required UiSession session,
    required super.child,
  }) : super(notifier: session);
  static UiSession? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PreviewScope>()?.notifier;
}

class UiSession extends ChangeNotifier {
  UiSession({this.staking, this.choiceShuffle});
  // The capture tool can fix the order of the synthetic backup quiz.
  final Random? choiceShuffle;
  final Widget? staking;
  final _values = <String, String>{};
  String read(String key, [String fallback = '']) => _values[key] ?? fallback;
  bool enabled(String key) => read(key) == 'on';
  void set(String key, String value) {
    _values[key] = value;
    notifyListeners();
  }

  final _orders = <({String from, String to, String status})>[];
  List<({String from, String to, String status})> get orders =>
      List.unmodifiable(_orders);
  void order(String from, String to, String status) {
    _orders.insert(0, (from: from, to: to, status: status));
    notifyListeners();
  }
}

Future<bool> reviewPreview(
  BuildContext context,
  String title,
  String summary, {
  String action = 'Confirm',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(
          '$summary\n\nPreview only. No changes will be sent to a wallet or service.',
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class GioSwitch extends StatelessWidget {
  const GioSwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 38,
    height: 28,
    child: FittedBox(
      child: Switch(
        value: value,
        onChanged: onChanged,
        thumbIcon: const WidgetStatePropertyAll(
          Icon(Icons.circle, color: Colors.transparent),
        ),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
  );
}

class GioSwitchTile extends StatelessWidget {
  const GioSwitchTile({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
  });
  final Widget title;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: ListTile(
      title: title,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      trailing: GioSwitch(value: value, onChanged: onChanged),
    ),
  );
}

class SessionToggle extends StatelessWidget {
  const SessionToggle(this.label, {super.key, this.group = '', this.warning});
  final String label, group;
  final String? warning;
  @override
  Widget build(BuildContext context) {
    final session = PreviewScope.of(context);
    final id = '$group/$label';
    return GioSwitchTile(
      title: Text(
        translate(context, label),
        style: const TextStyle(
          fontFamily: 'Source Sans 3',
          letterSpacing: 0,
          fontWeight: FontWeight.normal,
        ),
      ),
      value: session?.enabled(id) ?? false,
      onChanged: session == null
          ? null
          : (v) async {
              if (warning != null &&
                  !await reviewPreview(context, label, warning!)) {
                return;
              }
              if (context.mounted) session.set(id, v ? 'on' : 'off');
            },
    );
  }
}

class SessionChoice extends StatelessWidget {
  const SessionChoice(this.title, this.options, {super.key, this.group = ''});
  final String title, group;
  final List<String> options;
  @override
  Widget build(BuildContext context) {
    final session = PreviewScope.of(context);
    final id = '$group/$title';
    final current = session?.read(id, options.first) ?? options.first;
    return ListTile(
      title: Text(title),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(current, style: const TextStyle(fontSize: 14, letterSpacing: 0)),
          const Icon(Icons.chevron_right, size: 18),
        ],
      ),
      onTap: session == null
          ? null
          : () async {
              final value = await showDialog<String>(
                context: context,
                builder: (ctx) => SimpleDialog(
                  title: Text(title),
                  children: [
                    for (final item in options)
                      ListTile(
                        title: Text(item),
                        selected: current == item,
                        trailing: item == current
                            ? const Icon(Icons.check)
                            : null,
                        onTap: () => Navigator.pop(ctx, item),
                      ),
                  ],
                ),
              );
              if (value != null && context.mounted) session.set(id, value);
            },
    );
  }
}

Widget picker(
  String title,
  List<String> options,
  String selected,
  ValueChanged<String> change,
) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 6),
  child: DropdownButtonFormField<String>(
    initialValue: selected,
    isExpanded: true,
    decoration: InputDecoration(labelText: title),
    items: [
      for (final item in options)
        DropdownMenuItem(
          value: item,
          child: Text(item, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) {
      if (v != null) change(v);
    },
  ),
);
