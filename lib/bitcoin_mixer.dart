import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'branding.dart';
import 'backend/wallet_backend.dart';
import 'wallet_services.dart' show confirmAction, passwordFor;

class BitcoinMixerPage extends StatefulWidget {
  const BitcoinMixerPage(
    this.backend,
    this.id, {
    super.key,
    required this.hidden,
  });
  final WalletBackend backend;
  final int id;
  final bool hidden;
  @override
  State<BitcoinMixerPage> createState() => _BitcoinMixerPageState();
}

class _BitcoinMixerPageState extends State<BitcoinMixerPage> {
  Timer? timer;
  Map<String, dynamic>? data;
  bool busy = false, reading = false;
  String? error, address;
  int generation = 0;
  @override
  void initState() {
    super.initState();
    refresh();
    timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        refresh();
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> refresh() async {
    if (busy || reading) return;
    final epoch = generation;
    reading = true;
    try {
      final state = await widget.backend.call('bitcoinMixer', {
        'walletId': widget.id,
      });
      if (mounted && epoch == generation) {
        setState(() {
          data = state;
        });
      }
    } on Object catch (e) {
      if (mounted && epoch == generation) setState(() => error = e.toString());
    } finally {
      reading = false;
    }
  }

  Future<void> action(String method) async {
    if (busy) return;
    generation++;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final start = method == 'bitcoinMixerStart';
      final params = <String, Object?>{'walletId': widget.id};
      if (method != 'bitcoinMixerStop') {
        if (start) {
          final agreed = await confirmAction(
            context,
            'Start Bitcoin mixing?',
            'Mix eligible legacy inputs automatically on new blocks. The wallet stays unlocked until stopped. Simnet only. The target rate is 1 sat/vB. Small amounts left over may be paid as fees.',
          );
          if (!mounted || !agreed) return;
          params['enabled'] = true;
        }
        final pass = await passwordFor(
          context,
          start ? 'Unlock for mixing' : 'Prepare mixer accounts',
        );
        if (!mounted || pass == null) return;
        params['passphrase'] = pass;
      }
      final result = await widget.backend.call(method, params);
      if (mounted && result['address'] is String) {
        setState(() => address = result['address'] as String);
      }
    } on Object catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) {
        setState(() => busy = false);
        reading = false;
        await refresh();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = data?['active'] == true;
    final configured = data?['configured'] == true;
    final synced = data?['synced'] == true;
    return Scaffold(
      appBar: AppBar(title: const Text('Bitcoin mixer')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Simnet only · Experimental',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          const Text(
            'Use disposable test coins. This mixer uses separate legacy Bitcoin accounts. Your usual SegWit receive address does not fund the mixer. Mixed outputs are not available in the regular Send screen.',
          ),
          if (data == null && error == null) const LinearProgressIndicator(),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (data != null) ...[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (configured) ...[
                      for (final item in [
                        ('Unmixed', 'unmixedBalance'),
                        ('Mixed', 'mixedBalance'),
                      ])
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(item.$1),
                          subtitle: Text(
                            widget.hidden
                                ? '••••'
                                : data![item.$2] as String? ?? '—',
                          ),
                        ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(active ? 'Stop mixer' : 'Start mixer'),
                        value: active,
                        onChanged: busy || (!synced && !active)
                            ? null
                            : (v) => action(
                                v ? 'bitcoinMixerStart' : 'bitcoinMixerStop',
                              ),
                      ),
                      if (active) ...[
                        Text(data!['phase'] as String? ?? 'Running'),
                        Text(
                          'Keep $walletAppName open. Inputs in a round may be excluded from the available balance.',
                        ),
                      ],
                    ] else
                      const Text(
                        'Set up two dedicated accounts for mixed and unmixed coins. Setup does not move funds.',
                      ),
                    if (!synced)
                      const Text(
                        'Sync this wallet with a mixing-enabled Simnet peer first.',
                      ),
                    if (!active)
                      OutlinedButton(
                        onPressed: !synced || busy
                            ? null
                            : () => action('bitcoinMixerSetup'),
                        child: Text(
                          configured ? 'Show funding address' : 'Set up mixer',
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (address != null && !active)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('Unmixed · BTC Simnet'),
                      SelectableText(address!),
                      TextButton.icon(
                        onPressed: () =>
                            Clipboard.setData(ClipboardData(text: address!)),
                        icon: const Icon(Icons.copy),
                        label: const Text('Copy address'),
                      ),
                      const Text(
                        'Allow at least two confirmations. A round needs another participant with a matching denomination and a solver.',
                      ),
                    ],
                  ),
                ),
              ),
          ],
          TextButton.icon(
            onPressed: busy
                ? null
                : () {
                    setState(() => error = null);
                    refresh();
                  },
            icon: const Icon(Icons.refresh),
            label: const Text('Refresh'),
          ),
        ],
      ),
    );
  }
}
