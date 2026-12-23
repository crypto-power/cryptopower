import 'package:cryptopower_flutter/gio_features.dart';
import 'package:cryptopower_flutter/gio_settings.dart';
import 'package:flutter/material.dart';

class StakingPreview extends StatefulWidget {
  const StakingPreview({super.key});
  @override
  State<StakingPreview> createState() => _StakingPreviewState();
}

typedef TicketSettings = ({String provider, String account, String reserve});

class _StakingPreviewState extends State<StakingPreview> {
  TicketSettings? settings;

  Future<void> edit(BuildContext context) async {
    final result = await showDialog<TicketSettings>(
      context: context,
      builder: (_) => TicketDialog(initial: settings),
    );
    if (result != null && mounted) setState(() => settings = result);
  }

  @override
  Widget build(BuildContext context) => Staking(
    editTickets: () => edit(context),
    ticketSummary: settings == null
        ? 'Preview only'
        : '${settings!.provider} • ${settings!.account}\nBalance to maintain: ${settings!.reserve} DCR',
  );
}

class TicketDialog extends StatefulWidget {
  const TicketDialog({super.key, this.initial});
  final TicketSettings? initial;
  @override
  State<TicketDialog> createState() => _TicketDialogState();
}

class _TicketDialogState extends State<TicketDialog> {
  late String? provider = widget.initial?.provider;
  late String account = widget.initial?.account ?? 'Default';
  late String reserve = widget.initial?.reserve ?? '';
  bool review = false;

  @override
  Widget build(BuildContext context) {
    final valid = RegExp(r'^\d{1,8}(\.\d{1,8})?$').hasMatch(reserve);
    return AlertDialog(
      scrollable: true,
      title: Text(review ? 'Confirm purchase' : 'Auto ticket purchase'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Preview only. No tickets will be purchased.'),
            const SizedBox(height: 16),
            if (review) ...[
              valueRow('Wallet', 'Sample DCR'),
              valueRow('Account', account),
              Text('VSP: $provider'),
              Text('Balance to maintain: $reserve DCR'),
            ] else ...[
              DropdownButtonFormField<String>(
                initialValue: account,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Account'),
                items: [
                  for (final name in ['Default', 'Savings'])
                    DropdownMenuItem(value: name, child: Text(name)),
                ],
                onChanged: (value) => setState(() => account = value!),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: provider,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Select VSP'),
                items: [
                  for (final name in ['vsp1.example', 'vsp2.example'])
                    DropdownMenuItem(value: name, child: Text(name)),
                ],
                onChanged: (value) => setState(() => provider = value),
              ),
              const SizedBox(height: 16),
              TextFormField(
                initialValue: reserve,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Balance to maintain',
                  suffixText: 'DCR',
                  errorText: reserve.isEmpty || valid
                      ? null
                      : 'Enter up to 8 decimal places',
                ),
                onChanged: (value) => setState(() => reserve = value.trim()),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            if (review) {
              setState(() => review = false);
            } else {
              Navigator.pop(context);
            }
          },
          child: Text(review ? 'Back' : 'Cancel'),
        ),
        FilledButton(
          onPressed: provider == null || !valid
              ? null
              : () {
                  if (!review) {
                    setState(() => review = true);
                    return;
                  }
                  Navigator.pop(context, (
                    provider: provider!,
                    account: account,
                    reserve: reserve,
                  ));
                },
          child: Text(review ? 'Save preview' : 'Save'),
        ),
      ],
    );
  }
}
