import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Schedules daily Android (`AlarmManager` + `POST_NOTIFICATIONS`) and iOS
/// local training reminders via platform channel, with safe no-op fallback in tests.
class DailyReminderService {
  static const MethodChannel _channel =
      MethodChannel('com.chessmind.chessmind/reminder');

  Future<bool> scheduleDaily({
    required int hour,
    int minute = 0,
    required bool isArabic,
  }) async {
    final safeHour = hour.clamp(0, 23);
    final safeMin = minute.clamp(0, 59);
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) {
      return true;
    }
    try {
      final ok = await _channel.invokeMethod<bool>('scheduleDaily', {
        'hour': safeHour,
        'minute': safeMin,
        'isArabic': isArabic,
      });
      return ok ?? true;
    } catch (_) {
      return false;
    }
  }

  Future<void> cancelDaily() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) {
      return;
    }
    try {
      await _channel.invokeMethod<bool>('cancelDaily');
    } catch (_) {}
  }

  Future<bool> sendTest({required bool isArabic}) async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) {
      return false;
    }
    try {
      final ok = await _channel.invokeMethod<bool>('sendTest', {
        'isArabic': isArabic,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }
}

final dailyReminderServiceProvider = Provider<DailyReminderService>(
  (ref) => DailyReminderService(),
);
