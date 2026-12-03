import 'package:archive/archive.dart';

bool get isAndroidPlatform => false;
bool get isIosPlatform => false;
bool get isWindowsPlatform => false;
bool get isDesktopPlatform => false;
bool get isFlutterTestEnv => false;
int get processorCount => 2;

String get currentPlatformName => 'web';

List<int> gzipDecodeBytes(List<int> bytes) => GZipDecoder().decodeBytes(bytes);

Future<T> runCompute<T>(T Function() fn) async => fn();
