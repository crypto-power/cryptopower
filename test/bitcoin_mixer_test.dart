import 'package:cryptopower_flutter/bitcoin_mixer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fake_wallet_backend.dart';

class _BitcoinBackend extends FakeWalletBackend {
  bool active = false;
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    expect(params['walletId'], 7);
    calls.add(method);
    switch (method) {
      case 'bitcoinMixer':
        return {
          'configured': true,
          'synced': true,
          'active': active,
          'phase': 'Waiting for a block',
          'unmixedBalance': '0.01100000 BTC',
          'mixedBalance': '0 BTC',
        };
      case 'bitcoinMixerStart':
        expect(params['enabled'], true);
        expect(params['passphrase'], 'test password');
        active = true;
        return {};
      case 'bitcoinMixerStop':
        expect(params.containsKey('passphrase'), false);
        active = false;
        return {};
      default:
        throw StateError(method);
    }
  }
}

void main() {
  testWidgets(
    'Bitcoin mixer requires confirmation and password, stop requires neither',
    (tester) async {
      final api = _BitcoinBackend();
      await tester.pumpWidget(
        MaterialApp(home: BitcoinMixerPage(api, 7, hidden: false)),
      );
      await tester.pumpAndSettle();
      expect(find.text('0.01100000 BTC'), findsOneWidget);
      Future<void> tap(String label) async {
        final target = find.text(label).last;
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap('Start mixer');
      await tap('Cancel');
      expect(api.calls, isNot(contains('bitcoinMixerStart')));
      await tap('Start mixer');
      await tap('Confirm');
      expect(api.active, false);
      await tester.enterText(find.byType(TextField), 'test password');
      await tap('Confirm');
      expect(find.text('Waiting for a block'), findsOneWidget);
      await tap('Stop mixer');
      expect(api.active, false);
      expect(api.calls.where((m) => m == 'bitcoinMixerStart').length, 1);
    },
  );
  testWidgets('Bitcoin mixer respects hidden balances', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: BitcoinMixerPage(_BitcoinBackend(), 7, hidden: true)),
    );
    await tester.pumpAndSettle();
    expect(find.text('0.01100000 BTC'), findsNothing);
    expect(find.text('••••'), findsNWidgets(2));
  });
}
