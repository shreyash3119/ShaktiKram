import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/anatomy/body_map.dart';
import '../../../core/anatomy/muscle_mapping.dart';
import '../../../core/routing/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/controls.dart';
import '../../../core/widgets/editor_sheet.dart';
import '../../progress/data/progress_providers.dart';
import '../data/training_models.dart';
import '../data/training_providers.dart';
import '../data/workout_session_service.dart';
import 'training_exercise_screens.dart';
import 'workout_session_screen.dart';

const _primaryBlue = Color(0xFF3B82F6);
const _secondaryAmber = Color(0xFFF59E0B);

/// The parsed body-map geometry, loaded once.
final muscleBundleProvider = FutureProvider<MuscleBundle>(
  (ref) => loadMuscleBundle(),
);

/// What an exercise trains, by body-map group: primary 100 %, secondary 50 % (a group that is both counts as primary).
class ExerciseTargets {
  const ExerciseTargets(this.primary, this.secondary);
  final Set<String> primary;
  final Set<String> secondary;

  bool get isEmpty => primary.isEmpty && secondary.isEmpty;
}

ExerciseTargets exerciseTargets(
  List<({String muscleId, String role})> links,
  Map<String, String> muscleKeyById,
) {
  final primary = <String>{};
  final secondary = <String>{};
  for (final l in links) {
    final key = muscleKeyById[l.muscleId];
    final group = key == null ? null : anatomyGroupFor(key);
    if (group == null) continue;
    (l.role == 'primary' ? primary : secondary).add(group);
  }
  secondary.removeAll(primary);
  return ExerciseTargets(primary, secondary);
}

/// The exercise bottom sheet opened from the Exercises tab: what it trains on the body map, a link to its strength
/// chart, and the two things most often wanted next.
Future<void> showExerciseSheet(BuildContext context, String exerciseId) {
  return showEditorSheet<void>(
    context,
    title: 'Exercise',
    builder: (sheet) => _ExerciseSheetBody(
      exerciseId: exerciseId,
      screenContext: context,
    ),
  );
}

class _ExerciseSheetBody extends ConsumerStatefulWidget {
  const _ExerciseSheetBody({
    required this.exerciseId,
    required this.screenContext,
  });
  final String exerciseId;
  final BuildContext screenContext;

  @override
  ConsumerState<_ExerciseSheetBody> createState() => _ExerciseSheetBodyState();
}

class _ExerciseSheetBodyState extends ConsumerState<_ExerciseSheetBody> {
  bool? _back; // null = not chosen yet: start on the side with the primary muscle

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final exercise = (ref.watch(exerciseLibraryProvider).valueOrNull ?? const <Exercise>[])
        .where((e) => e.id == widget.exerciseId)
        .firstOrNull;
    if (exercise == null) return const SizedBox.shrink();
    final equipment = {
      for (final e in ref.watch(equipmentProvider).valueOrNull ?? const <EquipmentRef>[]) e.id: e.label,
    };
    final muscles = ref.watch(musclesProvider).valueOrNull ?? const <MuscleRef>[];
    final links = ref.watch(exerciseLinksProvider).valueOrNull?[exercise.id] ?? const [];
    final targets = exerciseTargets(links, {for (final m in muscles) m.id: m.key});
    final bundle = ref.watch(muscleBundleProvider).valueOrNull;

    String viewOf(String group) => bundle?.groupById[group]?.primaryView ?? anatomyViewByGroup[group] ?? 'front';
    final startBack = targets.primary.isNotEmpty
        ? viewOf(targets.primary.first) == 'back'
        : targets.secondary.isNotEmpty && viewOf(targets.secondary.first) == 'back';
    final back = _back ?? startBack;

    final fills = <String, Color>{
      for (final g in targets.secondary) g: _secondaryAmber,
      for (final g in targets.primary) g: _primaryBlue,
    };
    final tags = <({String group, String label, int percent})>[
      for (final g in targets.primary) (group: g, label: _label(bundle, g), percent: 100),
      for (final g in targets.secondary) (group: g, label: _label(bundle, g), percent: 50),
    ];
    final subtitle = [
      if (exercise.category == 'compound') 'Compound',
      if (exercise.category == 'isolation') 'Isolation',
      if (exercise.equipmentId != null && equipment[exercise.equipmentId] != null) equipment[exercise.equipmentId]!,
    ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          exercise.name,
          key: const Key('exercise-sheet-name'),
          style: TextStyle(color: p.text, fontSize: 22, fontWeight: FontWeight.w800),
        ),
        if (subtitle.isNotEmpty)
          Text(subtitle, style: TextStyle(color: p.muted, fontSize: 15)),
        const SizedBox(height: 14),
        Divider(color: p.divider, height: 1),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Text(
                'TARGETED MUSCLES',
                style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.6),
              ),
            ),
            _SideToggle(back: back, onChanged: (v) => setState(() => _back = v)),
          ],
        ),
        const SizedBox(height: 10),
        if (targets.isEmpty)
          Text(
            'No muscles are recorded for this exercise yet.',
            style: TextStyle(color: p.muted, fontSize: 14),
          )
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 150,
                child: bundle == null
                    ? const SizedBox(height: 200)
                    : BodyMap(
                        key: const Key('exercise-body-map'),
                        bundle: bundle,
                        back: back,
                        groupFills: fills,
                      ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _Legend(color: _primaryBlue, text: 'Primary 100%'),
                    const SizedBox(height: 4),
                    const _Legend(color: _secondaryAmber, text: 'Secondary 50%'),
                    const SizedBox(height: 12),
                    for (final t in tags)
                      InkWell(
                        key: Key('muscle-tag-${t.group}'),
                        onTap: () => setState(() => _back = viewOf(t.group) == 'back'),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                            '${t.label}${viewOf(t.group) == 'back' ? ' (Post)' : ''} · ${t.percent}%',
                            style: TextStyle(color: p.text, fontSize: 15),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        const SizedBox(height: 14),
        Divider(color: p.divider, height: 1),
        const SizedBox(height: 6),
        ListTile(
          key: const Key('exercise-strength-link'),
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.bar_chart, color: p.primary),
          title: Text('View Strength Progress (${exercise.name})', style: TextStyle(color: p.text, fontSize: 15)),
          trailing: Icon(Icons.chevron_right, color: p.muted),
          onTap: () {
            ref.read(strengthFocusProvider.notifier).state = exercise.id;
            ref.read(progressTabRequestProvider.notifier).state = 1;
            Navigator.of(context).pop();
            GoRouter.of(widget.screenContext).go(AppRoutes.progress);
          },
        ),
        Divider(color: p.divider, height: 1),
        const SizedBox(height: 14),
        AppButton.primary('Add to workout', key: const Key('exercise-add'), onPressed: () => _addToWorkout(exercise)),
        const SizedBox(height: 8),
        Center(
          child: Wrap(
            spacing: 24,
            children: [
              LinkText(
                'View workout history',
                onTap: () {
                  ref.read(historyExerciseFilterProvider.notifier).state = exercise.id;
                  ref.read(trainingTabRequestProvider.notifier).state = 3;
                  Navigator.of(context).pop();
                },
              ),
              LinkText(
                'Details & edit',
                onTap: () {
                  Navigator.of(context).pop();
                  showExerciseDetail(widget.screenContext, exercise.id);
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _label(MuscleBundle? b, String group) => b?.groupById[group]?.label ?? group;

  Future<void> _addToWorkout(Exercise exercise) async {
    final messenger = ScaffoldMessenger.of(widget.screenContext);
    final service = ref.read(workoutSessionServiceProvider);
    try {
      final active = await ref.read(trainingRepositoryProvider).activeSession();
      if (active != null) {
        await service.addExercise(active.id, exercise.id);
      } else {
        await service.startSessionWith([PlannedExercise(exercise.id)]);
      }
    } on SessionAlreadyActive {
      messenger.showSnackBar(const SnackBar(content: Text('A workout is already in progress.')));
      return;
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    if (widget.screenContext.mounted) {
      await startOrContinueWorkout(widget.screenContext, ref);
    }
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.text});
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(width: 12, height: 12, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 8),
        Text(text, style: TextStyle(color: context.pal.text, fontSize: 14)),
      ],
    );
  }
}

class _SideToggle extends StatelessWidget {
  const _SideToggle({required this.back, required this.onChanged});
  final bool back;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    Widget seg(String label, bool isBack) => InkWell(
      key: Key(isBack ? 'side-posterior' : 'side-anterior'),
      borderRadius: BorderRadius.circular(16),
      onTap: () => onChanged(isBack),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: back == isBack ? p.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: back == isBack ? p.onPrimary : p.muted,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
    return Container(
      decoration: BoxDecoration(color: p.tile, borderRadius: BorderRadius.circular(16)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [seg('Anterior', false), seg('Posterior', true)]),
    );
  }
}
