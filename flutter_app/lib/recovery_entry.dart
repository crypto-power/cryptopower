import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'ui_session.dart';

/// Keeps indexed entry and pasted words local until the user continues.
class RecoveryEntry extends StatefulWidget {
  const RecoveryEntry({
    super.key,
    required this.onContinue,
    required this.asset,
  });
  final ValueChanged<String> onContinue;
  final String asset;
  @override
  State<RecoveryEntry> createState() => _RecoveryEntryState();
}

class _RecoveryEntryState extends State<RecoveryEntry> {
  late int length = widget.asset == 'DCR' ? 33 : 12;
  bool paste = false, hex = false;
  final words = List.generate(33, (_) => TextEditingController());
  final scroll = ScrollController();
  final phrase = TextEditingController();
  String? error;
  String? indexedText;
  @override
  void dispose() {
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
                    children: [
                      SizedBox(
                        width: 26,
                        child: IconButton(
                          padding: EdgeInsets.zero,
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
                      DecoratedBox(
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
                                  minimumSize: const Size(58, 42),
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
                  if (!hex)
                    Row(
                      children: [
                        SizedBox(
                          width: 44,
                          child: Transform.scale(
                            scale: .7,
                            child: Switch(value: paste, onChanged: toggle),
                          ),
                        ),
                        const Expanded(child: Text('Paste Seed Words')),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: colors.outlineVariant,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<int>(
                              value: length,
                              items: [
                                for (final n in [
                                  12,
                                  24,
                                  if (widget.asset == 'DCR') 33,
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
                  Expanded(
                    child: Scrollbar(
                      controller: scroll,
                      thumbVisibility: true,
                      child: ListView(
                        controller: scroll,
                        key: ValueKey((hex, paste)),
                        padding: const EdgeInsets.only(
                          top: 16,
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
                                  16,
                                  15,
                                  16,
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
                                              width: 36,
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
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ),
                                            prefixIconConstraints:
                                                const BoxConstraints.tightFor(
                                                  width: 36,
                                                  height: 36,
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
