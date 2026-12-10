import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/storage/app_storage.dart';
import '../courses/courses_screen.dart';
import '../endgames/endgames_screen.dart';
import '../openings/openings_screen.dart';

class LearnHubScreen extends ConsumerWidget {
  const LearnHubScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final s = AppStrings.of(settings.isArabic);

    return DefaultTabController(
      length: 3,
      initialIndex: initialTab.clamp(0, 2),
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            s.navLearn,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          bottom: TabBar(
            tabs: [
              Tab(
                text: s.navCourses,
                icon: const Icon(Icons.route_rounded, size: 18),
              ),
              Tab(
                text: s.navOpenings,
                icon: const Icon(Icons.menu_book_rounded, size: 18),
              ),
              Tab(
                text: s.navEndgames,
                icon: const Icon(Icons.flag_rounded, size: 18),
              ),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            CoursesScreen(embedded: true),
            OpeningsScreen(embedded: true),
            EndgamesScreen(embedded: true),
          ],
        ),
      ),
    );
  }
}
