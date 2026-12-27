import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/controls.dart';
import '../../../core/widgets/editor_sheet.dart';
import '../../../core/widgets/section_widgets.dart';
import '../../progress/data/progress_providers.dart';
import '../../training/data/exercise_type.dart' as app_ex;
import '../../training/data/training_management_service.dart' show TemplateExerciseDraft;
import '../../training/data/training_models.dart';
import '../../training/data/training_providers.dart';
import '../data/skill_models.dart';
import '../data/skill_split_service.dart';
import '../data/skills_engine_ports.dart';
import '../data/skills_providers.dart';
import '../engine/skills_engine.dart';
import 'skills_format.dart';
import 'skills_widgets.dart';

/// Opens the existing Progress > Strength view with [exerciseId] selected. No charts are drawn in Skills.
void openExerciseProgress(WidgetRef ref, BuildContext context, String exerciseId) {
  ref.read(strengthFocusProvider.notifier).state = exerciseId;
  ref.read(progressTabRequestProvider.notifier).state = 1;
  GoRouter.of(context).go(AppRoutes.progress);
}

/// The live exercise id for the first mapped key of [item], looking through every tracked skill's mapping.
String? mappedExerciseId(SkillRecommendationItem item, List<SkillSnapshot> snapshots) {
  final keys = [...item.resolvedExerciseKeys, item.exerciseKey];
  for (final k in keys) {
    for (final s in snapshots) {
      final id = s.mappings[k]?.exerciseId;
      if (id != null) return id;
    }
  }
  return null;
}

String skillNamesOf(KnowledgeBase kb, SkillRecommendationItem item) =>
    item.skillKeys.map((k) => kb.skill(k)?.name ?? humanize(k)).join(' + ');

Map<String, String> _stageContext(List<SkillSnapshot> snaps, SkillRecommendationItem item) => {
  for (final s in snaps)
    if (item.skillKeys.contains(s.skill.key)) s.skill.key: s.assessment.estimatedStageKey,
};

List<String> _activationIds(List<SkillSnapshot> snaps, SkillRecommendationItem item) => [
  for (final s in snaps)
    if (item.skillKeys.contains(s.skill.key)) s.activation.id,
];

/// Hides a card for a while (contextual dismissal is decided by the engine; this only records the decision).
Future<void> dismissRecommendation(BuildContext context, WidgetRef ref, SkillRecommendationItem item) async {
  await runSkillsAction(context, () async {
    final service = await ref.read(skillsServiceProvider.future);
    final snaps = await ref.read(trackedSkillSnapshotsProvider.future);
    await service.recordRecommendationDecision(
      recommendation: item,
      decision: 'dismissed',
      stageContext: _stageContext(snaps, item),
      activationIds: _activationIds(snaps, item),
    );
  }, done: 'Dismissed. It can come back if your stage changes.');
}

/// One recommendation row: exercise, skills, suggested day, status and a contextual action.
class RecommendationTile extends ConsumerWidget {
  const RecommendationTile({super.key, required this.item, required this.kb, required this.snapshots, this.dismissible = false});

  final SkillRecommendationItem item;
  final KnowledgeBase kb;
  final List<SkillSnapshot> snapshots;
  final bool dismissible;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final skills = skillNamesOf(kb, item);
    final multi = item.skillKeys.length > 1;
    final day = item.dayLabel == null ? 'No suitable split day' : item.dayLabel!;
    final protectedNote = item.reasonCode == 'PROTECTED_BY_OTHER_SKILL';
    final exerciseId = mappedExerciseId(item, snapshots);
    final isNote = item.kind == 'note';
    final isContinue = item.kind == 'continue';

    Widget? action;
    if (item.isActionable) {
      action = _SmallButton('Review', () => showRecommendationReview(context, ref, item));
    } else if (isContinue && exerciseId != null) {
      action = _SmallButton('View', () => openExerciseProgress(ref, context, exerciseId));
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  exerciseName(kb, item.exerciseKey),
                  style: TextStyle(color: p.text, fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  '$skills${isNote ? '' : ' · $day'}',
                  style: TextStyle(color: p.muted, fontSize: 14),
                ),
                const SizedBox(height: 2),
                Text(
                  protectedNote ? 'Kept for another skill' : recommendationVerb(item.kind),
                  style: TextStyle(color: item.isActionable ? p.link : p.muted, fontSize: 14, fontWeight: FontWeight.w600),
                ),
                if (item.text.isNotEmpty && dismissible)
                  Padding(padding: const EdgeInsets.only(top: 6), child: Text(item.text, style: TextStyle(color: p.muted, fontSize: 13))),
                if (dismissible && item.isActionable)
                  LinkText('Dismiss', onTap: () => dismissRecommendation(context, ref, item)),
                if (multi)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text('Supports ${item.skillKeys.length} skills', style: TextStyle(color: p.muted, fontSize: 12)),
                  ),
              ],
            ),
          ),
          if (action != null) ...[const SizedBox(width: 12), action],
        ],
      ),
    );
  }
}

/// A suggestion on the skill page: exercise, kind of suggestion, the target, the training day and a Review action.
class RecommendationCard extends ConsumerWidget {
  const RecommendationCard({super.key, required this.item, required this.kb, required this.snapshots});

  final SkillRecommendationItem item;
  final KnowledgeBase kb;
  final List<SkillSnapshot> snapshots;

  static IconData _kindIcon(String kind) {
    switch (kind) {
      case 'add':
        return Icons.add_rounded;
      case 'modify':
        return Icons.edit_rounded;
      case 'replace':
        return Icons.swap_horiz_rounded;
      case 'remove':
        return Icons.remove_rounded;
      case 'continue':
        return Icons.check_rounded;
      default:
        return Icons.info_outline_rounded;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final protectedNote = item.reasonCode == 'PROTECTED_BY_OTHER_SKILL';
    final isNote = item.kind == 'note';
    final exerciseId = mappedExerciseId(item, snapshots);
    final rx = item.prescription == null ? null : prescriptionSummary(item.prescription!);
    final day = isNote ? null : (item.dayLabel ?? (item.kind == 'continue' ? null : 'Training day not selected'));

    Widget? action;
    if (item.isActionable) {
      action = _SmallButton('Review', () => showRecommendationReview(context, ref, item));
    } else if (item.kind == 'continue' && exerciseId != null) {
      action = _SmallButton('View', () => openExerciseProgress(ref, context, exerciseId));
    }
    final label = protectedNote ? 'Kept for another skill' : recommendationVerb(item.kind);
    final tint = item.isActionable ? p.link : p.muted;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(exerciseName(kb, item.exerciseKey), style: TextStyle(color: p.text, fontSize: 20, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: tint.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(999)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_kindIcon(item.kind), size: 16, color: tint),
                    const SizedBox(width: 4),
                    Text(label, style: TextStyle(color: tint, fontSize: 13, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (rx != null) Text(rx, style: TextStyle(color: p.text, fontSize: 18, fontWeight: FontWeight.w700)),
                    if (day != null) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(Icons.calendar_today_outlined, size: 16, color: p.muted),
                          const SizedBox(width: 6),
                          Expanded(child: Text(day, style: TextStyle(color: p.muted, fontSize: 15))),
                        ],
                      ),
                    ],
                    if (item.skillKeys.length > 1)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('Supports ${item.skillKeys.length} skills', style: TextStyle(color: p.muted, fontSize: 13)),
                      ),
                  ],
                ),
              ),
              if (action != null) ...[const SizedBox(width: 12), action],
            ],
          ),
        ],
      ),
    );
  }
}

class _SmallButton extends StatelessWidget {
  const _SmallButton(this.label, this.onTap);

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radius),
      child: Container(
        constraints: const BoxConstraints(minWidth: 84, minHeight: 44),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppTheme.radius),
          border: Border.all(color: p.link.withValues(alpha: 0.7)),
        ),
        child: Text(label, style: TextStyle(color: p.link, fontWeight: FontWeight.w600, fontSize: 15)),
      ),
    );
  }
}

/// Full review flow for one actionable recommendation: choose a day, inspect the exact change, then confirm.
Future<void> showRecommendationReview(BuildContext context, WidgetRef ref, SkillRecommendationItem item) {
  return showEditorSheet<void>(
    context,
    title: recommendationVerb(item.kind),
    builder: (sheet) => _ReviewBody(item: item),
  );
}

class _ReviewBody extends ConsumerStatefulWidget {
  const _ReviewBody({required this.item});

  final SkillRecommendationItem item;

  @override
  ConsumerState<_ReviewBody> createState() => _ReviewBodyState();
}

class _ReviewBodyState extends ConsumerState<_ReviewBody> {
  List<SplitDay>? _days;
  String? _dayId;
  SplitChangePreview? _preview;
  Map<String, TemplateExercise>? _existing; // the template's current lines, to show what the change adds or alters
  List<TemplateExercise> _existingOrdered = const [];
  bool _onlyThisDay = false;
  bool _busy = false;
  String? _error;

  SkillRecommendationItem get item => widget.item;

  @override
  void initState() {
    super.initState();
    _loadDays();
  }

  Future<void> _loadDays() async {
    try {
      final days = await ref.read(skillSplitServiceProvider).workoutDays();
      String? pre;
      final want = item.dayLabel?.trim().toLowerCase();
      if (want != null) {
        for (final d in days) {
          if (d.label.trim().toLowerCase() == want) {
            pre = d.id;
            break;
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _days = days;
        _dayId = pre;
      });
    } catch (e) {
      if (mounted) setState(() => _error = skillsErrorText(e));
    }
  }

  SplitDay? get _day => _days?.where((d) => d.id == _dayId).firstOrNull;

  Future<void> _buildPreview() async {
    final day = _day;
    if (day?.templateId == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final kb = await ref.read(skillsKnowledgeBaseProvider.future);
      final adapter = ref.read(skillsInputAdapterProvider);
      final mapper = await adapter.buildMapper(kb, skillKey: item.skillKeys.isEmpty ? null : item.skillKeys.first);
      final preview = await ref.read(skillSplitServiceProvider).preview(
        recommendation: item,
        templateId: day!.templateId!,
        mapper: mapper,
        skillKey: item.skillKeys.isEmpty ? null : item.skillKeys.first,
      );
      // Read-only look at the template as it is now, so the preview can mark what is added or changed.
      Map<String, TemplateExercise>? existing;
      List<TemplateExercise> ordered = const [];
      try {
        final repo = ref.read(skillSplitServiceProvider).trainingRepo;
        final version = await repo.currentVersionOfTemplate(day.templateId!);
        ordered = version == null ? const [] : await repo.templateExercises(version.id);
        existing = {for (final l in ordered) l.exerciseId: l};
      } catch (_) {
        existing = null;
      }
      if (mounted) {
        setState(() {
          _preview = preview;
          _existing = existing;
          _existingOrdered = ordered;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = skillsErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _apply() async {
    final preview = _preview;
    final day = _day;
    if (preview == null || day == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final service = await ref.read(skillsServiceProvider.future);
      final snaps = await ref.read(trackedSkillSnapshotsProvider.future);
      await ref.read(skillSplitServiceProvider).applyApproved(
        preview: preview,
        recommendation: item,
        duplicateForDayId: preview.isSharedAcrossDays && _onlyThisDay ? day.id : null,
      );
      await service.recordRecommendationDecision(
        recommendation: item,
        decision: 'approved',
        stageContext: _stageContext(snaps, item),
        activationIds: _activationIds(snaps, item),
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      showSkillsSnack(context, 'Split updated. Your past workouts are unchanged.');
    } catch (e) {
      if (mounted) setState(() => _error = skillsErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// `3 sets · 10-15 reps` for a line of a template (or of the proposed template).
  String _lineText(int sets, int? repMin, int? repMax) {
    final reps = repMin == null
        ? ''
        : ' \u00b7 $repMin${repMax != null && repMax != repMin ? '\u2013$repMax' : ''} reps';
    return '${sets == 1 ? '1 set' : '$sets sets'}$reps';
  }

  bool _changed(TemplateExercise old, TemplateExerciseDraft now) =>
      old.targetSets != now.targetSets || old.repMin != now.repMin || old.repMax != now.repMax || (old.notes ?? '') != (now.notes ?? '');

  /// The "What will change" card: the template's own lines in order, then what is added.
  Widget _changes(BuildContext context, SplitChangePreview preview, Map<String, String> names) {
    final p = context.pal;
    final existing = _existing;
    final proposed = {for (final e in preview.proposedExercises) e.exerciseId: e};
    final addedIds = [
      for (final e in preview.proposedExercises)
        if (existing != null && !existing.containsKey(e.exerciseId)) e.exerciseId,
    ];
    final removed = existing == null ? const <TemplateExercise>[] : [for (final l in _existingOrdered) if (!proposed.containsKey(l.exerciseId)) l];
    final changed = existing == null ? 0 : [for (final l in _existingOrdered) if (proposed[l.exerciseId] != null && _changed(l, proposed[l.exerciseId]!)) l].length;
    final replacing = item.kind == 'replace';
    final parts = <String>[
      if (existing != null) '${_existingOrdered.length} existing exercise${_existingOrdered.length == 1 ? '' : 's'}',
      if (existing == null) '${preview.proposedExercises.length} exercises',
      if (addedIds.isNotEmpty) '${addedIds.length} addition${addedIds.length == 1 ? '' : 's'}',
      if (removed.isNotEmpty) '${removed.length} ${replacing ? 'replaced' : 'removed'}',
      if (changed > 0) '$changed changed',
    ];
    Widget row(String name, String detail, {Widget? chip, String? was, bool strike = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              name,
              style: TextStyle(color: strike ? p.muted : p.text, fontSize: 16, decoration: strike ? TextDecoration.lineThrough : null),
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(detail, style: TextStyle(color: p.muted, fontSize: 15)),
              if (was != null) Text('was $was', style: TextStyle(color: p.faint, fontSize: 12)),
            ],
          ),
          if (chip != null) ...[const SizedBox(width: 8), chip],
        ],
      ),
    );
    Widget chip(String label, Color c) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(999)),
      child: Text(label, style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w600)),
    );
    final lines = <Widget>[];
    if (existing == null) {
      for (final e in preview.proposedExercises) {
        lines.add(row(names[e.exerciseId] ?? 'Exercise', _lineText(e.targetSets, e.repMin, e.repMax)));
      }
    } else {
      for (final l in _existingOrdered) {
        final now = proposed[l.exerciseId];
        final name = names[l.exerciseId] ?? 'Exercise';
        if (now == null) {
          lines.add(row(name, _lineText(l.targetSets, l.repMin, l.repMax), strike: true, chip: chip(replacing ? 'Replaced' : 'Removed', p.red)));
        } else if (_changed(l, now)) {
          lines.add(row(name, _lineText(now.targetSets, now.repMin, now.repMax), was: _lineText(l.targetSets, l.repMin, l.repMax), chip: chip('Changed', p.amber)));
        } else {
          lines.add(row(name, _lineText(l.targetSets, l.repMin, l.repMax)));
        }
      }
    }
    final rxText = item.prescription == null ? null : prescriptionSummary(item.prescription!);
    final added = [
      for (final id in addedIds)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: p.green.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(AppTheme.radius),
            border: Border.all(color: p.green.withValues(alpha: 0.6)),
          ),
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(color: p.green, shape: BoxShape.circle),
                child: Icon(Icons.add_rounded, size: 20, color: p.bg),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(names[id] ?? 'Exercise', style: TextStyle(color: p.text, fontSize: 17, fontWeight: FontWeight.w700)),
                    Text(
                      rxText ?? _lineText(proposed[id]!.targetSets, proposed[id]!.repMin, proposed[id]!.repMax),
                      style: TextStyle(color: p.muted, fontSize: 15),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              chip('Added', p.green),
            ],
          ),
        ),
    ];
    return InnerTile(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(preview.templateName, style: TextStyle(color: p.text, fontWeight: FontWeight.w700, fontSize: 20))),
              if (preview.affectedDayLabels.isNotEmpty) ...[
                const SizedBox(width: 10),
                Flexible(
                  child: Text('Used by: ${preview.affectedDayLabels.join(', ')}', textAlign: TextAlign.end, style: TextStyle(color: p.muted, fontSize: 13)),
                ),
              ],
            ],
          ),
          const SizedBox(height: 2),
          Text(
            [...parts, if (preview.affectedDayLabels.isEmpty) 'not used by any day of the active split'].join(' \u00b7 '),
            style: TextStyle(color: p.muted, fontSize: 14),
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < lines.length; i++) ...[
            Divider(height: 1, color: p.divider),
            lines[i],
          ],
          ...added,
        ],
      ),
    );
  }

  Widget _dayGrid(BuildContext context, List<SplitDay> days) {
    final p = context.pal;
    return LayoutBuilder(
      builder: (context, c) {
        final w = (c.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final d in days)
              Semantics(
                button: true,
                selected: d.id == _dayId,
                label: 'Training day ${d.label}',
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppTheme.radius),
                  onTap: _busy
                      ? null
                      : () => setState(() {
                            _dayId = d.id;
                            _preview = null;
                            _existing = null;
                            _onlyThisDay = false;
                          }),
                  child: Container(
                    width: w,
                    constraints: const BoxConstraints(minHeight: 56),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(
                      color: d.id == _dayId ? p.link.withValues(alpha: 0.16) : Colors.transparent,
                      borderRadius: BorderRadius.circular(AppTheme.radius),
                      border: Border.all(color: d.id == _dayId ? p.link : p.divider, width: d.id == _dayId ? 2 : 1.5),
                    ),
                    child: Row(
                      children: [
                        Expanded(child: ExcludeSemantics(child: Text(d.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.text, fontSize: 17)))),
                        const SizedBox(width: 8),
                        Icon(d.id == _dayId ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: d.id == _dayId ? p.link : p.muted, size: 26),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final kb = ref.watch(skillsKnowledgeBaseProvider).valueOrNull;
    final names = {for (final e in ref.watch(exerciseLibraryProvider).valueOrNull ?? const <Exercise>[]) e.id: e.name};
    final name = kb == null ? humanize(item.exerciseKey) : exerciseName(kb, item.exerciseKey);
    final rx = item.prescription;
    final days = _days;
    final preview = _preview;
    final stage = kb == null || item.skillKeys.isEmpty ? null : kb.skill(item.skillKeys.first);
    final stageText = stage == null || item.stageKey == null ? null : stageName(stage, item.stageKey);
    final stageContext = kb == null ? null : [skillNamesOf(kb, item), if (stageText != null && stageText.isNotEmpty) stageText].join(', ');
    final safety = rx?.fatigueNote?.trim();
    final canPreview = !_busy && _day?.templateId != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, style: TextStyle(color: p.text, fontSize: 26, fontWeight: FontWeight.w800, height: 1.15)),
        if (stageContext != null && stageContext.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: MutedText(stageContext, size: 16)),
        if (rx != null) ...[
          const SizedBox(height: 14),
          _PrescriptionCells(item: item, kb: kb),
        ],
        if (preview == null && item.text.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(item.text, style: TextStyle(color: p.text, fontSize: 16, height: 1.3)),
        ],
        if (safety != null && safety.isNotEmpty) ...[
          const SizedBox(height: 12),
          _SafetyNote(safety),
        ],
        if (preview == null && item.alternativePrescriptions.isNotEmpty) ...[
          const SizedBox(height: 8),
          MutedText(
            'Other skills suggest different targets for this exercise: ${[
              for (final a in item.alternativePrescriptions) prescriptionSummary(a),
            ].join(' | ')}',
            size: 13,
          ),
        ],
        const SizedBox(height: 18),
        Text('Training day', style: TextStyle(color: p.text, fontSize: 20, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        if (days == null && _error == null) const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator()),
        if (days != null && days.isEmpty)
          const MutedText('There is no active split with a training day yet. Set one up in Training first.'),
        if (days != null && days.isNotEmpty) ...[
          if (_dayId == null) const Padding(padding: EdgeInsets.only(bottom: 2), child: MutedText('No suitable day was found. Pick one.', size: 15)),
          const SizedBox(height: 8),
          _dayGrid(context, days),
        ],
        const SizedBox(height: 16),
        if (preview == null)
          AppButton.primary('Preview the change', onPressed: canPreview ? _buildPreview : null)
        else ...[
          Text('What will change', style: TextStyle(color: p.text, fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          _changes(context, preview, names),
          if (preview.warning != null) ...[const SizedBox(height: 8), InfoLine(preview.warning!)],
          if (preview.hasUnmappedExercise)
            InfoLine('Not linked to one of your exercises yet: ${preview.unmappedKeys.map(humanize).join(', ')}. Link it from the skill page first.'),
          if (preview.hasActiveSession) const InfoLine('Finish the workout in progress before changing the split.'),
          if (preview.isSharedAcrossDays) ...[
            const SizedBox(height: 8),
            const InfoLine('This template is shared by several days. Choose where the change applies.'),
            RadioGroupTile(
              value: _onlyThisDay,
              onChanged: _busy ? null : (v) => setState(() => _onlyThisDay = v),
              dayLabel: _day?.label ?? 'this day',
              all: preview.affectedDayLabels.join(', '),
            ),
          ],
          const SizedBox(height: 16),
          ButtonPair(
            AppButton('Cancel', onPressed: _busy ? null : () => Navigator.of(context).pop()),
            AppButton.primary('Apply to split', onPressed: (_busy || !preview.canApplyDirectly) ? null : _apply),
          ),
        ],
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: TextStyle(color: p.red))),
        const SizedBox(height: 12),
        Center(
          child: LinkText(
            'Not now, hide this suggestion',
            onTap: _busy
                ? null
                : () async {
                    final nav = Navigator.of(context);
                    await dismissRecommendation(context, ref, item);
                    if (nav.canPop()) nav.pop();
                  },
          ),
        ),
      ],
    );
  }
}

/// Sets, hold duration or repetitions, and the exercise type, in three equal cells.
class _PrescriptionCells extends StatelessWidget {
  const _PrescriptionCells({required this.item, required this.kb});

  final SkillRecommendationItem item;
  final KnowledgeBase? kb;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final rx = item.prescription!;
    final hold = rx.holdS != null && rx.holdS!.isNotEmpty;
    final amount = prescriptionAmount(rx);
    final def = kb?.exercise(item.exerciseKey);
    final type = def == null ? (hold ? 'Duration' : null) : app_ex.ExerciseType.fromWire(exerciseTypeName(def.type)).label;
    final cells = <(String, String)>[
      ('Sets', '${rx.sets}'),
      if (amount != null) (hold ? 'Hold duration' : 'Repetitions', rx.perSide ? '$amount / side' : amount),
      if (type != null) ('Exercise type', type),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(color: p.tile, borderRadius: BorderRadius.circular(AppTheme.radius)),
      child: IntrinsicHeight(
        child: Row(
          children: [
            for (var i = 0; i < cells.length; i++) ...[
              if (i > 0) VerticalDivider(width: 1, thickness: 1, color: p.divider),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(cells[i].$1, textAlign: TextAlign.center, style: TextStyle(color: p.muted, fontSize: 14)),
                    const SizedBox(height: 2),
                    Text(cells[i].$2, textAlign: TextAlign.center, style: TextStyle(color: p.text, fontSize: 21, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Short safety guidance with a warm info icon.
class _SafetyNote extends StatelessWidget {
  const _SafetyNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: const EdgeInsets.only(top: 1, right: 10), child: Icon(Icons.info_rounded, size: 22, color: p.amber)),
        Expanded(child: Text(text, style: TextStyle(color: p.muted, fontSize: 15, height: 1.3))),
      ],
    );
  }
}

/// Two choices for a shared template: change it for every day, or only the selected day (a copy).
class RadioGroupTile extends StatelessWidget {
  const RadioGroupTile({
    super.key,
    required this.value,
    required this.onChanged,
    required this.dayLabel,
    required this.all,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String dayLabel;
  final String all;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    Widget option(bool v, String title, String sub) => InkWell(
      onTap: onChanged == null ? null : () => onChanged!(v),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(value == v ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: value == v ? p.link : p.muted),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(color: p.text, fontWeight: FontWeight.w600)),
                  MutedText(sub, size: 13),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return Column(
      children: [
        option(false, 'All days that use it', all),
        option(true, 'Only $dayLabel', 'Makes a copy of the template for this day'),
      ],
    );
  }
}
