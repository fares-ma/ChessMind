import 'dart:ui';

Future<bool> speakWebTts(
  String text, {
  required bool isArabic,
  required double rate,
  VoidCallback? onFinished,
}) async =>
    false;

Future<void> stopWebTts() async {}

Future<bool> isWebTtsAvailable() async => false;
