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

  static Future<void> applyIcon(AppIconOption option) async {
    if (kIsWeb || isFlutterTestEnv) return;
    try {
      if (isAndroidPlatform) {
        await _channel.invokeMethod<void>('setIcon', {
          'alias': option.androidAlias,
        });
      } else if (isIosPlatform) {
        await _channel.invokeMethod<void>('setAlternateIcon', {
          'iconName': iosAlternateName(option) ?? '',
        });
      }
    } catch (_) {
      // Safe no-op on desktop / simulators without alternate icon support.
    }
  }
}
