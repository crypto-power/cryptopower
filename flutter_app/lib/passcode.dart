import 'dart:io' show Platform;
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'backend/wallet_backend.dart';
import 'ui_session.dart' show GioSwitchTile;

const _channel = MethodChannel('com.dreacotdigital.cryptopower_flutter/wallet');
bool get usesWalletPasscode => Platform.isIOS || Platform.isAndroid;

class WalletAccess {
  const WalletAccess(
    this.credential, {
    this.enrolled = false,
    this.offerFace = false,
    this.biometricName = 'Face ID',
  });
  final String credential, biometricName;
  final bool enrolled, offerFace;

  static Future<WalletAccess?> request(
    BuildContext context,
    String title, {
    bool setup = false,
    Future<String?> Function()? legacy,
  }) async {
    Map<String, dynamic>? status;
    try {
      status = await _channel.invokeMapMethod<String, dynamic>(
        'passcode.status',
      );
    } on PlatformException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message ?? 'Keychain unavailable.')),
        );
      }
      return null;
    }
    if (!context.mounted || status == null) return null;
    final face = status['face'] == true;
    final name = status['biometricName'] as String? ?? 'Face ID';
    final create = status['configured'] != true;
    if (create && !setup) {
      final old = await legacy?.call();
      return old == null ? null : WalletAccess(old);
    }
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PasscodePage(
          create: create,
          title: title,
          face: face && !setup,
          biometricName: name,
          allowPassword: legacy != null,
        ),
      ),
    );
    if (result == null || !context.mounted) return null;
    if (result.isEmpty) {
      final old = await legacy?.call();
      return old == null ? null : WalletAccess(old);
    }
    return WalletAccess(
      result,
      enrolled: create,
      biometricName: name,
      offerFace: status['faceAvailable'] == true,
    );
  }

  Future<void> options(BuildContext context, WalletBackend backend) async {
    if (!enrolled || !context.mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _ProtectionOptions(this, backend),
      ),
    );
  }
}

class PasscodePage extends StatefulWidget {
  const PasscodePage({
    super.key,
    required this.create,
    required this.title,
    this.face = false,
    this.biometricName = 'Face ID',
    this.currentCredential,
    this.allowPassword = false,
  });
  final bool create, face, allowPassword;
  final String title, biometricName;
  final String? currentCredential;
  @override
  State<PasscodePage> createState() => _PasscodePageState();
}

class _PasscodePageState extends State<PasscodePage>
    with WidgetsBindingObserver {
  final input = TextEditingController();
  final focus = FocusNode();
  String? first, error;
  bool busy = false;
  int revision = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      revision++;
      first = null;
      input.clear();
      if (ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    first = null;
    input.dispose();
    focus.dispose();
    super.dispose();
  }

  void enter(String text) {
    if (busy) return;
    setState(() => error = null);
    if (text.length != 6) return;
    if (widget.create) {
      if (first == null) {
        setState(() {
          first = text;
          input.clear();
        });
        return;
      }
      if (first != text) {
        setState(() {
          first = null;
          input.clear();
          error = 'Passcodes did not match. Start again.';
        });
        return;
      }
    }
    submit(
      widget.currentCredential != null
          ? 'change'
          : widget.create
          ? 'create'
          : 'unlock',
      text,
    );
  }

  Future<void> submit(String method, [String? code]) async {
    if (busy) return;
    final current = revision;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final value = await _channel.invokeMethod<String>(
        'passcode.$method',
        method == 'change'
            ? {'pin': code, 'credential': widget.currentCredential}
            : code,
      );
      if (!mounted || revision != current) return;
      if (value == null || value.isEmpty) {
        throw PlatformException(code: 'empty');
      }
      Navigator.pop(context, value);
    } on PlatformException catch (e) {
      if (!mounted || revision != current) return;
      setState(() {
        busy = false;
        first = null;
        input.clear();
        error = e.message ?? 'Unable to unlock. Try again.';
      });
      focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final prompt = widget.create
        ? (first == null
              ? (widget.currentCredential == null
                    ? 'Create passcode'
                    : 'New passcode')
              : 'Confirm passcode')
        : 'Enter passcode';
    return _SetupPage(
      child: Column(
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: _SetupButton(
                  icon: Icons.close,
                  tooltip: 'Close',
                  onTap: busy ? null : () => Navigator.pop(context),
                ),
              ),
              const Text(
                'Passcode',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, size) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: size.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        prompt,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 32),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 22),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            ExcludeSemantics(
                              child: Row(
                                children: [
                                  for (var i = 0; i < 6; i++) ...[
                                    if (i != 0) const SizedBox(width: 12),
                                    Expanded(
                                      child: AspectRatio(
                                        aspectRatio: .92,
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            border: Border.all(
                                              color:
                                                  i == input.text.length &&
                                                      input.text.isNotEmpty
                                                  ? Theme.of(
                                                      context,
                                                    ).colorScheme.primary
                                                  : Theme.of(
                                                      context,
                                                    ).colorScheme.outline,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              9,
                                            ),
                                          ),
                                          child: Center(
                                            child: i < input.text.length
                                                ? const Icon(
                                                    Icons.circle,
                                                    size: 13,
                                                  )
                                                : null,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            Positioned.fill(
                              child: TextField(
                                controller: input,
                                focusNode: focus,
                                autofocus: true,
                                readOnly: busy,
                                keyboardType: TextInputType.number,
                                keyboardAppearance: Theme.of(
                                  context,
                                ).brightness,
                                obscureText: true,
                                autocorrect: false,
                                enableSuggestions: false,
                                enableInteractiveSelection: false,
                                enableIMEPersonalizedLearning: false,
                                showCursor: false,
                                style: const TextStyle(
                                  color: Colors.transparent,
                                ),
                                // Only the six cells should paint a focus border.
                                decoration: null,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(6),
                                ],
                                onChanged: enter,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 32),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 28),
                        child: Text(
                          error ??
                              (widget.create
                                  ? (first == null
                                        ? 'Choose six digits to unlock your wallet. Keep your recovery phrase safe in case you lose access to this device.'
                                        : 'Enter your six digits again to confirm.')
                                  : widget.title),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: error == null
                                ? Theme.of(context).colorScheme.onSurfaceVariant
                                : Theme.of(context).colorScheme.error,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      if (busy)
                        const Padding(
                          padding: EdgeInsets.only(top: 14),
                          child: LinearProgressIndicator(),
                        ),
                      if (widget.face)
                        TextButton.icon(
                          onPressed: busy ? null : () => submit('face'),
                          icon: Icon(
                            widget.biometricName != 'Face ID'
                                ? Icons.fingerprint
                                : Icons.face,
                          ),
                          label: Text('Use ${widget.biometricName}'),
                        ),
                      if (widget.allowPassword)
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => Navigator.pop(context, ''),
                          child: const Text('Use wallet password'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SetupPage extends StatelessWidget {
  const _SetupPage({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: child,
          ),
        ),
      ),
    ),
  );
}

class _SetupButton extends StatelessWidget {
  const _SetupButton({this.icon, required this.tooltip, required this.onTap});
  final IconData? icon;
  final String tooltip;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: Theme.of(context).colorScheme.surface,
      shape: StadiumBorder(
        side: BorderSide(color: Theme.of(context).dividerColor),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          height: 46,
          width: icon == null ? 66 : 46,
          child: icon == null
              ? Text(
                  tooltip,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                )
              : Icon(icon, size: 26),
        ),
      ),
    ),
  );
}

class _ProtectionOptions extends StatefulWidget {
  const _ProtectionOptions(this.access, this.backend);
  final WalletAccess access;
  final WalletBackend backend;
  @override
  State<_ProtectionOptions> createState() => _ProtectionOptionsState();
}

class _ProtectionOptionsState extends State<_ProtectionOptions>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  String get biometric => widget.access.biometricName;
  late bool face = widget.access.offerFace;
  bool busy = false, enabled = false;
  String? error;
  void next() {
    if (face) {
      setState(() {
        face = false;
        error = null;
      });
    } else {
      Navigator.pop(context);
    }
  }

  Future<void> enable() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (face) {
        if (!enabled) {
          enabled =
              await _channel.invokeMethod<bool>(
                'passcode.enableFace',
                widget.access.credential,
              ) ==
              true;
        }
        if (!enabled) throw StateError('$biometric unavailable');
      } else {
        final allowed = await widget.backend.systemAlerts(request: true);
        if (!allowed) throw StateError('Permission denied');
        await widget.backend.call('setPreference', {
          'name': 'notifications',
          'enabled': true,
        });
      }
      if (mounted) next();
    } on Object {
      if (mounted) {
        setState(
          () => error = face
              ? '$biometric unavailable. You can skip this step.'
              : 'Allow notifications in device settings or tap Skip.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: _SetupPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _SetupButton(
                icon: Icons.arrow_back,
                tooltip: 'Back',
                onTap: busy
                    ? null
                    : () {
                        if (!face && widget.access.offerFace) {
                          setState(() {
                            face = true;
                            error = null;
                          });
                        } else {
                          Navigator.pop(context);
                        }
                      },
              ),
              _SetupButton(tooltip: 'Skip', onTap: busy ? null : next),
            ],
          ),
          const SizedBox(height: 24),
          Text(
            face ? 'Protect your wallet' : 'Stay up to date',
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 28,
              letterSpacing: -.6,
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, size) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: size.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _ProtectionArt(face),
                      const SizedBox(height: 30),
                      Text(
                        face
                            ? 'Use $biometric to unlock your wallet and approve transfers.'
                            : 'Turn on notifications for wallet transaction updates.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: 16,
                          height: 1.4,
                        ),
                      ),
                      if (error != null)
                        Text(
                          error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          FilledButton.icon(
            onPressed: busy ? null : enable,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
            icon: Icon(
              face
                  ? (biometric != "Face ID" ? Icons.fingerprint : Icons.face)
                  : Icons.notifications_outlined,
            ),
            label: Text(
              busy
                  ? 'Please wait…'
                  : face
                  ? (enabled ? 'Continue' : 'Enable $biometric')
                  : 'Enable notifications',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    ),
  );
}

class _ProtectionArt extends StatelessWidget {
  const _ProtectionArt(this.face);
  final bool face;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      height: 168,
      width: 190,
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (final depth in [9.0, 4.0, 0.0])
            Transform.translate(
              offset: Offset(-depth, depth),
              child: Icon(
                face ? Icons.shield : Icons.notifications_rounded,
                size: 156,
                color: depth == 0
                    ? colors.primary
                    : depth == 4
                    ? colors.secondaryContainer
                    : colors.onSurfaceVariant,
              ),
            ),
          Transform.translate(
            offset: const Offset(26, 5),
            child: Transform.rotate(
              angle: (face ? 1 : -1) * math.pi / 13,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  gradient: LinearGradient(
                    colors: [colors.secondaryContainer, colors.surface],
                  ),
                  border: Border.all(color: colors.onSurfaceVariant),
                  boxShadow: [
                    BoxShadow(
                      color: colors.onSurfaceVariant,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      face
                          ? Icons.fingerprint
                          : Icons.account_balance_wallet_outlined,
                      color: colors.onSurface,
                      size: 28,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      face ? '••••' : 'Received',
                      style: TextStyle(
                        fontSize: face ? 22 : 15,
                        color: colors.onSurface,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class WalletProtectionSettings extends StatefulWidget {
  const WalletProtectionSettings({super.key});
  @override
  State<WalletProtectionSettings> createState() =>
      _WalletProtectionSettingsState();
}

class _WalletProtectionSettingsState extends State<WalletProtectionSettings> {
  Future<Map<String, dynamic>?> status = _channel
      .invokeMapMethod<String, dynamic>('passcode.status');
  bool busy = false;

  Future<String?> prompt(
    String title, {
    bool create = false,
    String? current,
  }) => Navigator.of(context).push<String>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => PasscodePage(
        title: title,
        create: create,
        currentCredential: current,
      ),
    ),
  );

  Future<void> update(bool configured, {bool? biometrics}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final credential = await prompt(
        'Enter your current wallet passcode.',
        create: !configured,
      );
      if (!mounted || credential == null || credential.isEmpty) return;
      if (biometrics != null) {
        final method = biometrics
            ? 'passcode.enableFace'
            : 'passcode.disableFace';
        if (await _channel.invokeMethod<bool>(method, credential) != true) {
          throw PlatformException(code: 'biometric');
        }
      } else if (configured) {
        final changed = await prompt(
          'New passcode',
          create: true,
          current: credential,
        );
        if (changed == null || !mounted) return;
      }
      if (mounted && biometrics == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              configured
                  ? 'Wallet passcode changed.'
                  : 'Passcode created. Switch existing password wallets in each wallet’s settings.',
            ),
          ),
        );
      }
    } on PlatformException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.message ?? 'Could not update wallet protection.'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          status = _channel.invokeMapMethod<String, dynamic>('passcode.status');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: status,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return ListTile(
          title: const Text('Wallet passcode'),
          subtitle: const Text('Unavailable. Tap to retry.'),
          onTap: () => setState(
            () => status = _channel.invokeMapMethod<String, dynamic>(
              'passcode.status',
            ),
          ),
        );
      }
      if (!snapshot.hasData) return const SizedBox.shrink();
      final data = snapshot.data!;
      final configured = data['configured'] == true;
      final enabled = data['biometricEnabled'] == true;
      final name = data['biometricName'] as String? ?? '';
      return Column(
        children: [
          ListTile(
            title: Text(
              configured ? 'Change wallet passcode' : 'Set up wallet passcode',
            ),
            trailing: const Icon(Icons.chevron_right, size: 18),
            onTap: busy ? null : () => update(configured),
          ),
          if (name.isNotEmpty || enabled)
            GioSwitchTile(
              title: Text(name.isEmpty ? 'Biometric unlock' : name),
              value: enabled,
              onChanged: busy
                  ? null
                  : (value) => update(configured, biometrics: value),
            ),
        ],
      );
    },
  );
}
