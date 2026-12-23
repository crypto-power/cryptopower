import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Same fields as Gio's wallet export. Append each fetched page immediately so
/// old pages and their transaction metadata can be released before saving.
class TransactionCsv {
  final _csv = StringBuffer('Time,Hash,Type,Direction,Fee,Amount\r\n');
  int _count = 0;
  int get count => _count;

  static String _field(Object? value) {
    var text = value?.toString() ?? '';
    // Quoting alone does not prevent a spreadsheet interpreting a formula.
    if (RegExp(r'^\s*[=+@-]').hasMatch(text)) text = "'$text";
    if (text.contains(RegExp('[",\r\n]'))) {
      return '"${text.replaceAll('"', '""')}"';
    }
    return text;
  }

  void add(Map<String, dynamic> tx) {
    final time = DateTime.fromMillisecondsSinceEpoch(
      (tx['timestamp'] as int) * 1000,
      isUtc: true,
    );
    final direction = switch (tx['direction']) {
      0 => 'Sent',
      1 => 'Received',
      2 => 'Transferred',
      _ => tx['direction'],
    };
    final row = [
      time.toIso8601String(),
      tx['hash'],
      tx['type'],
      direction,
      tx['fee'],
      tx['amount'],
    ];
    _csv.write(row.map(_field).join(','));
    _csv.write('\r\n');
    _count++;
  }

  /// A null or empty path means that the user dismissed the save dialog.
  Future<bool> save() async => saveWithPicker(
    iosDocuments: Platform.isIOS
        ? await getApplicationDocumentsDirectory()
        : null,
  );

  @visibleForTesting
  Future<bool> saveWithPicker({Directory? iosDocuments}) async {
    final bytes = utf8.encode(_csv.toString());
    final timestamp = DateTime.now().microsecondsSinceEpoch;
    final fileName = 'transaction_export_$timestamp.csv';
    final mobile = Platform.isAndroid || iosDocuments != null;

    // file_picker on iOS creates a copy under Documents before it opens
    // the share sheet. Never let the plugin overwrite an existing file.
    final staging = iosDocuments == null
        ? null
        : File('${iosDocuments.path}/$fileName');
    if (staging != null &&
        await FileSystemEntity.type(staging.path, followLinks: false) !=
            FileSystemEntityType.notFound) {
      throw const FileSystemException('Export file already exists. Try again.');
    }

    String? selected;
    try {
      selected = await FilePicker.platform.saveFile(
        dialogTitle: 'Export transactions',
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: const ['csv'],
        bytes: mobile ? bytes : null,
      );
      if (selected == null || selected.isEmpty) return false;
      // Mobile providers write the bytes themselves. Desktop pickers return
      // the selected path, and Linux requires an explicit write.
      if (!mobile) await File(selected).writeAsBytes(bytes, flush: true);
      return true;
    } finally {
      if (staging != null) await _removeStagingCopy(staging, selected, bytes);
    }
  }

  static Future<void> _removeStagingCopy(
    File staging,
    String? selected,
    List<int> bytes,
  ) async {
    try {
      if (await FileSystemEntity.type(staging.path, followLinks: false) !=
          FileSystemEntityType.file) {
        return;
      }
      if (selected != null && selected.isNotEmpty) {
        // The user can choose this very file in Files. Handle alternate
        // paths to the same file before deleting anything.
        final destination = await File(selected).resolveSymbolicLinks();
        if (await FileSystemEntity.identical(staging.path, destination)) return;
      }
      if (await staging.length() == bytes.length &&
          listEquals(await staging.readAsBytes(), bytes)) {
        await staging.delete();
      }
    } on FileSystemException {
      // Preserve the file if iOS cannot establish the destination's identity.
    }
  }
}
