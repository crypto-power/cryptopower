import 'package:qr_flutter/qr_flutter.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'app_updates.dart';
import 'passcode.dart';
import 'live_trade.dart';
import 'bitcoin_mixer.dart';
import 'evm_wallet.dart';
import 'chain_wallet.dart';
import 'asset_badge.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'wallet_services.dart';
import 'backend/operations.dart';
import 'dart:async';
import 'trade_views.dart';
import 'recovery_entry.dart';
import 'ui_session.dart';
import 'gio_preferences.dart';
import 'package:flutter/material.dart';

import 'backend/wallet_backend.dart';
import 'wallet_screens.dart';
import 'transaction_export.dart';
import 'gio_shell.dart';
import 'gio_overview.dart';
import 'gio_details.dart';
import 'seed_backup.dart';
import 'gio_features.dart';
import 'gio_settings.dart';

part 'wallet_list.dart';
part 'instant_wallet.dart';
part 'profiles.dart';
part 'dashboard.dart';
part 'live_governance.dart';
part 'transactions.dart';
part 'staking_activity.dart';

const _pageBackground = Color(0xFFF3F5F6);
const _navy = Color(0xFF091440);
const _primary = Color(0xFF2970FF);

ThemeData _theme(bool dark, double width) {
  final surface = dark ? const Color(0xff252525) : Colors.white;
  final background = dark ? const Color(0xff121212) : _pageBackground;
  final primary = dark ? const Color(0xff57b6ff) : _primary;
  final text = dark ? const Color(0xdeffffff) : _navy;
  final divider = dark ? const Color(0xff3d3d3d) : const Color(0xffe6eaed);
  final scheme = ColorScheme.fromSeed(
    seedColor: primary,
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: primary,
    onPrimary: dark ? _navy : Colors.white,
    onSurface: text,
    onSurfaceVariant: dark ? const Color(0x99ffffff) : const Color(0xff3d5873),
    error: const Color(0xffed6d47),
    secondaryContainer: dark
        ? const Color(0xff363636)
        : const Color(0xffe4f6ff),
    onSecondaryContainer: primary,
    surface: surface,
    outlineVariant: divider,
  );
  const buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(8)),
  );
  const cardShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(14)),
  );
  const buttonText = TextStyle(
    fontFamily: 'Source Sans 3',
    fontSize: 16,
    fontWeight: FontWeight.w600,
  );
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(8),
    borderSide: BorderSide(color: divider),
  );
  return ThemeData(
    fontFamily: 'Source Sans 3',
    colorScheme: scheme,
    scaffoldBackgroundColor: background,
    dividerColor: divider,
    appBarTheme: AppBarTheme(
      backgroundColor: background,
      foregroundColor: text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: 'Source Sans 3',
        color: text,
        fontWeight: FontWeight.w600,
        fontSize: 20,
      ),
    ),
    cardTheme: CardThemeData(
      color: surface,
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: cardShape,
    ),
    dialogTheme: DialogThemeData(
      constraints: BoxConstraints(
        minWidth: (width - 32).clamp(0.0, 440.0),
        maxWidth: 560,
      ),
      backgroundColor: surface,
      shape: cardShape,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: buttonShape,
        textStyle: buttonText,
        minimumSize: const Size(80, 44),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: buttonShape,
        textStyle: buttonText,
        minimumSize: const Size(80, 44),
        side: BorderSide(color: primary),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(borderSide: BorderSide(color: primary)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? primary
            : const Color(0xffc4cbd2),
      ),
    ),
    listTileTheme: const ListTileThemeData(
      minVerticalPadding: 10,
      horizontalTitleGap: 12,
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: primary,
      indicatorColor: primary,
      dividerColor: divider,
      labelStyle: buttonText,
    ),
  );
}

void main() {
  runApp(CryptopowerApp());
}

class CryptopowerApp extends StatelessWidget {
  CryptopowerApp({
    super.key,
    WalletBackend? backend,
    this.home,
    this.themeMode = ThemeMode.light,
  }) : backend = backend ?? WalletBackend.platform();

  final Widget? home;
  final ThemeMode themeMode;
  final WalletBackend backend;

  @override
  Widget build(BuildContext context) {
    return DisplayPreferences(
      child: Builder(
        builder: (context) => MaterialApp(
          title: 'Dreacot Wallet',

          debugShowCheckedModeBanner: false,
          themeMode: DisplayPreferences.of(context)?.theme ?? themeMode,
          darkTheme: _theme(true, MediaQuery.sizeOf(context).width),
          theme: _theme(false, MediaQuery.sizeOf(context).width),
          home: home ?? WelcomeScreen(backend: backend, checkLaunch: true),
        ),
      ),
    );
  }
}

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.backend, this.onComplete});
  final VoidCallback? onComplete;

  final WalletBackend backend;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _controller = PageController();
  int _page = 0;

  static const _pages = [
    (
      asset: 'assets/ic_multi_wallet.png',
      title: 'Multi-wallet support',
      subtitle: 'Send, receive and exchange Decred, Bitcoin and Litecoin.',
    ),
    (
      asset: 'assets/ic_cross_platform.png',
      title: 'Cross platform',
      subtitle: 'Dreacot Wallet is available on desktop and mobile.',
    ),
    (
      asset: 'assets/ic_integrated_exchange.png',
      title: 'Integrated Exchange',
      subtitle: 'Easily exchange coins within the app.',
    ),
  ];

  void _next() {
    if (_page < _pages.length - 1) {
      _controller.nextPage(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => SetupTypeScreen(
            backend: widget.backend,
            onComplete: widget.onComplete,
          ),
        ),
      );
    }
  }

  void _skip() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SetupTypeScreen(
          backend: widget.backend,
          onComplete: widget.onComplete,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mobile = MediaQuery.sizeOf(context).width <= 600;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final short = box.maxHeight < 540;
            final gap = short
                ? 20.0
                : mobile
                ? 65.0
                : 24.0;
            final imageHeight = short ? 125.0 : 172.0;
            final pageHeight =
                imageHeight +
                gap +
                15 +
                (mobile ? 60 : 80) * scale +
                (box.maxWidth < 370 || scale > 1 ? 48 * scale : 0);
            final next = FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: Size(0, mobile ? 45 : 51),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                textStyle: const TextStyle(
                  fontFamily: 'Source Sans 3',
                  fontSize: 16,
                  fontWeight: FontWeight.normal,
                ),
              ),
              onPressed: _next,
              child: GioLabel(_page == 2 ? 'Get Started' : 'Next'),
            );
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          height: pageHeight,
                          child: PageView.builder(
                            controller: _controller,
                            onPageChanged: (index) =>
                                setState(() => _page = index),
                            itemCount: _pages.length,
                            itemBuilder: (context, index) {
                              final page = _pages[index];
                              return Column(
                                children: [
                                  Image.asset(
                                    page.asset,
                                    width: 282,
                                    height: imageHeight,
                                    fit: BoxFit.fill,
                                  ),
                                  SizedBox(height: gap),
                                  Flexible(
                                    child: SingleChildScrollView(
                                      child: Column(
                                        children: [
                                          Text(
                                            page.title,
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                              fontSize: 32,
                                              height: 1.25,
                                              fontWeight: FontWeight.bold,
                                              letterSpacing: 0,
                                            ),
                                          ),
                                          const SizedBox(height: 15),
                                          Text(
                                            page.subtitle,
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: mobile ? 14 : 16,
                                              height: 1.28,
                                              color: colors.onSurface,
                                              letterSpacing: 0,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 22),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (int dot = 0; dot < _pages.length; dot++)
                              Container(
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                ),
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: dot == _page
                                      ? colors.primary
                                      : const Color(0xffc4c4c4),
                                ),
                              ),
                          ],
                        ),
                        SizedBox(
                          height: short
                              ? 24
                              : mobile
                              ? 99
                              : 35,
                        ),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: mobile ? 340 : 420,
                          ),
                          child: _page == 2
                              ? SizedBox(width: double.infinity, child: next)
                              : Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                        textStyle: const TextStyle(
                                          fontFamily: 'Source Sans 3',
                                          fontWeight: FontWeight.normal,
                                          fontSize: 16,
                                        ),
                                      ),
                                      onPressed: _skip,
                                      child: const GioLabel('Skip'),
                                    ),
                                    next,
                                  ],
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class SetupTypeScreen extends StatefulWidget {
  const SetupTypeScreen({super.key, required this.backend, this.onComplete});
  final VoidCallback? onComplete;

  final WalletBackend backend;

  @override
  State<SetupTypeScreen> createState() => _SetupTypeScreenState();
}

class _SetupTypeScreenState extends State<SetupTypeScreen> {
  bool _recommended = true;

  bool saving = false;

  Future<void> _continue() async {
    if (saving) return;
    if (!_recommended) {
      final done = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (ctx) => AppSettings(
            backend: widget.onComplete == null ? null : widget.backend,
            onContinue: () => Navigator.of(ctx).pop(true),
          ),
        ),
      );
      if (!mounted || done != true) return;
    } else if (widget.onComplete != null) {
      setState(() => saving = true);
      try {
        for (final name in [
          if (!usesWalletPasscode) 'notifications',
          'Governance API(s)',
          'Exchange API',
          'Fee Rates API',
          'VSP API',
          'Check for Update API',
          'exchange',
        ]) {
          await widget.backend.call('setPreference', {
            'name': name,
            if (name == 'exchange') 'value': 'binance' else 'enabled': true,
          });
        }
        if (mounted && !usesWalletPasscode) {
          await widget.backend.systemAlerts(request: true);
        }
      } on Object catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Could not finish setup. $e')));
        }
        return;
      } finally {
        if (mounted) setState(() => saving = false);
      }
      if (!mounted) return;
    }
    if (widget.onComplete != null) {
      Navigator.of(context).pop();
      widget.onComplete!();
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => WelcomeScreen(backend: widget.backend),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 58, 12, 58),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: (box.maxHeight - 116).clamp(
                        0,
                        double.infinity,
                      ),
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              translate(context, 'Choose a setup type'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 38),
                            _SetupChoice(
                              title: 'Recommended',
                              description:
                                  'Enable transaction notifications, Binance rates and network APIs.',
                              selected: _recommended,
                              onTap: () => setState(() => _recommended = true),
                            ),
                            const SizedBox(height: 12),
                            _SetupChoice(
                              title: 'Advanced',
                              description:
                                  'Allow to customize all settings. Recommended for advanced users.',
                              selected: !_recommended,
                              onTap: () => setState(() => _recommended = false),
                            ),
                            SizedBox(height: box.maxHeight > 680 ? 109 : 20),
                            SizedBox(
                              width: double.infinity,
                              height: 45,
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  textStyle: const TextStyle(
                                    fontFamily: 'Source Sans 3',
                                    fontSize: 16,
                                    fontWeight: FontWeight.normal,
                                  ),
                                ),
                                onPressed: saving ? null : _continue,
                                child: const GioLabel('Next'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Row(
                children: [
                  const SizedBox(width: 8),
                  BackButton(
                    color: colors.onSurfaceVariant,
                    style: const ButtonStyle(
                      iconSize: WidgetStatePropertyAll(18),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      translate(context, 'Language'),
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Container(
                    width: 120,
                    height: 40,
                    margin: const EdgeInsets.all(10),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: colors.outlineVariant,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const LanguageMenu(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SetupChoice extends StatelessWidget {
  const _SetupChoice({
    required this.title,
    required this.description,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String description;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        constraints: const BoxConstraints(minHeight: 116),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? _primary : Colors.transparent,
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    translate(context, title),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  icon: Icon(
                    Icons.info,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    size: 20,
                  ),
                  tooltip: 'About $title',
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: Text(translate(context, title)),
                      content: Text(
                        title == 'Advanced'
                            ? 'Advanced setup lets you review each network service separately.'
                            : 'Recommended setup enables transaction notifications and connects to Binance for exchange rates. It allows exchange, VSP, fee rate, governance and update services.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const GioLabel('Got it'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              translate(context, description),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 16,
                height: 1.2,
                letterSpacing: 0,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({
    super.key,
    required this.backend,
    this.checkLaunch = false,
  });
  final bool checkLaunch;

  final WalletBackend backend;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  String _network = 'Connecting…';
  String selectedNetwork = const String.fromEnvironment(
    'CRYPTOPOWER_NETWORK',
    defaultValue: 'mainnet',
  );
  bool startupLocked = false, connected = false, busy = true;
  bool onboarding = false;
  bool evmAvailable = false;
  String? _backendError;
  List<Map<String, dynamic>> _wallets = [];

  @override
  void initState() {
    super.initState();
    _initializeBackend();
  }

  @override
  void dispose() {
    widget.backend.close();
    super.dispose();
  }

  Future<void> _initializeBackend() async {
    try {
      var status = connected
          ? await widget.backend.call('status')
          : await widget.backend.initialize(selectedNetwork);
      connected = true;
      if (!mounted) return;
      if (status['startupLocked'] == true) {
        setState(() => startupLocked = true);
        final pass = await showDialog<String>(
          context: context,
          builder: (_) => const BackupPassword(
            title: 'Unlock Dreacot Wallet',
            label: 'Startup password',
          ),
        );
        if (!mounted) return;
        if (pass == null) {
          setState(() => busy = false);
          return;
        }
        status = await widget.backend.call('openWallets', {'passphrase': pass});
      }
      if (!mounted) return;
      // Open the wallet databases after startup authentication. Spending
      // keys stay locked until the user explicitly authorizes an operation.
      if (widget.checkLaunch &&
          !startupLocked &&
          (status['wallets'] as List).any((w) => w['opened'] == false)) {
        status = await widget.backend.call('openWallets', {'passphrase': ''});
      }
      if (!mounted) return;
      final wasLocked = startupLocked;
      startupLocked = false;
      if (widget.checkLaunch) {
        final launch = await widget.backend.call('recordLaunch');
        if (!mounted) return;
        onboarding =
            !wasLocked &&
            status['startupSecuritySet'] != true &&
            (status['wallets'] as List).isEmpty &&
            launch['firstLaunch'] == true;
      }
      if (status['settings'] case final Map prefs) {
        DisplayPreferences.of(context)?.load(widget.backend, prefs);
      }
      if (!mounted) return;
      setState(() {
        evmAvailable = status['evmAvailable'] == true;
        final network = status['network'] as String?;
        _network = network == null || network.isEmpty
            ? 'Mainnet'
            : '${network[0].toUpperCase()}${network.substring(1)}';
        final wallets = status['wallets'];
        _wallets = wallets is List
            ? wallets
                  .map((wallet) => Map<String, dynamic>.from(wallet as Map))
                  .toList()
            : [];
        _backendError = null;
      });
      if (widget.checkLaunch && _wallets.isNotEmpty) {
        final wallet = _wallets.first;
        unawaited(
          openPage(
            context,
            WalletHomeScreen(
              backend: widget.backend,
              walletId: wallet['id'],
              name: wallet['name'],
              asset: wallet['asset'],
            ),
          ).then((_) {
            if (mounted) _refreshWallets();
          }),
        );
      } else if (widget.checkLaunch && !onboarding && WalletUpdates.supported) {
        unawaited(WalletUpdates.instance.check(context, widget.backend));
      }
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _network = selectedNetwork;
        _backendError = error.toString();
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _openExistingWallet(Map<String, dynamic> wallet) async {
    await _openWallet(context, widget.backend, wallet, showInfo: false);
    if (mounted) _refreshWallets();
  }

  Future<void> _refreshWallets() async {
    try {
      final status = await widget.backend.call('status');
      if (!mounted) return;
      final wallets = status['wallets'];
      setState(() {
        _wallets = wallets is List
            ? wallets
                  .map((wallet) => Map<String, dynamic>.from(wallet as Map))
                  .toList()
            : [];
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _backendError = error.toString());
    }
  }

  Future<void> _showWalletOptions(BuildContext context) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => WalletSelectionScreen(
          backend: widget.backend,
          existingWallets: _wallets.isNotEmpty,
        ),
      ),
    );
    if (mounted) await _refreshWallets();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.checkLaunch && busy && !startupLocked) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (onboarding) {
      return OnboardingScreen(
        backend: widget.backend,
        onComplete: () => setState(() => onboarding = false),
      );
    }
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final mobile = constraints.maxWidth <= 600;
                  final compact =
                      constraints.maxHeight < 624 ||
                      _wallets.isNotEmpty ||
                      _backendError != null;
                  return SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 48,
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: (constraints.maxHeight - 96).clamp(
                          0,
                          double.infinity,
                        ),
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Image.asset(
                                'assets/appicon.png',
                                width: 150,
                                height: 150,
                                semanticLabel: 'Dreacot Wallet logo',
                              ),
                              const SizedBox(height: 24),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  'DREACOT WALLET',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: mobile ? 36 : 60,
                                    height: 1.25,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                _network,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w500,
                                  height: 1.25,
                                ),
                              ),
                              if (_backendError != null) ...[
                                const SizedBox(height: 12),
                                Text(
                                  'Wallet backend unavailable: $_backendError',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 24),
                              Text(
                                translate(
                                  context,
                                  'Welcome to Dreacot Wallet.',
                                ),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: mobile ? 18 : 24,
                                  letterSpacing: 0,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                  height: 1.25,
                                ),
                              ),
                              if (_wallets.isNotEmpty) ...[
                                const SizedBox(height: 24),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    'Your wallets',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                for (final wallet in _wallets)
                                  Card(
                                    child: ListTile(
                                      title: Text(
                                        wallet['name'] as String? ?? 'Wallet',
                                      ),
                                      subtitle: Text(
                                        '${wallet['asset'] as String? ?? ''}'
                                        '${wallet['watchOnly'] == true ? ' · Watch-only' : ''}',
                                      ),
                                      trailing: const Icon(Icons.chevron_right),
                                      onTap: () => _openExistingWallet(wallet),
                                    ),
                                  ),
                              ],
                              SizedBox(
                                height: compact || evmAvailable
                                    ? 16
                                    : mobile
                                    ? 268
                                    : 100,
                              ),
                              SizedBox(
                                width: 350,
                                height: 41,
                                child: FilledButton(
                                  onPressed: busy
                                      ? null
                                      : startupLocked || _backendError != null
                                      ? () {
                                          setState(() => busy = true);
                                          _initializeBackend();
                                        }
                                      : () => _showWalletOptions(context),
                                  child: GioLabel(
                                    startupLocked
                                        ? 'Unlock'
                                        : _backendError != null
                                        ? 'Retry'
                                        : 'Add wallet',
                                  ),
                                ),
                              ),
                              if (evmAvailable &&
                                  !busy &&
                                  !startupLocked &&
                                  _backendError == null) ...[
                                const SizedBox(height: 24),
                                EvmEntry(widget.backend),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (!widget.checkLaunch)
              const Positioned(left: 8, top: 0, child: BackButton()),
          ],
        ),
      ),
    );
  }
}

class WalletSelectionScreen extends StatefulWidget {
  const WalletSelectionScreen({
    super.key,
    required this.backend,
    this.initialAsset = 'DCR',
    this.existingWallets = false,
  });
  final String initialAsset;
  final bool existingWallets;

  final WalletBackend backend;

  @override
  State<WalletSelectionScreen> createState() => _WalletSelectionState();
}

class _WalletSelectionState extends State<WalletSelectionScreen> {
  late String asset = widget.initialAsset;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 70,
        leadingWidth: 46,
        titleSpacing: 0,
        leading: IconButton(
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: Icon(
            Icons.arrow_back,
            size: 18,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        title: const Text(
          'Create wallet',
          style: TextStyle(fontWeight: FontWeight.normal, fontSize: 18),
        ),
      ),
      body: SafeArea(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 3, 34, 24),
            children: [
              const Text(
                'Multi-asset wallet',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              const Text(
                'One 24-word phrase protects all assets in this profile. Anyone with it can spend them all.',
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => widget.existingWallets
                        ? ProfileAssets(
                            widget.backend,
                            newProfile: true,
                            restore: false,
                          )
                        : WalletSetupScreen(
                            backend: widget.backend,
                            profile: true,
                            initialAsset: asset,
                          ),
                  ),
                ),
                child: const Text('Create multi-asset wallet'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => widget.existingWallets
                        ? ProfileAssets(
                            widget.backend,
                            newProfile: true,
                            restore: true,
                          )
                        : WalletSetupScreen(
                            backend: widget.backend,
                            profile: true,
                            restore: true,
                          ),
                  ),
                ),
                child: const Text('Restore multi-asset wallet'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ProfileAssets(widget.backend),
                  ),
                ),
                child: const Text('Add assets to a profile'),
              ),
              const Divider(),
              const Text(
                'Standalone wallet · Select Asset Type',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: asset,
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  fillColor: Theme.of(context).colorScheme.outlineVariant,
                ),
                items: [
                  for (final (ticker, image) in const [
                    ('DCR', 'logo_dcr'),
                    ('BTC', 'go_logo_btc'),
                    ('LTC', 'go_logo_ltc'),
                  ])
                    DropdownMenuItem(
                      value: ticker,
                      child: Row(
                        children: [
                          Image.asset(
                            'assets/$image.png',
                            width: 21,
                            height: 24,
                          ),
                          const SizedBox(width: 7),
                          Text(
                            ticker,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => asset = v);
                },
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    flex: 10,
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => WalletSetupScreen(
                            initialAsset: asset,
                            backend: widget.backend,
                          ),
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Theme.of(
                          context,
                        ).colorScheme.onSurfaceVariant,
                        side: BorderSide.none,
                        backgroundColor: Theme.of(context).colorScheme.surface,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 10,
                        ),
                        textStyle: const TextStyle(
                          fontFamily: "Source Sans 3",
                          fontSize: 16,
                        ),
                      ),
                      child: const GioLabel('New wallet'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 18,
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => WalletSetupScreen(
                            initialAsset: asset,
                            backend: widget.backend,
                            restore: true,
                          ),
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Theme.of(
                          context,
                        ).colorScheme.onSurfaceVariant,
                        side: BorderSide.none,
                        backgroundColor: Theme.of(context).colorScheme.surface,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 10,
                        ),
                        textStyle: const TextStyle(
                          fontFamily: "Source Sans 3",
                          fontSize: 16,
                        ),
                      ),
                      child: const GioLabel('Restore existing wallet'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => WalletSetupScreen(
                      initialAsset: asset,
                      backend: widget.backend,
                      watchOnly: true,
                    ),
                  ),
                ),
                child: const GioLabel('Import a watch-only wallet'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class WalletSetupScreen extends StatefulWidget {
  const WalletSetupScreen({
    super.key,
    required this.backend,
    this.initialAsset = 'DCR',
    this.restore = false,
    this.watchOnly = false,
    this.profile = false,
    this.profileChoices,
  });

  final Map<String, Object?>? profileChoices;
  final WalletBackend backend;
  final String initialAsset;
  final bool restore;
  final bool watchOnly;
  final bool profile;

  @override
  State<WalletSetupScreen> createState() => _WalletSetupScreenState();
}

class _WalletSetupScreenState extends State<WalletSetupScreen>
    with WidgetsBindingObserver {
  final _nameController = TextEditingController();
  final _passphraseController = TextEditingController();
  final _confirmationController = TextEditingController();
  final _seedController = TextEditingController();
  final _xpubController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  late String _asset = widget.initialAsset;
  int _seedWordCount = 12;
  bool _instant = false;
  bool _submitting = false;
  bool _enteredSeed = false;
  Map<String, dynamic>? _createdWallet;
  String? _error;

  int _restoreRevision = 0;
  int _backgroundRevision = 0;
  bool _restoring = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!widget.restore && !widget.watchOnly) {
      _nameController.text = 'wallet-1';
      _suggestAvailableName();
    }
  }

  bool _nameEdited = false;

  Future<void> _suggestAvailableName() async {
    try {
      final status = await widget.backend.call('status');
      final wallets = (status['wallets'] as List? ?? []).cast<Map>();
      if (wallets.isEmpty || !mounted || _nameEdited) return;
      final names = <String>{
        for (final wallet in wallets)
          (wallet['name'] as String).trim().toLowerCase(),
      };
      if (widget.profile) {
        final info = await widget.backend.call('profiles');
        for (final profile in (info['profiles'] as List? ?? []).cast<Map>()) {
          names.add((profile['name'] as String).trim().toLowerCase());
        }
      }
      if (!mounted || _nameEdited || _submitting) return;
      var index = 1;
      while (names.contains('wallet-$index') ||
          const [
            'btc',
            'ltc',
            'dcr',
          ].any((asset) => names.contains('wallet-$index · $asset'))) {
        index++;
      }
      if (index > 1) _nameController.text = 'wallet-$index';
    } on WalletBackendException {
      // Creation still checks for duplicate names if the suggestion lookup fails.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _backgroundRevision++;
    }
    if (!widget.restore ||
        state == AppLifecycleState.resumed ||
        !_enteredSeed) {
      return;
    }
    _seedController.clear();
    _passphraseController.clear();
    _confirmationController.clear();
    setState(() {
      _restoreRevision++;
      _error = null;
      // An already dispatched restore may still commit. Keep the form
      // disabled until it returns, then require re-entry on failure.
      if (!_restoring) {
        _enteredSeed = false;
        _submitting = false;
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _nameController.dispose();
    _passphraseController.dispose();
    _confirmationController.dispose();
    _seedController.dispose();
    _xpubController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
    });

    final revision = _restoreRevision;
    final background = _backgroundRevision;
    WalletAccess? access;
    try {
      final params = <String, Object?>{
        if (widget.profileChoices == null)
          'asset': _asset
        else
          'seedOnly': true,
        if (_instant) 'instant': true,
        'name': _nameController.text.trim(),
      };
      if (widget.watchOnly) {
        params['extendedPublicKey'] = _xpubController.text.trim();
      } else {
        if (!usesWalletPasscode) {
          params['passphrase'] = _passphraseController.text;
        }
        params['seedWordCount'] = widget.profile
            ? 24
            : widget.restore
            ? _seedController.text.trim().split(RegExp(r'\s+')).length
            : _seedWordCount;
      }
      if (widget.profile && widget.restore && widget.profileChoices == null) {
        final info = await widget.backend.call('profiles');
        if (!mounted || revision != _restoreRevision) return;
        if (info['mainnet'] == true) {
          if (!await confirmAction(
            context,
            'Restore on mainnet?',
            'Restore BTC, LTC, DCR, EVM, Solana and TRON accounts and start wallet discovery. Use standalone restore for older Litecoin wallets.',
          )) {
            if (mounted && revision == _restoreRevision) {
              setState(() => _submitting = false);
            }
            return;
          }
          params['confirmMainnet'] = true;
        }
        params['sync'] = true;
      }
      if (!mounted || revision != _restoreRevision) return;
      if (usesWalletPasscode && !widget.watchOnly) {
        access = await WalletAccess.request(
          context,
          'Unlock to continue',
          setup: true,
        );
        if (!mounted) return;
        if (access == null ||
            revision != _restoreRevision ||
            background != _backgroundRevision) {
          setState(() => _submitting = false);
          return;
        }
        params['passphrase'] = access.credential;
      }
      _restoring = widget.restore;
      final wallet = await widget.backend.call(
        widget.profile
            ? (widget.restore ? 'restoreProfile' : 'createProfile')
            : widget.watchOnly
            ? 'importWatchOnly'
            : widget.restore
            ? 'restoreWallet'
            : 'createWallet',
        widget.restore
            ? {...params, 'seed': _seedController.text.trim()}
            : params,
      );
      if (!mounted) return;

      _seedController.clear();
      if (access != null) {
        await access.options(context, widget.backend);
        if (!mounted) return;
      }
      if (wallet['syncWarning'] != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(wallet['syncWarning'] as String)),
        );
      }
      if (widget.restore && widget.profileChoices != null) {
        try {
          await widget.backend.call('addProfileAssets', {
            ...widget.profileChoices!,
            'walletId': wallet['id'],
            'passphrase': params['passphrase'],
          });
          if (mounted) Navigator.pop(context, true);
        } on Object catch (e) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Profile restored. Review Add assets. $e')),
          );
          Navigator.pop(context, false);
        }
        return;
      }
      if (widget.restore || widget.watchOnly) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => WalletHomeScreen(
              backend: widget.backend,
              walletId: wallet['id'] as int,
              name: wallet['name'] as String? ?? _nameController.text.trim(),
              asset: wallet['asset'] as String? ?? _asset,
            ),
          ),
        );
        return;
      }

      _createdWallet = wallet;
      if (usesWalletPasscode && background != _backgroundRevision) {
        setState(() => _submitting = false);
        return;
      }
      await _showRecoveryPhrase(access?.credential);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _restoring = false;
        if (revision != _restoreRevision) _enteredSeed = false;
        _error = error.toString();
        _submitting = false;
      });
    }
  }

  Future<void> _showRecoveryPhrase([String? credential]) async {
    final wallet = _createdWallet;
    if (wallet == null) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final background = _backgroundRevision;
      final password =
          credential ??
          (usesWalletPasscode
              ? await spendingPrompt(context, 'Show recovery phrase')
              : _passphraseController.text);
      if (!mounted) return;
      if (password == null || background != _backgroundRevision) {
        setState(() => _submitting = false);
        return;
      }
      final seedResponse = await widget.backend.call('getSeed', {
        'walletId': wallet['id'],
        'passphrase': password,
      });
      if (!mounted) return;
      if (background != _backgroundRevision) {
        setState(() => _submitting = false);
        return;
      }
      final seed = seedResponse['value'] as String?;
      if (seed == null || seed.trim().isEmpty) {
        throw const WalletBackendException(
          'Wallet was created but the recovery phrase could not be retrieved.',
        );
      }
      if (widget.profileChoices != null) {
        final nav = Navigator.of(context);
        final done = await nav.push<bool>(
          MaterialPageRoute(
            builder: (_) => SeedBackupScreen(
              backend: widget.backend,
              walletId: wallet['id'],
              seed: seed,
              profileChoices: widget.profileChoices,
              successLabel: 'Back to Wallets',
              onDone: () => nav.pop(false),
              onSaved: () => nav.pop(true),
            ),
          ),
        );
        if (mounted) nav.pop(done == true);
        return;
      }
      final home = WalletHomeScreen(
        backend: widget.backend,
        walletId: wallet['id'] as int,
        name: wallet['name'] as String? ?? _nameController.text.trim(),
        asset: wallet['asset'] as String? ?? _asset,
      );
      final navigator = Navigator.of(context);
      final profile = widget.profile;

      navigator.pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => SeedBackupScreen(
            backend: home.backend,
            walletId: home.walletId,
            seed: seed,
            successLabel: profile ? 'Choose assets' : 'Back to Wallets',
            onDone: () => navigator.pushReplacement(
              MaterialPageRoute<void>(
                builder: (_) =>
                    profile ? ProfileAssets(home.backend, home: home) : home,
              ),
            ),
          ),
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.restore && !_enteredSeed) {
      return RecoveryEntry(
        profile: widget.profile,
        asset: _asset,
        onContinue: (phrase) {
          _seedController.text = phrase;
          setState(() => _enteredSeed = true);
        },
      );
    }
    final title = widget.watchOnly
        ? 'Import watch-only wallet'
        : widget.restore
        ? 'Restore wallet'
        : 'Create wallet';
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: SafeArea(
        child: _createdWallet == null
            ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Form(
                    key: _formKey,
                    child: ListView(
                      padding: const EdgeInsets.all(24),
                      children: [
                        if (widget.profileChoices != null)
                          Text(
                            widget.restore
                                ? 'Name your restored profile. Existing wallets stay separate.'
                                : 'Name your new profile. After you verify its 24-word phrase, only your selected assets will be enabled.',
                          )
                        else if (widget.profile) ...[
                          Text(
                            widget.restore
                                ? 'Restore native and EVM accounts, including Solana and TRON on supported networks. For wallets created separately, use standalone restore to keep the original addresses.'
                                : 'Choose a first asset. After verifying your 24-word phrase, you can add the others.',
                          ),
                          const SizedBox(height: 16),
                        ],
                        if (!widget.watchOnly &&
                            widget.profileChoices == null &&
                            const String.fromEnvironment(
                                  'CRYPTOPOWER_NETWORK',
                                  defaultValue: 'mainnet',
                                ) ==
                                'mainnet')
                          _WalletMode(
                            instant: _instant,
                            onChanged: _submitting
                                ? null
                                : (v) => setState(() => _instant = v),
                          ),
                        if (widget.profileChoices == null &&
                            (!widget.profile || !widget.restore))
                          DropdownButtonFormField<String>(
                            key: const ValueKey('wallet-asset'),
                            initialValue: _asset,
                            decoration: const InputDecoration(
                              labelText: 'Select Asset Type',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'DCR',
                                child: Text('Decred (DCR)'),
                              ),
                              DropdownMenuItem(
                                value: 'BTC',
                                child: Text('Bitcoin (BTC)'),
                              ),
                              DropdownMenuItem(
                                value: 'LTC',
                                child: Text('Litecoin (LTC)'),
                              ),
                            ],
                            onChanged: _submitting || widget.restore
                                ? null
                                : (value) {
                                    if (value != null) {
                                      setState(() => _asset = value);
                                    }
                                  },
                          ),
                        const SizedBox(height: 16),
                        TextFormField(
                          key: const ValueKey('wallet-name'),
                          controller: _nameController,
                          onChanged: (_) => _nameEdited = true,
                          decoration: const InputDecoration(
                            hintText: 'Enter wallet name',
                          ),
                          validator: (value) =>
                              value == null || value.trim().isEmpty
                              ? 'Enter a wallet name.'
                              : null,
                        ),
                        if (widget.restore)
                          TextButton(
                            onPressed: _submitting
                                ? null
                                : () => setState(() {
                                    _seedController.clear();
                                    _enteredSeed = false;
                                  }),
                            child: const Text('Re-enter recovery phrase'),
                          ),
                        if (widget.watchOnly) ...[
                          const SizedBox(height: 16),
                          TextFormField(
                            key: const ValueKey('wallet-xpub'),
                            controller: _xpubController,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: const InputDecoration(
                              labelText: 'Extended public key',
                            ),
                            validator: (value) =>
                                value == null || value.trim().isEmpty
                                ? 'Enter an extended public key.'
                                : null,
                          ),
                        ],
                        if (!widget.profile &&
                            !widget.restore &&
                            !widget.watchOnly) ...[
                          const SizedBox(height: 16),
                          DropdownButtonFormField<int>(
                            key: const ValueKey('wallet-seed-length'),
                            initialValue: _seedWordCount,
                            decoration: const InputDecoration(
                              labelText: 'Recovery phrase length',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 12,
                                child: Text('12 words'),
                              ),
                              DropdownMenuItem(
                                value: 24,
                                child: Text('24 words'),
                              ),
                              DropdownMenuItem(
                                value: 33,
                                child: Text('33 words'),
                              ),
                            ],
                            onChanged: _submitting
                                ? null
                                : (value) {
                                    if (value != null) {
                                      setState(() => _seedWordCount = value);
                                    }
                                  },
                          ),
                        ],
                        const SizedBox(height: 16),
                        if (!widget.watchOnly && usesWalletPasscode)
                          const Text(
                            'Secure your wallet with a six-digit passcode on this device.',
                          ),
                        if (!widget.watchOnly && !usesWalletPasscode) ...[
                          TextFormField(
                            key: const ValueKey('wallet-passphrase'),
                            controller: _passphraseController,
                            obscureText: true,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: const InputDecoration(
                              hintText: 'Spending passphrase',
                            ),
                            validator: (value) => value == null || value.isEmpty
                                ? 'Enter a spending passphrase.'
                                : widget.profile &&
                                      value.trim().runes.length < 10
                                ? 'Use at least 10 characters.'
                                : null,
                          ),
                        ],
                        if (!widget.restore &&
                            !widget.watchOnly &&
                            !usesWalletPasscode) ...[
                          const SizedBox(height: 16),
                          TextFormField(
                            key: const ValueKey('wallet-passphrase-confirm'),
                            controller: _confirmationController,
                            obscureText: true,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: const InputDecoration(
                              hintText: 'Confirm spending passphrase',
                            ),
                            validator: (value) =>
                                value != _passphraseController.text
                                ? 'Passphrases do not match.'
                                : null,
                          ),
                        ],
                        if (_error != null) ...[
                          const SizedBox(height: 16),
                          Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                        const SizedBox(height: 24),
                        FilledButton(
                          onPressed: _submitting ? null : _submit,
                          child: _submitting
                              ? const SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(
                                  widget.watchOnly
                                      ? 'Import wallet'
                                      : widget.restore
                                      ? 'Restore wallet'
                                      : 'Continue',
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: ListView(
                    padding: const EdgeInsets.all(24),
                    shrinkWrap: true,
                    children: [
                      Text(
                        'Wallet created',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'The wallet was created. Retrieve and back up its '
                        'recovery phrase before continuing.',
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 16),
                        Text(
                          _error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: _submitting ? null : _showRecoveryPhrase,
                        child: _submitting
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Show recovery phrase'),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

class WalletHomeScreen extends StatefulWidget {
  final bool showInfo;
  final Map<String, ({String price, String change})> quotes;
  const WalletHomeScreen({
    this.quotes = const {},
    this.showInfo = false,
    super.key,
    required this.backend,
    required this.walletId,
    required this.name,
    required this.asset,
  });

  final WalletBackend backend;
  final int walletId;
  final String name;
  final String asset;

  @override
  State<WalletHomeScreen> createState() => _WalletHomeScreenState();
}

class _WalletHomeScreenState extends State<WalletHomeScreen>
    with WidgetsBindingObserver {
  int? rateRevision, proposalRevision, balanceRevision;
  Map<String, List<String>> networkBalances = {};
  bool testnet = false;
  DateTime? retryAfter;
  int retrySeconds = 3;
  bool foreground = true;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (foreground) _checkForUpdates();
    if (foreground && poll != null) {
      retryAfter = null;
      retrySeconds = 3;
      _otherRetry.clear();
      rateRevision = null;
      if (polling) {
        _resumePending = true;
      } else {
        unawaited(updateActivity());
      }
    }
  }

  late Future<Map<String, dynamic>> _overview;
  Section _section = Section.overview;
  bool _showTradeHistory = false, _showStakingHistory = false;
  Timer? poll;
  bool polling = false;
  bool _resumePending = false;
  Map<String, dynamic> activity = {};
  Map<String, ({String price, String change})> rates = {};
  String _tab = 'Info';
  bool _hidden = false, _refreshingMarket = false;
  bool? _marketEnabled;
  bool _marketLoading = false;
  int _settingsRevision = 0;
  late bool _details = widget.showInfo;
  String? _asset;
  int? _cardId;
  int _updated = 0;
  List<Map<String, dynamic>> _wallets = [], _proposals = [];
  final _otherActivity = <int, Params>{};
  // Activity remains available during wallet operations. A running mixer
  // can therefore be visible before the balance summary can be read.
  final _mixers = <int, ({int read, Map? summary})>{};
  int _readNumber = 0;
  bool _retryOverview = false;

  void _mixerSnapshot(int id, int read, Params wallet) {
    if (read < (_mixers[id]?.read ?? 0)) return;
    _mixers[id] = (read: read, summary: wallet['mixer'] as Map?);
  }

  void _mixerActivity(int id, int read, Params data) {
    final active = data['mixerActive'];
    final previous = _mixers[id];
    if (active is! bool || read < (previous?.read ?? 0)) return;
    final summary = active ? previous?.summary ?? const {} : null;
    _mixers[id] = (read: read, summary: summary);
    if (active != (previous?.summary != null)) setState(() {});
  }

  final _otherRetry = <int, DateTime>{};
  bool _broadcasting = false;

  void _openTradeHistory() => setState(() {
    _showTradeHistory = true;
    _section = Section.trade;
  });

  bool _requestedBalances = false;

  Future<void> _loadMissingBalances() async {
    final backend = widget.backend;
    _requestedBalances = true;
    try {
      await backend.perform('refreshMissingBalances');
    } on WalletBackendException {
      if (mounted && widget.backend == backend) _requestedBalances = false;
    }
  }

  Future<void> _dashboardData() async {
    final id = widget.walletId;
    final read = ++_readNumber;
    final data = await widget.backend.call('dashboard');
    if (!mounted || id != widget.walletId) return;
    final quotes = data['quotes'] as Map? ?? {};
    setState(() {
      testnet = data['testnet'] == true;
      networkBalances = {
        for (final entry in (data['networkBalances'] as Map? ?? {}).entries)
          entry.key as String: (entry.value as List).cast<String>(),
      };
      _updated = data['updated'] as int? ?? 0;
      _marketEnabled = data['privacy'] == true
          ? null
          : data['marketEnabled'] as bool?;
      _marketLoading = data['marketRefreshing'] == true;
      _wallets = (data['wallets'] as List? ?? []).cast<Map<String, dynamic>>();
      for (final wallet in _wallets) {
        _mixerSnapshot(wallet['id'] as int, read, wallet);
      }
      _proposals = (data['proposals'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .where((p) => p['name']?.toString().trim().isNotEmpty == true)
          .take(3)
          .toList();
      rates = {
        for (final e in quotes.entries)
          e.key as String: (
            price: _usd(e.value['price']),
            change: e.value['change'] == null
                ? '----'
                : '${(e.value["change"] as num).toStringAsFixed(2)}%',
          ),
      };
    });
    if (_marketEnabled != true) {
      _requestedBalances = false;
    } else if (!_requestedBalances &&
        foreground &&
        networkBalances.values.any((amounts) => amounts.contains(''))) {
      unawaited(_loadMissingBalances());
    }
  }

  Future<void> _refreshMarket() async {
    if (_refreshingMarket) return;
    setState(() => _refreshingMarket = true);
    try {
      await widget.backend.perform('refreshMarket');
      if (mounted) await _dashboardData();
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not update prices: $e')));
      }
    } finally {
      if (mounted) setState(() => _refreshingMarket = false);
    }
  }

  void _showTransactionAlert(Map? old, Map data, {required bool activeWallet}) {
    final events = data['transactionEvents'] as int? ?? 0;
    final previous = old?['transactionEvents'] as int? ?? events;
    if (events > previous &&
        foreground &&
        ModalRoute.of(context)?.isCurrent == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            events - previous == 1
                ? 'New wallet transaction'
                : 'New wallet transactions',
          ),
          action: SnackBarAction(
            label: 'View',
            onPressed: () {
              if (!mounted || _broadcasting) return;
              setState(() {
                if (_details && activeWallet) {
                  _tab = 'Transactions';
                } else {
                  _details = false;
                  _showStakingHistory = false;
                  _section = Section.transactions;
                }
              });
            },
          ),
        ),
      );
    }
  }

  Future<bool> _readOtherWallets(int primary) async {
    var refresh = false;
    for (final wallet in _wallets) {
      final id = wallet['id'] as int;
      if (id == primary || wallet['opened'] != true) continue;
      if (!mounted || !foreground || primary != widget.walletId) break;
      try {
        final params = {'walletId': id};
        final read = ++_readNumber;
        var data = await widget.backend.call('walletActivity', params);
        if (!mounted || !foreground || primary != widget.walletId) break;
        if (data['autoSync'] == true &&
            data['discoveryPasswordRequired'] != true &&
            data['syncing'] != true &&
            data['synced'] != true &&
            data['rescanning'] != true &&
            !_updatingAutoSync &&
            (_otherRetry[id]?.isAfter(DateTime.now()) != true)) {
          _otherRetry[id] = DateTime.now().add(const Duration(seconds: 30));
          data = await widget.backend.call('resumeSync', params);
        }
        if (!mounted || !foreground || primary != widget.walletId) break;
        _mixerActivity(id, read, data);
        final previous = _otherActivity[id];
        _showTransactionAlert(previous, data, activeWallet: false);
        if ((previous == null &&
                data['mixerActive'] == true &&
                wallet['mixer'] == null) ||
            previous != null &&
                (previous['revision'] != data['revision'] ||
                    previous['mixerActive'] != data['mixerActive'] ||
                    previous['mixerPhase'] != data['mixerPhase'] ||
                    previous['synced'] != data['synced'] ||
                    previous['rescanning'] != data['rescanning'])) {
          refresh = true;
        }
        if (previous == null ||
            data.keys.any((key) => previous[key] != data[key])) {
          setState(() => _otherActivity[id] = data);
        }
      } on WalletBackendException {
        // An unavailable wallet should not prevent other balances from refreshing.
      }
    }
    return refresh;
  }

  Future<void> updateActivity() async {
    if (polling || !mounted || !foreground) {
      return;
    }
    polling = true;
    final id = widget.walletId;
    try {
      final read = ++_readNumber;
      var data = await widget.backend.call('walletActivity', {'walletId': id});
      if (!mounted || widget.walletId != id) return;
      if (!foreground) return;
      if (data['autoSync'] == true &&
          data['discoveryPasswordRequired'] != true &&
          data['syncing'] != true &&
          data['synced'] != true &&
          data['rescanning'] != true) {
        if (!_updatingAutoSync &&
            (retryAfter == null || DateTime.now().isAfter(retryAfter!))) {
          retryAfter = DateTime.now().add(Duration(seconds: retrySeconds));
          retrySeconds = (retrySeconds * 2).clamp(3, 120);
          data = await widget.backend.call('resumeSync', {'walletId': id});
          if (!mounted || widget.walletId != id) return;
        }
      } else if (data['autoSync'] != true ||
          data['synced'] == true ||
          (data['peers'] as int? ?? 0) > 0) {
        retryAfter = null;
        retrySeconds = 3;
      }
      _mixerActivity(id, read, data);
      _showTransactionAlert(activity, data, activeWallet: true);
      final changed =
          _retryOverview ||
          activity['syncing'] != data['syncing'] ||
          activity['autoSync'] != data['autoSync'] ||
          activity['revision'] != data['revision'] ||
          activity['mixerActive'] != data['mixerActive'] ||
          activity['mixerPhase'] != data['mixerPhase'] ||
          activity['discoveryPasswordRequired'] !=
              data['discoveryPasswordRequired'] ||
          activity['transactionEvents'] != data['transactionEvents'] ||
          activity['synced'] != data['synced'];
      if (changed ||
          activity['backgroundSync'] != data['backgroundSync'] ||
          activity['syncHeight'] != data['syncHeight'] ||
          activity['syncStage'] != data['syncStage'] ||
          activity['syncCurrent'] != data['syncCurrent'] ||
          activity['syncTarget'] != data['syncTarget'] ||
          activity['progress'] != data['progress'] ||
          activity['syncProgressUnits'] != data['syncProgressUnits'] ||
          activity['syncRemainingSeconds'] != data['syncRemainingSeconds'] ||
          activity['peers'] != data['peers'] ||
          activity['rescanning'] != data['rescanning']) {
        Params? latest;
        if (changed) {
          try {
            latest = await _loadOverview();
            _retryOverview = false;
          } on WalletBackendException {
            // Keep polling the other wallets even when balances are busy.
            _retryOverview = true;
          }
        }
        if (!mounted || widget.walletId != id) return;
        setState(() {
          activity = data;
          if (latest != null) _overview = Future.value(latest);
        });
      }
      final firstDashboard = _wallets.isEmpty;
      final otherChanged = await _readOtherWallets(id);
      if (!mounted || id != widget.walletId || !foreground) return;
      if (changed ||
          otherChanged ||
          rateRevision == null ||
          rateRevision != data['ratesRevision'] ||
          balanceRevision != data['balanceRevision'] ||
          proposalRevision != data['proposalRevision']) {
        await _dashboardData();
        // Subscribe as soon as the dashboard returns the other wallet IDs.
        if (firstDashboard && mounted && id == widget.walletId) {
          await _readOtherWallets(id);
        }
        if (mounted && id == widget.walletId) {
          rateRevision = data['ratesRevision'] as int?;
          balanceRevision = data['balanceRevision'] as int?;
          proposalRevision = data['proposalRevision'] as int?;
        }
      }
    } on WalletBackendException {
      // A failed dashboard fetch must be retried even if activity
      // revisions were already consumed by this poll.
      rateRevision = null;
    } finally {
      polling = false;
      if (_resumePending) {
        _resumePending = false;
        if (mounted && foreground) unawaited(updateActivity());
      }
    }
  }

  final estimates = ValueNotifier<List<String>>([]);
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    poll?.cancel();
    estimates.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(WalletHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.walletId != widget.walletId ||
        oldWidget.backend != widget.backend) {
      activity = {};
      rateRevision = null;
      retryAfter = null;
      retrySeconds = 3;
      rates = {};
      networkBalances = {};
      _requestedBalances = false;
      balanceRevision = null;
      testnet = false;
      _wallets = [];
      _proposals = [];
      _asset = null;
      _cardId = null;
      _otherActivity.clear();
      _mixers.clear();
      _retryOverview = false;
      _otherRetry.clear();
      _details = false;
      estimates.value = [];
      _overview = _loadOverview(resume: true);
    }
  }

  bool _updatingAutoSync = false;

  void _checkForUpdates() {
    if (!WalletUpdates.supported) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _section == Section.overview) {
        unawaited(WalletUpdates.instance.check(context, widget.backend));
      }
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _overview = _loadOverview(resume: true);
    _checkForUpdates();
  }

  Future<Map<String, dynamic>> _loadOverview({bool resume = false}) async {
    final id = widget.walletId;
    final read = ++_readNumber;
    final result = await widget.backend.call('walletOverview', {
      'walletId': widget.walletId,
    });
    if (mounted && widget.walletId == id) {
      _mixerSnapshot(id, read, result);
    }
    if (mounted &&
        widget.walletId == id &&
        result['activitySupported'] == true) {
      if (resume) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.walletId == id) unawaited(updateActivity());
        });
      }
      poll ??= Timer.periodic(
        const Duration(seconds: 3),
        (_) => updateActivity(),
      );
    }
    return result;
  }

  Future<void> _refresh() async {
    final id = widget.walletId;
    try {
      final data = await _loadOverview();
      if (!mounted || widget.walletId != id) return;
      setState(() {
        _overview = Future.value(data);
      });
      if (data["activitySupported"] == true) await _dashboardData();
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not refresh wallet: $error')),
      );
    }
  }

  Future<void> _setAutoSync(bool enabled, {int? other}) async {
    setState(() => _updatingAutoSync = true);
    try {
      final id = other ?? widget.walletId;
      final overview = await setWalletSync(
        context,
        widget.backend,
        id,
        enabled: enabled,
        name:
            _wallets.where((w) => w['id'] == id).firstOrNull?['name'] ??
            (other == null ? widget.name : null),
      );
      if (!mounted) return;
      if (overview == null) {
        setState(() => _updatingAutoSync = false);
        return;
      }
      setState(() {
        if (other == null) {
          _overview = Future.value(overview);
          activity = {};
        } else {
          _wallets = [
            for (final w in _wallets)
              if (w['id'] == other) overview else w,
          ];
          _otherActivity.remove(other);
        }
        _updatingAutoSync = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _updatingAutoSync = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update sync setting: $error')),
      );
    }
  }

  Future<void> _backup([int? walletId]) async {
    final nav = Navigator.of(context);
    await openPage(
      context,
      SeedBackupScreen(
        backend: widget.backend,
        walletId: walletId ?? widget.walletId,
        onDone: () => nav.pop(),
      ),
    );
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: SafeArea(
        child: FutureBuilder<Map<String, dynamic>>(
          future: _overview,
          builder: (context, snapshot) {
            if (!snapshot.hasData &&
                snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Could not load wallet overview: ${snapshot.error}',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _refresh,
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
                ),
              );
            }

            final overview = snapshot.data!;
            final opened = overview['opened'] as bool? ?? false;
            final lockedWallet = overview['locked'] as bool? ?? !opened;
            final canUseWallet = opened;

            final watchOnly = overview['watchOnly'] as bool? ?? false;
            final balance = overview['total'] as String? ?? '';
            final spendable = overview['spendable'] as String? ?? '';
            final locked = overview['lockedFunds'] as String? ?? '';
            final backupNeeded = overview['backupNeeded'] as bool? ?? false;

            final walletName = overview['name'] as String? ?? widget.name;
            final current = <String, dynamic>{
              ...overview,
              ...activity,
              'id': widget.walletId,
              'asset': widget.asset,
              'name': walletName,
            };
            final wallets = [
              current,
              for (final w in _wallets)
                if (w['id'] != widget.walletId)
                  <String, dynamic>{...w, ...?_otherActivity[w['id']]},
            ];
            final detailWallets = [current];
            final dcrWallets = wallets
                .where(
                  (w) =>
                      w['asset'] == 'DCR' &&
                      w['opened'] == true &&
                      w['instant'] != true,
                )
                .toList();
            void instantDetails() => setState(() => _details = true);
            final spvWallets = wallets
                .where((w) => w['instant'] != true)
                .toList();
            final canSend =
                current['instant'] == true ||
                spvWallets.any(
                  (w) => w['opened'] == true && w['watchOnly'] != true,
                );
            final sendWallet = spvWallets.firstWhere(
              (w) => w['opened'] == true && w['watchOnly'] != true,
              orElse: () => current,
            );
            final sendAction = _DashboardAction(
              asset: 'assets/go_ic_send.png',
              label: 'Send',
              onTap: current['instant'] == true
                  ? instantDetails
                  : !canSend
                  ? null
                  : () async {
                      await showDialog<void>(
                        context: context,
                        barrierDismissible: false,
                        builder: (_) => SendScreen(
                          backend: widget.backend,
                          walletId: sendWallet['id'],
                          hidden: _hidden,
                          quotes: widget.quotes.isEmpty ? rates : widget.quotes,
                          asset: sendWallet['asset'],
                          wallets: spvWallets,
                        ),
                      );
                      if (mounted) await _refresh();
                    },
            );
            final receiveAction = _DashboardAction(
              asset: 'assets/go_ic_receive.png',
              label: 'Receive',
              onTap: current['instant'] == true
                  ? instantDetails
                  : !canUseWallet
                  ? null
                  : () async {
                      final add = await showDialog<bool>(
                        context: context,
                        builder: (dialog) => ReceiveScreen(
                          backend: widget.backend,
                          walletId: widget.walletId,
                          asset: widget.asset,
                          wallets: spvWallets,
                          addAssets: () => Navigator.pop(dialog, true),
                        ),
                      );
                      if (!context.mounted || add != true) return;
                      await openPage(context, ProfileAssets(widget.backend));
                      if (mounted) await _refresh();
                    },
            );
            final actions = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (canSend) ...[sendAction, const SizedBox(width: 8)],
                receiveAction,
              ],
            );
            final history = TransactionHistoryScreen(
              initialStaking: _showStakingHistory,
              wallets: wallets,
              backend: widget.backend,
              walletId: widget.walletId,
              asset: widget.asset,
            );
            final dcr = widget.asset.toUpperCase() == 'DCR';
            final statistics = WalletStatistics(
              backend: widget.backend,
              walletId: widget.walletId,
            );
            final mobile = MediaQuery.sizeOf(context).width < 600;
            final preview = PreviewScope.of(context);
            final quotes = widget.quotes.isEmpty ? rates : widget.quotes;
            final portfolio = _Portfolio(wallets, quotes, networkBalances);
            final symbol = portfolio.amounts.containsKey(_asset)
                ? _asset!
                : portfolio.amounts.keys.firstOrNull ?? widget.asset;
            final index = wallets
                .indexWhere((w) => w['id'] == _cardId)
                .clamp(0, wallets.length - 1);
            final card = wallets[index];
            void selectCard(int i) {
              setState(() {
                _cardId = wallets[i]['id'];
              });
              unawaited(updateActivity());
            }

            void info() => setState(() {
              _details = true;
              _tab = 'Info';
            });
            Widget syncCard(bool detail) {
              final local = detail || index == 0;
              final data = local ? current : card;
              final status = local
                  ? activity
                  : _otherActivity[data['id']] ?? <String, dynamic>{};
              final other = local ? null : data['id'] as int;
              return _SyncCard(
                wallet: {...data, ...status},
                activity: status,
                toggle: _updatingAutoSync || data['opened'] != true
                    ? null
                    : (v) => _setAutoSync(v, other: other),
                open: detail
                    ? null
                    : local
                    ? info
                    : () => _openWallet(context, widget.backend, data),
                backup: () => _backup(other),
                pager: detail || wallets.length < 2
                    ? null
                    : _Pager(index, wallets.length, selectCard),
              );
            }

            final balanceCard = _AssetSlide(
              portfolio,
              symbol,
              (v) => setState(() => _asset = v),
              _hidden,
            );
            final visibility = IconButton(
              tooltip: _hidden ? 'Show balances' : 'Hide balances',
              onPressed: () => setState(() => _hidden = !_hidden),
              icon: Icon(
                _hidden ? Icons.visibility : Icons.visibility_off,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            );
            final extraInfo = <Widget>[
              Group(walletName, [
                if (opened && !_hidden) ...[
                  _BalanceRow(
                    label: 'Spendable',
                    amount: formatWalletAmount(spendable, widget.asset),
                  ),
                  _BalanceRow(
                    label: 'Locked',
                    amount: formatWalletAmount(locked, widget.asset),
                  ),
                ],
                if (backupNeeded && !watchOnly)
                  ListTile(
                    title: const Text('Back up recovery phrase'),
                    onTap: _backup,
                    trailing: const Icon(Icons.chevron_right),
                  ),
                valueRow(
                  'Balance',
                  _hidden
                      ? '••••'
                      : opened
                      ? formatWalletAmount(balance, widget.asset)
                      : 'Locked',
                ),
              ]),
              Group('Security', [
                for (final tool in MessageTool.values)
                  if (tool != MessageTool.sign || !watchOnly)
                    ListTile(
                      title: Text(tool.title),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        await openPage(
                          context,
                          MessagePage(
                            tool,
                            backend: widget.backend,
                            walletId: widget.walletId,
                          ),
                        );
                        if (mounted && tool == MessageTool.sign) {
                          await _refresh();
                        }
                      },
                    ),
              ]),
              link(context, 'Statistics', statistics),
            ];
            final busy =
                activity['rescanning'] == true ||
                ((activity['syncing'] ?? current['syncing']) == true &&
                    (activity['synced'] ?? current['synced']) != true);
            final walletInfo = ListView(
              padding: const EdgeInsets.fromLTRB(21, 12, 31, 24),
              children: [
                syncCard(true),
                if (activity['rescanning'] == true)
                  OutlinedButton(
                    onPressed: () async {
                      if (!await confirmAction(
                            context,
                            'Cancel rescan',
                            'Stop rescanning this wallet?',
                          ) ||
                          !context.mounted) {
                        return;
                      }
                      try {
                        await widget.backend.call('cancelRescan', {
                          'walletId': widget.walletId,
                        });
                        await updateActivity();
                      } on Object catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(
                            context,
                          ).showSnackBar(SnackBar(content: Text(e.toString())));
                        }
                      }
                    },
                    child: const Text('Cancel rescan'),
                  ),
                if (!busy) ...extraInfo,
              ],
            );
            final tabs = [
              'Info',
              if (!watchOnly) 'Send',
              'Receive',
              'Transactions',
              if (dcr && !watchOnly) 'StakeShuffle',
              if (widget.asset == 'BTC' &&
                  !watchOnly &&
                  current['bitcoinMixer'] == true)
                'Bitcoin mixer',
              if (dcr) 'Staking',
              'Accounts',
              'Settings',
            ];
            Widget mixerPage(Params wallet) {
              if (wallet['asset'] == 'BTC') {
                return BitcoinMixerPage(
                  widget.backend,
                  wallet['id'] as int,
                  hidden: _hidden,
                );
              }
              final history = TransactionHistoryScreen(
                backend: widget.backend,
                walletId: wallet['id'],
                asset: 'DCR',
                activity: WalletActivity.mixed,
              );
              return preview == null
                  ? DecredServicePage(
                      widget.backend,
                      wallet['id'],
                      'mixer',
                      history: history,
                    )
                  : MixerIntro(
                      backend: widget.backend,
                      walletId: wallet['id'],
                      history: history,
                    );
            }

            Future<void> selectTab(String name) async {
              if (_broadcasting) return;
              if (!context.mounted) return;
              if (name == 'Staking' ||
                  name == 'StakeShuffle' ||
                  name == 'Bitcoin mixer') {
                await openPage(
                  context,
                  name == 'Staking'
                      ? preview?.staking ??
                            WalletStaking(
                              backend: widget.backend,
                              walletId: widget.walletId,
                            )
                      : mixerPage(current),
                );
                if (mounted) await _refresh();
                return;
              }
              setState(() => _tab = name);
            }

            Widget content() => switch (_tab) {
              'Send' => SendScreen(
                onBroadcasting: (busy) {
                  if (mounted) setState(() => _broadcasting = busy);
                },
                backend: widget.backend,
                walletId: widget.walletId,
                asset: widget.asset,
                wallets: detailWallets,
                embedded: true,
              ),
              'Receive' => ReceiveScreen(
                backend: widget.backend,
                walletId: widget.walletId,
                asset: widget.asset,
                wallets: detailWallets,
                embedded: true,
              ),
              'Transactions' => TransactionHistoryScreen(
                backend: widget.backend,
                walletId: widget.walletId,
                asset: widget.asset,
                wallets: detailWallets,
                embedded: true,
              ),
              'Accounts' => AccountsScreen(
                backend: widget.backend,
                walletId: widget.walletId,
                asset: widget.asset,
                watchOnly: watchOnly,
                embedded: true,
              ),
              'Settings' => WalletSettingsScreen(
                locked: lockedWallet,
                key: ValueKey(widget.walletId),
                backup: _backup,
                backend: widget.backend,
                walletId: widget.walletId,
                asset: widget.asset,
                name: walletName,
                watchOnly: watchOnly,
                embedded: true,
                onResult: (result) {
                  if (!mounted) return;
                  if (result == WalletSettingsResult.deleted) {
                    setState(() => _details = false);
                    Navigator.of(context).pop();
                  } else {
                    setState(() => _tab = 'Info');
                    _refresh();
                  }
                },
              ),
              _ => walletInfo,
            };
            final wallet = Column(
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Row(
                    spacing: 6,
                    children: [
                      for (final name in tabs)
                        Builder(
                          builder: (tabContext) {
                            final colors = Theme.of(context).colorScheme;
                            final selected = _tab == name;
                            return Semantics(
                              selected: selected,
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 28,
                                  ),
                                  minimumSize: const Size(0, 34),
                                  backgroundColor: selected
                                      ? colors.primary.withValues(alpha: .08)
                                      : colors.outlineVariant,
                                  foregroundColor: selected
                                      ? colors.primary
                                      : colors.onSurfaceVariant,
                                  textStyle: const TextStyle(
                                    fontFamily: 'Source Sans 3',
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                onPressed:
                                    opened ||
                                        name == 'Info' ||
                                        name == 'Settings'
                                    ? () {
                                        Scrollable.ensureVisible(
                                          tabContext,
                                          alignment: .5,
                                          duration: const Duration(
                                            milliseconds: 200,
                                          ),
                                        );
                                        selectTab(name);
                                      }
                                    : null,
                                child: GioLabel(name),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
                Expanded(child: content()),
              ],
            );
            void showTransactions({bool staking = false}) => setState(() {
              _showStakingHistory = staking;
              _section = Section.transactions;
            });

            final mixingWallets =
                [
                      ...dcrWallets,
                      if (preview == null)
                        ...wallets.where(
                          (w) =>
                              w['asset'] == 'BTC' &&
                              w['bitcoinMixer'] == true &&
                              w['opened'] == true,
                        ),
                    ]
                    .where(
                      (w) =>
                          w['watchOnly'] != true &&
                          (preview == null
                              ? _mixers[w['id']]?.summary != null
                              : preview.enabled('/Mix')),
                    )
                    .toList()
                  ..sort((a, b) => (a['id'] as int).compareTo(b['id']));
            final mixers = [
              for (final w in mixingWallets)
                _RunningMixer(
                  wallet: {...w, 'mixer': _mixers[w['id']]?.summary},
                  hidden: _hidden,
                  preview: preview != null,
                  onTap: () async {
                    await openPage(
                      context,
                      preview == null
                          ? mixerPage(w)
                          : const AccountMixer(
                              mixed: '0.75 DCR',
                              unmixed: '0.25 DCR',
                              progress: .75,
                              mixedAccount: 'Mixed',
                              unmixedAccount: 'Unmixed',
                            ),
                    );
                    if (mounted) await _refresh();
                  },
                ),
            ];
            final dashboard = Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 940),
                child: RefreshIndicator(
                  onRefresh: _refresh,
                  child: ListView(
                    padding: mobile
                        ? const EdgeInsets.fromLTRB(16, 5, 16, 0)
                        : const EdgeInsets.fromLTRB(24, 15, 24, 24),
                    children: [
                      if (mixers.isEmpty || mobile) ...[
                        balanceCard,
                        for (final mixer in mixers) ...[
                          const SizedBox(height: 12),
                          mixer,
                        ],
                      ] else
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: balanceCard),
                            const SizedBox(width: 10),
                            Expanded(child: Column(children: mixers)),
                          ],
                        ),
                      const SizedBox(height: 20),
                      GestureDetector(
                        onHorizontalDragEnd: wallets.length < 2
                            ? null
                            : (d) => selectCard(
                                (index + (d.primaryVelocity! < 0 ? 1 : -1)) %
                                    wallets.length,
                              ),
                        child: syncCard(false),
                      ),
                      const SizedBox(height: 16),
                      if (!opened)
                        FilledButton.icon(
                          onPressed: () async {
                            if (await _ensureOpen(
                                  context,
                                  widget.backend,
                                  current,
                                ) &&
                                mounted) {
                              await _refresh();
                            }
                          },
                          icon: const Icon(
                            Icons.account_balance_wallet_outlined,
                          ),
                          label: const Text('Open wallet'),
                        ),
                      if (quotes.isEmpty && _marketEnabled != null)
                        Card(
                          child: ListTile(
                            leading: const Icon(Icons.show_chart),
                            title: const Text('Market Overview'),
                            subtitle: Text(
                              !_marketEnabled!
                                  ? 'Choose a price source in Settings.'
                                  : _marketLoading || _refreshingMarket
                                  ? 'Fetching prices…'
                                  : 'Prices are temporarily unavailable.',
                            ),
                            trailing: IconButton(
                              tooltip: _marketEnabled!
                                  ? 'Retry prices'
                                  : 'Price settings',
                              icon: Icon(
                                _marketEnabled!
                                    ? Icons.refresh
                                    : Icons.chevron_right,
                              ),
                              onPressed: !_marketEnabled!
                                  ? () async {
                                      await openPage(
                                        context,
                                        AppSettings(backend: widget.backend),
                                      );
                                      if (mounted) await _refresh();
                                    }
                                  : _marketLoading || _refreshingMarket
                                  ? null
                                  : _refreshMarket,
                            ),
                          ),
                        ),
                      if (quotes.isNotEmpty)
                        MarketOverview(
                          quotes: quotes,
                          updated: _updated > 0 ? _ago(_updated) : null,
                          refresh: _refreshingMarket || widget.quotes.isNotEmpty
                              ? null
                              : _refreshMarket,
                        ),
                      if (wallets.any((w) => w['opened'] == true))
                        RecentTransactionsCard(
                          key: ValueKey(('recentTransactions', _overview)),
                          backend: widget.backend,
                          wallets: wallets,
                          onViewAll: () => showTransactions(),
                        ),
                      if (dcrWallets.isNotEmpty)
                        RecentTransactionsCard(
                          key: ValueKey(('recentStaking', _overview)),
                          backend: widget.backend,
                          wallets: dcrWallets,
                          staking: true,
                          onViewAll: () => showTransactions(staking: true),
                        ),
                      if (Theme.of(context).platform != TargetPlatform.iOS)
                        if (preview == null)
                          RecentTrades(
                            key: ValueKey(('recentTrades', _overview)),
                            backend: widget.backend,
                            onViewAll: _openTradeHistory,
                          )
                        else if (preview.orders.isNotEmpty)
                          Card(
                            child: Column(
                              children: [
                                ListTile(
                                  title: const GioLabel('Recent Trades'),
                                  trailing: TextButton(
                                    onPressed: _openTradeHistory,
                                    child: const Text('View all'),
                                  ),
                                ),
                                for (final order in preview.orders.take(3))
                                  orderTile(context, order),
                              ],
                            ),
                          ),
                      if (_proposals.isNotEmpty)
                        _ProposalFeed(
                          _proposals,
                          () => setState(() => _section = Section.governance),
                          onProposal: dcrWallets.isEmpty
                              ? null
                              : (p) => openPage(
                                  context,
                                  _ProposalPage(widget.backend, p, dcrWallets),
                                ),
                        ),
                    ],
                  ),
                ),
              ),
            );
            if (_details) {
              void back() {
                if (_broadcasting) return;
                if (widget.showInfo && Navigator.canPop(context)) {
                  Navigator.of(context).pop();
                } else {
                  setState(() {
                    _details = false;
                    _tab = 'Info';
                  });
                }
              }

              if (current['instant'] == true) {
                return _InstantWallet(
                  key: ValueKey(widget.walletId),
                  backend: widget.backend,
                  wallet: current,
                  hidden: _hidden,
                  backup: _backup,
                  back: () {
                    back();
                    if (mounted) unawaited(_refresh());
                  },
                );
              }
              return PopScope(
                canPop: false,
                onPopInvokedWithResult: (popped, result) {
                  if (!popped) back();
                },
                child: Column(
                  children: [
                    Container(
                      height: 58,
                      padding: const EdgeInsets.only(right: 20),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors:
                              Theme.of(context).brightness == Brightness.dark
                              ? [
                                  const Color(0xff262d50),
                                  const Color(0xff213932),
                                ]
                              : [
                                  const Color(0xffcdd1fa),
                                  const Color(0xffd0efdf),
                                ],
                        ),
                      ),
                      child: Row(
                        children: [
                          BackButton(onPressed: back),
                          Image.asset(
                            widget.asset == 'DCR'
                                ? 'assets/logo_dcr.png'
                                : _assetLogo(widget.asset),
                            width: 22,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: wallets.length == 1
                                ? Text(
                                    walletName,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 18,
                                    ),
                                  )
                                : PopupMenuButton<int>(
                                    enabled: !_broadcasting,
                                    tooltip: 'Switch wallet',
                                    position: PopupMenuPosition.under,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.surface,
                                    onSelected: (id) async {
                                      if (id == widget.walletId) return;
                                      await _openWallet(
                                        context,
                                        widget.backend,
                                        wallets.firstWhere(
                                          (w) => w['id'] == id,
                                        ),
                                      );
                                      if (mounted) await _refresh();
                                    },
                                    itemBuilder: (_) => [
                                      for (final item in wallets)
                                        PopupMenuItem<int>(
                                          value: item['id'],
                                          child: Row(
                                            children: [
                                              Image.asset(
                                                _assetLogo(item['asset']),
                                                width: 24,
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  item['name'],
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ),
                                              if (item['id'] == widget.walletId)
                                                const Icon(
                                                  Icons.check,
                                                  color: _primary,
                                                ),
                                            ],
                                          ),
                                        ),
                                    ],
                                    child: Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            walletName,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 18,
                                            ),
                                          ),
                                        ),
                                        const Icon(Icons.arrow_drop_down),
                                      ],
                                    ),
                                  ),
                          ),
                          visibility,
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: MediaQuery.sizeOf(context).width * .37,
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: DefaultTextStyle.merge(
                                style: const TextStyle(fontSize: 16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    if (_hidden || !opened)
                                      Text(_hidden ? '••••' : 'Locked')
                                    else
                                      TransactionAmount(
                                        {'amount': balance},
                                        widget.asset,
                                        size: 16,
                                      ),
                                    Text(
                                      _hidden
                                          ? '••••'
                                          : _usd(
                                              _walletUsd(
                                                balance,
                                                quotes[widget.asset]?.price,
                                              ),
                                            ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Material(
                        color: Theme.of(context).scaffoldBackgroundColor,
                        child: wallet,
                      ),
                    ),
                  ],
                ),
              );
            }
            return GioShell(
              total: _hidden ? '••••' : portfolio.total,
              testnet: testnet,
              partial: portfolio.partial,
              visibility: visibility,
              section: _section,
              select: (item) {
                setState(() {
                  _showTradeHistory = false;
                  _showStakingHistory = false;
                  _section = item;
                });
                if (item == Section.overview && poll != null) {
                  unawaited(updateActivity());
                }
              },
              actions: actions,
              settings: () async {
                await openPage(context, AppSettings(backend: widget.backend));
                if (mounted) {
                  setState(() => _settingsRevision++);
                  await _refresh();
                }
              },
              body: switch (_section) {
                Section.overview => dashboard,
                Section.transactions when current['instant'] == true => Center(
                  child: FilledButton(
                    onPressed: instantDetails,
                    child: const Text('View Instant wallet activity'),
                  ),
                ),
                Section.transactions => opened ? history : wallet,
                Section.wallets => _WalletList(
                  widget,
                  wallets,
                  portfolio,
                  quotes,
                  _marketEnabled == true,
                  balanceRevision,
                  _hidden,
                  info,
                  _refresh,
                ),
                Section.trade =>
                  preview == null
                      ? LiveTradeTabs(
                          showHistory: _showTradeHistory,
                          backend: widget.backend,
                          estimates: estimates,
                        )
                      : Trade(backend: widget.backend, estimates: estimates),
                Section.governance =>
                  preview == null && dcrWallets.isNotEmpty
                      ? KeyedSubtree(
                          key: ValueKey(_settingsRevision),
                          child: _LiveGovernance(widget.backend, dcrWallets),
                        )
                      : Governance(
                          walletId: dcr && opened ? widget.walletId : null,
                          backend: widget.backend,
                          votes: dcr && opened
                              ? TransactionHistoryScreen(
                                  backend: widget.backend,
                                  walletId: widget.walletId,
                                  asset: 'DCR',
                                  activity: WalletActivity.votes,
                                )
                              : null,
                        ),
              },
            );
          },
        ),
      ),
    );
  }
}

class _BalanceRow extends StatelessWidget {
  const _BalanceRow({required this.label, required this.amount});

  final String label;
  final String amount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Expanded(child: Text(label, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              amount,
              textAlign: TextAlign.end,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _DashboardAction extends StatelessWidget {
  const _DashboardAction({
    required this.asset,
    required this.label,
    required this.onTap,
  });

  final String asset;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xff3d3d3d)
          : const Color(0xffe6eaed),
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(asset, width: 16, height: 16),
              const SizedBox(width: 8),
              Text(
                translate(context, label),
                style: const TextStyle(fontSize: 14),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GoStatusLine extends StatelessWidget {
  const _GoStatusLine({
    required this.label,
    required this.value,
    this.heading = false,
  });

  final String label;
  final String value;
  final bool heading;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const style = TextStyle(fontSize: 14, height: 20 / 14, letterSpacing: 0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        spacing: 6,
        overflowAlignment: OverflowBarAlignment.end,
        children: [
          Text(
            label,
            style: style.copyWith(
              color: heading ? colors.onSurface : colors.onSurfaceVariant,
            ),
          ),
          Text(value, textAlign: TextAlign.end, style: style),
        ],
      ),
    );
  }
}
