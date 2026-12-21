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
import 'gio_shell.dart';
import 'gio_overview.dart';
import 'gio_details.dart';
import 'seed_backup.dart';
import 'gio_features.dart';
import 'gio_settings.dart';

part 'wallet_list.dart';
part 'dashboard.dart';
part 'staking_activity.dart';

const _pageBackground = Color(0xFFF3F5F6);
const _navy = Color(0xFF091440);
const _primary = Color(0xFF2970FF);

ThemeData _theme(bool dark) {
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
          title: 'Cryptopower',

          debugShowCheckedModeBanner: false,
          themeMode: DisplayPreferences.of(context)?.theme ?? themeMode,
          darkTheme: _theme(true),
          theme: _theme(false),
          home: home ?? OnboardingScreen(backend: backend),
        ),
      ),
    );
  }
}

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.backend});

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
      subtitle: 'Cryptopower has cross platform apps for desktop and mobile.',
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
          builder: (_) => SetupTypeScreen(backend: widget.backend),
        ),
      );
    }
  }

  void _skip() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SetupTypeScreen(backend: widget.backend),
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
  const SetupTypeScreen({super.key, required this.backend});

  final WalletBackend backend;

  @override
  State<SetupTypeScreen> createState() => _SetupTypeScreenState();
}

class _SetupTypeScreenState extends State<SetupTypeScreen> {
  bool _recommended = true;

  void _continue() {
    if (!_recommended) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AppSettings(
            onContinue: () {
              Navigator.of(context).pop();
              _recommended = true;
              _continue();
            },
          ),
        ),
      );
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
                                  'Use the most common settings. Recommended for most users.',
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
                                onPressed: _continue,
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
                            : 'Recommended setup groups exchange rates, exchange, VSP, fee rates and governance services.',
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
  const WelcomeScreen({super.key, required this.backend});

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
        startupLocked = true;
        final pass = await showDialog<String>(
          context: context,
          builder: (_) => const BackupPassword(
            title: 'Unlock CryptoPower',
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
      startupLocked = false;
      if (status['settings'] case final Map prefs) {
        DisplayPreferences.of(context)?.load(widget.backend, prefs);
      }
      if (!mounted) return;
      setState(() {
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

  Future<void> _showWalletOptions(BuildContext context) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => WalletSelectionScreen(backend: widget.backend),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
                                semanticLabel: 'Cryptopower logo',
                              ),
                              const SizedBox(height: 24),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  'CRYPTOPOWER',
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
                                  'Welcome to Cryptopower Wallet.',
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
                                height: compact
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
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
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
  });
  final String initialAsset;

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
                'Select Asset Type',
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
  });

  final WalletBackend backend;
  final String initialAsset;
  final bool restore;
  final bool watchOnly;

  @override
  State<WalletSetupScreen> createState() => _WalletSetupScreenState();
}

class _WalletSetupScreenState extends State<WalletSetupScreen> {
  final _nameController = TextEditingController();
  final _passphraseController = TextEditingController();
  final _confirmationController = TextEditingController();
  final _seedController = TextEditingController();
  final _xpubController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  late String _asset = widget.initialAsset;
  int _seedWordCount = 12;
  bool _submitting = false;
  bool _enteredSeed = false;
  Map<String, dynamic>? _createdWallet;
  String? _error;

  @override
  void dispose() {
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

    try {
      final params = <String, Object?>{
        'asset': _asset,
        'name': _nameController.text.trim(),
      };
      if (widget.watchOnly) {
        params['extendedPublicKey'] = _xpubController.text.trim();
      } else {
        params['passphrase'] = _passphraseController.text;
        params['seedWordCount'] = widget.restore
            ? _seedController.text.trim().split(RegExp(r'\s+')).length
            : _seedWordCount;
      }
      final wallet = await widget.backend.call(
        widget.watchOnly
            ? 'importWatchOnly'
            : widget.restore
            ? 'restoreWallet'
            : 'createWallet',
        widget.restore
            ? {...params, 'seed': _seedController.text.trim()}
            : params,
      );
      if (!mounted) return;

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
      await _showRecoveryPhrase();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _submitting = false;
      });
    }
  }

  Future<void> _showRecoveryPhrase() async {
    final wallet = _createdWallet;
    if (wallet == null) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final seedResponse = await widget.backend.call('getSeed', {
        'walletId': wallet['id'],
        'passphrase': _passphraseController.text,
      });
      if (!mounted) return;
      final seed = seedResponse['value'] as String?;
      if (seed == null || seed.trim().isEmpty) {
        throw const WalletBackendException(
          'Wallet was created but the recovery phrase could not be retrieved.',
        );
      }
      final home = WalletHomeScreen(
        backend: widget.backend,
        walletId: wallet['id'] as int,
        name: wallet['name'] as String? ?? _nameController.text.trim(),
        asset: wallet['asset'] as String? ?? _asset,
      );
      final navigator = Navigator.of(context);
      navigator.pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => SeedBackupScreen(
            backend: home.backend,
            walletId: home.walletId,
            seed: seed,
            onDone: () => navigator.pushReplacement(
              MaterialPageRoute<void>(builder: (_) => home),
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
                          textCapitalization: TextCapitalization.words,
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
                        if (!widget.restore && !widget.watchOnly) ...[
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
                        if (!widget.watchOnly) ...[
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
                                : null,
                          ),
                        ],
                        if (!widget.restore && !widget.watchOnly) ...[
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
  int? rateRevision;
  DateTime? retryAfter;
  int retrySeconds = 3;
  bool foreground = true;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (foreground && poll != null) {
      retryAfter = null;
      rateRevision = null;
      unawaited(updateActivity());
    }
  }

  late Future<Map<String, dynamic>> _overview;
  Section _section = Section.overview;
  Timer? poll;
  bool polling = false;
  Map<String, dynamic> activity = {};
  Map<String, ({String price, String change})> rates = {};
  bool _hidden = false, _refreshingMarket = false;
  late bool _details = widget.showInfo;
  String? _asset;
  int? _cardId;
  int _updated = 0;
  List<Map<String, dynamic>> _wallets = [], _proposals = [];
  Map<String, dynamic> _otherActivity = {};
  Future<void> _dashboardData() async {
    final id = widget.walletId;
    final data = await widget.backend.call('dashboard');
    if (!mounted || id != widget.walletId) return;
    final quotes = data['quotes'] as Map? ?? {};
    setState(() {
      _updated = data['updated'] as int? ?? 0;
      _wallets = (data['wallets'] as List? ?? []).cast<Map<String, dynamic>>();
      _proposals = (data['proposals'] as List? ?? [])
          .cast<Map<String, dynamic>>();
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

  Future<void> _readOther(int id) async {
    final data = await widget.backend.call('walletActivity', {'walletId': id});
    if (mounted && _cardId == id) setState(() => _otherActivity = data);
  }

  Future<void> updateActivity() async {
    if (polling || !mounted || !foreground) {
      return;
    }
    polling = true;
    final id = widget.walletId;
    try {
      var data = await widget.backend.call('walletActivity', {'walletId': id});
      if (!mounted || widget.walletId != id) return;
      if (!foreground) return;
      if (data['autoSync'] == true &&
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
      final changed =
          activity['syncing'] != data['syncing'] ||
          activity['autoSync'] != data['autoSync'] ||
          activity['revision'] != data['revision'] ||
          activity['synced'] != data['synced'];
      if (changed ||
          activity['syncHeight'] != data['syncHeight'] ||
          activity['syncStage'] != data['syncStage'] ||
          activity['syncCurrent'] != data['syncCurrent'] ||
          activity['syncTarget'] != data['syncTarget'] ||
          activity['progress'] != data['progress'] ||
          activity['syncProgressUnits'] != data['syncProgressUnits'] ||
          activity['syncRemainingSeconds'] != data['syncRemainingSeconds'] ||
          activity['peers'] != data['peers'] ||
          activity['rescanning'] != data['rescanning']) {
        final latest = changed ? await _loadOverview() : null;
        if (!mounted || widget.walletId != id) return;
        setState(() {
          activity = data;
          if (latest != null) _overview = Future.value(latest);
        });
      }
      if (_cardId != null && _cardId != id && !_details) {
        await _readOther(_cardId!);
      }
      if (changed ||
          rateRevision == null ||
          rateRevision != data['ratesRevision']) {
        await _dashboardData();
        if (mounted && id == widget.walletId) {
          rateRevision = data['ratesRevision'] as int?;
        }
      }
    } on WalletBackendException {
      // The next poll retries after a wallet operation.
    } finally {
      polling = false;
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
      _wallets = [];
      _proposals = [];
      _asset = null;
      _cardId = null;
      _otherActivity = {};
      _details = false;
      estimates.value = [];
      _overview = _loadOverview(resume: true);
    }
  }

  bool _updatingAutoSync = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _overview = _loadOverview(resume: true);
  }

  Future<Map<String, dynamic>> _loadOverview({bool resume = false}) async {
    final id = widget.walletId;
    final result = await widget.backend.call('walletOverview', {
      'walletId': widget.walletId,
    });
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
    final overview = _loadOverview();
    setState(() {
      _overview = overview;
    });
    try {
      final data = await overview;
      if (mounted && data["activitySupported"] == true) await _dashboardData();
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
      final overview = await widget.backend.call('setWalletAutoSync', {
        'walletId': other ?? widget.walletId,
        'enabled': enabled,
      });
      if (!mounted) return;
      setState(() {
        if (other == null) {
          _overview = Future.value(overview);
          activity = {};
        } else {
          _wallets = [
            for (final w in _wallets)
              if (w['id'] == other) overview else w,
          ];
          _otherActivity = {};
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

  Future<void> _backup() async {
    final password = await showDialog<String>(
      context: context,
      builder: (_) => const BackupPassword(title: 'View seed phrase'),
    );
    if (!mounted || password == null) return;
    try {
      final response = await widget.backend.call('getSeed', {
        'walletId': widget.walletId,
        'passphrase': password,
      });
      if (!mounted) return;
      final seed = response['value'] as String;
      if (seed.trim().isEmpty) throw const FormatException();
      final nav = Navigator.of(context);
      await openPage(
        context,
        SeedBackupScreen(
          backend: widget.backend,
          walletId: widget.walletId,
          seed: seed,
          onDone: () => nav.pop(),
        ),
      );
      if (mounted) await _refresh();
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not retrieve recovery phrase.')),
        );
      }
    }
  }

  void _openSettings(String name, bool watchOnly, Widget statistics) {
    final navigator = Navigator.of(context);
    navigator
        .push<WalletSettingsResult>(
          MaterialPageRoute<WalletSettingsResult>(
            builder: (_) => WalletSettingsScreen(
              backup: _backup,
              statistics: statistics,
              backend: widget.backend,
              walletId: widget.walletId,
              name: name,
              asset: widget.asset,
              watchOnly: watchOnly,
            ),
          ),
        )
        .then((result) {
          if (!mounted) return;
          if (result == WalletSettingsResult.deleted) {
            navigator.pop();
          } else {
            _refresh();
          }
        });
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
            final blockHeight = overview['blockHeight'] as int? ?? 0;
            final peers = overview['peers'] as int? ?? 0;
            final backupNeeded = overview['backupNeeded'] as bool? ?? false;

            final walletName = overview['name'] as String? ?? widget.name;
            final sendAction = _DashboardAction(
              asset: 'assets/go_ic_send.png',
              label: 'Send',
              onTap: !canUseWallet
                  ? null
                  : () async {
                      if (lockedWallet) {
                        final unlocked = await Navigator.of(context).push<bool>(
                          MaterialPageRoute<bool>(
                            builder: (_) => WalletUnlockScreen(
                              backend: widget.backend,
                              walletId: widget.walletId,
                              name: walletName,
                              asset: widget.asset,
                              watchOnly: watchOnly,
                              requiresPassphrase: true,
                            ),
                          ),
                        );
                        if (!context.mounted || unlocked != true) {
                          return;
                        }
                        await _refresh();
                      }
                      if (!context.mounted) return;
                      await Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => SendScreen(
                            backend: widget.backend,
                            walletId: widget.walletId,
                            asset: widget.asset,
                          ),
                        ),
                      );
                    },
            );
            final receiveAction = _DashboardAction(
              asset: 'assets/go_ic_receive.png',
              label: 'Receive',
              onTap: !canUseWallet
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ReceiveScreen(
                          backend: widget.backend,
                          walletId: widget.walletId,
                          asset: widget.asset,
                        ),
                      ),
                    ),
            );
            final actions = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!watchOnly) ...[sendAction, const SizedBox(width: 8)],
                receiveAction,
              ],
            );
            final history = TransactionHistoryScreen(
              key: ValueKey(activity['revision']),
              backend: widget.backend,
              walletId: widget.walletId,
              asset: widget.asset,
            );
            final dcr = widget.asset.toUpperCase() == 'DCR';
            final statistics = PageList('Statistics', [
              Group('', [
                valueRow(
                  'Build',
                  const String.fromEnvironment('BUILD_DATE', defaultValue: '—'),
                ),
                valueRow('Peers connected', peers.toString()),
                valueRow('Network', activity['network']?.toString() ?? '—'),
                valueRow('Best block', blockHeight.toString()),
              ]),
            ]);
            final mobile = MediaQuery.sizeOf(context).width < 600;
            final preview = PreviewScope.of(context);
            final current = <String, dynamic>{
              ...overview,
              'id': widget.walletId,
              'asset': widget.asset,
              'name': walletName,
            };
            final wallets = [
              current,
              ..._wallets.where((w) => w['id'] != widget.walletId),
            ];
            final quotes = widget.quotes.isEmpty ? rates : widget.quotes;
            final portfolio = _Portfolio(wallets, quotes);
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
                _otherActivity = {};
              });
              unawaited(updateActivity());
            }

            void info() => setState(() => _details = true);
            Widget syncCard(bool detail) {
              final local = detail || index == 0;
              final data = local ? current : card;
              final status = local ? activity : _otherActivity;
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
                backup: local
                    ? _backup
                    : () => _openWallet(context, widget.backend, data),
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
                if (activity.isNotEmpty &&
                    (overview['synced'] == true ||
                        activity['rescanning'] == true))
                  TextButton(
                    onPressed: () async {
                      try {
                        await widget.backend.call(
                          activity['rescanning'] == true
                              ? 'cancelRescan'
                              : 'startRescan',
                          {'walletId': widget.walletId},
                        );
                        await updateActivity();
                      } on Object catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(
                            context,
                          ).showSnackBar(SnackBar(content: Text(e.toString())));
                        }
                      }
                    },
                    child: Text(
                      activity['rescanning'] == true
                          ? 'Cancel rescan'
                          : 'Rescan blockchain',
                    ),
                  ),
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

                if (opened)
                  _RecentTransactions(widget, key: ObjectKey(_overview)),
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
              children: [syncCard(true), if (!busy) ...extraInfo],
            );
            final wallet = Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 15, 16, 0),
                  child: TextButtonTheme(
                    data: TextButtonThemeData(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        minimumSize: const Size(0, 34),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        backgroundColor: Theme.of(
                          context,
                        ).colorScheme.outlineVariant,
                        foregroundColor: Theme.of(
                          context,
                        ).colorScheme.onSurfaceVariant,
                        textStyle: const TextStyle(
                          fontFamily: 'Source Sans 3',
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        spacing: 6,
                        children: [
                          Container(
                            height: 34,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 32),
                            decoration: BoxDecoration(
                              color: _primary.withValues(alpha: .08),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Text(
                              'Info',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: _primary,
                              ),
                            ),
                          ),
                          if (!watchOnly)
                            TextButton(
                              onPressed: sendAction.onTap,
                              child: const GioLabel('Send'),
                            ),
                          TextButton(
                            onPressed: receiveAction.onTap,
                            child: const GioLabel('Receive'),
                          ),
                          TextButton(
                            onPressed: opened
                                ? () => openPage(context, history)
                                : null,
                            child: const GioLabel('Transactions'),
                          ),
                          if (dcr && !watchOnly)
                            TextButton(
                              onPressed: () => openPage(
                                context,
                                MixerIntro(
                                  history: opened
                                      ? TransactionHistoryScreen(
                                          backend: widget.backend,
                                          walletId: widget.walletId,
                                          asset: widget.asset,
                                          activity: WalletActivity.mixed,
                                        )
                                      : null,
                                  backend: widget.backend,
                                  walletId: widget.walletId,
                                ),
                              ),
                              child: const Text('StakeShuffle'),
                            ),
                          if (dcr)
                            TextButton(
                              onPressed: () => openPage(
                                context,
                                PreviewScope.of(context)?.staking ??
                                    WalletStaking(
                                      backend: widget.backend,
                                      walletId: widget.walletId,
                                    ),
                              ),
                              child: const GioLabel('Staking'),
                            ),
                          TextButton(
                            onPressed: opened
                                ? () => openPage(
                                    context,
                                    AccountsScreen(
                                      backend: widget.backend,
                                      walletId: widget.walletId,
                                      asset: widget.asset,
                                      watchOnly: watchOnly,
                                    ),
                                  )
                                : null,
                            child: const GioLabel('Accounts'),
                          ),
                          TextButton(
                            onPressed: () => _openSettings(
                              walletName,
                              watchOnly,
                              statistics,
                            ),
                            child: const GioLabel('Settings'),
                          ),
                          if (busy)
                            TextButton(
                              onPressed: () => openPage(
                                context,
                                Scaffold(
                                  appBar: AppBar(title: Text(walletName)),
                                  body: ListView(
                                    padding: const EdgeInsets.all(16),
                                    children: extraInfo,
                                  ),
                                ),
                              ),
                              child: const Text('Details'),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(child: walletInfo),
              ],
            );
            final mixer = Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    gioImage('ic_mixer', 48),
                    const GioLabel('Mixer'),
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(value: .75),
                    const Text('75% mixed'),
                    TextButton(
                      onPressed: () => openPage(
                        context,
                        const AccountMixer(
                          mixed: '0.75 DCR',
                          unmixed: '0.25 DCR',
                          progress: .75,
                          mixedAccount: 'Mixed',
                          unmixedAccount: 'Unmixed',
                        ),
                      ),
                      child: const Text('View mixer'),
                    ),
                  ],
                ),
              ),
            );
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
                      if (dcr && preview?.enabled('/Mix') == true) ...[
                        if (mobile) ...[
                          balanceCard,
                          const SizedBox(height: 16),
                          mixer,
                        ] else
                          Row(
                            children: [
                              Expanded(child: balanceCard),
                              const SizedBox(width: 10),
                              Expanded(child: mixer),
                            ],
                          ),
                      ] else
                        balanceCard,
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
                      if (!opened || lockedWallet) ...[
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: () async {
                            final unlocked = await Navigator.of(context)
                                .push<bool>(
                                  MaterialPageRoute<bool>(
                                    builder: (_) => WalletUnlockScreen(
                                      backend: widget.backend,
                                      walletId: widget.walletId,
                                      name:
                                          overview['name'] as String? ??
                                          widget.name,
                                      asset: widget.asset,
                                      watchOnly: watchOnly,
                                      requiresPassphrase:
                                          !watchOnly &&
                                          (lockedWallet || !opened),
                                    ),
                                  ),
                                );
                            if (unlocked == true) _refresh();
                          },
                          icon: const Icon(Icons.lock_open),
                          label: Text(
                            !opened || watchOnly
                                ? 'Open wallet'
                                : 'Unlock wallet',
                          ),
                        ),
                      ],

                      if (quotes.isNotEmpty)
                        MarketOverview(
                          quotes: quotes,
                          updated: _updated > 0 ? _ago(_updated) : null,
                          refresh: _refreshingMarket || widget.quotes.isNotEmpty
                              ? null
                              : _refreshMarket,
                        ),
                      if (_proposals.isNotEmpty)
                        _ProposalFeed(
                          _proposals,
                          () => setState(() => _section = Section.governance),
                        ),
                      const SizedBox(height: 16),
                      Card(
                        child: ListTile(
                          key: const ValueKey('open-transactions'),
                          title: const GioLabel('Recent Transactions'),
                          trailing: TextButton(
                            onPressed: opened
                                ? () => setState(
                                    () => _section = Section.transactions,
                                  )
                                : null,
                            child: const Text('View all'),
                          ),
                        ),
                      ),
                      if (opened)
                        _RecentTransactions(widget, key: ObjectKey(_overview)),
                      if (dcr)
                        Card(
                          child: ListTile(
                            title: const GioLabel('Staking Activities'),
                            trailing: TextButton(
                              onPressed: () => openPage(
                                context,
                                PreviewScope.of(context)?.staking ??
                                    WalletStaking(
                                      backend: widget.backend,
                                      walletId: widget.walletId,
                                    ),
                              ),
                              child: const Text('View all'),
                            ),
                          ),
                        ),
                      if (Theme.of(context).platform != TargetPlatform.iOS)
                        Card(
                          child: ListTile(
                            title: const GioLabel('Recent Trades'),
                            trailing: TextButton(
                              onPressed: () =>
                                  setState(() => _section = Section.trade),
                              child: const Text('View all'),
                            ),
                          ),
                        ),
                      if (preview != null &&
                          Theme.of(context).platform != TargetPlatform.iOS)
                        for (final order in preview.orders.take(3))
                          orderTile(context, order),
                    ],
                  ),
                ),
              ),
            );
            if (_details) {
              void back() => setState(() => _details = false);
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
                            child: InkWell(
                              onTap: () => setState(() {
                                _details = false;
                                _section = Section.wallets;
                              }),
                              child: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      walletName,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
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
                                    Text(
                                      _hidden
                                          ? '••••'
                                          : opened
                                          ? formatWalletAmount(
                                              balance,
                                              widget.asset,
                                            )
                                          : 'Locked',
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
              visibility: visibility,
              section: _section,
              select: (item) => setState(() => _section = item),
              actions: actions,
              settings: () =>
                  openPage(context, AppSettings(backend: widget.backend)),
              body: switch (_section) {
                Section.overview => dashboard,
                Section.transactions => opened ? history : wallet,
                Section.wallets => _WalletList(widget, overview, info),
                Section.trade => Trade(
                  backend: widget.backend,
                  estimates: estimates,
                ),
                Section.governance => Governance(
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

enum WalletActivity {
  tickets('Ticket purchases', {'ticket', 'sstx'}),
  votes('Vote transactions', {'vote', 'ssgen'}),
  revocations('Revocations', {'revocation', 'ssrtx'}),
  mixed('Mixed transactions', {'mixed'});

  const WalletActivity(this.title, this.types);
  final String title;
  final Set<String> types;
}

class TransactionHistoryScreen extends StatefulWidget {
  const TransactionHistoryScreen({
    super.key,
    required this.backend,
    required this.walletId,
    required this.asset,
    this.initialStaking = false,
    this.activity,
  });

  final WalletBackend backend;
  final int walletId;
  final String asset;
  final bool initialStaking;
  final WalletActivity? activity;

  @override
  State<TransactionHistoryScreen> createState() =>
      _TransactionHistoryScreenState();
}

class _TransactionHistoryScreenState extends State<TransactionHistoryScreen> {
  static const _pageSize = 50;

  final List<Map<String, dynamic>> _transactions = [];
  String search = '';
  late bool staking = widget.initialStaking;
  bool _matches(Map<String, dynamic> tx) {
    final activity = widget.activity;
    if (activity != null) {
      if (!activity.types.contains(tx['type']?.toString().toLowerCase())) {
        return false;
      }
    } else if (widget.asset == 'DCR' && staking != _isStakingTransaction(tx)) {
      return false;
    }
    return [
      'label',
      'hash',
      'type',
      'amount',
    ].any((key) => tx[key]?.toString().toLowerCase().contains(search) ?? false);
  }

  bool _newestFirst = true;
  int _offset = 0;
  bool _isLoading = false;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadTransactions();
  }

  Future<void> _loadTransactions({bool refresh = false}) async {
    if (_isLoading) return;
    if (refresh) {
      _offset = 0;
      _hasMore = true;
    }
    setState(() {
      _isLoading = true;
      _error = null;
      if (refresh) _transactions.clear();
    });

    try {
      final response = await widget.backend.call('transactions', {
        'walletId': widget.walletId,
        'offset': _offset,
        'limit': _pageSize,
        'newestFirst': _newestFirst,
      });
      final rawTransactions = response['transactions'];
      if (rawTransactions is! List) {
        throw const FormatException(
          'Wallet backend returned an invalid transaction list.',
        );
      }
      final transactions = rawTransactions
          .map((item) => item as Map<String, dynamic>)
          .toList(growable: false);
      if (!mounted) return;
      setState(() {
        _transactions.addAll(transactions);
        _offset += transactions.length;
        _hasMore = response['hasMore'] == true && transactions.isNotEmpty;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.activity?.title ?? 'Transactions',
          style: const TextStyle(fontSize: 18),
        ),
        automaticallyImplyLeading:
            Navigator.canPop(context) &&
            context.findAncestorWidgetOfExactType<GioShell>() == null,
        actions: [
          PopupMenuButton<bool>(
            tooltip: 'Filter',
            enabled: !_isLoading,
            initialValue: _newestFirst,
            icon: const Icon(Icons.filter_list),
            onSelected: (value) {
              _newestFirst = value;
              _loadTransactions(refresh: true);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: true, child: GioLabel('Newest')),
              PopupMenuItem(value: false, child: GioLabel('Oldest')),
            ],
          ),
          IconButton(
            tooltip: 'Export transactions',
            onPressed: () => showDialog<void>(
              context: context,
              builder: (ctx) => AlertDialog(
                scrollable: true,
                title: const Text('Export transactions'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('CSV preview · loaded rows only'),
                    SelectableText(
                      [
                        'Type,Amount,Hash',
                        for (final tx in _transactions.where(_matches))
                          [
                            for (final key in ['type', 'amount', 'hash'])
                              '"${(tx[key] ?? '').toString().replaceAll('"', '""')}"',
                          ].join(','),
                      ].join('\n'),
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Done'),
                  ),
                ],
              ),
            ),
            icon: const Icon(Icons.ios_share),
          ),
          IconButton(
            tooltip: 'Refresh transactions',
            onPressed: _isLoading
                ? null
                : () => _loadTransactions(refresh: true),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: _transactions.isEmpty && _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _transactions.isEmpty && _error != null
                ? _TransactionLoadError(
                    error: _error!,
                    onRetry: () => _loadTransactions(refresh: true),
                  )
                : _transactions.isEmpty
                ? const Center(child: Text('No transactions yet.'))
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      TransactionFilters(
                        showStaking:
                            widget.asset == 'DCR' && widget.activity == null,
                        staking: staking,
                        onCategory: (v) => setState(() => staking = v),
                        onSearch: (v) =>
                            setState(() => search = v.trim().toLowerCase()),
                      ),
                      if (!_transactions.any(_matches))
                        const Padding(
                          padding: EdgeInsets.all(20),
                          child: Center(
                            child: Text('No matching transactions'),
                          ),
                        ),
                      for (final transaction in _transactions.where(_matches))
                        _TransactionTile(
                          transaction: transaction,
                          asset: widget.asset,
                          backend: widget.backend,
                          walletId: widget.walletId,
                        ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            'Could not load more transactions: $_error',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      if (_hasMore)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Center(
                            child: _isLoading
                                ? const CircularProgressIndicator()
                                : OutlinedButton(
                                    onPressed: () => _loadTransactions(),
                                    child: const Text('Load more'),
                                  ),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _TransactionLoadError extends StatelessWidget {
  const _TransactionLoadError({required this.error, required this.onRetry});

  final String error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Could not load transactions: $error',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}

class _TransactionTile extends StatelessWidget {
  const _TransactionTile({
    required this.transaction,
    required this.asset,
    required this.backend,
    required this.walletId,
  });

  final Map<String, dynamic> transaction;
  final String asset;
  final WalletBackend backend;
  final int walletId;

  @override
  Widget build(BuildContext context) {
    final direction = transaction['direction'] as int? ?? -1;
    final amount = transaction['amount'] as String? ?? '0';
    final directionLabel = switch (direction) {
      0 => 'Sent',
      1 => 'Received',
      2 => 'Transferred',
      _ => transaction['type'] as String? ?? 'Transaction',
    };
    final sign = switch (direction) {
      0 => '−',
      1 => '+',
      _ => '',
    };
    final label = transaction['label'] as String? ?? '';
    final timestamp = transaction['timestamp'] as int? ?? 0;
    final blockHeight = transaction['blockHeight'] as int? ?? 0;
    final hash = transaction['hash'] as String? ?? '';
    final title = label.isNotEmpty
        ? label
        : _isStakingTransaction(transaction)
        ? transaction['type'] as String
        : directionLabel;
    final date = timestamp > 0 ? _formatTransactionDate(timestamp) : 'Pending';
    final status = blockHeight > 0
        ? 'Confirmed · Block $blockHeight'
        : 'Pending';

    return Card(
      child: ListTile(
        key: ValueKey('transaction-${transaction['hash']}'),
        leading: Icon(
          direction == 1 ? Icons.south_west : Icons.north_east,
          color: direction == 1 ? Colors.green : _primary,
        ),
        title: Text(title),
        subtitle: Text(
          '$directionLabel · $date\n$status'
          '${hash.isEmpty ? '' : ' · ${hash.substring(0, hash.length < 12 ? hash.length : 12)}'}',
        ),
        isThreeLine: true,
        trailing: Text('$sign${formatWalletAmount(amount, asset)}'),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => TransactionDetailsScreen(
              transaction: transaction,
              asset: asset,
              backend: backend,
              walletId: walletId,
            ),
          ),
        ),
      ),
    );
  }
}

String _formatTransactionDate(int timestamp) {
  final date = DateTime.fromMillisecondsSinceEpoch(timestamp * 1000).toLocal();
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  final hour = date.hour.toString().padLeft(2, '0');
  final minute = date.minute.toString().padLeft(2, '0');
  return '${date.year}-$month-$day $hour:$minute';
}

class _BalanceRow extends StatelessWidget {
  const _BalanceRow({required this.label, required this.amount});

  final String label;
  final String amount;

  @override
  Widget build(BuildContext context) {
    return Row(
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
