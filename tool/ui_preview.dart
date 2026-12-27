// Run with flutter run -t tool/ui_preview.dart. No native wallet is opened.
import 'package:cryptopower_flutter/gio_details.dart';
import 'package:cryptopower_flutter/gio_features.dart';
import 'package:cryptopower_flutter/gio_settings.dart';
import 'package:cryptopower_flutter/main.dart' as wallet;
import 'package:cryptopower_flutter/wallet_screens.dart';
import 'package:flutter/material.dart';
import '../test/fake_wallet_backend.dart';
import 'staking_preview.dart';
import 'package:cryptopower_flutter/gio_preferences.dart';
import 'package:cryptopower_flutter/governance_views.dart';
import 'package:cryptopower_flutter/trade_views.dart';
import 'package:cryptopower_flutter/ui_session.dart';

void main() => runApp(const Preview());

class Preview extends StatefulWidget {
  const Preview({super.key});
  @override
  State<Preview> createState() => _PreviewState();
}

class _PreviewState extends State<Preview> {
  final backend = FakeWalletBackend();

  final session = UiSession(staking: const StakingPreview());
  @override
  void dispose() {
    session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PreviewScope(
    session: session,
    child: wallet.CryptopowerApp(
      backend: backend,

      home: Builder(
        builder: (context) {
          final dark = Theme.of(context).brightness == Brightness.dark;
          final routes = <String, Widget>{
            'Onboarding': wallet.OnboardingScreen(backend: backend),
            'Wallet overview': wallet.WalletHomeScreen(
              quotes: const {
                'DCR': (price: r'$15.00', change: '+2.0%'),
                'BTC': (price: r'$65,000', change: '-0.7%'),
                'LTC': (price: r'$72.00', change: '+1.2%'),
              },
              backend: backend,
              walletId: 42,
              name: 'Sample DCR',
              asset: 'DCR',
            ),
            'Add wallet': wallet.WalletSelectionScreen(backend: backend),
            'Migrate wallet': const MigrationPage(['Sample DCR']),
            'Accounts': AccountsScreen(
              backend: backend,
              walletId: 42,
              asset: 'DCR',
              watchOnly: false,
            ),
            'Send': SendScreen(backend: backend, walletId: 42, asset: 'DCR'),
            'Coin selection': const CoinSelection(
              outputs: [
                (
                  account: 'Default',
                  address: 'Example output 1',
                  amount: '0.25 DCR',
                  confirmations: 12,
                  date: '2026-06-01',
                ),
                (
                  account: 'Savings',
                  address: 'Example output 2',
                  amount: '0.50 DCR',
                  confirmations: 24,
                  date: '2026-05-28',
                ),
              ],
            ),
            'Receive': ReceiveScreen(
              backend: backend,
              walletId: 42,
              asset: 'DCR',
            ),
            'Transactions': wallet.TransactionHistoryScreen(
              backend: backend,
              walletId: 42,
              asset: 'DCR',
            ),
            'Wallet settings': WalletSettingsScreen(
              backend: backend,
              walletId: 42,
              name: 'Sample DCR',
              asset: 'DCR',
              watchOnly: false,
            ),
            'StakeShuffle': const MixerIntro(),
            'Mixer': const AccountMixer(
              mixed: '0.75 DCR',
              unmixed: '0.25 DCR',
              progress: 0.75,
              mixedAccount: 'Mixed',
              unmixedAccount: 'Unmixed',
            ),
            'Staking': const StakingPreview(),
            'Governance': const Scaffold(
              body: SafeArea(child: GovernanceTabs()),
            ),
            'Proposal details': const ProposalDetails(
              title: 'Example proposal',
              version: '1',
              published: 'Today',
              token: 'example',
              yes: 75,
              no: 25,
              quorum: '20%',
              discussions: 1,
            ),
            'Trade': Scaffold(
              appBar: AppBar(title: const Text('Trade')),
              body: const SafeArea(child: Trade()),
            ),
            'Centralized Exchange': const ExchangeOrder(),
            'Trade History': Scaffold(
              appBar: AppBar(title: const Text('Trade History')),
              body: const TradeHistory(),
            ),
            'DCRDEX market': const DexMarket(
              server: 'Example',
              pair: 'DCR/BTC',
            ),
            'Order details': const OrderDetails(
              sending: '1 DCR',
              receiving: '0.1 LTC',
              status: 'Pending',
              expires: '10m',
            ),
            'Settings': const AppSettings(),
            'Application log': const LogPage(
              log: '[INF] Preview wallet opened',
            ),
          };
          return Scaffold(
            appBar: AppBar(
              title: const Text('Dreacot Wallet UI'),
              actions: [
                IconButton(
                  tooltip: 'Switch theme',
                  icon: Icon(dark ? Icons.light_mode : Icons.dark_mode),
                  onPressed: () =>
                      DisplayPreferences.of(context)?.setDark(!dark),
                ),
              ],
            ),
            body: SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'Sample data only. Do not enter real recovery words or passwords.',
                  ),
                  Group('Screens', [
                    for (final route in routes.entries)
                      link(context, route.key, route.value),
                  ]),
                  Group('Dialogs', [
                    for (final entry in <String, Widget>{
                      'Consensus vote': const BallotDialog(
                        'Treasury policy changes',
                        Ballot.consensus,
                      ),

                      'Order scheduler': const ExchangePreferences(
                        schedule: true,
                      ),
                      'Auto ticket purchase': const TicketDialog(),
                    }.entries)
                      ListTile(
                        title: Text(entry.key),
                        onTap: () => showDialog<void>(
                          context: context,
                          builder: (_) => entry.value,
                        ),
                      ),
                  ]),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}
