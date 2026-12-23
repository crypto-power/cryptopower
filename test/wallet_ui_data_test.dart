import 'package:cryptopower_flutter/ui_session.dart';
import 'package:cryptopower_flutter/exchange_wallets.dart';
import 'package:cryptopower_flutter/main.dart' as wallet;
import 'package:cryptopower_flutter/gio_features.dart';
import 'package:cryptopower_flutter/gio_settings.dart';
import 'package:cryptopower_flutter/recovery_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fake_wallet_backend.dart';

class ReadOnlyWallet extends FakeWalletBackend {
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    calls.add(method);
    if (method == 'status') {
      return {
        'network': 'testnet',
        'startupSecuritySet': true,
        'wallets': [
          {
            'id': 11,
            'asset': 'DCR',
            'name': 'Primary',
            'opened': true,
            'watchOnly': false,
          },
          {
            'id': 12,
            'asset': 'LTC',
            'name': 'Reserve',
            'opened': true,
            'watchOnly': true,
          },
          {
            'id': 13,
            'asset': 'BTC',
            'name': 'Closed',
            'opened': false,
            'watchOnly': false,
          },
        ],
      };
    }
    expect(params['walletId'], 11);
    if (method == 'accounts') {
      return {
        'accounts': [
          {
            'name': 'Primary',
            'canSendReceive': true,
            'lockedByTickets': '7 DCR',
            'spendable': '3 DCR',
          },
          {
            'name': 'Reserve',
            'canSendReceive': true,
            'votingAuthority': '8 DCR',
          },
          {
            'name': 'Imported',
            'canSendReceive': false,
            'number': 2147483647,
            'importedKeyCount': 0,
            'total': '0.00000000 DCR',
          },
        ],
      };
    }
    if (method == 'transactions') {
      return {
        'transactions': [
          {'type': 'Ticket', 'hash': 'aaa', 'amount': '7 DCR'},
          {'type': 'Vote', 'hash': 'vvv'},
          {'type': 'Revocation', 'hash': 'rrr'},
          {'type': 'Mixed', 'hash': 'mmm'},
          {'type': 'Regular', 'hash': 'bbb', 'amount': '1 DCR'},
        ],
      };
    }
    throw StateError('Unexpected call $method');
  }
}

class PrivacyWallet extends FakeWalletBackend {
  bool privacy = true;
  Map<String, dynamic> get settings => {
    'privacy': privacy,
    'Governance API(s)': true,
    'exchange': 'none',
  };
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    calls.add(method);
    switch (method) {
      case 'settings':
        return settings;
      case 'status':
        return {'settings': settings, 'network': 'testnet'};
      case 'setPreference':
        expect(params, {'name': 'privacy', 'enabled': false});
        privacy = false;
        return settings;
      default:
        throw StateError(method);
    }
  }
}

void main() {
  testWidgets(
    'governance respects global privacy and refreshes after settings',
    (tester) async {
      final backend = PrivacyWallet();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: Governance(backend: backend, walletId: 11)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enable Governance API in settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Block external APIs'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Governance and network settings'), findsOneWidget);
      expect(backend.calls, [
        'settings',
        'status',
        'setPreference',
        'settings',
      ]);
    },
  );

  testWidgets('Server drafts validate locally and can be removed', (
    tester,
  ) async {
    final backend = ReadOnlyWallet();
    await tester.pumpWidget(MaterialApp(home: DexSetup(backend: backend)));
    await tester.tap(find.text('Select Server'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add server'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField),
      'https://user@example.org',
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a host with an optional port.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'example.org:1234');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('example.org:1234'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove server'));
    await tester.pumpAndSettle();
    expect(find.text('example.org:1234'), findsNothing);
    expect(backend.calls, isEmpty);
  });

  testWidgets('Manual estimates use exact decimal amounts and stay local', (
    tester,
  ) async {
    final backend = ReadOnlyWallet();
    final estimates = ValueNotifier<List<String>>([]);
    addTearDown(estimates.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Trade(backend: backend, estimates: estimates),
        ),
      ),
    );
    await tester.tap(find.text('Centralized Exchange'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Start Trading').last);
    await tester.tap(find.text('Start Trading').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '1,23456789');
    await tester.enterText(find.byType(TextFormField).last, '1e6');
    await tester.pumpAndSettle();
    expect(find.textContaining('Enter a positive amount'), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Save estimate'),
          )
          .onPressed,
      isNull,
    );
    await tester.enterText(find.byType(TextFormField).last, '0.5');
    await tester.pumpAndSettle();
    expect(find.text('Estimated amount · 0.61728394 LTC'), findsOneWidget);
    await tester.ensureVisible(find.text('Save estimate'));
    await tester.tap(find.text('Save estimate'));
    await tester.pumpAndSettle();
    expect(estimates.value.single, contains('0.61728394 LTC'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trade History'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Primary → Reserve'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete estimate'));
    await tester.pumpAndSettle();
    expect(estimates.value, isEmpty);
    expect(backend.calls, ['status']);
  });
  for (final (activity, hash) in [
    (wallet.WalletActivity.votes, 'vvv'),
    (wallet.WalletActivity.tickets, 'aaa'),
    (wallet.WalletActivity.revocations, 'rrr'),
    (wallet.WalletActivity.mixed, 'mmm'),
  ]) {
    testWidgets('Only ${activity.title} from the selected wallet are shown', (
      tester,
    ) async {
      final backend = ReadOnlyWallet();
      final history = wallet.TransactionHistoryScreen(
        backend: backend,
        walletId: 11,
        asset: 'DCR',
        activity: activity,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: activity == wallet.WalletActivity.votes
              ? Scaffold(
                  body: Governance(backend: backend, votes: history),
                )
              : activity == wallet.WalletActivity.mixed
              ? MixerIntro(backend: backend, walletId: 11, history: history)
              : history,
        ),
      );
      await tester.pumpAndSettle();
      if (activity == wallet.WalletActivity.votes) {
        await tester.tap(find.byTooltip('About governance'));
        await tester.pumpAndSettle();
      }
      if (activity == wallet.WalletActivity.votes ||
          activity == wallet.WalletActivity.mixed) {
        await tester.ensureVisible(find.text(activity.title));
        await tester.tap(find.text(activity.title));
        await tester.pumpAndSettle();
      }
      for (final id in ['aaa', 'bbb', 'vvv', 'rrr', 'mmm']) {
        expect(
          find.byKey(ValueKey('transaction-$id')),
          id == hash ? findsOneWidget : findsNothing,
        );
      }
      expect(backend.calls, ['transactions']);
    });
  }
  testWidgets(
    'Verify and Validate flag missing fields before contacting a wallet',
    (tester) async {
      final backend = ReadOnlyWallet();
      for (final tool in [MessageTool.validate, MessageTool.verify]) {
        await tester.pumpWidget(
          MaterialApp(
            home: MessagePage(
              tool,
              key: ValueKey(tool),
              backend: backend,
              walletId: 11,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(FilledButton).last);
        await tester.pumpAndSettle();
        expect(find.text('Address is required'), findsOneWidget);
        await tester.tap(find.byType(FilledButton).first);
        await tester.pumpAndSettle();
        expect(find.text('Address is required'), findsNothing);
      }
      expect(backend.calls, isEmpty);
    },
  );

  testWidgets('Exchange selects distinct open assets without a service call', (
    tester,
  ) async {
    final backend = ReadOnlyWallet();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ExchangeWallets(backend: backend)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Primary · DCR'), findsOneWidget);
    expect(find.text('Reserve · LTC'), findsOneWidget);
    expect(find.text('Closed · BTC'), findsNothing);
    expect(backend.calls, ['status']);
  });

  testWidgets(
    'Staking reads selected wallet balances and opens filtered history',
    (tester) async {
      final backend = ReadOnlyWallet();
      await tester.pumpWidget(
        MaterialApp(home: wallet.WalletStaking(backend: backend, walletId: 11)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Imported'), findsNothing);
      expect(find.text('7 DCR'), findsOneWidget);
      expect(find.text('8 DCR'), findsOneWidget);
      await tester.ensureVisible(find.text('Staking Transactions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Staking Transactions'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('transaction-aaa')), findsOneWidget);
      expect(find.byKey(const ValueKey('transaction-bbb')), findsNothing);
      expect(backend.calls, ['accounts', 'transactions']);
    },
  );
  testWidgets('Mixer lists eligible accounts without enabling submission', (
    tester,
  ) async {
    final backend = ReadOnlyWallet();
    await tester.pumpWidget(
      MaterialApp(home: WalletMixerAccounts(backend: backend, walletId: 11)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Primary'), findsOneWidget);
    expect(find.text('Reserve'), findsOneWidget);
    expect(find.text('Imported'), findsNothing);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    expect(backend.calls, ['accounts']);
  });
  testWidgets(
    'Settings uses reported network and startup protection in both themes',
    (tester) async {
      final backend = ReadOnlyWallet();
      await tester.pumpWidget(
        wallet.CryptopowerApp(
          backend: backend,
          home: AppSettings(backend: backend),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Testnet'), findsOneWidget);
      await tester.tap(find.byTooltip('Switch theme'));
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.text('Testnet'))).brightness,
        Brightness.dark,
      );
      await tester.scrollUntilVisible(
        find.text('Startup Password'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      final protection = tester.widget<GioSwitchTile>(
        find.widgetWithText(GioSwitchTile, 'Startup Password'),
      );
      expect(protection.value, isTrue);
      expect(protection.onChanged, isNull);
      expect(backend.calls, ['status']);
    },
  );
  testWidgets('Numbered entries preserve order and require every word', (
    tester,
  ) async {
    String? phrase;
    await tester.pumpWidget(
      MaterialApp(
        home: RecoveryEntry(asset: 'BTC', onContinue: (v) => phrase = v),
      ),
    );
    for (int i = 0; i < 12; i++) {
      final field = find.byKey(ValueKey('recovery-word-$i'));
      await tester.ensureVisible(field);
      await tester.enterText(field, 'example$i');
    }
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -800));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    expect(phrase, List.generate(12, (i) => 'example$i').join(' '));
  });
}
