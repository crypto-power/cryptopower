import 'package:flutter/material.dart';
import 'gio_settings.dart';
import 'gio_shell.dart';
import 'gio_details.dart';
import 'ui_session.dart';

class DexWizard extends StatefulWidget {
  const DexWizard({super.key});
  @override
  State<DexWizard> createState() => _DexWizardState();
}

class _DexWizardState extends State<DexWizard> {
  final servers = ['dex.example'];
  String server = 'dex.example', strength = '1', account = 'Default';
  int step = 0;
  Future<void> add() async {
    String host = '';
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          scrollable: true,
          title: const Text('Add server'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  decoration: const InputDecoration(labelText: 'Server URL'),
                  onChanged: (v) => refresh(() => host = v.trim()),
                ),
                const SizedBox(height: 12),
                const TextField(
                  maxLines: 4,
                  decoration: InputDecoration(
                    labelText: 'Certificate (Optional)',
                  ),
                ),
                const Text('Preview only. No connection will be made.'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: host.isEmpty || host.contains(' ')
                  ? null
                  : () => Navigator.pop(ctx, host),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    if (value != null && mounted) {
      setState(() {
        if (!servers.contains(value)) servers.add(value);
        server = value;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = PreviewScope.of(context)!;
    return PageList('DCRDEX', [
      LinearProgressIndicator(value: (step + 1) / 4),
      const SizedBox(height: 16),
      if (step == 0) ...[
        gioImage('logo_dcrdex', 100),
        Text(
          'Welcome to DCR Decentralized Exchange!',
          style: Theme.of(context).textTheme.titleLarge,
          textAlign: TextAlign.center,
        ),
        const Text('Set Password', textAlign: TextAlign.center),
        for (final label in [
          'New Password',
          'Confirm Password',
          'Restoration Seed (optional)',
        ])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: TextFormField(
              readOnly: true,
              obscureText: true,
              initialValue: label.startsWith('Restoration') ? '' : 'example',
              decoration: InputDecoration(labelText: label),
            ),
          ),
        const Text('A sample password is filled in for this preview.'),
      ] else if (step == 1) ...[
        Group('Select Server', [
          Padding(
            padding: const EdgeInsets.all(12),
            child: picker(
              'Server',
              servers,
              server,
              (v) => setState(() => server = v),
            ),
          ),
          ListTile(
            title: const Text('Add server'),
            trailing: const Icon(Icons.add),
            onTap: add,
          ),
        ]),
        valueRow('Supported wallets', 'DCR, BTC'),
      ] else if (step == 2) ...[
        Text('Post Bond', style: Theme.of(context).textTheme.titleLarge),
        const Text('To trade, you need a minimum account tier of 1.'),
        picker(
          'Account',
          ['Default', 'Savings'],
          account,
          (v) => setState(() => account = v),
        ),
        picker(
          'Bond Strength',
          ['1', '2', '3'],
          strength,
          (v) => setState(() => strength = v),
        ),
        Group('Payment details', [
          valueRow('Current Tier', '0'),
          valueRow('New Tier', strength),
          valueRow('Currency', 'DCR'),
          valueRow('Total Cost', '$strength DCR'),
        ]),
      ] else ...[
        Group('Confirmation status', [
          valueRow('Server', server),
          valueRow('Tier', strength),
          valueRow('Confirmations', '2 / 2'),
        ]),
        const Text('Preview only. No bond was posted.'),
      ],
      const SizedBox(height: 16),
      if (step > 0 && step < 3)
        OutlinedButton(
          onPressed: () => setState(() => step--),
          child: const Text('Back'),
        ),
      FilledButton(
        onPressed: () async {
          if (step == 3) {
            session.set('server', server);
            Navigator.pushReplacement<void, void>(
              context,
              MaterialPageRoute(
                builder: (_) => DexMarket(server: server, pair: 'DCR/BTC'),
              ),
            );
            return;
          }
          if (step == 2 &&
              !await reviewPreview(
                context,
                'Post Bond',
                '$server\n$account · $strength DCR',
              )) {
            return;
          }
          if (mounted) setState(() => step++);
        },
        child: Text(
          step == 2
              ? 'Post Bond'
              : step == 3
              ? 'Start trading'
              : 'Next',
        ),
      ),
    ]);
  }
}

class ManualMixer extends StatefulWidget {
  const ManualMixer({
    super.key,
    this.accounts = const ['Mixed', 'Unmixed', 'Savings'],
  });
  final List<String> accounts;
  @override
  State<ManualMixer> createState() => _ManualMixerState();
}

class _ManualMixerState extends State<ManualMixer> {
  late String mixed = widget.accounts.first, unmixed = widget.accounts[1];
  @override
  Widget build(BuildContext context) {
    final accounts = widget.accounts;
    final available = PreviewScope.of(context) != null;
    return PageList('Manual Setup', [
      picker(
        'Mixed account',
        accounts,
        mixed,
        (v) => setState(() => mixed = v),
      ),
      picker(
        'Unmixed account',
        accounts,
        unmixed,
        (v) => setState(() => unmixed = v),
      ),
      Text(
        'Account Selection Warning',
        style: TextStyle(
          fontWeight: FontWeight.bold,
          color: Theme.of(context).colorScheme.error,
        ),
      ),
      const Text(
        'Make sure to select the corresponding accounts to the previous setup. Failing to do so could damage wallet privacy.',
      ),
      if (!available)
        const Text(
          'Mixing is unavailable. The selected accounts will not be changed.',
        ),
      if (mixed == unmixed) const Text('Select two different accounts.'),
      FilledButton(
        onPressed: !available || mixed == unmixed
            ? null
            : () => setupMixer(context, mixed, unmixed),
        child: const Text('Set up'),
      ),
    ]);
  }
}

Future<void> setupMixer(
  BuildContext context,
  String mixed,
  String unmixed,
) async {
  final session = PreviewScope.of(context)!;
  if (!await reviewPreview(
        context,
        'Set up mixer',
        'Mixed account  $mixed\nUnmixed account  $unmixed',
      ) ||
      !context.mounted) {
    return;
  }
  session.set('mixed', mixed);
  session.set('unmixed', unmixed);
  await openPage(
    context,
    AccountMixer(
      mixed: '0.75 DCR',
      unmixed: '0.25 DCR',
      progress: .75,
      mixedAccount: mixed,
      unmixedAccount: unmixed,
    ),
  );
}
