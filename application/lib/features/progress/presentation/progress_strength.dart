import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/controls.dart';
import '../../../core/widgets/editor_sheet.dart';
import '../../intelligence/data/intelligence_composer_providers.dart';
import '../../intelligence/data/intelligence_providers.dart';
import '../../intelligence/engine/m1_strength/m1_formulas.dart';
import '../../intelligence/insights/intelligence_composer.dart';
import '../../intelligence/presentation/intelligence_widgets.dart';
import '../../training/data/exercise_sets.dart';
import '../../training/data/exercise_type.dart';
import '../../training/data/training_metrics.dart';
import '../../training/data/training_providers.dart';
import '../../training/presentation/training_format.dart';
import '../data/progress_local.dart';
import '../data/progress_math.dart';
import '../data/progress_providers.dart';
import 'progress_charts.dart';

const _ranges = ['4W', '12W', '6M', 'All'];
const _rangeDays = [28, 84, 182, 100000];

String _kg(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
String _d(String date) => dateText(date).split(', ').last;

/// The exercise on show: the one chosen (from Overview or the Training sheet), else the most recently logged.
final selectedExerciseProvider = Provider<String?>((ref) {
  final focus = ref.watch(strengthFocusProvider);
  final by = ref.watch(logsByExerciseProvider).valueOrNull ?? const <String, List<ExerciseLog>>{};
  if (focus != null && by.containsKey(focus)) return focus;
  String? latest;
  String? date;
  by.forEach((id, logs) {
    final d = logs.map((l) => l.localDate).reduce((a, b) => a.compareTo(b) >= 0 ? a : b);
    if (date == null || d.compareTo(date!) > 0) {
      date = d;
      latest = id;
    }
  });
  return latest;
});

/// Strength: pick an exercise, then see how much you trained it (all sets), how strong you got (working sets), the
/// rep ranges you used and how heavy each session was.
class ProgressStrength extends ConsumerStatefulWidget {
  const ProgressStrength({super.key});

  @override
  ConsumerState<ProgressStrength> createState() => _ProgressStrengthState();
}

class _ProgressStrengthState extends ConsumerState<ProgressStrength> {
  int _range = 1;
  int? _pickProgress;
  int? _pickStrength;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final id = ref.watch(selectedExerciseProvider);
    final by = ref.watch(logsByExerciseProvider).valueOrNull ?? const <String, List<ExerciseLog>>{};
    final names = ref.watch(exerciseNamesProvider);
    if (id == null) {
      return const AppCard(child: MutedText('Finish a workout to see how an exercise is progressing.'));
    }
    final logs = by[id] ?? const <ExerciseLog>[];
    final from = datePlus(todayDate(), -_rangeDays[_range]);
    final sessions = strengthSessions(logs, from: from);
    final flags = loadFlags([for (final s in sessions) s.credit]);
    final weeks = repZoneWeeks([for (final l in logs) if (l.localDate.compareTo(from) >= 0) l]);

    List<double> xsOf(List<StrengthSession> l) {
      if (l.isEmpty) return const [];
      final d0 = DateTime.parse(l.first.localDate);
      return [for (final s in l) DateTime.parse(s.localDate).difference(d0).inDays.toDouble()];
    }

    Map<int, String> labels(List<StrengthSession> l) => {
      if (l.isNotEmpty) 0: _d(l.first.localDate),
      if (l.length > 2) (l.length ~/ 2): _d(l[l.length ~/ 2].localDate),
      if (l.length > 1) l.length - 1: _d(l.last.localDate),
    };

    final strong = [for (final s in sessions) if (s.workingE1rm != null) s];
    // Bodyweight, assisted and timed exercises are followed by reps, assistance or time; a weighted-bodyweight exercise
    // switches to its added-load charts once it has two workouts with a load.
    final type = logs.isEmpty ? ExerciseType.weighted : logs.first.type;
    final useReps = !type.hasE1rm || (type == ExerciseType.weightedBodyweight && sessions.length < 2);
    final repSess = repSessions(logs, from: from);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          key: const Key('exercise-picker'),
          borderRadius: BorderRadius.circular(AppTheme.radius),
          onTap: () => showExercisePicker(context, ref),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(AppTheme.radius)),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    names[id] ?? 'Exercise',
                    style: TextStyle(color: p.text, fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ),
                Icon(Icons.expand_more, color: p.muted),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        PillTabs(labels: _ranges, index: _range, container: true, onChanged: (i) => setState(() {
          _range = i;
          _pickProgress = null;
          _pickStrength = null;
        })),
        IntelligenceObservationsCard(
          screen: IntelligenceScreen.progressStrength,
          title: 'M1 strength analytics',
          exerciseId: id,
          itemSelector: (items, max) =>
              selectStrengthCardObservations(items, maxItems: max),
        ),
        const SizedBox(height: AppTheme.gap),
        if (useReps) ..._repCards(id, logs, repSess, weeks, type) else ...[
        // ---- Exercise progress: every set counts
        AppCard(
          key: const Key('exercise-progress'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader('Exercise progress'),
              const SizedBox(height: 4),
              Text(
                'Points from ALL sets, warm-ups included. Heavier sets earn more per kg.',
                style: TextStyle(color: p.muted, fontSize: 12),
              ),
              const SizedBox(height: 10),
              if (sessions.length < 2)
                const MutedText('Log this exercise in two workouts in this period to see a chart.')
              else ...[
                SeriesChart(
                  values: [for (final s in sessions) s.credit],
                  xs: xsOf(sessions),
                  xLabels: labels(sessions),
                  selected: _pickProgress,
                  onSelect: (i) => setState(() => _pickProgress = i),
                ),
                _Summary(
                  empty: 'Tap a point to see that workout.',
                  line: _pickProgress == null
                      ? null
                      : () {
                          final s = sessions[_pickProgress!];
                          return '${_d(s.localDate)} · ${s.credit.round()} points · ${_kg(s.rawKg)} kg raw · ${s.sets.length} sets';
                        }(),
                  action: _pickProgress == null ? null : 'View sets',
                  onAction: _pickProgress == null ? null : () => showSetTable(context, sessions[_pickProgress!], strength: false),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppTheme.gap),
        // ---- Exercise strength: M1 session-best e1RM when routed, else legacy average of top 2 working sets
        AppCard(
          key: const Key('exercise-strength'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader('Exercise strength'),
              const SizedBox(height: 4),
              Builder(
                builder: (context) {
                  final allowM1Best = ref.watch(
                    intelligenceDirectOutputAllowedProvider((
                      modelId: 'm1',
                      outputId: 'f02_session_best_e1rm_kg',
                    )),
                  );
                  if (allowM1Best) {
                    final anchor = currentIntelligenceAsOfUtc();
                    final m1 = ref.watch(
                      intelligenceM1ResultsProvider((
                        exerciseId: id,
                        formula: E1rmFormula.epley,
                        asOfUtc: anchor,
                      )),
                    ).valueOrNull;
                    final f02 = m1?.where((r) => r.outputId == 'f02_session_best_e1rm_kg').firstOrNull;
                    final bestKg = f02?.value is num ? (f02!.value as num).toDouble() : null;
                    final lowConf = f02?.reasonCodes.contains('REPS_EXCEED_PROVISIONAL_CAP') ?? false;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Session-best e1RM (Epley display formula${lowConf ? ' · low confidence >10 reps' : ''}).',
                          style: TextStyle(color: p.muted, fontSize: 12),
                        ),
                        const SizedBox(height: 8),
                        if (bestKg == null)
                          const MutedText('No eligible external-load working-set estimate yet.')
                        else
                          Text(
                            '${bestKg.toStringAsFixed(1)} kg',
                            key: const Key('m1-session-best-value'),
                            style: TextStyle(color: p.green, fontSize: 28, fontWeight: FontWeight.w800),
                          ),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Working e1RM: the average of your two best working sets (kg).',
                        style: TextStyle(color: p.muted, fontSize: 12),
                      ),
                      const SizedBox(height: 10),
                      if (strong.length < 2)
                        const MutedText('Needs two workouts with working sets in this period.')
                      else ...[
                        SeriesChart(
                          values: [for (final s in strong) s.workingE1rm!],
                          xs: xsOf(strong),
                          xLabels: labels(strong),
                          color: p.green,
                          unit: '',
                          selected: _pickStrength,
                          onSelect: (i) => setState(() => _pickStrength = i),
                        ),
                        _Summary(
                          empty: '${_kg(strong.last.workingE1rm!)} kg now (${_d(strong.last.localDate)}). Tap a point for a workout.',
                          line: _pickStrength == null
                              ? null
                              : '${_d(strong[_pickStrength!].localDate)} · ${strong[_pickStrength!].workingE1rm!.toStringAsFixed(1)} kg working e1RM',
                          action: _pickStrength == null ? null : 'View sets',
                          onAction: _pickStrength == null ? null : () => showSetTable(context, strong[_pickStrength!], strength: true),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: AppTheme.gap),
        // ---- Rep ranges
        AppCard(
          key: const Key('rep-ranges'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader('Rep ranges'),
              const SizedBox(height: 4),
              Text('Share of working sets per week.', style: TextStyle(color: p.muted, fontSize: 12)),
              const SizedBox(height: 10),
              if (weeks.isEmpty)
                const MutedText('No working sets in this period.')
              else ...[
                StackedColumns(
                  columns: [for (final w in weeks.length > 12 ? weeks.sublist(weeks.length - 12) : weeks) w.share],
                  colors: _zoneColors,
                  labels: [for (final w in weeks.length > 12 ? weeks.sublist(weeks.length - 12) : weeks) _d(w.weekStart)],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  children: [
                    for (var z = 0; z < 4; z++)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(width: 10, height: 10, decoration: BoxDecoration(color: _zoneColors[z], borderRadius: BorderRadius.circular(2))),
                          const SizedBox(width: 6),
                          Text(_zoneNames[z], style: TextStyle(color: p.muted, fontSize: 12)),
                        ],
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppTheme.gap),
        // ---- Session volume
        AppCard(
          key: const Key('session-volume'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader('Session load'),
              const SizedBox(height: 4),
              Text(
                'Points per workout. Amber: 25% above your last four. Red: 25% below.',
                style: TextStyle(color: p.muted, fontSize: 12),
              ),
              const SizedBox(height: 10),
              if (sessions.isEmpty)
                const MutedText('No workouts in this period.')
              else
                _LoadBars(sessions: sessions.length > 16 ? sessions.sublist(sessions.length - 16) : sessions, flags: flags.length > 16 ? flags.sublist(flags.length - 16) : flags),
            ],
          ),
        ),
        ],
      ],
    );
  }

  /// The four cards for an exercise measured in reps, assistance or time. Same order and look as the weighted ones.
  List<Widget> _repCards(String id, List<ExerciseLog> logs, List<RepSession> sess, List<({String weekStart, List<double> share})> weeks, ExerciseType type) {
    final p = context.pal;
    final change = repChange(id, sess);
    final byAssist = change?.byAssistance ?? (type == ExerciseType.assisted && sess.isNotEmpty && sess.every((s) => s.leastAssistKg != null && s.leastAssistKg! > 0));
    double headline(RepSession s) => byAssist ? s.leastAssistKg! : s.headline;
    String headlineText(RepSession s) => type == ExerciseType.duration
        ? durationText(s.bestDurationSeconds ?? 0)
        : byAssist
        ? '${_kg(s.leastAssistKg!)} kg assist'
        : '${s.bestReps} reps';
    final progressNote = switch (type) {
      ExerciseType.duration => 'The longest single set of each workout (seconds).',
      ExerciseType.assisted => byAssist ? 'The least assistance you used in each workout (kg). Lower is better.' : 'The most reps in one set of each workout.',
      ExerciseType.weightedBodyweight => 'The most reps in one set of each workout.',
      _ => 'The most reps in one set of each workout.',
    };
    List<double> xsOf(List<RepSession> l) {
      final d0 = DateTime.parse(l.first.localDate);
      return [for (final s in l) DateTime.parse(s.localDate).difference(d0).inDays.toDouble()];
    }

    Map<int, String> labels(List<RepSession> l) => {
      0: _d(l.first.localDate),
      if (l.length > 2) (l.length ~/ 2): _d(l[l.length ~/ 2].localDate),
      l.length - 1: _d(l.last.localDate),
    };

    final inferred = logs.any((l) => l.inferred);
    String totalText(RepSession s) => type == ExerciseType.duration ? durationText(s.totalDurationSeconds) : '${s.totalReps} reps';
    double total(RepSession s) => type == ExerciseType.duration ? s.totalDurationSeconds.toDouble() : s.totalReps.toDouble();
    final recent = [
      for (final l in logs.reversed)
        if (l.sets.any((s) => s.isWorking && setCounts(s, l.type))) l,
    ].take(8).toList();

    return [
      if (inferred) ...[
        AppCard(
          key: const Key('bodyweight-hint'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Looks like a bodyweight exercise', style: TextStyle(color: p.text, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                'Every set of this exercise was logged without a weight, so it is shown by reps. Make it a bodyweight exercise so logging asks for reps only. Your sets stay as they are.',
                style: TextStyle(color: p.muted, fontSize: 12, height: 1.35),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const Key('make-bodyweight'),
                  onPressed: () => ref.read(trainingManagementServiceProvider).setExerciseType(id, ExerciseType.bodyweight),
                  child: const Text('Make it bodyweight'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppTheme.gap),
      ],
      // ---- Exercise progress: the best set of each workout
      AppCard(
        key: const Key('exercise-progress'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader('Exercise progress'),
            const SizedBox(height: 4),
            Text(progressNote, style: TextStyle(color: p.muted, fontSize: 12)),
            const SizedBox(height: 10),
            if (sess.length < 2)
              const MutedText('Log this exercise in two workouts in this period to see a chart.')
            else ...[
              SeriesChart(
                values: [for (final s in sess) headline(s)],
                xs: xsOf(sess),
                xLabels: labels(sess),
                selected: _pickProgress,
                onSelect: (i) => setState(() => _pickProgress = i),
              ),
              _Summary(
                empty: change == null
                    ? 'Tap a point to see that workout.'
                    : '${headlineText(sess.last)} now (${_d(sess.last.localDate)}), ${change.pct >= 0 ? '+' : ''}${change.pct.toStringAsFixed(0)}% since the start of this period.',
                line: _pickProgress == null
                    ? null
                    : '${_d(sess[_pickProgress!].localDate)} · ${headlineText(sess[_pickProgress!])} · ${sess[_pickProgress!].sets} sets',
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: AppTheme.gap),
      // ---- Work per workout: total reps or time (never mixed with kg)
      AppCard(
        key: const Key('exercise-work'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader('Work per workout'),
            const SizedBox(height: 4),
            Text(
              type == ExerciseType.duration ? 'Total time under tension across the working sets.' : 'Total reps across the working sets.',
              style: TextStyle(color: p.muted, fontSize: 12),
            ),
            const SizedBox(height: 10),
            if (sess.length < 2)
              const MutedText('Needs two workouts with working sets in this period.')
            else ...[
              SeriesChart(
                values: [for (final s in sess) total(s)],
                xs: xsOf(sess),
                xLabels: labels(sess),
                color: p.green,
                selected: _pickStrength,
                onSelect: (i) => setState(() => _pickStrength = i),
              ),
              _Summary(
                empty: '${totalText(sess.last)} in the last workout (${_d(sess.last.localDate)}). Tap a point for a workout.',
                line: _pickStrength == null ? null : '${_d(sess[_pickStrength!].localDate)} · ${totalText(sess[_pickStrength!])} in ${sess[_pickStrength!].sets} sets',
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: AppTheme.gap),
      // ---- Rep ranges
      AppCard(
        key: const Key('rep-ranges'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader('Rep ranges'),
            const SizedBox(height: 4),
            Text('Share of working sets per week.', style: TextStyle(color: p.muted, fontSize: 12)),
            const SizedBox(height: 10),
            if (type == ExerciseType.duration)
              const MutedText('Timed exercises are not counted in reps.')
            else if (weeks.isEmpty)
              const MutedText('No working sets in this period.')
            else ...[
              StackedColumns(
                columns: [for (final w in weeks.length > 12 ? weeks.sublist(weeks.length - 12) : weeks) w.share],
                colors: _zoneColors,
                labels: [for (final w in weeks.length > 12 ? weeks.sublist(weeks.length - 12) : weeks) _d(w.weekStart)],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  for (var z = 0; z < 4; z++)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(width: 10, height: 10, decoration: BoxDecoration(color: _zoneColors[z], borderRadius: BorderRadius.circular(2))),
                        const SizedBox(width: 6),
                        Text(_zoneNames[z], style: TextStyle(color: p.muted, fontSize: 12)),
                      ],
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: AppTheme.gap),
      // ---- Recent workouts: the sets as logged
      AppCard(
        key: const Key('session-volume'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader('Recent workouts'),
            const SizedBox(height: 4),
            Text('Your working sets, newest first.', style: TextStyle(color: p.muted, fontSize: 12)),
            const SizedBox(height: 10),
            if (recent.isEmpty)
              const MutedText('No workouts in this period.')
            else
              for (final l in recent)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 64, child: Text(_d(l.localDate), style: TextStyle(color: p.muted, fontSize: 13))),
                      Expanded(
                        child: Text(
                          [for (final s in l.sets) if (s.isWorking && setCounts(s, l.type)) setShort(s, l.type)].join('  ·  '),
                          style: TextStyle(color: p.text, fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    ];
  }
}

const _zoneNames = ['1–5', '6–8', '9–12', '13+'];
const _zoneColors = [Color(0xFF3B82F6), Color(0xFF10B981), Color(0xFFF59E0B), Color(0xFF8B5CF6)];

class _Summary extends StatelessWidget {
  const _Summary({required this.empty, this.line, this.action, this.onAction});
  final String empty;
  final String? line;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(line ?? empty, style: TextStyle(color: line == null ? p.muted : p.text, fontSize: 13)),
          ),
          if (action != null) TextButton(key: const Key('view-sets'), onPressed: onAction, child: Text(action!)),
        ],
      ),
    );
  }
}

class _LoadBars extends StatelessWidget {
  const _LoadBars({required this.sessions, required this.flags});
  final List<StrengthSession> sessions;
  final List<LoadFlag> flags;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final top = sessions.map((s) => s.credit).reduce((a, b) => a > b ? a : b);
    return SizedBox(
      height: 120,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < sessions.length; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Container(
                      height: top <= 0 ? 2 : (sessions[i].credit / top * 96).clamp(2.0, 96.0),
                      decoration: BoxDecoration(
                        color: switch (flags[i]) {
                          LoadFlag.spike => p.amber,
                          LoadFlag.drop => p.red,
                          LoadFlag.normal => p.link,
                        },
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(_d(sessions[i].localDate).split(' ').last, style: TextStyle(color: p.muted, fontSize: 9)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Every set of one workout. [strength] shows how each set was treated for the Working e1RM; otherwise its points.
void showSetTable(BuildContext context, StrengthSession s, {required bool strength}) {
  showEditorSheet<void>(
    context,
    title: _d(s.localDate),
    builder: (ctx) {
      final p = ctx.pal;
      TextStyle head() => TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w700);
      String label(SetClass c) => switch (c) {
        SetClass.warmup => 'Warm-up',
        SetClass.counted => 'Counted',
        SetClass.working => 'Working',
        SetClass.dropped => 'Dropped',
      };
      Color colour(SetClass c) => switch (c) {
        SetClass.warmup => p.muted,
        SetClass.counted => p.link,
        SetClass.working => p.green,
        SetClass.dropped => p.amber,
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            strength
                ? 'Working e1RM ${s.workingE1rm?.toStringAsFixed(1) ?? '–'} kg = the average of the two Working sets. Warm-ups come before the first set at 85% of the heaviest weight; sets over 12 reps or under 92% of the best are dropped.'
                : '${s.credit.round()} points from ${s.sets.length} sets. Each set earns weight × reps × (weight ÷ best e1RM)².',
            style: TextStyle(color: p.muted, fontSize: 13),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(flex: 2, child: Text('SET', style: head())),
              Expanded(flex: 4, child: Text('KG × REPS', style: head())),
              Expanded(flex: 3, child: Text('E1RM', style: head())),
              Expanded(flex: 3, child: Text(strength ? 'USED AS' : 'POINTS', style: head())),
            ],
          ),
          const Divider(),
          for (var i = 0; i < s.sets.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(flex: 2, child: Text('${i + 1}', style: TextStyle(color: p.muted))),
                  Expanded(flex: 4, child: Text('${_kg(s.sets[i].set.weightKg!)} × ${s.sets[i].set.reps}', style: TextStyle(color: p.text, fontWeight: FontWeight.w600))),
                  Expanded(flex: 3, child: Text(s.sets[i].e1rm.toStringAsFixed(1), style: TextStyle(color: p.text))),
                  Expanded(
                    flex: 3,
                    child: strength
                        ? Text(label(s.sets[i].cls), style: TextStyle(color: colour(s.sets[i].cls), fontWeight: FontWeight.w700))
                        : Text(s.sets[i].credit.round().toString(), style: TextStyle(color: p.text)),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

/// Pick an exercise you have logged, narrowed by search and by the muscle it trains.
Future<void> showExercisePicker(BuildContext context, WidgetRef ref) {
  final by = ref.read(logsByExerciseProvider).valueOrNull ?? const <String, List<ExerciseLog>>{};
  final names = ref.read(exerciseNamesProvider);
  final roles = ref.read(groupRolesProvider).valueOrNull ?? const <String, GroupRoles>{};
  final groups = {
    for (final r in ref.read(muscleRowsProvider).valueOrNull ?? const <MuscleRow>[]) r.group.id: r.group.label,
  };
  final ids = by.keys.toList()..sort((a, b) => (names[a] ?? '').compareTo(names[b] ?? ''));
  return showEditorSheet<void>(
    context,
    title: 'Choose exercise',
    builder: (ctx) {
      var query = '';
      String? group;
      return StatefulBuilder(
        builder: (ctx, set) {
          final shown = [
            for (final id in ids)
              if ((names[id] ?? '').toLowerCase().contains(query.toLowerCase()) &&
                  (group == null || (roles[id]?.primary.contains(group) ?? false)))
                id,
          ];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const Key('picker-search'),
                decoration: const InputDecoration(hintText: 'Search', prefixIcon: Icon(Icons.search)),
                onChanged: (v) => set(() => query = v),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final g in groups.entries)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          key: Key('picker-group-${g.key}'),
                          label: Text(g.value),
                          selected: group == g.key,
                          onSelected: (v) => set(() => group = v ? g.key : null),
                        ),
                      ),
                  ],
                ),
              ),
              if (shown.isEmpty) const Padding(padding: EdgeInsets.all(12), child: MutedText('No logged exercise matches.')),
              for (final id in shown)
                ListTile(
                  key: Key('pick-$id'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(names[id] ?? 'Exercise'),
                  subtitle: Text('${by[id]!.length} workouts'),
                  onTap: () {
                    ref.read(strengthFocusProvider.notifier).state = id;
                    Navigator.of(ctx).pop();
                  },
                ),
            ],
          );
        },
      );
    },
  );
}
