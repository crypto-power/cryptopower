import 'package:cryptopower_flutter/wallet_services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_wallet_backend.dart';

class _MixerBackend extends FakeWalletBackend {
  bool active = false, ready = true;
  int mixed = 1;
  Map<String, Object?>? submitted;
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    expect(params['walletId'], 42);
    calls.add(method);
    if (method == 'mixer') {
      return {
        'configured': true,
        'active': active,
        'synced': true,
        'canReassign': !active,
        'ready': ready,
        'accounts': [
          {'number': 0, 'name': 'default'},
          {'number': 1, 'name': 'Private'},
          {'number': 2, 'name': 'Change'},
          {'number': 3, 'name': 'New account'},
        ],
        'mixed': mixed,
        'unmixed': 2,
        'walletBalance': '125 DCR',
        'mixedBalance': '3 DCR',
        'unmixedBalance': '1 DCR',
        'progress': .75,
      };
    }
    if (method == 'mixerSetup') {
      submitted = params;
      mixed = params['account'] as int;
      return {};
    }
    throw StateError(method);
  }
}

void main() {
  Future<_MixerBackend> open(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final backend = _MixerBackend();
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: DecredServicePage(backend, 42, 'mixer')),
    );
    await tester.pumpAndSettle();
    return backend;
  }

  testWidgets(
    'Mixer shows selected account share and refreshes activity without starting',
    (tester) async {
      final backend = await open(tester);
      for (final text in [
        '125 DCR',
        '3 DCR',
        '1 DCR',
        '75% mixed',
        'Ready to mix',
      ]) {
        expect(find.text(text), findsOneWidget);
      }
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        .75,
      );
      backend.active = true;
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      expect(find.text('Stop mixer'), findsOneWidget);
      expect(find.text('Change mixer accounts'), findsNothing);
      backend.active = false;
      backend.ready = false;
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      expect(find.text('No mixable outputs'), findsOneWidget);
      expect(
        tester
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, 'Start mixer'),
            )
            .onChanged,
        isNull,
      );
      expect(backend.calls.every((m) => m == 'mixer'), isTrue);
    },
  );

  testWidgets('Mixer account changes require explicit review and password', (
    tester,
  ) async {
    final backend = await open(tester);
    Future<void> tap(String text) async {
      final finder = find.text(text).last;
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
    }

    await tap('Settings');
    await tap('Change mixer accounts');
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Review'))
          .onPressed,
      isNull,
    );
    await tap('Private');
    expect(find.text('default'), findsNothing);
    await tap('New account');
    await tap('Review');
    expect(
      find.textContaining('Spending unmixed funds will be turned off.'),
      findsOneWidget,
    );
    expect(backend.submitted, isNull);
    await tap('Confirm');
    expect(backend.submitted, isNull);
    await tester.enterText(find.byType(TextField), 'fake');
    await tap('Confirm');
    expect(backend.submitted, {
      'walletId': 42,
      'choice': 'reassign',
      'value': '1/2',
      'account': 3,
      'other': 2,
      'passphrase': 'fake',
    });
    expect(find.text('New account'), findsOneWidget);
    expect(backend.calls, ['mixer', 'mixerSetup', 'mixer']);
  });
}
