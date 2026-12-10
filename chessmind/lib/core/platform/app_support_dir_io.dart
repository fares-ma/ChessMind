import 'package:path_provider/path_provider.dart';

Future<String?> getAppSupportDirPath() async {
  try {
    final dir = await getApplicationSupportDirectory();
    return dir.path;
  } catch (_) {
    return null;
  }
}
