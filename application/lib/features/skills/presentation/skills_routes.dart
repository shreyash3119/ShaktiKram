import 'package:go_router/go_router.dart';

import 'skill_achievements_screen.dart';
import 'skill_detail_screen.dart';
import 'skill_recommendations_screen.dart';
import 'skills_library_screen.dart';

export 'skills_screen.dart' show SkillsScreen;

/// Pages opened from the Skills tab. They sit inside the Skills branch, so Back returns to the overview and the
/// bottom bar stays visible.
final skillsSubRoutes = <RouteBase>[
  GoRoute(path: 'library', builder: (context, state) => const SkillsLibraryScreen()),
  GoRoute(path: 'recommendations', builder: (context, state) => const SkillRecommendationsScreen()),
  GoRoute(path: 'achievements', builder: (context, state) => const SkillAchievementsScreen()),
  GoRoute(
    path: 'skill/:key',
    builder: (context, state) => SkillDetailScreen(skillKey: state.pathParameters['key'] ?? ''),
  ),
];
