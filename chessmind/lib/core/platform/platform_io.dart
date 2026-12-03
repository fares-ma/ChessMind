import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

bool get isAndroidPlatform => !kIsWeb && Platform.isAndroid;
bool get isIosPlatform => !kIsWeb && Platform.isIOS;
bool get isWindowsPlatform => !kIsWeb && Platform.isWindows;
bool get isDesktopPlatform =>
    !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);
bool get isFlutterTestEnv => Platform.environment.containsKey('FLUTTER_TEST');
int get processorCount => Platform.numberOfProcessors;

String get currentPlatformName {
  if (kIsWeb) return 'web';
  if (Platform.isAndroid) return 'android';
  if (Platform.isIOS) return 'ios';
  if (Platform.isWindows) return 'windows';
  if (Platform.isMacOS) return 'macos';
  if (Platform.isLinux) return 'linux';
  return 'unknown';
}

List<int> gzipDecodeBytes(List<int> bytes) => gzip.decode(bytes);

Future<T> runCompute<T>(T Function() fn) => Isolate.run(fn);
