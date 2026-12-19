import 'package:flutter_riverpod/flutter_riverpod.dart';

class ShellNavBranchMapNotifier extends Notifier<Map<int, bool>> {
  @override
  Map<int, bool> build() => const {0: false, 1: false, 2: false, 3: false};

  void setBranchHidden(int branchIndex, bool hidden) {
    if (!ref.mounted) return;
    if (state[branchIndex] == hidden) return;
    state = {...state, branchIndex: hidden};
  }

  void clearBranch(int branchIndex) {
    if (!ref.mounted) return;
    if (state[branchIndex] != true) return;
    state = {...state, branchIndex: false};
  }

  void resetAll() {
    if (!ref.mounted) return;
    if (!state.values.any((v) => v)) return;
    state = const {0: false, 1: false, 2: false, 3: false};
  }
}

/// Per-branch hidden flags (`{0: false, 1: puzzlesActive, 2: false, 3: reviewActive}`).
/// Ensures an offstage active drill/review in branch 1 or 3 never hides navigation
/// on branch 0 (`/train`) or branch 2 (`/play`).
final shellNavBranchMapProvider =
    NotifierProvider<ShellNavBranchMapNotifier, Map<int, bool>>(
  ShellNavBranchMapNotifier.new,
);

class ShellNavHiddenNotifier extends Notifier<bool> {
  @override
  bool build() {
    final map = ref.watch(shellNavBranchMapProvider);
    return map.values.any((v) => v);
  }

  void setHidden(bool hidden, {int? branch}) {
    if (!ref.mounted) return;
    final key = branch ?? -1;
    ref.read(shellNavBranchMapProvider.notifier).setBranchHidden(key, hidden);
    final nextAny = ref.read(shellNavBranchMapProvider).values.any((v) => v);
    if (state != nextAny) state = nextAny;
  }

  void clearBranch(int branch) {
    if (!ref.mounted) return;
    ref.read(shellNavBranchMapProvider.notifier).clearBranch(branch);
  }

  void resetAll() {
    if (!ref.mounted) return;
    ref.read(shellNavBranchMapProvider.notifier).resetAll();
  }
}

/// Backwards-compatible aggregate flag synced with [shellNavBranchMapProvider].
/// Temporarily hides the main shell navigation bar/rail while a user is inside
/// an active full-screen drill or puzzle inside a shell tab (e.g. Puzzles).
final shellNavHiddenProvider = NotifierProvider<ShellNavHiddenNotifier, bool>(
  ShellNavHiddenNotifier.new,
);
