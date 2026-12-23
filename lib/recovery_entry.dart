import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'ui_session.dart';

/// Keeps indexed entry and pasted words local until the user continues.
class RecoveryEntry extends StatefulWidget {
  const RecoveryEntry({
    super.key,
    required this.onContinue,
    required this.asset,
    this.profile = false,
  });
  final ValueChanged<String> onContinue;
  final String asset;
  final bool profile;
  @override
  State<RecoveryEntry> createState() => _RecoveryEntryState();
}

class _RecoveryEntryState extends State<RecoveryEntry>
    with WidgetsBindingObserver {
  late int length = widget.profile
      ? 24
      : widget.asset == 'DCR'
      ? 33
      : 12;
  bool paste = false, hex = false;
  final words = List.generate(33, (_) => TextEditingController());
  final scroll = ScrollController();
  final phrase = TextEditingController();
  String? error;
  String? indexedText;
  int revision = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;
    final hasDraft =
        phrase.text.isNotEmpty ||
        indexedText != null ||
        words.any((word) => word.text.isNotEmpty);
    FocusScope.of(context).unfocus();
    phrase.clear();
    for (final word in words) {
      word.clear();
    }
    setState(() {
      indexedText = null;
      // Rebuild the text fields to discard their undo histories too.
      revision++;
      if (hasDraft) {
        error = 'Recovery words cleared for privacy. Enter them again.';
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    scroll.dispose();
    phrase.dispose();
    for (final word in words) {
      word.dispose();
    }
    super.dispose();
  }

  List<String> get parts => phrase.text.trim().split(RegExp(r'\s+'));
  void toggle(bool value) {
    if (value) {
      phrase.text = words
          .take(length)
          .map((c) => c.text.trim())
          .join(' ')
          .trim();
      indexedText = phrase.text;
    } else if (phrase.text != indexedText) {
      final entered = parts;
      if (entered.length > length) {
        setState(
          () => error = 'Choose the correct phrase length before switching.',
        );
        return;
      }
      for (int i = 0; i < length; i++) {
        words[i].text = i < entered.length ? entered[i] : '';
      }
    }
    setState(() {
      paste = value;
      error = null;
    });
  }

  void next() {
    final entered = paste
        ? parts
        : words.take(length).map((c) => c.text.trim()).toList();
    if (entered.length != length ||
        entered.any((s) => s.isEmpty || s.contains(RegExp(r'\s')))) {
      setState(() => error = 'Enter all $length words.');
      return;
    }
    widget.onContinue(entered.join(' '));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final demo = PreviewScope.of(context) != null;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 5, 16, 0),
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 24,
                        child: IconButton(
                          alignment: Alignment.topCenter,
                          padding: const EdgeInsets.only(top: 2),
                          onPressed: () => Navigator.maybePop(context),
                          icon: const Icon(Icons.close, size: 18),
                          tooltip: 'Close',
                        ),
                      ),
                      const Expanded(
                        child: Text(
                          'Restore wallet',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (!widget.profile)
                        Container(
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            color: colors.outlineVariant,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              for (final (v, label) in const [
                                (false, 'Seed Words'),
                                (true, 'Hex'),
                              ])
                                TextButton(
                                  style: TextButton.styleFrom(
                                    backgroundColor: hex == v
                                        ? colors.surface
                                        : null,
                                    foregroundColor: colors.onSurface,
                                    minimumSize: const Size(54, 37),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    textStyle: const TextStyle(
                                      fontFamily: 'Source Sans 3',
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  onPressed: () => setState(() {
                                    hex = v;
                                    error = null;
                                  }),
                                  child: Text(label),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  if (!hex) ...[
                    const SizedBox(height: 13),
                    Row(
                      children: [
                        Expanded(
                          child: MergeSemantics(
                            child: InkWell(
                              onTap: () => toggle(!paste),
                              child: Row(
                                children: [
                                  GioSwitch(value: paste, onChanged: toggle),
                                  const SizedBox(width: 4),
                                  const Expanded(
                                    child: Text(
                                      'Paste Seed Words',
                                      style: TextStyle(
                                        fontSize: 16,
                                        letterSpacing: 0,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: colors.outlineVariant,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<int>(
                              value: length,
                              isDense: true,
                              style: TextStyle(
                                fontFamily: 'Source Sans 3',
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                                color: colors.onSurface,
                              ),
                              iconSize: 20,
                              items: [
                                for (final n in [
                                  if (!widget.profile) 12,
                                  24,
                                  if (!widget.profile && widget.asset == 'DCR')
                                    33,
                                ])
                                  DropdownMenuItem(
                                    value: n,
                                    child: Text('$n-word seed'),
                                  ),
                              ],
                              onChanged: (v) {
                                if (v == null) return;
                                setState(() {
                                  length = v;
                                  error = null;
                                });
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  Expanded(
                    child: Scrollbar(
                      controller: scroll,
                      thumbVisibility: true,
                      thickness: 6,
                      radius: const Radius.circular(3),
                      child: ListView(
                        controller: scroll,
                        key: ValueKey((hex, paste, revision)),
                        padding: const EdgeInsets.only(
                          top: 11,
                          bottom: 16,
                          right: 10,
                        ),
                        children: [
                          if (hex)
                            TextField(
                              readOnly: true,
                              enabled: demo,
                              decoration: InputDecoration(
                                labelText: 'Enter wallet hex',
                                helperText: demo
                                    ? 'Sample only'
                                    : 'Hex restore is unavailable.',
                                hintText: demo
                                    ? '00112233445566778899aabbccddeeff'
                                    : null,
                              ),
                              maxLines: 4,
                            )
                          else if (paste)
                            TextField(
                              key: const ValueKey('wallet-seed'),
                              controller: phrase,
                              autocorrect: false,
                              enableSuggestions: false,
                              enableIMEPersonalizedLearning: false,
                              minLines: 4,
                              maxLines: 8,
                              decoration: const InputDecoration(
                                labelText: 'Recovery phrase',
                              ),
                            )
                          else
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  15,
                                  15,
                                  15,
                                  16,
                                ),
                                child: Column(
                                  children: [
                                    for (int i = 0; i < length; i++)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 5,
                                        ),
                                        child: TextField(
                                          key: ValueKey('recovery-word-$i'),
                                          controller: words[i],
                                          autocorrect: false,
                                          enableSuggestions: false,
                                          enableIMEPersonalizedLearning: false,
                                          textInputAction: i == length - 1
                                              ? TextInputAction.done
                                              : TextInputAction.next,
                                          inputFormatters: [
                                            TextInputFormatter.withFunction(
                                              (old, next) =>
                                                  next.text.contains(
                                                    RegExp(r'\s'),
                                                  )
                                                  ? old
                                                  : next,
                                            ),
                                          ],
                                          decoration: InputDecoration(
                                            isDense: true,
                                            enabledBorder: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              borderSide: BorderSide(
                                                width: 2,
                                                color: colors.outlineVariant,
                                              ),
                                            ),
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                                  vertical: 8.5,
                                                ),
                                            prefixIcon: Container(
                                              alignment: Alignment.center,
                                              width: 39,
                                              decoration: BoxDecoration(
                                                border: Border(
                                                  right: BorderSide(
                                                    color:
                                                        colors.outlineVariant,
                                                  ),
                                                ),
                                              ),
                                              child: Text(
                                                '${i + 1}',
                                                style: const TextStyle(
                                                  fontSize: 13,
                                                ),
                                              ),
                                            ),
                                            prefixIconConstraints:
                                                const BoxConstraints.tightFor(
                                                  width: 39,
                                                  height: 31,
                                                ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          if (error != null)
                            Text(error!, style: TextStyle(color: colors.error)),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: hex
                                ? demo
                                      ? () => reviewPreview(
                                          context,
                                          'Restore wallet',
                                          'Sample hex',
                                        )
                                      : null
                                : next,
                            child: const Text('Next'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
