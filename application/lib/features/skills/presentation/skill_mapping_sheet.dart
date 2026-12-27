import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/controls.dart';
import '../../../core/widgets/editor_sheet.dart';
import '../../training/data/exercise_type.dart' as app_ex;
import '../../training/data/training_models.dart';
import '../../training/data/training_providers.dart';
import '../data/exercise_mapper.dart';
import '../data/skill_models.dart';
import '../data/skills_providers.dart';
import '../engine/skills_engine.dart';
import 'skills_format.dart';
import 'skills_recommendation_flow.dart';
import 'skills_widgets.dart';

/// Exercise links for one skill: unmapped exercises (link or create, never automatic), logging-type mismatches
/// (fixed only after confirmation) and the links you made.
Future<void> showMappingSheet(BuildContext context, {required String skillKey, String? skillName}) {
  return showEditorSheet<void>(
    context,
    title: '${skillName ?? humanize(skillKey)} exercises',
    builder: (sheet) => _MappingBody(skillKey: skillKey),
  );
}

class _MappingBody extends ConsumerStatefulWidget {
  const _MappingBody({required this.skillKey});

  final String skillKey;

  @override
  ConsumerState<_MappingBody> createState() => _MappingBodyState();
}

class _MappingBodyState extends ConsumerState<_MappingBody> {
  ExerciseMapper? _mapper;
  List<SkillExerciseLink> _links = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final kb = await ref.read(skillsKnowledgeBaseProvider.future);
      final mapper = await ref.read(skillsInputAdapterProvider).buildMapper(kb, skillKey: widget.skillKey);
      final links = await ref.read(skillsRepositoryProvider).exerciseLinks(skillKey: widget.skillKey);
      if (mounted) {
        setState(() {
          _mapper = mapper;
          _links = links;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = skillsErrorText(e));
    }
  }

  Future<void> _link(String exerciseKey, String exerciseId) async {
    final ok = await runSkillsAction(context, () async {
      final service = await ref.read(skillsServiceProvider.future);
      await service.linkExercise(exerciseKey: exerciseKey, exerciseId: exerciseId, skillKey: widget.skillKey);
    }, done: 'Linked.');
    if (ok) await _load();
  }

  Future<bool> _confirm(String title, String body, String yes) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: Text(yes)),
        ],
      ),
    );
    return r == true;
  }

  Future<void> _create(String key, String name) async {
    if (!await _confirm('Create "$name"?', 'This adds a new exercise to your library with the muscles from the skill data, then links it. You can edit or remove it later in Training.', 'Create and link')) {
      return;
    }
    if (!mounted) return;
    final ok = await runSkillsAction(context, () async {
      final service = await ref.read(skillsServiceProvider.future);
      await service.createAndLinkExercise(key, skillKey: widget.skillKey);
    }, done: 'Created and linked.');
    if (ok) await _load();
  }

  Future<void> _pick(String key) async {
    final library = await ref.read(exerciseLibraryProvider.future);
    if (!mounted) return;
    final chosen = await showModalBottomSheet<Exercise>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.pal.card,
      builder: (s) => _ExercisePicker(library: library),
    );
    if (chosen != null) await _link(key, chosen.id);
  }

  Future<void> _fixType(TypeMismatchInfo m) async {
    final yes = await _confirm(
      'Change logging type?',
      '"${m.exerciseName}" is logged as ${m.currentType.label}, but this skill needs ${m.requiredType.label}. Your past sets are not changed; only how new sets are logged and counted.',
      'Change type',
    );
    if (!yes || !mounted) return;
    final ok = await runSkillsAction(context, () async {
      final service = await ref.read(skillsServiceProvider.future);
      await service.fixExerciseType(m.exerciseId, m.requiredType);
    }, done: 'Type updated.');
    if (ok) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final kb = ref.watch(skillsKnowledgeBaseProvider).valueOrNull;
    final snapAsync = ref.watch(skillSnapshotProvider(widget.skillKey));
    final snap = snapAsync.valueOrNull;
    if (kb == null || snap == null || _mapper == null) {
      return _error != null ? Text(_error!, style: TextStyle(color: p.red)) : const Padding(padding: EdgeInsets.all(24), child: LinearProgressIndicator());
    }
    final mapper = _mapper!;
    final linked = [
      for (final e in snap.mappings.entries)
        if (e.value.isMapped) e,
    ]..sort((a, b) => exerciseName(kb, a.key).toLowerCase().compareTo(exerciseName(kb, b.key).toLowerCase()));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _LinkedCount(linked: linked.length, total: snap.mappings.length),
        const SizedBox(height: 12),
        const MutedText('Skills reads your logged sets through these links. Nothing is linked or created without your confirmation.', size: 15),
        const SizedBox(height: 12),
        if (snap.typeMismatches.isNotEmpty) ...[
          const GroupLabel('Logging type differs'),
          for (final m in snap.typeMismatches)
            InnerTile(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(m.exerciseName, style: TextStyle(color: p.text, fontWeight: FontWeight.w600)),
                        MutedText('Logged as ${m.currentType.label}; the skill needs ${m.requiredType.label}.', size: 13),
                      ],
                    ),
                  ),
                  LinkText('Fix', onTap: () => _fixType(m)),
                ],
              ),
            ),
          const SizedBox(height: 12),
        ],
        if (snap.unmappedKeys.isNotEmpty) const GroupLabel('Not linked yet'),
        for (final key in snap.unmappedKeys) ...[
          InnerTile(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(exerciseName(kb, key), style: TextStyle(color: p.text, fontWeight: FontWeight.w700, fontSize: 16)),
                if (kb.exercise(key) != null)
                  MutedText('${app_ex.ExerciseType.fromWire(exerciseTypeName(kb.exercise(key)!.type)).label} exercise', size: 12),
                const SizedBox(height: 8),
                for (final c in mapper.suggestedCandidates(key))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Expanded(child: Text('Similar: ${c.name}', style: TextStyle(color: p.text, fontSize: 14))),
                        LinkText('Link', onTap: () => _link(key, c.id)),
                      ],
                    ),
                  ),
                Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  children: [
                    LinkText('Choose mine', onTap: () => _pick(key)),
                    LinkText('Create new', onTap: () => _create(key, exerciseName(kb, key))),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (_links.isNotEmpty) ...[
          const SizedBox(height: 8),
          const GroupLabel('Your links'),
          for (final l in _links)
            Row(
              children: [
                Expanded(child: Text(_pairText(exerciseName(kb, l.exerciseKey), snap.mappings[l.exerciseKey]?.exerciseName ?? 'your exercise'), style: TextStyle(color: p.text, fontSize: 14))),
                LinkText('Unlink', onTap: () async {
                  final ok = await runSkillsAction(context, () async {
                    final service = await ref.read(skillsServiceProvider.future);
                    await service.unlinkExercise(l.id);
                  }, done: 'Unlinked.');
                  if (ok) await _load();
                }),
              ],
            ),
        ],
        const SizedBox(height: 4),
        for (var i = 0; i < linked.length; i++) ...[
          if (i > 0) Divider(height: 1, color: p.divider),
          _LinkedRow(
            name: exerciseName(kb, linked[i].key),
            mappedName: linked[i].value.exerciseName,
            onProgress: () {
              openExerciseProgress(ref, context, linked[i].value.exerciseId!);
              Navigator.of(context).pop();
            },
          ),
        ],
        if (_error != null) Text(_error!, style: TextStyle(color: p.red)),
      ],
    );
  }
}

/// `Name` when the skill's exercise and yours are called the same, otherwise both names.
String _pairText(String source, String? mapped) =>
    mapped == null || mapped.trim().toLowerCase() == source.trim().toLowerCase() ? source : '$source  \u2192  $mapped';

/// Compact status: how many of the skill's exercises are linked to one of yours.
class _LinkedCount extends StatelessWidget {
  const _LinkedCount({required this.linked, required this.total});

  final int linked;
  final int total;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final all = linked == total;
    final color = all ? p.green : p.amber;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(999)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(all ? Icons.check_circle_rounded : Icons.link_off_rounded, size: 20, color: color),
            const SizedBox(width: 8),
            Text('$linked of $total exercises linked', style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}

/// One linked exercise: green tick, readable name (your own name only when it differs), and an aligned Progress action.
class _LinkedRow extends StatelessWidget {
  const _LinkedRow({required this.name, required this.mappedName, required this.onProgress});

  final String name;
  final String? mappedName;
  final VoidCallback onProgress;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final differs = mappedName != null && mappedName!.trim().toLowerCase() != name.trim().toLowerCase();
    return InkWell(
      onTap: onProgress,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            Icon(Icons.check_circle_rounded, color: p.green, size: 26),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: TextStyle(color: p.text, fontSize: 18)),
                  if (differs) Text('Your exercise: $mappedName', style: TextStyle(color: p.muted, fontSize: 13)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text('Progress', style: TextStyle(color: p.link, fontSize: 16, fontWeight: FontWeight.w600)),
            Icon(Icons.chevron_right_rounded, color: p.link, size: 22),
          ],
        ),
      ),
    );
  }
}

class _ExercisePicker extends StatefulWidget {
  const _ExercisePicker({required this.library});

  final List<Exercise> library;

  @override
  State<_ExercisePicker> createState() => _ExercisePickerState();
}

class _ExercisePickerState extends State<_ExercisePicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final shown = [
      for (final e in widget.library)
        if (e.removedOn == null && e.name.toLowerCase().contains(_q.trim().toLowerCase())) e,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return Padding(
      padding: EdgeInsets.fromLTRB(AppTheme.cardPadding, 16, AppTheme.cardPadding, MediaQuery.of(context).viewInsets.bottom + 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FieldBox(hint: 'Search your exercises', textAlign: TextAlign.start, autofocus: true, onChanged: (v) => setState(() => _q = v)),
          const SizedBox(height: 8),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: shown.length,
              itemBuilder: (c, i) => ListTile(
                title: Text(shown[i].name, style: TextStyle(color: p.text)),
                onTap: () => Navigator.pop(context, shown[i]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
