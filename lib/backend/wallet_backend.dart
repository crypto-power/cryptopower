import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract interface class WalletBackend {
  Future<Map<String, dynamic>> initialize(String network);
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]);
  Future<void> close();

  factory WalletBackend.platform() {
    if (Platform.isAndroid || Platform.isIOS) {
      return _MobileWalletBackend();
    }
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      return DesktopWalletBackend();
    }
    return _UnsupportedWalletBackend();
  }
}

class WalletBackendException implements Exception {
  const WalletBackendException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// System permission is independent of the wallet preference. A declined
/// prompt still allows the foreground transaction indicator.
extension TransactionAlerts on WalletBackend {
  Future<bool> systemAlerts({bool request = false}) async {
    if (this is! _MobileWalletBackend) return true;
    try {
      return await _MobileWalletBackend._channel.invokeMethod<bool>(
            request ? 'requestTransactionAlerts' : 'transactionAlertsAllowed',
          ) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

Future<bool?> backgroundSyncEnabled([bool? enabled]) => _MobileWalletBackend
    ._channel
    .invokeMethod<bool>('backgroundSyncEnabled', enabled);

Future<String?> backgroundSyncStatus(int id) async {
  try {
    return await _MobileWalletBackend._channel.invokeMethod<String>(
      'backgroundSyncStatus',
      id,
    );
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}

class _MobileWalletBackend implements WalletBackend {
  static const _channel = MethodChannel(
    'com.dreacotdigital.cryptopower_flutter/wallet',
  );
  bool _initialized = false;
  int _nextID = 0;

  @override
  Future<Map<String, dynamic>> initialize(String network) async {
    await _channel.invokeMethod<void>('initialize', network);
    _initialized = true;
    return call('status');
  }

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    if (!_initialized && method != 'initialize') {
      throw const WalletBackendException('Wallet backend is not initialized.');
    }
    final response = await _channel.invokeMethod<String>(
      'call',
      jsonEncode({
        'version': 1,
        'id': (++_nextID).toString(),
        'method': method,
        'params': params,
      }),
    );
    if (response == null) {
      throw const WalletBackendException(
        'Wallet backend returned no response.',
      );
    }
    final data = _decodeResponse(response);
    if (Platform.isIOS &&
        (method == 'walletActivity' || method == 'resumeSync') &&
        (data['syncing'] == true || data['rescanning'] == true) &&
        params['walletId'] is int) {
      return {
        ...data,
        'backgroundSync': await backgroundSyncStatus(params['walletId'] as int),
      };
    }
    return data;
  }

  @override
  Future<void> close() async {
    if (!_initialized) return;
    await _channel.invokeMethod<void>('close');
    _initialized = false;
  }
}

class DesktopWalletBackend implements WalletBackend {
  DesktopWalletBackend({this.executablePath, this.dataDirectory});

  final String? executablePath;
  final String? dataDirectory;

  Process? _process;
  StreamSubscription<String>? _stdoutSubscription;
  StreamSubscription<String>? _stderrSubscription;
  final Map<String, Completer<Map<String, dynamic>>> _pending = {};
  int _nextID = 0;
  bool _closing = false;

  @override
  Future<Map<String, dynamic>> initialize(String network) async {
    if (_process != null) {
      throw const WalletBackendException(
        'Wallet backend is already initialized.',
      );
    }

    final executableDirectory = File(Platform.resolvedExecutable).parent.path;
    final executableName = Platform.isWindows
        ? 'backend\\cryptopower-flutter-bridge.exe'
        : 'cryptopower-flutter-bridge';
    final bridgePath =
        executablePath ??
        '$executableDirectory${Platform.pathSeparator}$executableName';
    final arguments = ['--network=$network'];
    if (dataDirectory != null) {
      arguments.add('--data-dir=$dataDirectory');
    }
    try {
      _process = await Process.start(
        bridgePath,
        arguments,
        mode: ProcessStartMode.normal,
        runInShell: false,
      );
    } on ProcessException catch (error) {
      throw WalletBackendException(
        'Could not start wallet backend at $bridgePath: ${error.message}',
      );
    }

    _stdoutSubscription = _process!.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_handleResponse, onError: _failPending);
    _stderrSubscription = _process!.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((_) {});
    unawaited(_process!.exitCode.then(_handleExit));
    return call('status');
  }

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    final process = _process;
    if (process == null || _closing) {
      throw const WalletBackendException('Wallet backend is not running.');
    }

    final id = '${_nextID++}';
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;
    try {
      process.stdin.writeln(
        jsonEncode({
          'version': 1,
          'id': id,
          'method': method,
          'params': params,
        }),
      );
      await process.stdin.flush();
    } on Exception catch (error) {
      _pending.remove(id);
      throw WalletBackendException(
        'Could not send request to wallet backend: $error',
      );
    }
    return completer.future;
  }

  @override
  Future<void> close() async {
    if (_process == null || _closing) return;
    _closing = true;
    try {
      final id = '${_nextID++}';
      final completer = Completer<Map<String, dynamic>>();
      _pending[id] = completer;
      _process!.stdin.writeln(
        jsonEncode({
          'version': 1,
          'id': id,
          'method': 'close',
          'params': const {},
        }),
      );
      await _process!.stdin.flush();
      await completer.future;
    } finally {
      await _stdoutSubscription?.cancel();
      await _stderrSubscription?.cancel();
      _process = null;
    }
  }

  void _handleResponse(String line) {
    try {
      final envelope = jsonDecode(line) as Map<String, dynamic>;
      if (envelope['version'] != 1) {
        _failPending(
          const FormatException('Unsupported wallet backend protocol version.'),
        );
        return;
      }
      final id = envelope['id'] as String?;
      if (id == null) {
        _failPending(
          const FormatException('Wallet backend response has no request id.'),
        );
        return;
      }
      final completer = _pending.remove(id);
      final error = envelope['error'] as String?;
      if (completer == null) {
        if (error != null && id == '0') {
          _failPending(WalletBackendException(error));
        }
        return;
      }
      if (error != null && error.isNotEmpty) {
        completer.completeError(WalletBackendException(error));
        return;
      }
      final result = envelope['result'];
      if (result is Map<String, dynamic>) {
        completer.complete(result);
      } else {
        completer.complete({'value': result});
      }
    } on Object catch (error) {
      _failPending(error);
    }
  }

  void _handleExit(int exitCode) {
    if (_closing) return;
    _failPending(
      WalletBackendException('Wallet backend exited unexpectedly ($exitCode).'),
    );
    _process = null;
  }

  void _failPending(Object error) {
    for (final completer in _pending.values) {
      if (!completer.isCompleted) completer.completeError(error);
    }
    _pending.clear();
  }
}

class _UnsupportedWalletBackend implements WalletBackend {
  @override
  Future<Map<String, dynamic>> initialize(String network) {
    throw UnsupportedError(
      'The Go wallet backend is not integrated on this platform yet.',
    );
  }

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) {
    throw UnsupportedError(
      'The Go wallet backend is not integrated on this platform yet.',
    );
  }

  @override
  Future<void> close() async {}
}

Map<String, dynamic> _decodeResponse(String response) {
  final envelope = jsonDecode(response) as Map<String, dynamic>;
  if (envelope['version'] != 1) {
    throw const FormatException('Unsupported wallet backend protocol version.');
  }
  final error = envelope['error'] as String?;
  if (error != null && error.isNotEmpty) {
    throw WalletBackendException(error);
  }
  final result = envelope['result'];
  if (result is Map<String, dynamic>) return result;
  return {'value': result};
}

@visibleForTesting
Map<String, dynamic> decodeWalletBackendResponse(String response) =>
    _decodeResponse(response);
