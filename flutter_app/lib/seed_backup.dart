import 'gio_preferences.dart';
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

class _SeedBackupState extends State<SeedBackupScreen> {
  static const warnings = [
    'The seed phrase is EXTREMELY IMPORTANT.',
    'Your seed phrase is the only way to restore your wallet.',
    'It is recommended to store your seed phrase in a physical format (e.g. write down on a paper).',
    'It is highly discouraged to store your seed phrase in any digital format (e.g. screenshot).',
    'Anyone with your seed phrase can steal your funds. DO NOT show it to anyone.',
  ];
  final checked = <int>{};
  late final words = widget.seed.trim().split(RegExp(r'\s+'));
  late final choices = [
    for (final word in words)
      [
        word,
        ...(words.toSet().difference({word}).toList()..shuffle()).take(3),
      ]..shuffle(),
  ];
  final selected = <int, String>{};
  var step = _Step.warnings;
  bool busy = false;
  bool failed = false;

  Future<void> verify() async {
    final password = await showDialog<String>(
      context: context,
      builder: (_) => const BackupPassword(),
    );
    if (!mounted || password == null) return;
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
      if (verified) step = _Step.success;
    });
  }

  @override
  Widget build(BuildContext context) {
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
                            style: TextStyle(
                              fontSize: 22,
                              color: Color(0xff091440),
                            ),
                            textAlign: TextAlign.center,
                          ),
                          SizedBox(height: 16),
                          Text(
                            'Be sure to store your seed phrase backup in a secure location.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 16,
                              color: Color(0xff3d5873),
                            ),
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
  const BackupPassword({super.key, this.title = 'Confirm to verify seed'});
  final String title;
  @override
  State<BackupPassword> createState() => _BackupPasswordState();
}

class _BackupPasswordState extends State<BackupPassword> {
  final controller = TextEditingController();
  @override
  void dispose() {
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
      decoration: const InputDecoration(labelText: 'Spending password'),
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
