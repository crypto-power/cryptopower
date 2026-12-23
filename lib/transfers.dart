part of 'wallet_screens.dart';

typedef _WalletData = Map<String, dynamic>;

bool walletReady(Map<String, dynamic> wallet) =>
    wallet['synced'] == true && wallet['rescanning'] != true;

String _syncCounter(_WalletData wallet) {
  final height = wallet['syncHeight'] ?? wallet['blockHeight'] ?? 0;
  final target = wallet['syncTarget'] as int? ?? 0;
  final stage = wallet['syncStage'] == 'recovery'
      ? 'recovery'
      : wallet['rescanning'] == true
      ? 'rescan'
      : wallet['syncStage'];
  final current = wallet['syncCurrent'] ?? 0;
  final suffix = target > 0 ? ' of $target' : '';
  return switch (stage) {
    'recovery' => 'Blocks scanned $current$suffix',
    'filters' => 'Filters fetched $current$suffix',
    'rescan' => 'Blocks rescanned $current$suffix',
    'discovery' => 'Discovering addresses',
    _ =>
      target > 0
          ? 'Block header fetched $height$suffix'
          : 'Wallet syncing at block $height.',
  };
}

class _SyncNotice extends StatelessWidget {
  const _SyncNotice(this.wallet, this.start, {this.overlay = false});
  final Map<String, dynamic> wallet;
  final VoidCallback? start;
  final bool overlay;

  @override
  Widget build(BuildContext context) {
    final busy = wallet['syncing'] == true || wallet['rescanning'] == true;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          !overlay && !busy
              ? 'Function unavailable'
              : 'This function is unavailable until sync is complete.',
          style: TextStyle(
            color: overlay
                ? Theme.of(context).colorScheme.onSurface
                : Theme.of(context).colorScheme.error,
            fontSize: overlay ? 24 : 16,
            fontWeight: overlay ? FontWeight.bold : FontWeight.normal,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 14),
        if (busy)
          Text(
            _syncCounter(wallet),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          )
        else
          FilledButton(onPressed: start, child: const Text('Start sync')),
      ],
    );
  }
}

/// Keep the inactive form visible but unreachable by touch, keyboard, or assistive technology.
class WalletSyncOverlay extends StatelessWidget {
  const WalletSyncOverlay({
    super.key,
    required this.wallet,
    required this.child,
    this.onStart,
  });
  final Map<String, dynamic> wallet;
  final Widget child;
  final VoidCallback? onStart;

  @override
  Widget build(BuildContext context) {
    final blocked = !walletReady(wallet);
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: blocked,
          child: ExcludeSemantics(
            excluding: blocked,
            child: IgnorePointer(
              ignoring: blocked,
              child: Opacity(opacity: blocked ? .16 : 1, child: child),
            ),
          ),
        ),
        if (blocked)
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: _SyncNotice(wallet, onStart, overlay: true),
            ),
          ),
      ],
    );
  }
}

abstract class _TransferScreen extends StatefulWidget {
  const _TransferScreen({
    super.key,
    required this.backend,
    required this.walletId,
    required this.asset,
    this.embedded = false,
    this.wallets = const [],
  });
  final WalletBackend backend;
  final int walletId;
  final String asset;
  final bool embedded;
  final List<_WalletData> wallets;
}

class SendScreen extends _TransferScreen {
  const SendScreen({
    super.key,
    required super.backend,
    required super.walletId,
    required super.asset,
    super.embedded,
    super.wallets,
    this.onBroadcasting,
    this.hidden = false,
    this.quotes = const {},
  });

  final ValueChanged<bool>? onBroadcasting;
  final bool hidden;
  final AssetQuotes quotes;

  @override
  State<SendScreen> createState() => _SendScreenState();
}

class ReceiveScreen extends _TransferScreen {
  const ReceiveScreen({
    super.key,
    required super.backend,
    required super.walletId,
    required super.asset,
    super.embedded,
    super.wallets,
    this.addAssets,
  });
  final VoidCallback? addAssets;

  @override
  State<ReceiveScreen> createState() => _ReceiveScreenState();
}

abstract class _TransferState<T extends _TransferScreen> extends State<T> {
  bool get _sending => widget is SendScreen;
  bool get _modal => !widget.embedded && widget.wallets.isNotEmpty;
  List<_WalletData> get _wallets => [
    for (final entry in widget.wallets)
      if (entry['opened'] != false && (!_sending || entry['watchOnly'] != true))
        entry,
  ];
  late int _walletId;
  String get _asset => _wallet['asset'] as String? ?? widget.asset;
  _WalletData _wallet = {};
  bool get _synced => walletReady(_wallet);
  bool _loading = true, _starting = false, _polling = false;
  String? _error;
  Timer? _timer;
  int _generation = 0;
  List<_WalletData> _accounts = [];
  int? _accountNumber;
  _WalletData? get _account =>
      _accounts.where((a) => a['number'] == _accountNumber).firstOrNull;

  bool get _busy;
  void _resetForm();
  void _accountChanged();
  List<Widget> _fields(BuildContext context);
  Widget? _advanced(BuildContext context) => null;
  void _accountMetadata(_WalletData data) {}

  @override
  void initState() {
    super.initState();
    _walletId = widget.walletId;
    _initWallet();
  }

  void _initWallet() {
    _wallet =
        _wallets.where((w) => w['id'] == _walletId).firstOrNull ??
        _wallets.firstOrNull ??
        {};
    _walletId = _wallet['id'] as int? ?? widget.walletId;
    _loadAccounts();
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.walletId != oldWidget.walletId ||
        widget.backend != oldWidget.backend) {
      _resetForm();
      _walletId = widget.walletId;
      _initWallet();
    } else if (widget.embedded && widget.wallets.isNotEmpty) {
      _updateWallet(widget.wallets.first);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _updateWallet(_WalletData wallet) {
    final synced = _synced;
    _wallet = {..._wallet, ...wallet};
    if (_synced != synced) {
      _resetForm();
      if (_synced) _loadAccounts();
    }
  }

  Future<void> _poll() async {
    if (_polling ||
        _starting ||
        _loading ||
        _busy ||
        !mounted ||
        const {
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.detached,
        }.contains(WidgetsBinding.instance.lifecycleState)) {
      return;
    }
    final generation = _generation;
    _polling = true;
    try {
      final result = await widget.backend.call('walletActivity', {
        'walletId': _walletId,
      });
      if (mounted && _generation == generation) {
        setState(() => _updateWallet(result));
      }
    } on WalletBackendException {
      // A wallet operation can briefly hold the bridge. Retry on the next tick.
    } finally {
      _polling = false;
    }
  }

  Future<void> _startSync() async {
    final generation = _generation;
    setState(() => _starting = true);
    try {
      final result = await setWalletSync(
        context,
        widget.backend,
        _walletId,
        enabled: true,
        name: _wallet['name'],
      );
      if (mounted && generation == _generation && result != null) {
        setState(() => _updateWallet(result));
      }
    } on Object catch (error) {
      if (mounted && generation == _generation) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _loadAccounts() async {
    final generation = ++_generation;
    final id = _walletId;
    _timer?.cancel();
    setState(() {
      _loading = true;
      _accounts = [];
      _accountNumber = null;
      _error = null;
    });
    try {
      if (widget.wallets.isNotEmpty && _wallets.isEmpty) {
        throw const WalletBackendException('No eligible wallet.');
      }
      final response = await widget.backend.call('accounts', {'walletId': id});
      if (!mounted || generation != _generation) return;
      if (widget.wallets.isEmpty && (!_sending || response['synced'] != true)) {
        final overview = await widget.backend.call('walletOverview', {
          'walletId': id,
        });
        if (!mounted || generation != _generation) return;
        _wallet = overview;
      } else if (!widget.embedded && response['synced'] is bool) {
        // A dialog can outlive the snapshot from which it was opened.
        _wallet = {
          ..._wallet,
          for (final key in ['synced', 'syncing', 'rescanning'])
            if (response[key] != null) key: response[key],
        };
      }
      if (!mounted || generation != _generation) return;
      final accounts = (response['accounts'] as List)
          .map((row) => _WalletData.from(row as Map))
          .where(
            (a) =>
                (_sending
                    ? a['canSend'] ?? a['canSendReceive']
                    : a['canSendReceive']) !=
                false,
          )
          .toList();
      if (accounts.isEmpty) {
        throw WalletBackendException(
          _sending
              ? 'This wallet has no send accounts.'
              : 'This wallet has no receive accounts.',
        );
      }
      _accountMetadata(response);
      _accounts = accounts;
      _accountNumber = accounts.first['number'] as int;
      if (_synced) _accountChanged();
    } on Object catch (error) {
      if (mounted && generation == _generation) _error = error.toString();
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
        if (!widget.embedded && _wallet['activitySupported'] == true) {
          _timer = Timer.periodic(const Duration(seconds: 3), (_) => _poll());
          unawaited(_poll());
        }
      }
    }
  }

  Widget? _walletPicker() => _wallets.length > 1 ? _picker(wallet: true) : null;
  bool get _choosing => false;
  bool get _networkSelected => false;

  Widget _picker({required bool wallet}) {
    final label = wallet
        ? (_sending ? 'Source Wallet' : 'Destination Wallet')
        : widget.embedded
        ? 'Account'
        : (_sending ? 'Source Account' : 'Destination Account');
    final field = wallet ? 'id' : 'number';
    final options = wallet ? _wallets : _accounts;
    final chosen = wallet ? _wallet : _account;
    final colors = Theme.of(context).colorScheme;
    Widget row(_WalletData item, {required bool menu}) {
      final coin = item['asset'] as String? ?? _asset;
      Widget amount(String key, TextStyle style) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          item[key] == null ? '—' : formatWalletAmount(item[key], coin),
          style: style,
        ),
      );
      final subtle = TextStyle(fontSize: 14, color: colors.onSurfaceVariant);
      const bold = TextStyle(fontSize: 16, fontWeight: FontWeight.w600);
      return Row(
        children: [
          if (wallet) ...[
            Image.asset(switch (coin) {
              'BTC' => 'assets/go_logo_btc.png',
              'LTC' => 'assets/go_logo_ltc.png',
              _ => 'assets/logo_dcr_blue.png',
            }, width: 25),
            const SizedBox(width: 8),
          ] else if (widget.embedded) ...[
            Image.asset(
              colors.brightness == Brightness.dark
                  ? 'assets/gio/dm_account.png'
                  : 'assets/gio/ic_account.png',
              width: 22,
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item['name'] ?? coin,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: bold,
                ),
                Text(
                  'Spendable',
                  style: subtle,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [amount('total', bold), amount('spendable', subtle)],
            ),
          ),
          const SizedBox(width: 4),
          if (menu)
            SizedBox(
              width: 22,
              child: item[field] == chosen?[field]
                  ? Icon(Icons.check, color: colors.primary)
                  : null,
            )
          else
            const Icon(Icons.arrow_drop_down),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, constraints) => PopupMenuButton<int>(
              key: ValueKey(
                '${_sending ? "send" : "receive"}-${wallet ? "wallet" : "account"}',
              ),
              tooltip: label,
              position: PopupMenuPosition.under,
              constraints: BoxConstraints.tightFor(width: constraints.maxWidth),
              color: colors.surface,
              enabled: !_busy && !_starting && options.isNotEmpty,
              itemBuilder: (context) => [
                for (final item in options)
                  PopupMenuItem(
                    value: item[field],
                    height: 64,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: row(item, menu: true),
                  ),
              ],
              onSelected: (value) async {
                if (chosen?[field] == value || _busy) return;
                if (wallet) {
                  final destination = _wallets
                      .where((w) => w['id'] == value)
                      .firstOrNull;
                  if (destination == null) return;
                  _resetForm();
                  _walletId = value;
                  _initWallet();
                } else {
                  if (!_accounts.any((a) => a['number'] == value)) return;
                  setState(() => _accountNumber = value);
                  _accountChanged();
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: widget.embedded ? colors.surfaceContainerHigh : null,
                  border: widget.embedded
                      ? null
                      : Border.all(color: colors.outlineVariant, width: 1.5),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: chosen == null
                    ? const SizedBox(height: 40)
                    : row(chosen, menu: false),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = _sending ? 'Send' : 'Receive';
    final start = _starting ? null : _startSync;
    final body = ListView(
      shrinkWrap: _modal,
      padding: EdgeInsets.all(_modal ? 0 : 16),
      children: [
        Card(
          margin: EdgeInsets.zero,
          elevation: 0,
          color: Theme.of(context).colorScheme.surface,
          child: Padding(
            padding: EdgeInsets.all(_modal ? 20 : 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    IconButton(
                      tooltip: 'About $title',
                      icon: const Icon(Icons.info_outline, size: 19),
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: Text(title),
                          content: Text(
                            _sending
                                ? 'Choose the account to spend from. Check the recipient, amount and network fee before you confirm.'
                                : 'Check the asset and network before sharing the address or QR code. Some wallets provide a new address for each payment.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Done'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (_synced && !_networkSelected && !_choosing)
                      ?_advanced(context),
                  ],
                ),
                const SizedBox(height: 8),
                if (_modal) ?_walletPicker(),
                if (_choosing)
                  const SizedBox.shrink()
                else if (_networkSelected)
                  ..._fields(context)
                else if (_loading)
                  const Center(child: CircularProgressIndicator())
                else if (_accounts.isEmpty)
                  _ScreenError(
                    message: _error ?? 'No accounts',
                    onRetry: _loadAccounts,
                  )
                else ...[
                  _picker(wallet: false),
                  if (!widget.embedded && !_synced)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: _SyncNotice(_wallet, start),
                    ),
                  ..._fields(context),
                ],
                if (_modal &&
                    !_choosing &&
                    (!_sending || _accounts.isEmpty || _networkSelected))
                  OutlinedButton(
                    onPressed: _busy ? null : () => Navigator.maybePop(context),
                    child: const GioLabel('Cancel'),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
    if (widget.embedded) {
      return WalletSyncOverlay(wallet: _wallet, onStart: start, child: body);
    }
    if (_modal) {
      return Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 450),
          child: body,
        ),
      );
    }
    return Scaffold(
      appBar: Navigator.canPop(context) ? AppBar() : null,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: body,
          ),
        ),
      ),
    );
  }
}

typedef _Destination = ({
  int walletId,
  int account,
  String wallet,
  String name,
  bool watchOnly,
});

extension on _Destination {
  String get label => '$wallet · $name${watchOnly ? " · Watch-only" : ""}';
}

class _SendScreenState extends _AssetTransferState<SendScreen>
    with WidgetsBindingObserver {
  String? _network;
  int _session = 0;
  bool _unknownOutcome = false;
  bool _broadcasting = false;

  // Keep the route alive until the wallet reports the outcome. The parent
  // separately guards its navigation controls when this is a wallet tab.
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_broadcasting,
    child: AbsorbPointer(absorbing: _broadcasting, child: super.build(context)),
  );

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.paused &&
        state != AppLifecycleState.hidden) {
      return;
    }
    _session++;
    _passphraseController.clear();
    setState(() {
      _showPassword = false;
      draft = null;
      _estimatedFee = null;
    });
  }

  final _addressController = TextEditingController();
  final _amountController = TextEditingController();
  final _labelController = TextEditingController();
  final _passphraseController = TextEditingController();
  final _feeRateController = TextEditingController();
  int? _estimatedRate;
  int? _estimatedSize;
  bool get _hasFeeRate => reviewedSend && (_asset == 'BTC' || _asset == 'LTC');
  String get _rateUnit => _asset == 'LTC' ? 'Lit/kvB' : 'Sat/kvB';

  int? get _manualRate => _hasFeeRate
      ? int.tryParse(_feeRateController.text.trim(), radix: 10)
      : null;

  String? get _rateError {
    if (!_hasFeeRate || _feeRateController.text.trim().isEmpty) return null;
    final rate = _manualRate;
    if (rate == null || rate < 1000) {
      return 'Enter a whole number of at least 1,000 $_rateUnit.';
    }
    // The wallet multiplies the rate by size before dividing by 1000.
    if (rate > 0x7fffffffffffffff ~/ 4000000) {
      return 'Fee rate too large.';
    }
    return null;
  }

  bool _checkingRate = false;
  Future<void> _suggestRate() async {
    final id = _walletId, asset = _asset;
    setState(() => _checkingRate = true);
    try {
      final result = await widget.backend.perform('feeRates', {'name': asset});
      if (!mounted ||
          id != _walletId ||
          asset != _asset ||
          _busy ||
          result['asset'] != asset) {
        return;
      }
      final rate = result['rate'] as int;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Suggested fee rate'),
          content: Text(
            '$rate $_rateUnit · ${result["network"]}\n${asset == "BTC" ? "Blockstream · Target of 6 blocks" : "Litecoin Space · One-hour estimate"}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Use rate'),
            ),
          ],
        ),
      );
      if (confirmed == true && mounted && id == _walletId && !_busy) {
        _feeRateController.text = rate.toString();
        _rateChanged();
      }
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _checkingRate = false);
    }
  }

  void _rateChanged() {
    setState(() {
      draft = null;
      _estimatedFee = null;
      _estimatedAmount = null;
      _error = null;
      if (_sendMax) _amountController.clear();
    });
  }

  String? get _rateSummary {
    if (!_hasFeeRate || _estimatedFee == null || _estimatedRate == null) {
      return null;
    }
    final size = _estimatedSize;
    return '$_estimatedRate $_rateUnit${size != null && size > 0 ? ' · $size vB' : ''}';
  }

  bool reviewedSend = false;
  int? draft;
  Set<String> selected = {};
  Map<String, Object?> get extras => {
    if (reviewedSend) ...{
      'feeRate': ?_manualRate,
      'inputs': selected.toList(),
      'recipients': [
        for (final k in _additionalRecipients)
          {
            'address': _addresses[k]?.text.trim() ?? '',
            'amount': _amounts[k]?.trim() ?? '',
          },
      ],
    },
  };
  Future<void> coins() async {
    final session = _session;
    final account = _accountNumber;
    if (account == null) return;
    try {
      final res = await widget.backend.call('unspent', {
        'walletId': _walletId,
        'account': account,
      });
      if (!mounted || session != _session || account != _accountNumber) return;
      final outputs = res['outputs'] as List;
      final picked = selected.intersection(
        outputs.map((r) => r['id'] as String).toSet(),
      );
      final apply = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (context, update) => AlertDialog(
            scrollable: true,
            title: const Text('Coin selection'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Leave all unchecked for automatic selection.'),
                if (outputs.isEmpty) const Text('No spendable outputs'),
                for (final row in outputs)
                  CheckboxListTile(
                    title: Text(row['amount']),
                    subtitle: Text(
                      "${row['id']} · ${row['confirmations']} confirmations",
                    ),
                    value: picked.contains(row['id']),
                    onChanged: (v) => update(() {
                      if (v == true) {
                        picked.add(row['id']);
                      } else {
                        picked.remove(row['id']);
                      }
                    }),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Apply'),
              ),
            ],
          ),
        ),
      );
      if (mounted && session == _session && apply == true) {
        setState(() {
          selected = picked;
          _sendMax = false;
          _estimatedFee = null;
          _coins = picked.isEmpty ? null : picked.length.toString();
        });
      }
    } on Object catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  final _additionalRecipients = <UniqueKey>[];
  final _addresses = <UniqueKey, TextEditingController>{};
  final _amounts = <UniqueKey, String>{};
  String? _coins;
  void _reviewRecipients() {
    final entries = [
      (_addressController.text, _amountController.text),
      for (final k in _additionalRecipients)
        (_addresses[k]?.text ?? '', _amounts[k] ?? ''),
    ];
    if (entries.any(
      (e) =>
          e.$1.trim().isEmpty ||
          !RegExp(r'^\d+(\.\d{1,8})?$').hasMatch(e.$2) ||
          (double.tryParse(e.$2) ?? 0) <= 0,
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Enter an address and positive amount for each recipient.',
          ),
        ),
      );
      return;
    }
    reviewPreview(
      context,
      'Review transaction',
      entries.map((e) => '${e.$1} · ${e.$2} $_asset').join('\n'),
      action: 'Done',
    );
  }

  bool _sendMax = false;
  bool _isSubmitting = false;
  String? _estimatedFee;
  String? _estimatedAmount;
  String? _serviceFee;
  String? _serviceFeeAddress;
  bool _showPassword = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final editor in _addresses.values) {
      editor.dispose();
    }
    _addressController.dispose();
    _amountController.dispose();
    _feeRateController.dispose();
    _labelController.dispose();
    _passphraseController.dispose();
    super.dispose();
  }

  @override
  bool get _busy => _choosingDestination || _isSubmitting || _unknownOutcome;

  @override
  void _accountMetadata(_WalletData data) {
    _network = data['network'] as String?;
    reviewedSend = data['reviewedSend'] == true;
  }

  @override
  void _resetForm() {
    _accountChanged();
    _addressController.clear();
    _amountController.clear();
    _labelController.clear();
    _feeRateController.clear();
    _additionalRecipients.clear();
    for (final editor in _addresses.values) {
      editor.dispose();
    }
    _addresses.clear();
    _destinations.clear();
    _amounts.clear();
  }

  @override
  void _accountChanged() {
    _session++;
    _passphraseController.clear();
    _showPassword = false;
    // A recipient chosen from this wallet must not become its own source.
    _destinations.removeWhere((key, destination) {
      if (destination.walletId != _walletId ||
          destination.account != _accountNumber) {
        return false;
      }
      (key == null ? _addressController : _addresses[key])?.clear();
      return true;
    });
    if (_sendMax) _amountController.clear();
    _sendMax = false;
    _coins = null;
    selected.clear();
    _estimatedFee = null;
    _estimatedAmount = null;
    draft = null;
    if (!_unknownOutcome) _error = null;
  }

  bool _choosingDestination = false;
  final _destinations = <UniqueKey?, _Destination>{};

  Future<List<_Destination>> _eligibleDestinations() async {
    final choices = <_Destination>[];
    final snapshot = await widget.backend.call('dashboard');
    for (final wallet
        in (snapshot['wallets'] as List).cast<Map<String, dynamic>>()) {
      if (!mounted) break;
      if (wallet['opened'] != true ||
          wallet['asset'] != _asset ||
          !walletReady(wallet)) {
        continue;
      }
      final walletId = wallet['id'] as int;
      final data = await widget.backend.call('accounts', {
        'walletId': walletId,
      });
      if (_network == null ||
          data['network'] != _network ||
          !walletReady(data)) {
        continue;
      }
      for (final account in data['accounts'] as List) {
        final number = account['number'] as int;
        if (account['canSendReceive'] != true ||
            (walletId == _walletId && number == _accountNumber)) {
          continue;
        }
        choices.add((
          walletId: walletId,
          account: number,
          wallet: wallet['name'] as String,
          name: account['name'] as String,
          watchOnly: wallet['watchOnly'] == true,
        ));
      }
    }
    return choices;
  }

  Future<void> _chooseDestination(
    UniqueKey? recipient,
    TextEditingController editor,
  ) async {
    if (_busy || !_synced || !reviewedSend) return;
    final session = _session;
    setState(() => _choosingDestination = true);
    try {
      final choices = _eligibleDestinations();
      final destination = await showDialog<_Destination>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Destination account'),
          scrollable: true,
          content: SizedBox(
            width: 360,
            child: FutureBuilder<List<_Destination>>(
              future: choices,
              builder: (ctx, snapshot) {
                if (snapshot.hasError) {
                  return Text('Could not load accounts. ${snapshot.error}');
                }
                if (!snapshot.hasData) return const LinearProgressIndicator();
                if (snapshot.data!.isEmpty) {
                  return Text(
                    'No other synced $_asset accounts are available.',
                  );
                }
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final target in snapshot.data!)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(target.name),
                        subtitle: Text(
                          '${target.wallet} · $_asset${target.watchOnly ? " · Watch-only" : ""}',
                        ),
                        onTap: () => Navigator.pop(ctx, target),
                      ),
                  ],
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const GioLabel('Cancel'),
            ),
          ],
        ),
      );
      if (!mounted || session != _session || destination == null || !_synced) {
        return;
      }
      final response = await widget.backend.call('receiveAddress', {
        'walletId': destination.walletId,
        'accountNumber': destination.account,
        'next': false,
      });
      if (!mounted || session != _session || !_synced) return;
      final address = response['address'] as String?;
      if (address == null || address.trim().isEmpty) {
        throw const WalletBackendException('No address returned.');
      }
      setState(() {
        editor.text = address;
        _destinations[recipient] = destination;
        _error = null;
        _estimatedFee = null;
        draft = null;
      });
    } on Object catch (error) {
      if (mounted && session == _session) {
        setState(() => _error = error.toString());
      }
    } finally {
      if (mounted) setState(() => _choosingDestination = false);
    }
  }

  Widget _destinationField([UniqueKey? recipient]) {
    final editor = recipient == null
        ? _addressController
        : _addresses[recipient]!;
    return TextField(
      key: recipient == null ? const ValueKey('send-address') : null,
      controller: editor,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: 'Destination address',
        helperText: _destinations[recipient]?.label,
        suffixIcon: reviewedSend && _network != null
            ? IconButton(
                tooltip: 'Choose a wallet account',
                onPressed: _busy
                    ? null
                    : () => _chooseDestination(recipient, editor),
                icon: const Icon(Icons.account_balance_wallet_outlined),
              )
            : null,
      ),
      onChanged: (_) => setState(() {
        _destinations.remove(recipient);
        draft = null;
        _estimatedFee = null;
      }),
    );
  }

  Future<void> _prepare() async {
    if (_busy || !_synced || _rateError != null) return;
    final session = _session;
    final requestedRate = _manualRate;
    draft = null;
    if (!reviewedSend && _additionalRecipients.isNotEmpty) return;
    final accountNumber = _accountNumber;
    final address = _addressController.text.trim();
    final amount = _amountController.text.trim();
    if (accountNumber == null ||
        address.isEmpty ||
        (!_sendMax && amount.isEmpty)) {
      setState(() => _error = 'Address and amount are required.');
      return;
    }
    setState(() {
      _isSubmitting = true;
      _error = null;
      _estimatedFee = null;
    });
    try {
      final result = await widget.backend.call('sendPrepare', {
        ...extras,
        'walletId': _walletId,
        'accountNumber': accountNumber,
        'address': address,
        'amount': amount,
        'sendMax': _sendMax,
      });
      if (!mounted || session != _session) return;
      if (requestedRate != null && result['feeRate'] != requestedRate) {
        setState(
          () => _error = 'Wallet could not confirm the requested fee rate.',
        );
        return;
      }
      setState(() {
        _estimatedRate = result['feeRate'] as int?;
        _estimatedSize = result['estimatedSizeUnit'] == 'vB'
            ? result['estimatedSize'] as int?
            : null;
        draft = result['draft'] as int?;
        _serviceFee = result['serviceFee'] as String?;
        _serviceFeeAddress = result['serviceFeeAddress'] as String?;
        _estimatedFee = result['fee'] as String?;
        _estimatedAmount = result['amount'] as String?;
        if (_sendMax) {
          _amountController.text = result['amount'] as String? ?? '';
        }
      });
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _send() async {
    if (_busy || !_synced) return;
    final session = _session;
    if (!reviewedSend && _additionalRecipients.isNotEmpty) return;
    if (reviewedSend || _estimatedFee == null) {
      await _prepare();
      if (!mounted || _estimatedFee == null) return;
    }
    if (!usesWalletPasscode && _passphraseController.text.isEmpty) {
      setState(() => _error = 'Wallet passphrase is required.');
      return;
    }
    if (reviewedSend && draft == null) {
      setState(
        () => _error = "Missing transaction review. Please review again.",
      );
      return;
    }
    final reviewedFee = _estimatedFee!;
    final processing = _serviceFee;
    final payee = _serviceFeeAddress;
    final (cost, after) = _totals;
    if ((processing == null) != (payee == null) ||
        (processing != null && (payee!.trim().isEmpty || cost == '—'))) {
      setState(
        () => _error = 'Unable to verify the processing fee. Review again.',
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Review transaction'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_network != null) Text('Network: ${_network!.toUpperCase()}'),
            const GioLabel('From'),
            if (_wallet['name'] case final String name) Text(name),
            Text(
              _accounts.firstWhere(
                        (entry) => entry['number'] == _accountNumber,
                      )['name']
                      as String? ??
                  'Account',
            ),
            const SizedBox(height: 12),
            if (selected.isNotEmpty)
              for (final id in selected) SelectableText('Input $id'),
            for (final k in _additionalRecipients) ...[
              const GioLabel('To'),
              if (_destinations[k] case final destination?)
                Text(destination.label),
              SelectableText(_addresses[k]?.text ?? ''),
              Text('${_amounts[k]} $_asset'),
            ],
            const GioLabel('To'),
            if (_destinations[null] case final destination?)
              Text(destination.label),
            SelectableText(_addressController.text.trim()),
            const SizedBox(height: 12),
            Text(
              'Amount: ${formatWalletAmount(_amountController.text.trim(), _asset)}',
            ),
            Text(
              'Estimated network fee: '
              '${formatWalletAmount(reviewedFee, _asset)}',
            ),
            if (_rateSummary case final rate?) Text('Fee rate: $rate'),
            if (processing != null) ...[
              Text('Processing fee: ${formatWalletAmount(processing, _asset)}'),
              const GioLabel('Processing fee recipient'),
              SelectableText(payee!),
              const SizedBox(height: 12),
            ],
            Text('Total cost: $cost'),
            Text('Balance after send: $after'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const GioLabel('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('confirm-send-transaction'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm and send'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (confirmed != true || session != _session || !_synced) {
      _passphraseController.clear();
      setState(() => _showPassword = false);
      if (session != _session) {
        setState(
          () =>
              _error = 'Wallet was backgrounded. Review the transaction again.',
        );
      }
      return;
    }
    final passphrase = usesWalletPasscode
        ? await spendingPrompt(context, 'Confirm and send')
        : _passphraseController.text;
    if (!mounted || passphrase == null || session != _session || !_synced) {
      return;
    }
    _passphraseController.clear();

    setState(() {
      _showPassword = false;
      _isSubmitting = true;
      _broadcasting = true;
      _error = null;
    });
    final notify = widget.onBroadcasting;
    notify?.call(true);
    try {
      final result = await widget.backend.call('sendBroadcast', {
        ...extras,
        if (reviewedSend) 'draft': draft,
        if (processing != null) ...{
          'serviceFee': processing,
          'serviceFeeAddress': payee,
        },
        'walletId': _walletId,
        'accountNumber': _accountNumber,
        'address': _addressController.text.trim(),
        'amount': _amountController.text.trim(),
        'sendMax': _sendMax,
        'passphrase': passphrase,
        'label': _labelController.text.trim(),
      });
      if (!mounted) return;
      final hash = result['hash'] as String? ?? '';
      if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(hash) || hash == '0' * 64) {
        throw const WalletBackendException('No valid transaction ID returned.');
      }
      await showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Transaction sent'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SelectableText(hash),
              if (result['warning'] case final String warning) Text(warning),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const GioLabel('Done'),
            ),
          ],
        ),
      );
      if (mounted) {
        if (widget.embedded) {
          _resetForm();
          await _loadAccounts();
        } else if (Navigator.canPop(context) &&
            ModalRoute.of(context)?.isCurrent == true) {
          // Close this route explicitly after the successful receipt.
          Navigator.of(context).pop();
        } else {
          _resetForm();
        }
      }
    } on Object catch (error) {
      if (!mounted) return;
      if (error is WalletBackendException &&
          error.message == 'invalid_passphrase') {
        setState(() {
          _estimatedFee = null;
          draft = null;
          _error = 'Incorrect wallet passphrase. Review the transaction again.';
        });
        return;
      }
      // A transport error can arrive after the wallet published the transaction.
      // Require reconciliation in history before starting another submission.
      setState(() {
        _unknownOutcome = true;
        _error =
            'Could not confirm submission. Check transaction history before sending again.\n$error';
      });
    } finally {
      if (mounted) {
        setState(() {
          _broadcasting = false;
          _isSubmitting = false;
        });
      }
      notify?.call(false);
    }
  }

  // All three assets use eight decimal places. Never round the fee or
  // recipients through a double when showing what the wallet will debit.
  (String, String) get _totals {
    BigInt? atoms(String? raw) {
      if (raw == null) return null;
      final value = raw.trim().split(' ').first;
      if (!RegExp(r'^\d+(\.\d{1,8})?$').hasMatch(value)) return null;
      final parts = value.split('.');
      return BigInt.tryParse(
        parts.first + (parts.length > 1 ? parts.last : '').padRight(8, '0'),
      );
    }

    String show(BigInt value) {
      final digits = value.abs().toString().padLeft(9, '0');
      final point = digits.length - 8;
      return '${value.isNegative ? "−" : ""}${digits.substring(0, point)}.${digits.substring(point)} $_asset';
    }

    final balance = atoms(_account?['spendable']);
    final amount = atoms(_estimatedAmount);
    final fee = atoms(_estimatedFee);
    if (amount == null || fee == null) return ('—', '—');
    final processing = atoms(_serviceFee ?? '0');
    if (processing == null) return ('—', '—');
    final cost = amount + fee + processing;
    return (show(cost), balance == null ? '—' : show(balance - cost));
  }

  @override
  Widget _advanced(BuildContext context) => IconButton(
    tooltip: 'Coin selection',
    icon: const Icon(Icons.tune),
    onPressed: _busy
        ? null
        : () async {
            if (PreviewScope.of(context) == null) {
              if (reviewedSend) {
                await coins();
                return;
              }
              await openPage(context, const CoinSelection());
              return;
            }
            final selection = await Navigator.push<String>(
              context,
              MaterialPageRoute(
                builder: (_) => CoinSelection(
                  outputs: [
                    for (final n in [1, 2])
                      (
                        account: 'Default',
                        address: 'Sample output $n',
                        amount: '${n * .25} $_asset',
                        confirmations: n * 6,
                        date: 'Today',
                      ),
                  ],
                  returnAmount: true,
                ),
              ),
            );
            if (mounted && selection != null) {
              setState(() => _coins = selection);
            }
          },
  );

  @override
  Future<void> _select(_NetworkDestination destination) async {
    _clearDestination(destination);
  }

  Future<void> _openSend(_NetworkDestination d) async {
    setState(() => _choosingDestination = true);
    try {
      if (d.chain != null) {
        await ChainEntry(
          backend: widget.backend,
          hidden: widget.hidden,
          quotes: widget.quotes,
          profile: {
            'walletId': d.walletId,
            'chain': d.chain,
            'network': d.mainnet ? 'mainnet' : 'testnet',
            'usdtEnabled': d.usdtEnabled,
            'name': d.profile,
          },
          usdt: d.symbol == 'USDT',
        ).open(context, send: true);
      } else {
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => EvmWallet(
              evmProfile(widget.backend, d.profileId),
              hidden: widget.hidden,
              quotes: widget.quotes,
              initialChainId: d.chainId,
              initialContract: d.contract,
              initialSend: true,
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _choosingDestination = false);
    }
  }

  @override
  List<Widget> _fields(BuildContext context) {
    if (_networkSelected) {
      final selected = _destination;
      return [
        if (selected != null) ...[
          Text(
            '${selected.profile} · ${selected.route}',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : () => _openSend(selected),
            child: Text('Send ${selected.label}'),
          ),
          const SizedBox(height: 8),
        ],
      ];
    }

    final enabled =
        _synced &&
        !_busy &&
        _rateError == null &&
        (reviewedSend || _additionalRecipients.isEmpty);
    final (cost, balance) = _totals;
    return [
      if (_synced || widget.embedded) ...[
        AbsorbPointer(
          absorbing: _busy,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _destinationField(),
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey('send-amount'),
                controller: _amountController,
                enabled: !_sendMax,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(labelText: 'Amount ($_asset)'),
                onChanged: (_) => setState(() => _estimatedFee = null),
              ),
              if (_additionalRecipients.isEmpty && selected.isEmpty)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _sendMax,
                  title: const Text('Send maximum amount'),
                  onChanged: (value) => setState(() {
                    _sendMax = value ?? false;
                    _estimatedFee = null;
                    if (!_sendMax) _amountController.clear();
                  }),
                ),
              if (_coins != null) Text('Selected UTXOs · $_coins'),
              for (final key in _additionalRecipients)
                Card(
                  key: key,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Recipient ${_additionalRecipients.indexOf(key) + 2}',
                              ),
                            ),
                            IconButton(
                              tooltip: 'Remove recipient',
                              onPressed: () => setState(() {
                                _additionalRecipients.remove(key);
                                _estimatedFee = null;
                                _addresses.remove(key)?.dispose();
                                _destinations.remove(key);
                                _amounts.remove(key);
                              }),
                              icon: const Icon(Icons.close),
                            ),
                          ],
                        ),
                        _destinationField(key),
                        const SizedBox(height: 12),
                        TextFormField(
                          initialValue: _amounts[key],
                          onChanged: (v) => setState(() {
                            _amounts[key] = v;
                            _estimatedFee = null;
                          }),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: 'Amount ($_asset)',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _isSubmitting || _sendMax
                      ? null
                      : () => setState(() {
                          _estimatedFee = null;
                          final key = UniqueKey();
                          _additionalRecipients.add(key);
                          _addresses[key] = TextEditingController();
                        }),
                  icon: const Icon(Icons.add),
                  label: const Text('Add recipient'),
                ),
              ),
              if (_additionalRecipients.isNotEmpty &&
                  PreviewScope.of(context) != null)
                OutlinedButton(
                  onPressed: _reviewRecipients,
                  child: const Text('Review transaction'),
                )
              else if (!reviewedSend && _additionalRecipients.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    'Multiple recipients are available for layout preview only. Remove the extra recipients to send.',
                  ),
                ),
              if (_hasFeeRate) ...[
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('send-fee-rate'),
                  controller: _feeRateController,
                  enabled: !_busy,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => _rateChanged(),
                  decoration: InputDecoration(
                    labelText: 'Fee rate ($_rateUnit)',
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    hintText: 'Wallet default',
                    errorText: _rateError,
                    errorMaxLines: 2,
                    suffixIcon: _feeRateController.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Use wallet default',
                            onPressed: () {
                              _feeRateController.clear();
                              _rateChanged();
                            },
                            icon: const Icon(Icons.close),
                          ),
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: _busy || _checkingRate ? null : _suggestRate,
                    child: Text(
                      _checkingRate ? 'Checking…' : 'Check suggested rate',
                    ),
                  ),
                ),
              ],
              TextField(
                controller: _labelController,
                decoration: const InputDecoration(
                  labelText: 'Transaction label (optional)',
                ),
              ),
              const SizedBox(height: 16),
              if (!usesWalletPasscode)
                TextField(
                  key: const ValueKey('send-passphrase'),
                  controller: _passphraseController,
                  autocorrect: false,
                  enableSuggestions: false,
                  obscureText: !_showPassword,
                  decoration: InputDecoration(
                    labelText: 'Wallet passphrase',
                    suffixIcon: _PasswordToggle(
                      visible: _showPassword,
                      toggle: () =>
                          setState(() => _showPassword = !_showPassword),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (_rateSummary case final rate?)
          _DetailBalanceRow(label: 'Fee rate', amount: rate),
        if (_estimatedFee != null)
          _DetailBalanceRow(
            label: 'Estimated network fee',
            amount: formatWalletAmount(_estimatedFee!, _asset),
          ),
        if (_estimatedFee != null && _serviceFee != null)
          _DetailBalanceRow(
            label: 'Processing fee',
            amount: formatWalletAmount(_serviceFee!, _asset),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: enabled ? _prepare : null,
          child: const Text('Review fee'),
        ),
      ],
      const Divider(height: 24),
      _DetailBalanceRow(label: 'Total cost', amount: cost),
      _DetailBalanceRow(label: 'Balance after send', amount: balance),
      const SizedBox(height: 14),
      Row(
        children: [
          if (_modal) ...[
            Expanded(
              child: OutlinedButton(
                onPressed: _isSubmitting
                    ? null
                    : () => Navigator.maybePop(context),
                child: const GioLabel('Cancel'),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: FilledButton(
              key: const ValueKey('send-confirm'),
              onPressed: enabled ? _send : null,
              child: _isSubmitting
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const GioLabel('Next'),
            ),
          ),
        ],
      ),
    ];
  }
}

class _PasswordToggle extends StatelessWidget {
  const _PasswordToggle({required this.visible, required this.toggle});
  final bool visible;
  final VoidCallback toggle;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: visible ? 'Hide passphrase' : 'Show passphrase',
    icon: Icon(
      visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
    ),
    onPressed: toggle,
  );
}

abstract class _AssetTransferState<T extends _TransferScreen>
    extends _TransferState<T> {
  List<_ReceiveAsset> _networks = [];
  _ReceiveAsset? _selectedAsset;
  _RouteId? _route;
  _NetworkDestination? _destination;
  bool _partial = false, _fetching = false;
  int _catalog = 0;
  @override
  bool _choosing = false;
  @override
  bool get _networkSelected => _selectedAsset != null;

  @override
  void initState() {
    super.initState();
    if (_modal) _refreshDestinations();
  }

  @override
  void didUpdateWidget(T oldWidget) {
    if (oldWidget.backend != widget.backend ||
        oldWidget.walletId != widget.walletId) {
      _catalog++;
      _destination = null;
      _selectedAsset = null;
      _route = null;
      _networks = [];
      _choosing = false;
      if (_modal) _refreshDestinations();
    }
    super.didUpdateWidget(oldWidget);
  }

  Future<void> _refreshDestinations() async {
    final revision = ++_catalog;
    setState(() {
      _fetching = true;
      _partial = false;
    });
    try {
      final result = await _networkCatalog(widget.backend, sending: _sending);
      if (!mounted || revision != _catalog) return;
      _networks = _receiveAssets(result.rows);
      _partial = result.partial;
    } on WalletBackendException {
      if (mounted && revision == _catalog) _partial = true;
    } finally {
      if (mounted && revision == _catalog) setState(() => _fetching = false);
    }
  }

  void _native(int id) {
    setState(() => _choosing = false);
    if (!_networkSelected && id == _walletId) return;
    _selectedAsset = null;
    _route = null;
    _destination = null;
    _resetForm();
    _walletId = id;
    _initWallet();
  }

  void _chooseAsset(_ReceiveAsset asset) {
    _selectedAsset = asset;
    _chooseRoute(asset.routes.length == 1 ? asset.routes.keys.single : null);
  }

  void _chooseRoute(_RouteId? route) {
    _route = route;
    final options = _selectedAsset!.routes[route];
    if (options != null && options.length == 1) {
      _select(options.single);
    } else {
      _clearDestination();
    }
  }

  void _clearDestination([_NetworkDestination? destination]) {
    // Invalidate native polling and any delayed address from a prior route.
    _timer?.cancel();
    _generation++;
    _resetForm();
    setState(() {
      _choosing = false;
      _loading = false;
      _destination = destination;
    });
  }

  Future<void> _select(_NetworkDestination destination);
  Widget _dropdown<Option>(
    String label,
    Option? value,
    Map<Option, String> options,
    ValueChanged<Option> select,
  ) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: DropdownButtonFormField<Option>(
        key: ValueKey((label, _selectedAsset, value)),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          border: const OutlineInputBorder(),
        ),
        hint: Text('Select ${label.toLowerCase()}'),
        items: [
          for (final item in options.entries)
            DropdownMenuItem(
              value: item.key,
              child: Text(item.value, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: _sending && _busy
            ? null
            : (next) {
                if (next != null) select(next);
              },
      ),
    );
  }

  @override
  Widget? _walletPicker() {
    if (_sending && _networks.isEmpty && !_partial && !_choosing) {
      return super._walletPicker();
    }
    if (_wallets.length <= 1 && _networks.isEmpty && !_partial && !_choosing) {
      return null;
    }
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Asset',
            style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 6),
          if (_choosing)
            _ReceiveMenu(
              wallets: _wallets,
              networks: _networks,
              current: _selectedAsset,
              active: _walletId,
              partial: _partial,
              loading: _fetching,
              retry: _refreshDestinations,
              addAssets: widget is ReceiveScreen
                  ? (widget as ReceiveScreen).addAssets
                  : null,
              chooseNative: _native,
              chooseAsset: _chooseAsset,
              close: () => setState(() => _choosing = false),
            )
          else
            InkWell(
              key: ValueKey(_sending ? 'send-wallet' : 'receive-wallet'),
              onTap: _starting || (_sending && _busy)
                  ? null
                  : () => setState(() => _choosing = true),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: colors.outlineVariant, width: 1.5),
                ),
                child: _ReceiveRow(
                  wallet: {'asset': widget.asset, ..._wallet},
                  network: _selectedAsset,
                ),
              ),
            ),
          if (_selectedAsset case final asset? when !_choosing) ...[
            if (asset.routes.length > 1)
              _dropdown<_RouteId>('Network', _route, {
                for (final entry in asset.routes.entries)
                  entry.key: entry.value.first.route,
              }, _chooseRoute),
            if (asset.routes[_route] case final options?
                when options.length > 1)
              _dropdown<_NetworkDestination>('Wallet', _destination, {
                for (final option in options) option: option.profile,
              }, _select),
          ],
        ],
      ),
    );
  }
}

class _ReceiveScreenState extends _AssetTransferState<ReceiveScreen> {
  @override
  Future<void> _select(_NetworkDestination destination) async {
    _clearDestination(destination);
    _requesting = true;
    final request = _request;
    try {
      final address = await destination.address(context, widget.backend);
      if (!mounted || request != _request) return;
      if (address == null || address.trim().isEmpty) {
        _error = 'Unlock this wallet to view its address.';
      } else {
        _address = address;
      }
    } on Object catch (e) {
      if (mounted && request == _request) _error = e.toString();
    } finally {
      if (mounted && request == _request) setState(() => _requesting = false);
    }
  }

  String? _address;
  bool _requesting = false;
  int _request = 0;
  @override
  bool get _busy => _requesting;

  @override
  void _resetForm() {
    _request++;
    _address = null;
    _requesting = false;
    _error = null;
  }

  @override
  void _accountChanged() => _loadAddress();

  Future<void> _loadAddress({bool next = false}) async {
    if (!_synced || _accountNumber == null || _requesting) return;
    final request = ++_request;
    setState(() {
      _address = null;
      _requesting = true;
      _error = null;
    });
    try {
      final response = await widget.backend.call('receiveAddress', {
        'walletId': _walletId,
        'accountNumber': _accountNumber,
        'next': next,
      });
      if (!mounted || request != _request) return;
      final address = response['address'] as String?;
      if (address == null || address.trim().isEmpty) {
        throw const WalletBackendException('No address returned.');
      }
      _address = address;
    } on Object catch (error) {
      if (mounted && request == _request) _error = error.toString();
    } finally {
      if (mounted && request == _request) setState(() => _requesting = false);
    }
  }

  Future<void> _copyAddress() async {
    final address = _address;
    if ((!_networkSelected && !_synced) || address == null) return;
    await Clipboard.setData(ClipboardData(text: address));
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Address copied.')));
    }
  }

  @override
  List<Widget> _fields(BuildContext context) {
    final destination = _destination;
    if (_networkSelected && destination == null) return const [];
    if (destination == null && !_synced && !widget.embedded) return const [];
    final colors = Theme.of(context).colorScheme;
    Widget action(IconData icon, String label, VoidCallback run) => Expanded(
      flex: 2,
      child: InkWell(
        onTap: _address == null ? null : run,
        borderRadius: BorderRadius.circular(8),
        child: Column(
          children: [
            CircleAvatar(
              backgroundColor: colors.surfaceContainerHigh,
              foregroundColor: colors.onSurfaceVariant,
              radius: 22,
              child: Icon(icon, size: 21),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.onSurface, fontSize: 15),
            ),
          ],
        ),
      ),
    );
    return [
      const Divider(height: 24),
      const Text(
        'My Address',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 16),
      ),
      const SizedBox(height: 10),
      if (_error != null)
        _ScreenError(
          message: _error!,
          onRetry: destination == null
              ? _loadAddress
              : () => _select(destination),
        )
      else ...[
        Center(
          child: _address == null
              ? SizedBox.square(
                  dimension: 170,
                  child: Center(
                    child: _requesting
                        ? const CircularProgressIndicator()
                        : const Icon(Icons.qr_code_2, size: 144),
                  ),
                )
              : QrImageView(
                  key: const ValueKey('receive-qr'),
                  data: _address!,
                  size: 170,
                  backgroundColor: Colors.white,
                ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: colors.outlineVariant),
          ),
          child: Text(
            _address ?? '—',
            key: const ValueKey('receive-address'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.embedded) const Spacer(),
            action(
              Icons.copy_outlined,
              widget.embedded ? 'Copy' : 'Copy address',
              _copyAddress,
            ),
            if (destination == null)
              action(
                Icons.refresh,
                !widget.embedded && widget.wallets.isEmpty
                    ? 'Generate new address'
                    : 'Next Address',
                () => _loadAddress(next: true),
              ),
            if (widget.embedded) const Spacer(),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          destination == null
              ? 'Only send $_asset to this address.'
              : 'Only send ${destination.label} on ${destination.network} to this address.\n${destination.mainnet ? "" : "Test network · "}${destination.profile}',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
      if (_modal) const SizedBox(height: 14),
    ];
  }
}
