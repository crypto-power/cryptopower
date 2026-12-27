import 'passcode.dart';
import 'dart:math';

import 'package:flutter/material.dart';

import 'backend/wallet_backend.dart';
import 'gio_preferences.dart';
import 'ui_session.dart';

enum _Step { warnings, write, verify, success }

class SeedBackupScreen extends StatefulWidget {
  const SeedBackupScreen({
    super.key,
    required this.backend,
    required this.walletId,
    this.evm = false,
    this.successLabel = 'Back to Wallets',
    this.seed,
    this.profileChoices,
    this.onSaved,
    required this.onDone,
  });
  final WalletBackend backend;
  final int walletId;
  final bool evm;
  final String successLabel;
  // Only the create-wallet flow has already authenticated.
  final String? seed;
  final VoidCallback onDone;
  final VoidCallback? onSaved;
  final Map<String, Object?>? profileChoices;
  @override
  State<SeedBackupScreen> createState() => _SeedBackupState();
}

class _SeedBackupState extends State<SeedBackupScreen>
    with WidgetsBindingObserver {
  static const warnings = [
    'The seed phrase is EXTREMELY IMPORTANT.',
    'Your seed phrase is the only way to restore your wallet.',
    'It is recommended to store your seed phrase in a physical format (e.g. write down on a paper).',
    'It is highly discouraged to store your seed phrase in any digital format (e.g. screenshot).',
    'Anyone with your seed phrase can steal your funds. DO NOT show it to anyone.',
  ];

  final checked = <int>{};
  final selected = <int, String>{};
  final pasted = TextEditingController();
  var step = _Step.warnings;
  var words = <String>[];
  var choices = <List<String>>[];
  bool busy = false, paste = false, locked = false;
  int generation = 0;
  String? error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null) didChangeAppLifecycleState(state);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    pasted.dispose();
    super.dispose();
  }

  void discard() {
    words = [];
    choices = [];
    selected.clear();
    paste = false;
    pasted.clear();
    error = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.hidden &&
        state != AppLifecycleState.paused) {
      return;
    }
    generation++;
    if (step == _Step.success || step == _Step.warnings) return;
    setState(() {
      discard();
      step = _Step.write;
      busy = false;
      locked = true;
    });
  }

  Future<String?> password(String title) =>
      spendingPrompt(context, title, seedPrompt: true);

  Future<void> reveal() async {
    final current = generation;
    final wasLocked = locked;
    setState(() {
      step = _Step.write;
      error = null;
      busy = true;
    });
    try {
      var seed = wasLocked || generation > 0 ? null : widget.seed;
      if (seed == null) {
        final passphrase = await password(
          wasLocked ? 'Unlock recovery phrase' : 'Confirm to show seed',
        );
        if (!mounted || current != generation) return;
        if (passphrase == null) {
          if (!wasLocked) setState(() => step = _Step.warnings);
          return;
        }
        final result = await widget.backend.call(
          widget.evm ? 'evmGetSeed' : 'getSeed',
          {'walletId': widget.walletId, 'passphrase': passphrase},
        );
        if (!mounted || current != generation) return;
        seed = result['value'] as String?;
      }
      if (seed == null || seed.trim().isEmpty) throw const FormatException();
      setState(() {
        words = seed!.trim().split(RegExp(r'\s+'));
        locked = false;
      });
    } on Object {
      if (mounted && generation == current) {
        setState(() {
          locked = true;
          error =
              'Could not unlock the recovery phrase. Check your passphrase and try again.';
        });
      }
    } finally {
      if (mounted && generation == current) setState(() => busy = false);
    }
  }

  Future<void> startQuiz() async {
    final current = generation;
    final random = PreviewScope.of(context)?.choiceShuffle ?? Random.secure();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      // Sample from the same public lists as WordSeedType.AllWords in libwallet.
      final name = words.length == 33 ? 'pgp' : 'bip39';
      final text = await DefaultAssetBundle.of(
        context,
      ).loadString('assets/wordlists/$name.txt', cache: false);
      if (!mounted || current != generation) return;
      final dictionary = text.trim().split(RegExp(r'\s+'));
      if (dictionary.toSet().length < 4) throw const FormatException();
      List<String> optionsFor(String word) {
        final options = {word};
        while (options.length < 4) {
          options.add(dictionary[random.nextInt(dictionary.length)]);
        }
        return options.toList()..shuffle(random);
      }

      choices = words.map(optionsFor).toList();
      setState(() => step = _Step.verify);
    } on Object {
      if (mounted && current == generation) {
        setState(
          () => error = 'Could not load the word list. Please try again.',
        );
      }
    } finally {
      if (mounted && generation == current) setState(() => busy = false);
    }
  }

  List<String> get entered => pasted.text.trim().split(RegExp(r'\s+'));
  bool get complete =>
      paste ? entered.length == words.length : selected.length == words.length;

  Future<void> verify() async {
    final current = generation;
    FocusScope.of(context).unfocus();
    final passphrase = await password('Confirm to verify seed');
    if (!mounted || current != generation || passphrase == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    var verified = false;
    try {
      final result = await widget.backend.call(
        widget.evm ? 'evmVerifySeed' : 'verifySeed',
        {
          'walletId': widget.walletId,
          'passphrase': passphrase,
          'seed':
              (paste
                      ? entered
                      : [for (var i = 0; i < words.length; i++) selected[i]!])
                  .join(' '),
        },
      );
      verified = result['verified'] == true;
      if (verified &&
          widget.profileChoices != null &&
          mounted &&
          current == generation) {
        try {
          final updated = await widget.backend.call('addProfileAssets', {
            ...widget.profileChoices!,
            'walletId': widget.walletId,
            'passphrase': passphrase,
          });
          if (mounted && updated['syncWarning'] != null) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(updated['syncWarning'])));
          }
        } on Object catch (e) {
          if (!mounted) return;
          discard();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Backup verified. Review Add assets. $e')),
          );
          widget.onDone();
          return;
        }
      }
    } on Object {
      verified = false;
    }
    if (!mounted || current != generation) return;
    setState(() {
      busy = false;
      if (verified) {
        discard();
        step = _Step.success;
      } else {
        error =
            'Failed to verify. Check the passphrase and every word, then try again.';
      }
    });
  }

  Future<void> close() async {
    if (busy) return;
    if (step != _Step.success) {
      final exit = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Exit backup?'),
          content: const Text('You can restart the backup from your wallet.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Continue backup'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Exit'),
            ),
          ],
        ),
      );
      if (!mounted || exit != true) return;
    }
    if (step == _Step.success && widget.onSaved != null) {
      widget.onSaved!();
      return;
    }
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final title = switch (step) {
      _Step.warnings => 'Keep in mind',
      _Step.write => 'Write down seed phrase',
      _Step.verify => 'Verify Seed Phrase',
      _Step.success => '',
    };
    final count = words.length;
    final (button, action) = switch (step) {
      _Step.warnings => (
        'View seed phrase',
        checked.length == warnings.length ? reveal : null,
      ),
      _Step.write when locked => ('Unlock', reveal),
      _Step.write => (
        count == 0
            ? 'View seed phrase'
            : 'I have written down all $count words',
        count == 0 ? null : startQuiz,
      ),
      _Step.verify => ('Verify', complete ? verify : null),
      _Step.success => (widget.successLabel, widget.onSaved ?? widget.onDone),
    };
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) close();
      },
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (step != _Step.success) header(colors, title),
                    Expanded(child: body(colors)),
                    if (error != null)
                      Text(error!, style: TextStyle(color: colors.error)),
                    const SizedBox(height: 12),
                    footer(colors, button, action),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget header(ColorScheme colors, String title) => Padding(
    padding: EdgeInsets.only(top: step == _Step.warnings ? 4 : 12, bottom: 12),
    child: Row(
      children: [
        SizedBox(
          width: 24,
          child: IconButton(
            tooltip: 'Close',
            onPressed: busy ? null : close,
            padding: EdgeInsets.zero,
            icon: Icon(Icons.close, size: 20, color: colors.onSurfaceVariant),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                translate(context, title),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 18,
                ),
              ),
              if (step != _Step.warnings)
                Text(
                  translate(
                    context,
                    step == _Step.write ? 'Step 1/2' : 'Step 2/2',
                  ),
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 14,
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget footer(
    ColorScheme colors,
    String button,
    VoidCallback? action,
  ) => Material(
    color: colors.surface,
    borderRadius: BorderRadius.circular(6),
    elevation: 3,
    shadowColor: Colors.black26,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (step == _Step.write && !locked) ...[
            Text(
              'You will be asked to enter the seed phrase on the next screen.',
              style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
          ],
          FilledButton(
            onPressed: busy ? null : action,
            style: FilledButton.styleFrom(
              disabledBackgroundColor: colors.brightness == Brightness.light
                  ? const Color(0xffc4cbd2)
                  : colors.surfaceContainerHighest,
              disabledForegroundColor: colors.onPrimary,
            ),
            child: busy && step == _Step.write && words.isNotEmpty
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : GioLabel(button),
          ),
        ],
      ),
    ),
  );

  Widget body(ColorScheme colors) {
    final muted = TextStyle(
      color: colors.onSurfaceVariant,
      fontSize: 16,
      letterSpacing: 0,
    );
    return switch (step) {
      _Step.warnings => ListTileTheme(
        horizontalTitleGap: 2,
        child: ListView(
          children: [
            for (final (i, text) in warnings.indexed)
              CheckboxListTile(
                key: ValueKey('warning-$i'),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: const EdgeInsets.symmetric(vertical: 2),
                side: BorderSide(color: colors.primary, width: 2),
                title: Text(
                  translate(context, text),
                  style: const TextStyle(
                    fontSize: 16,
                    height: 1.22,
                    letterSpacing: 0,
                  ),
                ),
                value: checked.contains(i),
                onChanged: (v) => setState(() {
                  if (v == true) {
                    checked.add(i);
                  } else {
                    checked.remove(i);
                  }
                }),
              ),
          ],
        ),
      ),
      _Step.write when locked => ListView(
        children: const [
          Text('Recovery phrase locked'),
          Text('Unlock your wallet to continue your backup.'),
        ],
      ),
      _Step.write => ListView(
        children: [
          Text(
            words.isEmpty
                ? 'Write down the words in the correct order.'
                : 'Write down all ${words.length} words in the correct order.',
            style: muted,
          ),
          const SizedBox(height: 16),
          if (words.isNotEmpty)
            Card(
              key: const ValueKey('recovery-phrase'),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Your ${words.length}-word seed phrase', style: muted),
                    const Divider(height: 28),
                    LayoutBuilder(
                      builder: (context, box) {
                        final columns =
                            (box.maxWidth /
                                    MediaQuery.textScalerOf(context).scale(135))
                                .floor()
                                .clamp(1, 3);
                        final rows = (words.length / columns).ceil();
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (var col = 0; col < columns; col++)
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (
                                      var i = col * rows;
                                      i < min(words.length, (col + 1) * rows);
                                      i++
                                    )
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 6,
                                        ),
                                        child: Text(
                                          '${i + 1}. ${words[i]}',
                                          style: const TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
      _Step.verify => ListView(
        key: ValueKey(paste),
        children: [
          Row(
            children: [
              Switch(
                value: paste,
                onChanged: busy
                    ? null
                    : (value) => setState(() {
                        paste = value;
                        pasted.clear();
                        selected.clear();
                        error = null;
                      }),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Paste Seed Words', style: TextStyle(fontSize: 16)),
              ),
            ],
          ),
          if (paste)
            TextField(
              controller: pasted,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              readOnly: busy,
              minLines: 3,
              maxLines: 6,
              decoration: InputDecoration(
                labelText: 'Seed phrase',
                counterText:
                    '${pasted.text.trim().isEmpty ? 0 : entered.length}/${words.length} words',
              ),
              onChanged: (_) => setState(() => error = null),
            )
          else ...[
            const SizedBox(height: 6),
            Text(
              translate(context, 'Select the correct phrases to verify.'),
              style: muted,
            ),
            const SizedBox(height: 16),
            for (final (i, options) in choices.indexed)
              _WordCard(
                key: ValueKey('word-$i'),
                number: i + 1,
                options: options,
                selected: selected[i],
                onSelect: busy
                    ? null
                    : (option) => setState(() {
                        selected[i] = option;
                        error = null;
                      }),
              ),
          ],
        ],
      ),
      _Step.success => const Center(
        child: SingleChildScrollView(
          child: Column(
            children: [
              Icon(Icons.check_circle, color: Color(0xff41bf53), size: 64),
              SizedBox(height: 24),
              Text(
                'Your seed phrase backup is verified',
                style: TextStyle(fontSize: 22),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 16),
              Text(
                'Be sure to store your seed phrase backup in a secure location.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16),
              ),
            ],
          ),
        ),
      ),
    };
  }
}

class _WordCard extends StatelessWidget {
  const _WordCard({
    super.key,
    required this.number,
    required this.options,
    required this.selected,
    required this.onSelect,
  });
  final int number;
  final List<String> options;
  final String? selected;
  final ValueChanged<String>? onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  alignment: Alignment.center,
                  constraints: const BoxConstraints(minWidth: 30),
                  decoration: BoxDecoration(
                    border: Border.all(color: colors.outlineVariant),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    '$number',
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    selected ?? '-',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            LayoutBuilder(
              builder: (context, box) {
                final scale = MediaQuery.textScalerOf(context).scale(16);
                final columns =
                    box.maxWidth >= scale * 20 &&
                        options.every((s) => s.length <= 9)
                    ? 4
                    : 2;
                return Wrap(
                  spacing: 6,
                  children: [
                    for (final option in options)
                      SizedBox(
                        width: (box.maxWidth - (columns - 1) * 6) / columns,
                        child: Semantics(
                          selected: option == selected,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 30),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                                vertical: 3,
                              ),
                              foregroundColor: option == selected
                                  ? colors.onPrimary
                                  : colors.onSurfaceVariant,
                              backgroundColor: option == selected
                                  ? colors.primary
                                  : colors.surface,
                              side: BorderSide(
                                color: option == selected
                                    ? colors.primary
                                    : colors.outlineVariant,
                                width: 2,
                              ),
                              textStyle: const TextStyle(
                                fontSize: 16,
                                fontFamily: 'Source Sans 3',
                              ),
                            ),
                            onPressed: onSelect == null
                                ? null
                                : () => onSelect!(option),
                            child: Text(option, textAlign: TextAlign.center),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

Future<String?> spendingPrompt(
  BuildContext context,
  String title, {
  bool seedPrompt = false,
}) async {
  Future<String?> legacy() => showDialog<String>(
    context: context,
    barrierDismissible: !seedPrompt,
    builder: (_) => BackupPassword(
      title: title,
      label: seedPrompt ? 'Spending passphrase' : 'Spending password',
      seedPrompt: seedPrompt,
    ),
  );
  if (!usesWalletPasscode) return legacy();
  final access = await WalletAccess.request(context, title, legacy: legacy);
  return access?.credential;
}

class BackupPassword extends StatefulWidget {
  const BackupPassword({
    super.key,
    this.label = 'Spending password',
    this.title = 'Confirm to verify seed',
    this.switchWallet,
    this.onSwitch,
    this.seedPrompt = false,
  });
  final String title, label;
  final String? switchWallet;
  final ValueChanged<bool>? onSwitch;
  final bool seedPrompt;
  @override
  State<BackupPassword> createState() => _BackupPasswordState();
}

class _BackupPasswordState extends State<BackupPassword>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      controller.clear();
      if (visible) setState(() => visible = false);
      if (widget.seedPrompt && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }
    }
  }

  final controller = TextEditingController();
  bool visible = false;
  bool switchToPasscode = false;
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: widget.seedPrompt ? const EdgeInsets.all(20) : null,
    constraints: widget.seedPrompt
        ? const BoxConstraints(minWidth: 420, maxWidth: 440)
        : null,
    scrollable: widget.seedPrompt,
    title: Text(
      widget.title,
      style: widget.seedPrompt
          ? const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)
          : null,
    ),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.switchWallet != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              'Your device authenticated you, but ${widget.switchWallet} still uses its original spending password. Enter that password below.',
            ),
          ),
        TextField(
          controller: controller,
          autocorrect: false,
          enableSuggestions: false,
          autofocus: widget.seedPrompt,
          enableIMEPersonalizedLearning: false,
          obscureText: !visible,
          decoration: InputDecoration(
            labelText: translate(context, widget.label),
            suffixIcon: !widget.seedPrompt
                ? null
                : IconButton(
                    tooltip: visible ? 'Hide passphrase' : 'Show passphrase',
                    onPressed: () => setState(() => visible = !visible),
                    icon: Icon(
                      visible ? Icons.visibility_off : Icons.visibility,
                    ),
                  ),
          ),
        ),
        if (widget.switchWallet != null)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text('Switch ${widget.switchWallet} to my wallet passcode'),
            subtitle: const Text(
              'This replaces its spending password and enables biometric approval when turned on.',
            ),
            value: switchToPasscode,
            onChanged: (v) => setState(() => switchToPasscode = v == true),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const GioLabel('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (controller.text.isNotEmpty) {
            widget.onSwitch?.call(switchToPasscode);
            Navigator.pop(context, controller.text);
          }
        },
        child: const GioLabel('Confirm'),
      ),
    ],
  );
}
