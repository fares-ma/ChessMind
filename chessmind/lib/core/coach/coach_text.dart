import '../storage/app_storage.dart';

/// The coach's language register.
///
/// Arabic users choose between simplified Fusha (default) and Egyptian
/// colloquial in Settings. English users always get [en].
enum CoachRegister { english, fusha, egyptian }

CoachRegister coachRegisterOf(AppSettings s) {
  if (!s.isArabic) return CoachRegister.english;
  return s.coachEgyptian ? CoachRegister.egyptian : CoachRegister.fusha;
}

/// Picks the coach line for the current register. [egy] falls back to
/// [fusha] when a colloquial variant was not written.
String coachText(
  AppSettings s, {
  required String fusha,
  String? egy,
  required String en,
}) =>
    coachTextFor(coachRegisterOf(s), fusha: fusha, egy: egy, en: en);

String coachTextFor(
  CoachRegister r, {
  required String fusha,
  String? egy,
  required String en,
}) =>
    switch (r) {
      CoachRegister.english => en,
      CoachRegister.fusha => fusha,
      CoachRegister.egyptian => egy ?? fusha,
    };
