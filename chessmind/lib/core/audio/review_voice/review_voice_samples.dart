import 'narration_script.dart';

/// A short demo narration of the voiced game review (Settings preview).
class ReviewVoiceSamples {
  const ReviewVoiceSamples._();

  static NarrationScript sample({
    required bool isArabic,
    bool coachEgyptian = false,
    required bool Function(String key) has,
  }) {
    NarrationLineBuilder b() =>
        NarrationLineBuilder(has, arabicEgyptian: isArabic && coachEgyptian);
    if (isArabic) {
      return NarrationScript(
          lang: coachEgyptian ? 'ar_eg' : 'ar',
          lines: [
            b().ar('v:blunder').build(),
            b().ar('pc:N').ar('m:to').ar('sq:f5').build(),
            b().ar('d:left_hanging').build(),
            b().ar('b:better').ar('pc:Q').ar('m:takes').ar('sq:d5').build(),
          ]);
    }
    return NarrationScript(lang: 'en', lines: [
      b().enMove('Nf5').phrase('is a blunder.').build(),
      b().enMove('Nf5').phrase('is left hanging.').build(),
      b().enMove('Qxd5').phrase('was better.').build(),
    ]);
  }
}
