import 'dart:ui';

Future<bool> speakWebTts(
  String text, {
  required bool isArabic,
  required double rate,
  double volume = 1.0,
  VoidCallback? onFinished,
}) async =>
    false;

Future<void> stopWebTts() async {}

Future<bool> isWebTtsAvailable() async => false;
