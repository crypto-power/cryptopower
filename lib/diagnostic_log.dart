import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'backend/wallet_backend.dart';

/// The bridge reads a bounded slice from the end of a log. Keep the text in
/// file order and put older slices above it as the reader scrolls up.
class DiagnosticLogPage extends StatefulWidget {
  const DiagnosticLogPage({
    super.key,
    required WalletBackend this.backend,
    this.walletId,
  }) : preview = null,
       title = walletId == null ? 'Application log' : 'Wallet log';

  const DiagnosticLogPage.preview({
    super.key,
    required this.title,
    this.preview,
  }) : backend = null,
       walletId = null;

  final WalletBackend? backend;
  final int? walletId;
  final String? preview;
  final String title;

  @override
  State<DiagnosticLogPage> createState() => _DiagnosticLogPageState();
}

typedef _LogSlice = ({
  String text,
  int? older,
  bool sessionOnly,
  bool historyUnavailable,
});

class _DiagnosticLogPageState extends State<DiagnosticLogPage> {
  final _scroll = ScrollController();
  final _slices = <_LogSlice>[];
  Timer? _timer;
  bool _reading = false, _copying = false, _failed = false;
  String? _olderError;

  @override
  void initState() {
    super.initState();
    if (widget.backend == null) {
      _slices.add((
        text: widget.preview ?? '',
        older: null,
        sessionOnly: false,
        historyUnavailable: false,
      ));
      return;
    }
    _scroll.addListener(_onScroll);
    _load();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_atEnd &&
          ModalRoute.isCurrentOf(context) == true &&
          (WidgetsBinding.instance.lifecycleState == null ||
              WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed)) {
        _load();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  bool get _atEnd => !_scroll.hasClients || _scroll.position.pixels <= 1;
  bool get _hasText => _slices.any((p) => p.text.isNotEmpty);

  Future<_LogSlice> _read(int? cursor) async {
    final data = await widget.backend!.call(
      widget.walletId == null ? 'applicationLog' : 'walletLog',
      {'walletId': ?widget.walletId, 'cursor': ?cursor},
    );
    final older = data['cursor'] as int?;
    if (older != null && (older <= 0 || (cursor != null && older >= cursor))) {
      throw const FormatException('Invalid log cursor');
    }
    return (
      text: data['log'] as String,
      older: older,
      sessionOnly: data['sessionOnly'] == true,
      historyUnavailable: data['historyUnavailable'] == true,
    );
  }

  void _onScroll() {
    final cursor = _slices.lastOrNull?.older;
    if (mounted &&
        cursor != null &&
        _olderError == null &&
        (!_hasText ||
            (_scroll.hasClients && _scroll.position.extentAfter < 240))) {
      _load(cursor);
    }
  }

  Future<void> _load([int? cursor]) async {
    if (_reading || _copying) return;
    _reading = true;
    try {
      final slice = await _read(cursor);
      if (!mounted) return;
      // The reader may have scrolled up during a slow live refresh.
      if (cursor == null && !_atEnd) return;
      if (cursor == null && _slices.firstOrNull == slice && !_failed) return;
      setState(() {
        if (cursor == null) {
          _failed = false;
          if (_slices.firstOrNull == slice) return;
          _slices.clear();
        }
        _olderError = null;
        _slices.add(slice);
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        if (cursor == null) {
          _failed = true;
        } else {
          _olderError =
              e is WalletBackendException && e.message == 'log_history_rotated'
              ? 'Older entries have rotated out of storage.'
              : 'Couldn’t read older entries.';
        }
      });
    } finally {
      _reading = false;
      if (mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _onScroll());
      }
    }
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
  }

  Future<void> _copy() async {
    if (_copying || !_hasText) return;
    setState(() => _copying = true);
    try {
      // Freeze the displayed end of the log. New writes cannot shift older
      // cursors. Fetch the rest only on request, without moving the viewport.
      final pages = _slices.toList();
      while (pages.last.older != null) {
        final page = await _read(pages.last.older);
        if (!mounted) return;
        pages.add(page);
      }
      if (pages.last.historyUnavailable) {
        _notice(
          'Couldn’t copy the entire log. Part of the saved log is unavailable.',
        );
        return;
      }
      final text = pages.reversed
          .map((p) => p.text)
          .where((v) => v.isNotEmpty)
          .join('\n');
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) _notice('Copied!');
    } on Object {
      if (mounted) _notice('Couldn’t copy the log. Try again.');
    } finally {
      if (mounted) setState(() => _copying = false);
    }
  }

  Widget _message(String text, {VoidCallback? retry}) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    child: Row(
      children: [
        Expanded(child: Text(text)),
        if (retry != null)
          TextButton(onPressed: retry, child: const Text('Retry')),
      ],
    ),
  );

  Widget _body(BuildContext context) {
    if (_slices.isEmpty && !_failed) {
      return const Center(child: CircularProgressIndicator());
    }
    if (!_hasText && !_failed && _slices.lastOrNull?.older == null) {
      return _message('No entries at the selected log level.');
    }
    final olderError = _olderError;
    return Column(
      children: [
        if (_failed)
          _message(
            _hasText ? 'Couldn’t refresh the log.' : 'Couldn’t read the log.',
            retry: () => _load(),
          ),
        if (_slices.firstOrNull?.sessionOnly == true)
          _message(
            'Storage unavailable. Showing recent events from this session.',
          ),
        if (_slices.lastOrNull?.historyUnavailable == true)
          _message('Part of the saved log is unavailable.'),
        if (olderError != null)
          _message(olderError, retry: () => _load(_slices.last.older)),
        if (_hasText)
          Expanded(
            child: Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: Align(
                alignment: Alignment.topCenter,
                child: SelectionArea(
                  child: ListView.builder(
                    controller: _scroll,
                    reverse: true,
                    shrinkWrap:
                        _slices.length == 1 && _slices.last.older == null,
                    padding: const EdgeInsets.all(15),
                    itemCount: _slices.length,
                    itemBuilder: (context, index) => Text(
                      _slices[index].text,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: 16,
                        height: 1.28,
                        letterSpacing: 0,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: const BackButton(),
      leadingWidth: 46,
      titleSpacing: 0,
      title: Text(
        widget.title,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      ),
      actions: [
        IconButton(
          tooltip: 'Copy',
          onPressed: _hasText && !_copying ? _copy : null,
          icon: const Icon(Icons.copy_outlined, size: 22),
        ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: _body(context),
          ),
        ),
      ),
    ),
  );
}
