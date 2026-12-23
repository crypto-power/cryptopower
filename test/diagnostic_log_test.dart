import 'dart:async';

import 'package:cryptopower_flutter/backend/wallet_backend.dart';
import 'package:cryptopower_flutter/diagnostic_log.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _privateDetail = 'private-log-path';
const _interval = Duration(seconds: 2);

/// The bridge returns a page in chronological order. A cursor points to the
/// previous page, while omitting it always requests the newest page.
class _LogBackend implements WalletBackend {
  _LogBackend(this.pages);

  final List<String> pages;
  final calls = <(String, Map<String, Object?>)>[];
  bool unavailable = false;
  int? failingCursor;
  Completer<Map<String, dynamic>>? pending;

  int get latestReads =>
      calls.where((call) => call.$2['cursor'] == null).length;

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    calls.add((method, {...params}));
    final cursor = params['cursor'] as int?;
    if (unavailable || (cursor != null && cursor == failingCursor)) {
      throw const WalletBackendException(_privateDetail);
    }
    if (cursor == null && pending != null) return pending!.future;
    final index = cursor == null ? pages.length - 1 : cursor ~/ 10 - 1;
    return {
      if (method == 'walletLog') 'asset': 'BTC',
      'log': pages[index],
      if (index > 0) 'cursor': index * 10,
    };
  }

  void expectScope(int? walletId) {
    expect(calls, isNotEmpty);
    for (final (method, params) in calls) {
      expect(method, walletId == null ? 'applicationLog' : 'walletLog');
      expect(params['walletId'], walletId);
    }
  }

  @override
  Future<Map<String, dynamic>> initialize(String network) =>
      throw UnimplementedError();
  @override
  Future<void> close() async {}
}

String _longPage(String prefix) =>
    List.generate(100, (i) => '[INF] $prefix $i').join('\n');

Future<void> _show(WidgetTester t, _LogBackend backend, {int? walletId}) async {
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await t.pumpWidget(
    MaterialApp(
      home: DiagnosticLogPage(backend: backend, walletId: walletId),
    ),
  );
  await t.pumpAndSettle();
}

List<String> _recordClipboard(WidgetTester t) {
  final writes = <String>[];
  final messenger = t.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      writes.add((call.arguments as Map)['text'] as String);
    }
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return writes;
}

// The log may use a reversed list or a normal list anchored to the bottom.
ScrollPosition _position(WidgetTester t) => t
    .stateList<ScrollableState>(find.byType(Scrollable))
    .map((s) => s.position)
    .firstWhere((p) => p.maxScrollExtent > p.minScrollExtent);

double _latest(ScrollPosition p) => p.axisDirection == AxisDirection.down
    ? p.maxScrollExtent
    : p.minScrollExtent;

void main() {
  testWidgets('short logs prefetch earlier pages and display oldest first', (
    t,
  ) async {
    final backend = _LogBackend([
      '[INF] First',
      '[INF] Second',
      '[INF] Third\n[INF] Fourth',
    ]);
    await _show(t, backend, walletId: 17);
    expect(find.text('Wallet log'), findsOneWidget);
    expect(backend.calls.map((c) => c.$2['cursor']), [null, 20, 10]);
    backend.expectScope(17);

    // Check screen order, independent of whether the ListView is reversed.
    final visible = [
      for (final element in find.byType(Text).evaluate())
        if ((element.widget as Text).data?.startsWith('[INF]') ?? false)
          (
            t.getTopLeft(find.byWidget(element.widget)).dy,
            (element.widget as Text).data!,
          ),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    expect(visible.map((e) => e.$2).join('\n'), backend.pages.join('\n'));
    expect(find.byTooltip('Copy'), findsOneWidget);
    expect(find.byTooltip('Pause live updates'), findsNothing);
    expect(find.byTooltip('Latest entries'), findsNothing);
    for (final label in ['Newest first', 'Older', 'Newer', 'expired']) {
      expect(find.textContaining(label), findsNothing);
    }
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'copy includes unseen archived pages and preserves repeated messages',
    (t) async {
      final writes = _recordClipboard(t);
      final backend = _LogBackend([
        '[INF] Oldest\n[INF] Repeated',
        '[INF] Repeated\n[WRN] Earlier',
        _longPage('Latest'),
      ]);
      await _show(t, backend, walletId: 51);
      expect(find.textContaining('Oldest'), findsNothing);
      await t.tap(find.byTooltip('Copy'));
      await t.pumpAndSettle();
      expect(writes, [backend.pages.join('\n')]);
      expect(find.text('Copied!'), findsOneWidget);
      backend.expectScope(51);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'scrolling fetches older pages and suspends live refresh until the reader returns to the bottom',
    (t) async {
      final backend = _LogBackend([_longPage('Earlier'), _longPage('Current')]);
      await _show(t, backend, walletId: 23);
      final position = _position(t);
      expect(position.pixels, closeTo(_latest(position), 2));
      final reads = backend.latestReads;
      position.jumpTo(
        position.axisDirection == AxisDirection.down
            ? position.minScrollExtent
            : position.maxScrollExtent,
      );
      await t.pumpAndSettle();
      expect(backend.calls.map((c) => c.$2['cursor']), contains(10));
      backend.pages.last += '\n[INF] Incoming record';
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(backend.latestReads, reads);
      expect(find.textContaining('Incoming record'), findsNothing);

      final scrolled = _position(t);
      scrolled.jumpTo(_latest(scrolled));
      await t.pumpAndSettle();
      await t.pump(_interval);
      await t.pumpAndSettle();
      expect(backend.latestReads, greaterThan(reads));
      expect(find.textContaining('Incoming record'), findsOneWidget);
      expect(_position(t).pixels, closeTo(_latest(_position(t)), 2));
      backend.expectScope(23);
      await t.pumpWidget(const SizedBox.shrink());
      final disposedCalls = backend.calls.length;
      await t.pump(const Duration(seconds: 5));
      expect(backend.calls, hasLength(disposedCalls));
    },
  );

  testWidgets('a slow live response cannot replace the page being read', (
    t,
  ) async {
    final backend = _LogBackend([_longPage('Current')]);
    await _show(t, backend, walletId: 42);
    final pending = Completer<Map<String, dynamic>>();
    backend.pending = pending;
    final initialReads = backend.latestReads;
    await t.pump(_interval);
    expect(backend.latestReads, initialReads + 1);
    final position = _position(t);
    position.jumpTo((position.maxScrollExtent + position.minScrollExtent) / 2);
    await t.pump();
    final anchor = position.pixels;
    pending.complete({'log': '[INF] Delayed response'});
    await t.pumpAndSettle();
    expect(find.textContaining('Delayed response'), findsNothing);
    expect(find.textContaining('Current'), findsOneWidget);
    expect(_position(t).pixels, closeTo(anchor, 2));
    backend.expectScope(42);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('updates stop in the background and resume in the foreground', (
    t,
  ) async {
    final backend = _LogBackend(['[INF] Startup']);
    await _show(t, backend);
    final reads = backend.latestReads;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    try {
      backend.pages.last += '\n[INF] Ready';
      await t.pump(const Duration(seconds: 5));
      expect(backend.latestReads, reads);
      expect(find.textContaining('Ready'), findsNothing);
    } finally {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    await t.pump(_interval);
    await t.pumpAndSettle();
    expect(find.textContaining('Ready'), findsOneWidget);
    backend.expectScope(null);
    await t.pumpWidget(const SizedBox.shrink());
  });

  for (final manual in [false, true]) {
    testWidgets(
      'initial app log failure stays private and recovers ${manual ? "on Retry" : "automatically"}',
      (t) async {
        final backend = _LogBackend(['[INF] Service started'])
          ..unavailable = true;
        await _show(t, backend);
        expect(find.text('Application log'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        expect(find.textContaining(_privateDetail), findsNothing);
        expect(find.textContaining('expired'), findsNothing);
        backend.unavailable = false;
        if (manual) {
          await t.tap(find.text('Retry'));
        } else {
          await t.pump(_interval);
        }
        await t.pumpAndSettle();
        expect(find.textContaining('Service started'), findsOneWidget);
        expect(find.text('Retry'), findsNothing);
        backend.expectScope(null);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'a temporary refresh error retains the last log and retries at the next interval',
    (t) async {
      final backend = _LogBackend(['[INF] Started']);
      await _show(t, backend);
      final reads = backend.latestReads;
      backend.unavailable = true;
      await t.pump(_interval);
      await t.pumpAndSettle();
      expect(backend.latestReads, reads + 1);
      expect(find.textContaining(_privateDetail), findsNothing);
      expect(find.textContaining('Started'), findsOneWidget);
      backend.unavailable = false;
      backend.pages.last += '\n[INF] Connected';
      await t.pump(_interval);
      await t.pumpAndSettle();
      expect(backend.latestReads, reads + 2);
      expect(find.textContaining('Connected'), findsOneWidget);
      expect(find.textContaining('Started'), findsOneWidget);
      backend.expectScope(null);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'failure reading an archived page never copies partial data or leaks the error',
    (t) async {
      final writes = _recordClipboard(t);
      final backend = _LogBackend(['[INF] Older data', _longPage('Recent')]);
      await _show(t, backend, walletId: 31);
      backend.failingCursor = 10;
      await t.tap(find.byTooltip('Copy'));
      await t.pumpAndSettle();
      expect(writes, isEmpty);
      expect(find.text('Copied!'), findsNothing);
      expect(find.textContaining(_privateDetail), findsNothing);
      backend.expectScope(31);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
