import '../../training/data/training_management_service.dart';
import '../../training/data/training_models.dart';
import '../../training/data/training_repository.dart';
import 'exercise_mapper.dart';
import 'skill_models.dart';
import 'skills_engine_ports.dart';

/// Preview returned to Claude A's approval UI before modifying any template or split.
class SplitChangePreview {
  const SplitChangePreview({
    required this.templateId,
    required this.templateName,
    required this.affectedDayLabels,
    required this.proposedExercises,
    required this.hasUnmappedExercise,
    required this.unmappedKeys,
    required this.hasActiveSession,
    required this.canApplyDirectly,
    this.warning,
  });

  final String templateId;
  final String templateName;
  final List<String> affectedDayLabels;
  final List<TemplateExerciseDraft> proposedExercises;
  final bool hasUnmappedExercise;
  final List<String> unmappedKeys;
  final bool hasActiveSession;
  final bool canApplyDirectly;
  final String? warning;

  bool get isSharedAcrossDays => affectedDayLabels.length > 1;
}

/// Applies owner-approved skill recommendations to existing Training templates/splits.
/// Never auto-applies, never touches a workout session in progress, and always creates a new
/// template version via [TrainingManagementService] (so past workouts keep their version).
class SkillSplitService {
  SkillSplitService({
    required this.trainingRepo,
    required this.trainingManagement,
  });

  final TrainingRepository trainingRepo;
  final TrainingManagementService trainingManagement;

  /// Builds a reviewable preview of applying [recommendation] to [templateId].
  /// Optionally specify [targetDayId] when the user is reviewing a specific split day.
  Future<SplitChangePreview> preview({
    required SkillRecommendationItem recommendation,
    required String templateId,
    required ExerciseMapper mapper,
    String? skillKey,
  }) async {
    final current = await trainingRepo.currentVersionOfTemplate(templateId);
    if (current == null) {
      throw const ManagementError('That template is not on this phone.');
    }
    final existingLines = await trainingRepo.templateExercises(current.id);
    final activeSplit = await trainingRepo.activeSplit();
    final activeSession = await trainingRepo.activeSession();

    final affectedDays = <String>[
      if (activeSplit != null)
        for (final d in activeSplit.days)
          if (!d.isRest && d.templateId == templateId) d.label,
    ];

    final drafts = <TemplateExerciseDraft>[
      for (final l in existingLines)
        TemplateExerciseDraft(
          exerciseId: l.exerciseId,
          targetSets: l.targetSets,
          repMin: l.repMin,
          repMax: l.repMax,
          restSeconds: l.restSeconds,
          startWeightKg: l.startWeightKg,
          notes: l.notes,
        ),
    ];

    final unmappedKeys = <String>[];
    final targetKeys = recommendation.resolvedExerciseKeys.isNotEmpty
        ? recommendation.resolvedExerciseKeys
        : [recommendation.exerciseKey];
    final addIds = <String>[];
    for (final k in targetKeys) {
      final ids = mapper.resolveToExerciseIdsForTemplate(k, skillKey: skillKey);
      if (ids.isEmpty) {
        unmappedKeys.add(k);
      } else {
        for (final id in ids) {
          if (!addIds.contains(id)) addIds.add(id);
        }
      }
    }

    final replaceKeys = recommendation.replacesResolvedKeys.isNotEmpty
        ? recommendation.replacesResolvedKeys
        : (recommendation.replacesExerciseKey == null ? const <String>[] : [recommendation.replacesExerciseKey!]);
    final removeIds = <String>{};
    for (final k in replaceKeys) {
      removeIds.addAll(mapper.resolveToExerciseIdsForTemplate(k, skillKey: skillKey));
    }

    final p = recommendation.prescription;
    TemplateExerciseDraft buildDraft(String exerciseId) {
      final notes = p == null ? null : formatPrescriptionNotes(p);
      final repMin = p?.holdS != null ? null : (p?.reps?.isNotEmpty == true ? p!.reps!.first : null);
      final repMax = p?.holdS != null
          ? null
          : (p?.reps != null && p!.reps!.length >= 2 ? p.reps![1] : repMin);
      return TemplateExerciseDraft(
        exerciseId: exerciseId,
        targetSets: p?.sets ?? 3,
        repMin: repMin,
        repMax: repMax,
        restSeconds: p?.restS,
        notes: notes,
      );
    }

    switch (recommendation.kind) {
      case 'add':
        for (final id in addIds) {
          if (!drafts.any((d) => d.exerciseId == id)) {
            drafts.add(buildDraft(id));
          }
        }
        break;
      case 'replace':
        final firstIdx = drafts.indexWhere((d) => removeIds.contains(d.exerciseId));
        drafts.removeWhere((d) => removeIds.contains(d.exerciseId));
        final toInsert = [for (final id in addIds) if (!drafts.any((d) => d.exerciseId == id)) buildDraft(id)];
        if (firstIdx >= 0 && firstIdx <= drafts.length) {
          drafts.insertAll(firstIdx, toInsert);
        } else {
          drafts.addAll(toInsert);
        }
        break;
      case 'remove':
        final ids = {for (final id in addIds) id, ...removeIds};
        drafts.removeWhere((d) => ids.contains(d.exerciseId));
        break;
      case 'modify':
        if (recommendation.reasonCode == 'REPOSITION_EARLIER_IN_SESSION') {
          final moved = [for (final d in drafts) if (addIds.contains(d.exerciseId)) d];
          if (moved.isNotEmpty) {
            drafts.removeWhere((d) => addIds.contains(d.exerciseId));
            drafts.insertAll(0, moved);
          }
        } else if (recommendation.reasonCode == 'USE_SIDE_SPECIFIC_EXERCISES') {
          final parentId = mapper.resolve(recommendation.exerciseKey, skillKey: skillKey).exerciseId;
          final idx = parentId == null ? -1 : drafts.indexWhere((d) => d.exerciseId == parentId);
          if (idx >= 0) drafts.removeAt(idx);
          final toInsert = [for (final id in addIds) if (!drafts.any((d) => d.exerciseId == id)) buildDraft(id)];
          if (idx >= 0 && idx <= drafts.length) {
            drafts.insertAll(idx, toInsert);
          } else {
            drafts.addAll(toInsert);
          }
        }
        break;
    }

    String? warning;
    if (activeSession != null) {
      warning = 'A workout is currently in progress. Finish it before changing your template.';
    } else if (unmappedKeys.isNotEmpty) {
      warning = 'Some recommended exercises are not yet linked in your library: ${unmappedKeys.join(', ')}.';
    } else if (affectedDays.length > 1) {
      warning = 'This template is shared by ${affectedDays.join(', ')}. Editing it updates all of them, or you can copy it for one day.';
    } else if (drafts.isEmpty) {
      warning = 'Removing this exercise would leave the template empty.';
    }

    return SplitChangePreview(
      templateId: templateId,
      templateName: current.name,
      affectedDayLabels: affectedDays,
      proposedExercises: drafts,
      hasUnmappedExercise: unmappedKeys.isNotEmpty,
      unmappedKeys: unmappedKeys,
      hasActiveSession: activeSession != null,
      canApplyDirectly: activeSession == null && unmappedKeys.isEmpty && drafts.isNotEmpty,
      warning: warning,
    );
  }

  /// Applies an owner-approved preview as a new template version (never mutating history or active workouts).
  /// When [duplicateForDayId] is provided, creates a template copy and updates ONLY that split day's reference
  /// in a new split version (Contract section 10, item 6).
  Future<String> applyApproved({
    required SplitChangePreview preview,
    required SkillRecommendationItem recommendation,
    String? duplicateForDayId,
    List<TemplateExerciseDraft>? editedExercises,
  }) async {
    if (await trainingRepo.activeSession() != null) {
      throw const ManagementError('Finish your workout in progress before applying split changes.');
    }
    final finalExercises = editedExercises ?? preview.proposedExercises;
    if (finalExercises.isEmpty) {
      throw const ManagementError('A template needs at least one exercise.');
    }
    final reason = 'Skills (${recommendation.skillKeys.join(', ')}): ${recommendation.reasonCode}';

    if (duplicateForDayId != null) {
      final split = await trainingRepo.activeSplit();
      if (split == null) {
        throw const ManagementError('There is no active split.');
      }
      final day = split.days.where((d) => d.id == duplicateForDayId).firstOrNull;
      if (day == null) {
        throw const ManagementError('That split day was not found.');
      }
      final newTemplateId = await trainingManagement.createTemplate(
        name: '${preview.templateName} (${day.label})',
        duplicatedFromId: preview.templateId,
        exercises: finalExercises,
      );
      await trainingManagement.updateSplit(
        split.splitId,
        name: split.name,
        pattern: split.pattern,
        notes: split.notes,
        alwaysOffSunday: split.alwaysOffSunday,
        missedPolicy: split.missedPolicy,
        stopShiftsAtWeekEnd: split.stopShiftsAtWeekEnd,
        reason: reason,
        days: [
          for (final d in split.days)
            SplitDayDraft(
              label: d.label,
              isRest: d.isRest,
              templateId: d.id == duplicateForDayId ? newTemplateId : d.templateId,
            ),
        ],
      );
      return newTemplateId;
    }

    await trainingManagement.updateTemplate(
      preview.templateId,
      name: preview.templateName,
      exercises: finalExercises,
      reason: reason,
    );
    return preview.templateId;
  }

  /// Convenience helper: non-rest split days available for "add to day X" chooser.
  Future<List<SplitDay>> workoutDays() async {
    final split = await trainingRepo.activeSplit();
    if (split == null) return const [];
    return [for (final d in split.days) if (!d.isRest && d.templateId != null) d];
  }
}
