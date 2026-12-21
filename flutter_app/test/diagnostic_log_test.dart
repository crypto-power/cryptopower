import 'dart:async';

import 'package:cryptopower_flutter/backend/wallet_backend.dart';
import 'package:cryptopower_flutter/gio_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _LogBackend implements WalletBackend {
  final calls = <(String, Map<String, Object?>)>[];
  bool expired = false;
  Completer<Map<String, dynamic>>? pending;

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    calls.add((method, params));
    final cursor = params['cursor'];
    if (cursor != null && expired) {
      throw const WalletBackendException('private-log-path');
    }
    if (cursor == null && pending != null) return pending!.future;
    return {
      if (method == 'walletLog') 'asset': 'BTC',
      'log': switch (cursor) {
        10 => 'Oldest',
        20 => 'Earlier',
        _ => 'Recent\nLatest',
      },
      if (cursor != 10) 'cursor': cursor == 20 ? 10 : 20,
    };
  }

  @override
  Future<Map<String, dynamic>> initialize(String network) =>
      throw UnimplementedError();
  @override
  Future<void> close() async {}
}

void main() {
  late _LogBackend backend;
  Future<void> show(WidgetTester t, {int? walletId}) async {
    backend = _LogBackend();
    await t.pumpWidget(
      MaterialApp(
        home: DiagnosticLogPage(backend: backend, walletId: walletId),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets('wallet scope and cursors stay attached while browsing rolls', (
    t,
  ) async {
    await show(t, walletId: 17);
    expect(find.text('All BTC wallets · Newest first'), findsOneWidget);
    expect(find.text('Latest\nRecent'), findsOneWidget);
    await tap(t, find.text('Older'));
    expect(find.text('Earlier'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
    expect(backend.calls.length, 2);
    await tap(t, find.text('Older entries'));
    expect(find.text('Oldest'), findsOneWidget);
    expect(find.text('Older'), findsNothing);
    await tap(t, find.text('Newer'));
    expect(find.text('Earlier'), findsOneWidget);
    await tap(t, find.byTooltip('Latest entries'));
    expect(find.text('Latest\nRecent'), findsOneWidget);
    expect(backend.calls.map((c) => c.$1).toSet(), {'walletLog'});
    expect(backend.calls.map((c) => c.$2), [
      {'walletId': 17},
      {'walletId': 17, 'cursor': 20},
      {'walletId': 17, 'cursor': 10},
      {'walletId': 17, 'cursor': 20},
      {'walletId': 17},
    ]);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('pausing and expired cursor retry keep backend error private', (
    t,
  ) async {
    await show(t);
    expect(backend.calls.single.$1, 'applicationLog');
    expect(backend.calls.single.$2, isEmpty);
    await tap(t, find.byTooltip('Pause live updates'));
    await t.pump(const Duration(seconds: 4));
    expect(backend.calls.length, 1);
    await tap(t, find.byTooltip('Resume live updates'));
    expect(backend.calls.length, 2);
    backend.expired = true;
    await tap(t, find.text('Older'));
    expect(find.textContaining('private-log-path'), findsNothing);
    expect(find.text('Retry latest'), findsOneWidget);
    await tap(t, find.text('Retry latest'));
    expect(backend.calls.last.$2, isEmpty);
    expect(find.text('Latest\nRecent'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('slow live refresh cannot replace an older page', (t) async {
    await show(t);
    backend.pending = Completer<Map<String, dynamic>>();
    await t.pump(const Duration(seconds: 2));
    await tap(t, find.text('Older'));
    backend.pending!.complete({'log': 'Outdated response'});
    await t.pumpAndSettle();
    expect(find.text('Earlier'), findsOneWidget);
    expect(find.text('Outdated response'), findsNothing);
    await t.pump(const Duration(seconds: 4));
    expect(backend.calls.length, 3);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
