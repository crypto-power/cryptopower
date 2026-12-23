import 'wallet_backend.dart';

/// Wait for Go workers without holding a native channel call open.
extension WalletOperations on WalletBackend {
  Future<Map<String, dynamic>> perform(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    final response = await call(method, params);
    final id = response['operation'];
    if (id == null) return response;
    while (true) {
      await Future<void>.delayed(const Duration(milliseconds: 350));
      final next = await call('operation', {'operation': id});
      if (next['done'] == true) {
        return next['data'] as Map<String, dynamic>? ?? {};
      }
    }
  }
}
