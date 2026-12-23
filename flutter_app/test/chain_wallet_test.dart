import 'package:cryptopower_flutter/chain_wallet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cryptopower_flutter/backend/wallet_backend.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'fake_wallet_backend.dart';

class _Backend extends FakeWalletBackend {
  bool testnet = false;
  bool legacy = false;
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    calls.add(method);
    if (method == 'status') {
      return {
        'wallets': [
          {'id': 9, 'asset': 'DCR', 'name': 'Savings'},
        ],
      };
    }
    expectSync(params['walletId'], 9);
    switch (method) {
      case 'changeWalletPassphrase':
        expectSync(params['oldPassphrase'], 'fixture-password');
        expectSync(params['newPassphrase'], 'device-key');
        return {};
      case 'chainAddress':
        if (params['passphrase'] == 'device-key') {
          throw const WalletBackendException('incorrect spending password');
        }
        if (legacy) {
          if (!params.containsKey('passphrase')) return {'needsUnlock': true};
          expectSync(params['passphrase'], 'fixture-password');
          legacy = false;
        } else {
          expectSync(params.containsKey('passphrase'), isFalse);
        }
        return {'address': 'fixture-address'};
      case 'chainBalance':
        return {'native': '1.5', 'usdt': '24'};
      case 'chainReview':
        expectSync(params['asset'], 'USDT');
        expectSync(params.containsKey('passphrase'), isFalse);
        return {
          'id': 'test-review',
          'testnet': testnet,
          'amount': params['amount'],
          'asset': 'USDT',
          'from': params['address'],
          'to': params['recipient'],
          'fee': 'test fee',
        };
      case 'chainSend':
        expectSync(params['reviewId'], 'test-review');
        expectSync(params['confirmMainnet'], !testnet);
        expectSync(params['passphrase'], 'fixture-password');
        return {'hash': 'fixture-hash', 'state': 'Submitted'};
      default:
        throw StateError(method);
    }
  }
}

void main() {
  for (final convert in [true, false]) {
    testWidgets('Face ID and legacy TRON password, switch = $convert', (
      t,
    ) async {
      const channel = MethodChannel(
        'com.dreacotdigital.cryptopower_flutter/wallet',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'passcode.status') {
          return {'configured': true, 'face': true, 'biometricName': 'Face ID'};
        }
        expectSync(call.method, 'passcode.face');
        return 'device-key';
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final backend = _Backend()..legacy = true;
      await t.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('Start'))),
      );
      final result = unlockChain(
        t.element(find.text('Start')),
        backend,
        9,
        'TRX',
        'Unlock',
        useDevice: true,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Use Face ID'));
      await t.pumpAndSettle();
      expect(find.text('Unlock TRON'), findsOneWidget);
      expect(
        t.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        false,
      );
      if (convert) {
        await t.tap(find.text('Switch Savings (DCR) to my wallet passcode'));
      }
      await t.enterText(find.byType(TextField), 'fixture-password');
      await t.tap(find.text('Confirm'));
      await t.pumpAndSettle();
      final unlocked = await result;
      expect(unlocked?.address, 'fixture-address');
      expect(unlocked?.pass, convert ? 'device-key' : 'fixture-password');
      expect(backend.calls, [
        'chainAddress',
        'status',
        'chainAddress',
        if (convert) 'changeWalletPassphrase',
      ]);
    });
  }

  testWidgets('Older profile asks only once when opened again', (tester) async {
    final backend = _Backend()..legacy = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChainEntry(
            backend: backend,
            profile: {'walletId': 9, 'name': 'Test', 'chain': 'TRX'},
            hidden: false,
          ),
        ),
      ),
    );
    await tester.tap(find.text('TRON · Test'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'fixture-password');
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('TRON · Test'));
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsOneWidget);
    expect(backend.calls, ['chainAddress', 'chainAddress', 'chainAddress']);
  });
  for (final chain in ['SOL', 'TRX']) {
    for (final network in ['testnet', 'mainnet']) {
      testWidgets(
        '$network $chain receives and reviews USDT before password approval',
        (tester) async {
          final backend = _Backend()..testnet = network == 'testnet';
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: ChainEntry(
                  backend: backend,
                  profile: {
                    'walletId': 9,
                    'name': 'Test',
                    'chain': chain,
                    'network': network,
                  },
                  hidden: false,
                ),
              ),
            ),
          );
          // Progress remains animated while the user reviews the transaction.
          Future<void> animate() async {
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 500));
            await tester.pump();
          }

          Future<void> tap(String title) async {
            final f = find.text(title).last;
            await tester.ensureVisible(f);
            await animate();
            await tester.tap(f);
            await animate();
          }

          Future<void> unlock() async {
            await tester.enterText(
              find.byType(TextField).last,
              'fixture-password',
            );
            await tap('Confirm');
          }

          final token = chain == 'SOL' ? 'USDT (SPL)' : 'USDT (TRC-20)';
          await tap(chain);
          expect(find.byType(QrImageView), findsOneWidget);
          expect(backend.calls, ['chainAddress']);
          await tap('Refresh balances');
          await tester.drag(find.byType(ListView).last, const Offset(0, 500));
          await animate();
          expect(find.text('24'), findsOneWidget);
          await tap('Send');
          await tester.tap(find.byType(DropdownButtonFormField<String>));
          await animate();
          await tap(token);
          await tester.enterText(find.byType(TextField).first, 'recipient');
          await tester.enterText(find.byType(TextField).last, '1.2');
          await tap('Review transfer');
          await tap('Cancel');
          expect(backend.calls, isNot(contains('chainSend')));
          await tap('Review transfer');
          await tap('Confirm');
          await unlock();
          expect(backend.calls.last, 'chainSend');
          expect(find.text('Submitted'), findsOneWidget);
        },
      );
    }
  }
}
