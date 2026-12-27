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
      if (mounted) setState(() => _preview = preview);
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

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final kbAsync = ref.watch(skillsKnowledgeBaseProvider);
    final kb = kbAsync.valueOrNull;
    final names = {for (final e in ref.watch(exerciseLibraryProvider).valueOrNull ?? const <Exercise>[]) e.id: e.name};
    final name = kb == null ? humanize(item.exerciseKey) : exerciseName(kb, item.exerciseKey);
    final rx = item.prescription == null ? null : formatPrescriptionNotes(item.prescription!);
    final days = _days;
    final preview = _preview;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, style: TextStyle(color: p.text, fontSize: 22, fontWeight: FontWeight.w800)),
        if (kb != null) Padding(padding: const EdgeInsets.only(top: 4), child: MutedText(skillNamesOf(kb, item))),
        const SizedBox(height: 12),
        if (item.text.isNotEmpty) Text(item.text, style: TextStyle(color: p.text, fontSize: 15)),
        if (rx != null) ...[const SizedBox(height: 8), MutedText(rx)],
        if (item.alternativePrescriptions.isNotEmpty) ...[
          const SizedBox(height: 8),
          MutedText(
            'Other skills suggest different targets for this exercise: ${[
              for (final a in item.alternativePrescriptions) formatPrescriptionNotes(a) ?? '',
            ].where((t) => t.isNotEmpty).join(' | ')}',
            size: 13,
          ),
        ],
        const SizedBox(height: 16),
        const GroupLabel('Training day'),
        if (days == null && _error == null) const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator()),
        if (days != null && days.isEmpty)
          const MutedText('There is no active split with a training day yet. Set one up in Training first.'),
        if (days != null && days.isNotEmpty) ...[
          if (_dayId == null) const Padding(padding: EdgeInsets.only(bottom: 8), child: MutedText('No suitable day was found. Pick one.', size: 13)),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final d in days)
                ChoiceChip(
                  label: Text(d.label),
                  selected: d.id == _dayId,
                  onSelected: _busy ? null : (_) => setState(() {
                        _dayId = d.id;
                        _preview = null;
                        _onlyThisDay = false;
                      }),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        if (preview == null)
          AppButton.primary(
            'Preview the change',
            onPressed: (_busy || _day == null) ? null : _buildPreview,
          )
        else ...[
          const GroupLabel('What will change'),
          InnerTile(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(preview.templateName, style: TextStyle(color: p.text, fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 4),
                MutedText(
                  preview.affectedDayLabels.isEmpty
                      ? 'Not used by any day of the active split.'
                      : 'Used by: ${preview.affectedDayLabels.join(', ')}',
                  size: 13,
                ),
                const SizedBox(height: 8),
                for (final e in preview.proposedExercises)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      '• ${names[e.exerciseId] ?? 'Exercise'}  ${e.targetSets} sets'
                      '${e.repMin != null ? ' · ${e.repMin}${e.repMax != null && e.repMax != e.repMin ? '-${e.repMax}' : ''} reps' : ''}'
                      '${e.notes != null && e.notes!.isNotEmpty ? '\n   ${e.notes}' : ''}',
                      style: TextStyle(color: p.text, fontSize: 14),
                    ),
                  ),
              ],
            ),
          ),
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
