import '../../data/lotus_courses_loader.dart';
import 'lesson_exercise_logic.dart';

/// Bridges the asset loader's snippet model to the pure exercise rules in
/// `lesson_exercise_logic.dart`.

SnippetKind snippetKindOf(LotusSnippetType type) => switch (type) {
      LotusSnippetType.lesson => SnippetKind.lesson,
      LotusSnippetType.keyPosition => SnippetKind.keyPosition,
      LotusSnippetType.playableExercise => SnippetKind.playableExercise,
      LotusSnippetType.puzzle => SnippetKind.puzzle,
      LotusSnippetType.moveToPlay => SnippetKind.moveToPlay,
      LotusSnippetType.moveToSquare => SnippetKind.moveToSquare,
      LotusSnippetType.moveFourTimes => SnippetKind.moveFourTimes,
    };

SnippetSpec snippetSpecOf(LotusCourseSnippet sn) => SnippetSpec(
      kind: snippetKindOf(sn.type),
      fen: sn.fen,
      movesUci: sn.movesUci,
      arrows: sn.arrows,
      circles: sn.circles,
      hasQuiz: sn.quiz != null,
    );

final Map<String, bool> _lessonCompletableCache = {};

/// Whether every exercise of [lesson] can be finished by the learner. Lessons
/// whose snippets are not loaded yet (lazy SQLite path) count as completable.
bool lessonIsCompletable(LotusCourseLesson lesson) {
  if (lesson.snippets.isEmpty) return true;
  return _lessonCompletableCache.putIfAbsent(
    lesson.id,
    () => lesson.snippets.every((s) => snippetIsCompletable(snippetSpecOf(s))),
  );
}

/// Target of the courses "Continue" CTA: the first unfinished lesson (in
/// [orderedLessons] order) whose exercises are all completable. Falls back to
/// the first unfinished lesson (the player turns any dead-end step into a
/// passive slide, so it can never softlock) and `null` when all are done.
LotusCourseLesson? nextContinueLesson(
  Iterable<LotusCourseLesson> orderedLessons,
  Set<String> completedIds,
) {
  LotusCourseLesson? firstUnfinished;
  for (final lesson in orderedLessons) {
    if (completedIds.contains(lesson.id)) continue;
    firstUnfinished ??= lesson;
    if (lessonIsCompletable(lesson)) return lesson;
  }
  return firstUnfinished;
}
