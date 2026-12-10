import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../platform/platform_compat.dart';

/// Native bridge for local training reminders, post-game mistake analysis push
/// notifications, periodic background Lichess/Chess.com checks, and notification deep-links.
class DailyReminderService {
  DailyReminderService() {
    if (!kIsWeb && (isAndroidPlatform || isIosPlatform)) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onNotificationRoute' && call.arguments is String) {
          final route = (call.arguments as String).trim();
          if (route.isNotEmpty) {
            _routeController.add(route);
          }
        }
      });
    }
  }

  static const MethodChannel _channel =
      MethodChannel('com.chessmind.chessmind/reminder');

  final StreamController<String> _routeController =
      StreamController<String>.broadcast();

  /// Emits target routes (e.g. `/flashcards`) when the user taps an analysis notification.
  Stream<String> get notificationRoutes => _routeController.stream;

  Future<String?> consumePendingNotificationRoute() async {
    if (kIsWeb || (!isAndroidPlatform && !isIosPlatform)) return null;
    try {
      final route =
          await _channel.invokeMethod<String>('consumePendingRoute');
      return (route != null && route.trim().isNotEmpty) ? route.trim() : null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> scheduleDaily({
    required int hour,
    int minute = 0,
    required bool isArabic,
  }) async {
    final safeHour = hour.clamp(0, 23);
    final safeMin = minute.clamp(0, 59);
    if (kIsWeb || (!isAndroidPlatform && !isIosPlatform)) {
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
    if (kIsWeb || (!isAndroidPlatform && !isIosPlatform)) {
      return;
    }
    try {
      await _channel.invokeMethod<bool>('cancelDaily');
    } catch (_) {}
  }

  Future<bool> sendTest({required bool isArabic}) async {
    if (kIsWeb || (!isAndroidPlatform && !isIosPlatform)) {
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

  /// Sends an actionable local push notification when 3+ recent online games
  /// have been analyzed and mistake flashcards + study recommendations are ready.
  Future<bool> sendCoachAnalysisNotification({
    required String title,
    required String body,
    String route = '/flashcards',
  }) async {
    if (kIsWeb || (!isAndroidPlatform && !isIosPlatform) || isFlutterTestEnv) {
      return false;
    }
    try {
      final ok = await _channel.invokeMethod<bool>('sendCoachAnalysis', {
        'title': title,
        'body': body,
        'route': route,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Schedules (or cancels) periodic Android background checks so even if the
  /// player plays 3 long games on Lichess/Chess.com while ChessMind is closed,
  /// the OS checks periodically and sends a study notification automatically.
  Future<void> configureBackgroundGameWatcher({required bool enabled}) async {
    if (kIsWeb || !isAndroidPlatform || isFlutterTestEnv) {
      return;
    }
    try {
      await _channel.invokeMethod<bool>('configureBackgroundSync', {
        'enabled': enabled,
      });
    } catch (_) {}
  }

  void dispose() {
    if (!_routeController.isClosed) {
      _routeController.close();
    }
  }
}

final dailyReminderServiceProvider = Provider<DailyReminderService>((ref) {
  final service = DailyReminderService();
  ref.onDispose(service.dispose);
  return service;
});
