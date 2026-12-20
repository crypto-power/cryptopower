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
          {'name': 'Imported', 'canSendReceive': false},
        ],
      };
    }
    if (method == 'transactions') {
      return {
        'transactions': [
          {'type': 'Ticket', 'hash': 'aaa', 'amount': '7 DCR'},
          {'type': 'Regular', 'hash': 'bbb', 'amount': '1 DCR'},
        ],
      };
    }
    throw StateError('Unexpected call $method');
  }
}

void main() {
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
      final protection = tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, 'Startup Password'),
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
