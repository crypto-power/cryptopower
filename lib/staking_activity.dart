part of 'main.dart';

const _stakingTypes = [
  WalletActivity.tickets,
  WalletActivity.votes,
  WalletActivity.revocations,
];
bool _isStakingTransaction(Map<String, dynamic> tx) => _stakingTypes.any(
  (a) => a.types.contains(tx['type']?.toString().toLowerCase()),
);

/// Read-only staking data reported by the selected DCR wallet. A purchase
/// transaction by itself doesn't tell us whether a ticket is still live.
class WalletStaking extends StatefulWidget {
  const WalletStaking({
    super.key,
    required this.backend,
    required this.walletId,
  });
  final WalletBackend backend;
  final int walletId;
  @override
  State<WalletStaking> createState() => _WalletStakingState();
}

class _WalletStakingState extends State<WalletStaking> {
  late Future<Map<String, dynamic>> accounts = _loadAccounts();
  Future<Map<String, dynamic>> _loadAccounts() =>
      widget.backend.call('accounts', {'walletId': widget.walletId});
  @override
  Widget build(BuildContext context) => PageList('Staking', [
    FutureBuilder(
      future: accounts,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Column(
            children: [
              const Text('Could not load staking balances.'),
              OutlinedButton(
                onPressed: () => setState(() => accounts = _loadAccounts()),
                child: const Text('Try again'),
              ),
            ],
          );
        }
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final rows = (snapshot.data!['accounts'] as List)
            .cast<Map<String, dynamic>>()
            .where(
              (a) =>
                  a['number'] != 2147483647 ||
                  a['importedKeyCount'] != 0 ||
                  !RegExp(r'^0(?:\.0+)?(?: DCR)?$').hasMatch(a['total'] ?? ''),
            );
        if (rows.isEmpty) return const Text('No accounts');
        return Column(
          children: [
            for (final account in rows)
              Group(account['name'] as String? ?? 'Account', [
                for (final (name, key) in const [
                  ('Staked', 'lockedByTickets'),
                  ('Spendable', 'spendable'),
                  ('Voting authority', 'votingAuthority'),
                  ('Immature rewards', 'immatureReward'),
                  ('Immature stake generation', 'immatureStakeGeneration'),
                ])
                  if (account[key] case final String value)
                    valueRow(name, formatWalletAmount(value, 'DCR')),
              ]),
          ],
        );
      },
    ),
    Group('Staking Activities', [
      ListTile(
        title: const Text('Staking Transactions'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openPage(
          context,
          TransactionHistoryScreen(
            backend: widget.backend,
            walletId: widget.walletId,
            asset: 'DCR',
            initialStaking: true,
          ),
        ),
      ),
      for (final activity in _stakingTypes)
        ListTile(
          title: Text(activity.title),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => openPage(
            context,
            TransactionHistoryScreen(
              backend: widget.backend,
              walletId: widget.walletId,
              asset: 'DCR',
              activity: activity,
            ),
          ),
        ),
      ListTile(
        title: const Text('Purchase tickets'),
        subtitle: const Text('VSP and auto ticket purchase'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openPage(
          context,
          DecredServicePage(widget.backend, widget.walletId, 'staking'),
        ),
      ),
    ]),
  ]);
}
