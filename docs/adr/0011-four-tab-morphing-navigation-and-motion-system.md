---
status: accepted
---

# Four-Tab Morphing Navigation Shell and Unified Motion System

ChessMind expands its primary `Navigation Shell` from three to four branches (`Learn`, `Puzzles`, `Play`, `Games`) rendered via a custom floating translucent glass pill on phones (`FloatingGlassNavBar`) and an animated rail on wide screens, while reducing `Learn`'s top sub-tabs from four to three (`Foundations`, `Openings`, `Endgames`). A unified `Motion System` (`lib/core/motion/app_motion.dart`) governs context-aware page transitions, morphing active tab capsules, animated sliding sub-tab pills, tactile press scaling, and staggered card entrances while respecting `reduceVisualEffects` and `MediaQuery.disableAnimations`.

## Considered Options

- Keeping Puzzles buried as a sub-tab inside `Learn` with a 3-tab Material `NavigationBar` (rejected: hides daily tactical training behind extra taps and limits interactive button/pill animation and contrast control).
- Adding a dedicated 5th tab for Profile (rejected: crowds phone docks; keeping Profile as a top-bar avatar preserves 4 spacious morphing pills).
