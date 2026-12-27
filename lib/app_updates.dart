import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';
import 'package:url_launcher/url_launcher.dart';

import 'backend/wallet_backend.dart';

class WalletUpdate {
  const WalletUpdate(this.id, this.message, this.install);

  final String id;
  final String message;
  // A downloaded Shorebird patch just needs a normal relaunch.
  final Future<void> Function()? install;
}

Future<void> _openStore(Uri uri) async {
  if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
    throw StateError('Store unavailable');
  }
}

Future<WalletUpdate?> _playUpdate() async {
  final info = await InAppUpdate.checkForUpdate();
  if (info.updateAvailability == UpdateAvailability.updateNotAvailable) {
    return null;
  }
  if (info.updateAvailability == UpdateAvailability.unknown) {
    throw StateError('Google Play unavailable');
  }
  return WalletUpdate(
    'play-${info.availableVersionCode}',
    'A new version of Dreacot Wallet is available on Google Play.',
    () async {
      if (info.immediateUpdateAllowed) {
        try {
          final result = await InAppUpdate.performImmediateUpdate();
          if (result != AppUpdateResult.inAppUpdateFailed) return;
        } on Exception {
          // Fall back to the official listing when Play cannot start the flow.
        }
      }
      await _openStore(
        Uri.https('play.google.com', '/store/apps/details', {
          'id': info.packageName,
        }),
      );
    },
  );
}

WalletUpdate? appleUpdate(Map listing, PackageInfo installed) {
  final id = listing['trackId'];
  if (id is! int || id <= 0 || listing['bundleId'] != installed.packageName) {
    throw const FormatException('No matching App Store listing');
  }
  Version parse(String text) =>
      Version.parse(text.split('.').length == 2 ? '$text.0' : text);
  final version = parse(listing['version'] as String);
  if (version <= parse(installed.version)) return null;
  return WalletUpdate(
    'ios-$version',
    'Dreacot Wallet $version is available on the App Store.',
    () => _openStore(Uri.https('apps.apple.com', '/app/id$id')),
  );
}

Future<WalletUpdate?> _appStoreUpdate() async {
  final installed = await PackageInfo.fromPlatform();
  final country = WidgetsBinding.instance.platformDispatcher.locale.countryCode;
  final uri = Uri.https('itunes.apple.com', '/lookup', {
    'bundleId': installed.packageName,
    'country': ?country,
  });
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    final request = await client.getUrl(uri);
    final response = await request.close();
    if (response.statusCode != 200) throw const HttpException('Lookup failed');
    final data = jsonDecode(await response.transform(utf8.decoder).join());
    return appleUpdate((data['results'] as List).single as Map, installed);
  } finally {
    client.close(force: true);
  }
}

Future<WalletUpdate?> _availableUpdate() async {
  // Shorebird already downloads automatically. Read local state only.
  try {
    final updater = ShorebirdUpdater();
    if (updater.isAvailable) {
      final next = await updater.readNextPatch();
      if (next != null &&
          next.number != (await updater.readCurrentPatch())?.number) {
        return WalletUpdate(
          'patch-${next.number}',
          'An update has downloaded. Close and reopen Dreacot Wallet when convenient to apply it.',
          null,
        );
      }
    }
  } on Exception {
    // A patch read failure should not prevent a store check.
  }
  return Platform.isAndroid ? _playUpdate() : _appStoreUpdate();
}

enum _Action { later, skip, update }

class WalletUpdates {
  WalletUpdates({this.lookup = _availableUpdate});

  static final instance = WalletUpdates();
  static bool get supported => Platform.isAndroid || Platform.isIOS;
  final Future<WalletUpdate?> Function() lookup;
  static const _interval = Duration(hours: 3);
  bool _checking = false;
  DateTime? _lastCheck;

  Future<void> check(
    BuildContext context,
    WalletBackend backend, {
    bool manual = false,
  }) async {
    bool active() =>
        context.mounted &&
        ModalRoute.isCurrentOf(context) == true &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    Future<bool> enabled() async {
      final settings = await backend.call('settings');
      return settings['privacy'] != true &&
          settings['Check for Update API'] == true;
    }

    if (!active() || _checking) return;
    final now = DateTime.now();
    if (!manual &&
        _lastCheck != null &&
        now.difference(_lastCheck!) < _interval) {
      return;
    }
    var installing = false;
    _checking = true;
    try {
      if (!await enabled() || !active()) return;
      final prefs = await SharedPreferences.getInstance();
      final alerted = prefs.getInt('updates.alerted');
      if (!manual &&
          alerted != null &&
          now.difference(DateTime.fromMillisecondsSinceEpoch(alerted)) <
              _interval) {
        return;
      }
      if (!active()) return;
      final update = await lookup().timeout(const Duration(seconds: 10));
      if (!active() || !await enabled()) return;
      if (!context.mounted || !active()) return;
      _lastCheck = now;
      if (update == null) {
        if (manual) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Dreacot Wallet is up to date.')),
          );
        }
        return;
      }
      if (!manual && prefs.getString('updates.skipped') == update.id) return;
      final patch = update.install == null;
      final action = await showDialog<_Action>(
        context: context,
        barrierDismissible: false,
        builder: (dialog) => AlertDialog(
          title: Text(patch ? 'Update ready' : 'Update Dreacot Wallet'),
          content: Text(update.message),
          actions: [
            if (!patch)
              TextButton(
                onPressed: () => Navigator.pop(dialog, _Action.skip),
                child: const Text('Skip'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, _Action.later),
              child: Text(patch ? 'OK' : 'Later'),
            ),
            if (!patch)
              FilledButton(
                onPressed: () => Navigator.pop(dialog, _Action.update),
                child: const Text('Update Now'),
              ),
          ],
        ),
      );
      if (action == _Action.update) {
        installing = true;
        if (context.mounted) await update.install!();
      } else if (action == _Action.skip) {
        await prefs.setString('updates.skipped', update.id);
      } else {
        await prefs.setInt('updates.alerted', now.millisecondsSinceEpoch);
      }
    } on Object {
      if (context.mounted && active() && (manual || installing)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              installing
                  ? 'Could not open the store. Try again later.'
                  : 'Could not check for updates. Try again later.',
            ),
          ),
        );
      }
    } finally {
      _checking = false;
    }
  }
}
