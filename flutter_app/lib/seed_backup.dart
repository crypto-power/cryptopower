import 'gio_preferences.dart';
import 'ui_session.dart';
import 'package:flutter/material.dart';
import 'backend/wallet_backend.dart';
import 'gio_settings.dart';

enum _Step { warnings, write, verify, success }

class SeedBackupScreen extends StatefulWidget {
  const SeedBackupScreen({
    super.key,
    required this.backend,
    required this.walletId,
    required this.seed,
    required this.onDone,
  });
  final WalletBackend backend;
  final int walletId;
  final String seed;
  final VoidCallback onDone;
  @override
  State<SeedBackupScreen> createState() => _SeedBackupState();
}

class _SeedBackupState extends State<SeedBackupScreen>
    with WidgetsBindingObserver {
  bool _locked = false;
  bool _unlockFailed = false;
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _locked =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.hidden;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.hidden &&
        state != AppLifecycleState.paused) {
      return;
    }
    _generation++;
    if (step != _Step.success) {
      setState(() {
        _locked = true;
        _unlockFailed = false;
        selected.clear();
      });
    }
  }

  Future<void> _unlock() async {
    final generation = _generation;
    final password = await showDialog<String>(
      context: context,
      builder: (_) => const BackupPassword(title: 'Unlock recovery phrase'),
    );
    if (!mounted || password == null || generation != _generation) return;
    setState(() => busy = true);
    var valid = false;
    try {
      final response = await widget.backend.call('getSeed', {
        'walletId': widget.walletId,
        'passphrase': password,
      });
      valid = widget.seed.isNotEmpty && response['value'] == widget.seed;
    } on Object {
      valid = false;
    }
    if (!mounted) return;
    setState(() {
      busy = false;
      if (generation != _generation) return;
      _locked = !valid;
      _unlockFailed = !valid;
    });
  }

  static const warnings = [
    'The seed phrase is EXTREMELY IMPORTANT.',
    'Your seed phrase is the only way to restore your wallet.',
    'It is recommended to store your seed phrase in a physical format (e.g. write down on a paper).',
    'It is highly discouraged to store your seed phrase in any digital format (e.g. screenshot).',
    'Anyone with your seed phrase can steal your funds. DO NOT show it to anyone.',
  ];
  final checked = <int>{};
  late final words = widget.seed.trim().split(RegExp(r'\s+'));
  late final quizOrder = PreviewScope.of(context)?.choiceShuffle;
  late final choices = [
    for (final word in words)
      [
        word,
        ...(words.toSet().difference({
          word,
        }).toList()..shuffle(quizOrder)).take(3),
      ]..shuffle(quizOrder),
  ];
  final selected = <int, String>{};
  var step = _Step.warnings;
  bool busy = false;
  bool failed = false;

  Future<void> verify() async {
    final generation = _generation;
    final password = await showDialog<String>(
      context: context,
      builder: (_) => const BackupPassword(),
    );
    if (!mounted || password == null || _generation != generation) return;
    setState(() {
      busy = true;
      failed = false;
    });
    var verified = false;
    try {
      final result = await widget.backend.call('verifySeed', {
        'walletId': widget.walletId,
        'passphrase': password,
        'seed': [for (final i in words.asMap().keys) selected[i]!].join(' '),
      });
      verified = result['verified'] == true;
    } on Object {
      verified = false;
    }
    if (!mounted) return;
    setState(() {
      busy = false;
      failed = !verified;
      if (verified) {
        step = _Step.success;
        _locked = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_locked) {
      return PageList('Recovery phrase locked', [
        const Text('Enter the wallet passphrase to continue your backup.'),
        if (_unlockFailed) const Text('Could not unlock the recovery phrase.'),
        FilledButton(
          onPressed: busy ? null : _unlock,
          child: const Text('Unlock'),
        ),
      ]);
    }
    return switch (step) {
      _Step.warnings => PageList('Keep in mind', [
        for (final (i, text) in warnings.indexed)
          CheckboxListTile(
            key: ValueKey('warning-$i'),
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(text),
            value: checked.contains(i),
            onChanged: (v) => setState(() {
              if (v == true) {
                checked.add(i);
              } else {
                checked.remove(i);
              }
            }),
          ),
        FilledButton(
          onPressed: checked.length == warnings.length
              ? () => setState(() => step = _Step.write)
              : null,
          child: const GioLabel('View seed phrase'),
        ),
      ]),
      _Step.write => PageList('Write down seed phrase', [
        const GioLabel('Step 1/2'),
        Text('Write down all ${words.length} words in the correct order.'),
        Card(
          key: const ValueKey('recovery-phrase'),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: LayoutBuilder(
              builder: (context, box) => Wrap(
                runSpacing: 14,
                children: [
                  for (final (i, word) in words.indexed)
                    SizedBox(
                      width: box.maxWidth / (box.maxWidth < 360 ? 2 : 3),
                      child: Text('${i + 1}. $word'),
                    ),
                ],
              ),
            ),
          ),
        ),
        FilledButton(
          onPressed: () => setState(() => step = _Step.verify),
          child: Text('I have written down all ${words.length} words'),
        ),
      ]),
      _Step.verify => PageList('Verify Seed Phrase', [
        const GioLabel('Step 2/2'),
        const GioLabel('Select the correct phrases to verify.'),
        for (final (i, options) in choices.indexed)
          Card(
            key: ValueKey('word-$i'),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Text('${i + 1}.  '),
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      children: [
                        for (final option in options)
                          ChoiceChip(
                            label: Text(option),
                            selected: selected[i] == option,
                            onSelected: busy
                                ? null
                                : (_) => setState(() => selected[i] = option),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (failed)
          const Text(
            'Failed to verify. Check the passphrase and every word, then try again.',
            style: TextStyle(color: Colors.red),
          ),
        FilledButton(
          onPressed: busy || selected.length != words.length ? null : verify,
          child: const GioLabel('Verify'),
        ),
      ]),
      _Step.success => Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                const Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.check_circle,
                            color: Color(0xff41bf53),
                            size: 64,
                          ),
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
                ),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: widget.onDone,
                    child: const GioLabel('Back to Wallets'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    };
  }
}

class BackupPassword extends StatefulWidget {
  const BackupPassword({
    super.key,
    this.label = 'Spending password',
    this.title = 'Confirm to verify seed',
  });
  final String title, label;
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
    }
  }

  final controller = TextEditingController();
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: controller,
      autocorrect: false,
      enableSuggestions: false,
      obscureText: true,
      decoration: InputDecoration(labelText: widget.label),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const GioLabel('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (controller.text.isNotEmpty) {
            Navigator.pop(context, controller.text);
          }
        },
        child: const GioLabel('Confirm'),
      ),
    ],
  );
}
