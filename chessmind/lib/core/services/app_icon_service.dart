import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../platform/platform_compat.dart';
import '../theme/app_theme.dart';

/// Switches the home-screen launcher icon natively on Android & iOS.
class AppIconService {
  const AppIconService._();

  static const MethodChannel _channel =
      MethodChannel('com.chessmind.chessmind/app_icon');

  static String? iosAlternateName(AppIconOption option) {
    return switch (option) {
      AppIconOption.classic => null,
      AppIconOption.lotus => 'AppIconLotus',
      AppIconOption.blue => 'AppIconBlue',
      AppIconOption.emerald => 'AppIconEmerald',
      AppIconOption.violet => 'AppIconViolet',
      AppIconOption.gold => 'AppIconGold',
      AppIconOption.crimson => 'AppIconCrimson',
    };
  }

  static Future<bool> applyIcon(AppIconOption option) async {
    if (isFlutterTestEnv) return true;
    if (kIsWeb) return false;
    try {
      if (isAndroidPlatform) {
        final ok = await _channel.invokeMethod<bool>('setIcon', {
          'alias': option.androidAlias,
        });
        return ok ?? false;
      } else if (isIosPlatform) {
        final ok = await _channel.invokeMethod<bool>('setAlternateIcon', {
          'iconName': iosAlternateName(option) ?? '',
        });
        return ok ?? false;
      }
      return false;
    } catch (_) {
      // Safe no-op on desktop / simulators without alternate icon support.
      return false;
    }
  }

  static Future<AppIconOption?> getActiveAndroidIcon() async {
    if (kIsWeb || isFlutterTestEnv || !isAndroidPlatform) return null;
    try {
      final alias = await _channel.invokeMethod<String>('getActiveIcon');
      if (alias == null) return null;
      for (final opt in AppIconOption.values) {
        if (opt.androidAlias == alias) return opt;
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}
