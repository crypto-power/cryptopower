import 'dart:io';
import 'dart:typed_data';

import 'package:cryptopower_flutter/main.dart' show TransactionHistoryScreen;
import 'package:cryptopower_flutter/transaction_export.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_wallet_backend.dart';

class _Chooser extends FilePicker {
  String? path;
  int saves = 0;
  Future<String?> Function(String fileName, Uint8List? bytes)? onSave;

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    saves++;
    expect(fileName, matches(RegExp(r'^transaction_export_\d+\.csv$')));
    expect(allowedExtensions, ['csv']);
    if (onSave != null) return onSave!(fileName!, bytes);
    return path;
  }
}

const _row = {
  'timestamp': 0,
  'type': 'Regular',
  'hash': 'abc',
  'direction': 0,
  'amount': '0.01020304 BTC',
  'fee': '0.00000001 BTC',
};

class _History extends FakeWalletBackend {
  final offsets = <(int, int)>[];
  bool fail = false;

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    if (method != 'transactions' || params['limit'] != 100) {
      return super.call(method, params);
    }
    final offset = params['offset'] as int;
    offsets.add((params['walletId'] as int, offset));
    if (fail && offset > 0) throw StateError('Could not read page');
    return {
      'transactions': [
        for (int i = 0; i < (offset == 0 ? 100 : 1); i++)
          {..._row, 'hash': 'tx-${offset + i}'},
      ],
      'hasMore': offset == 0,
    };
  }
}

class _DcrExport extends FakeWalletBackend {
  final categories = <bool>[];
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    if (method != 'transactions' || params['limit'] != 100) {
      return super.call(method, params);
    }
    final staking = params['staking'] == true;
    categories.add(staking);
    return {
      'transactions': [
        {..._row, 'amount': '0.1 DCR', 'fee': '0.01 DCR'},
        if (staking)
          {
            ..._row,
            'hash': 'stake',
            'type': 'Ticket',
            'amount': '0.2 DCR',
            'fee': '0.02 DCR',
          },
      ],
      'hasMore': false,
    };
  }
}

void main() {
  late _Chooser picker;
  setUp(() {
    picker = _Chooser();
    FilePicker.platform = picker;
  });

  test(
    'writes a real CSV with all six Gio columns and quotes unsafe fields',
    () async {
      final directory = Directory.systemTemp.createTempSync('wallet-csv-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final file = File('${directory.path}/transactions.csv');
      picker.path = file.path;
      final csv = TransactionCsv()
        ..add(_row)
        ..add({
          ..._row,
          'hash': '=fixture',
          'type': 'A,"B"\nC',
          'direction': 1,
        });
      expect(await csv.save(), isTrue);
      expect(
        await file.readAsString(),
        'Time,Hash,Type,Direction,Fee,Amount\r\n'
        '1970-01-01T00:00:00.000Z,abc,Regular,Sent,0.00000001 BTC,0.01020304 BTC\r\n'
        '1970-01-01T00:00:00.000Z,\'=fixture,"A,""B""\nC",Received,0.00000001 BTC,0.01020304 BTC\r\n',
      );
      picker.path = directory.path;
      await expectLater(csv.save(), throwsA(isA<FileSystemException>()));
      picker.path = null;
      expect(await csv.save(), isFalse);
    },
  );

  for (final outcome in [
    'saved',
    'cancelled',
    'same file',
    'changed',
    'error',
  ]) {
    test(
      'iOS export preserves user data and cleans its own copy on $outcome',
      () async {
        final directory = Directory.systemTemp.createTempSync('wallet-ios-');
        addTearDown(() => directory.deleteSync(recursive: true));
        final original = File('${directory.path}/transaction_export_0.csv')
          ..writeAsStringSync('existing file');
        final destination = File('${directory.path}/chosen.csv');
        late File staging;
        picker.onSave = (name, bytes) async {
          staging = File('${directory.path}/$name');
          await staging.writeAsBytes(bytes!);
          switch (outcome) {
            case 'saved':
              await staging.copy(destination.path);
              return destination.path;
            case 'same file':
              return '${directory.path}/./$name';
            case 'changed':
              await staging.writeAsString('unrelated data');
              return null;
            case 'error':
              throw const FileSystemException('Fixture error');
            default:
              return null;
          }
        };
        final csv = TransactionCsv()..add(_row);
        final result = csv.saveWithPicker(iosDocuments: directory);
        if (outcome == 'error') {
          await expectLater(result, throwsA(isA<FileSystemException>()));
        } else {
          expect(await result, outcome == 'saved' || outcome == 'same file');
        }
        expect(await original.readAsString(), 'existing file');
        if (outcome == 'saved') {
          expect(
            await destination.readAsString(),
            contains('abc,Regular,Sent'),
          );
        }
        if (outcome == 'same file') {
          expect(await staging.readAsString(), contains('abc,Regular,Sent'));
        } else if (outcome == 'changed') {
          expect(await staging.readAsString(), 'unrelated data');
        } else {
          expect(await staging.exists(), isFalse);
        }
      },
    );
  }

  testWidgets('DCR export includes both categories without repeated hashes', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('wallet-history-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/history.csv');
    picker.path = file.path;
    final backend = _DcrExport();
    await tester.pumpWidget(
      MaterialApp(
        home: TransactionHistoryScreen(
          backend: backend,
          walletId: 1,
          asset: 'DCR',
          initialStaking: true,
          wallets: const [
            {'id': 1, 'name': 'Decred', 'asset': 'DCR', 'opened': true},
            {'id': 2, 'name': 'Bitcoin', 'asset': 'BTC', 'opened': true},
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Filter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export transactions'));
    await tester.pumpAndSettle();
    expect(find.textContaining('history of Decred'), findsOneWidget);
    await tester.tap(find.text('Export'));
    await tester.pump();
    expect(backend.categories, [false, true]);
    // The picker is a stub, but the desktop file write uses real I/O.
    final saved = find.text('Saved 2 transactions to CSV.');
    for (
      var attempt = 0;
      attempt < 100 && saved.evaluate().isEmpty;
      attempt++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(saved, findsOneWidget);
    final rows = file.readAsLinesSync();
    expect(rows, hasLength(3));
    expect(rows[1], contains(',abc,Regular,'));
    expect(rows[2], contains(',stake,Ticket,'));
  });

  for (final fail in [true, false]) {
    testWidgets(
      'selected wallet fetches every page before saving, failure $fail',
      (tester) async {
        final backend = _History()..fail = fail;
        await tester.pumpWidget(
          MaterialApp(
            home: TransactionHistoryScreen(
              backend: backend,
              walletId: 1,
              asset: 'BTC',
              wallets: const [
                {'id': 1, 'name': 'Primary', 'asset': 'BTC', 'synced': true},
                {'id': 2, 'name': 'Savings', 'asset': 'LTC', 'synced': true},
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('transaction-wallet')));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(PopupMenuItem<int>, 'Savings'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Filter'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Export transactions'));
        await tester.pumpAndSettle();
        expect(find.textContaining('history of Savings'), findsOneWidget);
        expect(picker.saves, 0);
        await tester.tap(find.text('Export'));
        await tester.pumpAndSettle();
        expect(backend.offsets, [(2, 0), (2, 100)]);
        expect(picker.saves, fail ? 0 : 1);
        expect(
          find.textContaining('Could not export'),
          fail ? findsOneWidget : findsNothing,
        );
        expect(find.textContaining('Saved'), findsNothing);
      },
    );
  }
}
