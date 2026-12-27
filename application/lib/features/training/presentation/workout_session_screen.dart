import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/notifications/notification_gateway.dart';
import '../../../core/routing/app_router.dart';
import '../../../core/settings/app_prefs.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/controls.dart';
import '../../../core/widgets/meters.dart';
import '../data/exercise_sets.dart';
import '../data/exercise_type.dart';
import '../data/live_workout.dart';
import '../data/training_models.dart';
import '../data/training_providers.dart';
import '../data/training_repository.dart';
import '../data/workout_notification.dart';
import '../data/workout_session_service.dart';
import 'exercise_picker_screen.dart';
import 'workout_builder.dart';
import 'training_format.dart' show dateText, todayDate;

/// Starts a workout (from [templateVersionId] when given) and opens the session screen. If one is already running
/// the screen simply continues it. Used by the Training and Home start buttons.
Future<void> startOrContinueWorkout(
  BuildContext context,
  WidgetRef ref, {
  String? templateVersionId,
  String? scheduleEntryId,
  String? splitVersionId,
  String? splitDayId,
  String? name,
}) async {
  final service = ref.read(workoutSessionServiceProvider);
  final router = GoRouter.of(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    final active = await ref.read(trainingRepositoryProvider).activeSession();
    if (active == null && templateVersionId != null) {
      await service.startSession(
        name: name,
        templateVersionId: templateVersionId,
        scheduleEntryId: scheduleEntryId,
        splitVersionId: splitVersionId,
        splitDayId: splitDayId,
      );
    }
  } on SessionAlreadyActive {
    // Fine: continue the one that is running.
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('$e')));
    return;
  }
  router.push(AppRoutes.session);
}

/// How the logger is used. [live] is today's workout as it happens (the default). [create] and [edit] are for a day
/// picked on the Workout Calendar: the same screen, dated to that day, with no running clock.
enum WorkoutLogMode { live, create, edit }

/// What the Workout Calendar passes to the logger: the picked day, whether a workout is being created or edited, and
/// the session to show (created beforehand for [WorkoutLogMode.create]).
class WorkoutLogArgs {
  const WorkoutLogArgs({
    required this.selectedDate,
    required this.mode,
    required this.sessionId,
  });

  /// `YYYY-MM-DD`.
  final String selectedDate;
  final WorkoutLogMode mode;
  final String sessionId;
}

/// The active workout. Everything is read from and written to the phone through the training providers and
/// [WorkoutSessionService]; the screen never talks to the backend. Sets are saved the moment they are confirmed,
/// so leaving or restarting the app does not lose them. Suggested weights and PRs are not computed here: they come
/// from the backend later (decision F5), so "Previous" shows only what was actually logged last time.
class WorkoutSessionScreen extends ConsumerStatefulWidget {
  const WorkoutSessionScreen({super.key, this.args});

  /// Null for today's normal workout. Set when opened from the Workout Calendar.
  final WorkoutLogArgs? args;

  @override
  ConsumerState<WorkoutSessionScreen> createState() =>
      _WorkoutSessionScreenState();
}

class _WorkoutSessionScreenState extends ConsumerState<WorkoutSessionScreen> with WidgetsBindingObserver implements WorkoutScreenActions {
  Timer? _ticker;
  int _exercise = 0;

  /// Where a newly added exercise goes: 0 before the open one, 1 right after it (the default), 2 at the start, 3 at the end.
  int _insertMode = 1;

  /// The exercise to stay on while the order changes. The open exercise is found by this id on every build, so adding or
  /// moving exercises never leaves the screen on a different one. Cleared when the person moves on or removes one.
  String? _pinId;

  /// When the rest ends. The countdown is worked out from this time, never counted down by the timer, so it is right
  /// after the screen was away, the phone was locked or the app was closed and reopened (it is saved, see
  /// [LiveWorkoutService]).
  DateTime? _restEnd;
  int _restTotal = 0;

  /// The rest-over alert is scheduled with Android (it rings even if the app is closed).
  bool _alarmArmed = false;

  int get _restLeft {
    final end = _restEnd;
    if (end == null) return 0;
    final ms = end.difference(_pausedAt ?? _now).inMilliseconds;
    return ms <= 0 ? 0 : (ms + 999) ~/ 1000;
  }

  // Saved screen state of the running workout (see LiveWorkoutService).
  String? _liveSessionId;
  bool _liveReady = false; // what was saved has been read (or there was nothing to read)
  bool _liveStarted = false;
  bool _liveClosed = false; // the workout ended here: nothing more is saved for it
  String? _savedExerciseId;
  Timer? _draftTimer;
  int? _rir;
  double? _rpe;
  bool _warmup = false;
  String? _kg; // null until typed: the previous weight is offered instead
  String _reps = '';
  String _setKey = '';
  String _workoutNote = '';
  DateTime _now = DateTime.now();
  DateTime? _pausedAt;
  String? _finishedId;
  bool _busy = false;

  /// A set is being saved. A plain flag, not state: it only blocks a second tap and never redraws the screen.
  bool _logging = false;

  /// The next draft row takes the keyboard focus (the keyboard was open when the set was confirmed).
  bool _refocusReps = false;

  late final LiveWorkoutService _liveService;

  @override
  void initState() {
    super.initState();
    _liveService = ref.read(liveWorkoutServiceProvider);
    WidgetsBinding.instance.addObserver(this);
    // The ongoing workout notification hands its quick actions to this screen while it is open (see WorkoutNotificationRunner).
    if (!_historical) WorkoutScreenRegistry.current = this;
    _liveReady = _historical;
    _warmup = ref.read(appPrefsProvider).warmupDefault;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _now = DateTime.now();
        _tickRest();
      });
    });
  }

  /// The rest is over: the sound and the vibration chosen under Settings > Notifications > Rest timer.
  void _restEnded() {
    final prefs = ref.read(appPrefsProvider);
    if (prefs.restVibration) HapticFeedback.vibrate();
    if (prefs.restSound) SystemSound.play(SystemSoundType.alert);
  }

  bool get _inForeground => WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused &&
      WidgetsBinding.instance.lifecycleState != AppLifecycleState.hidden &&
      WidgetsBinding.instance.lifecycleState != AppLifecycleState.detached;

  /// Called every second inside setState. When the screen is in front, the app plays the rest-over sound itself and
  /// removes the scheduled alert just before it would ring (so it is not heard twice). When the app is in the
  /// background, the scheduled alert does the job.
  void _tickRest() {
    final end = _restEnd;
    if (end == null || _pausedAt != null) return;
    final left = end.difference(_now);
    if (_inForeground && _alarmArmed && left <= const Duration(milliseconds: 1500)) _cancelRestAlarm();
    if (left <= Duration.zero) {
      _restEnd = null;
      _persistRest();
      if (_inForeground) _restEnded();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!mounted) return;
      setState(() {
        _now = DateTime.now();
        final end = _restEnd;
        if (end != null && _pausedAt == null && !_now.isBefore(end)) {
          // The rest ended while the app was away; the alert already told you.
          _restEnd = null;
          _cancelRestAlarm();
          _persistRest();
        }
      });
    } else if (state == AppLifecycleState.paused) {
      _persistDraftNow();
    }
  }

  /// A quick action from the ongoing workout notification, done the way the screen's own buttons do it. False when the
  /// screen cannot take it right now (it is busy or still loading); the notification then applies it to the saved state.
  @override
  Future<bool> handle(String action) async {
    final id = _liveSessionId;
    if (!mounted || _historical || !_liveReady || _liveClosed || _busy || id == null) return false;
    final session = ref.read(activeSessionProvider).valueOrNull;
    if (session == null || session.id != id) return false;
    switch (action) {
      case 'pause':
        if (_pausedAt == null) await _run(() => _pause(session));
        return true;
      case 'resume':
        if (_pausedAt != null) await _run(() => _resume(session));
        return true;
      case 'rest15':
        if (_pausedAt == null && _restEnd != null) _addRest(15);
        return true;
      case 'rest30':
        if (_pausedAt == null && _restEnd != null) _addRest(30);
        return true;
      case 'skipRest':
        if (_restEnd != null) _skipRest();
        return true;
    }
    return false;
  }

  /// "Finish" in the ongoing workout notification: the usual confirmation is shown, nothing is finished by the tap itself.
  @override
  void finish() {
    final id = _liveSessionId;
    final detail = id == null ? null : ref.read(sessionDetailProvider(id)).valueOrNull;
    if (!mounted || detail == null) {
      WorkoutScreenRegistry.pendingFinish = true;
      return;
    }
    if (!_busy) _finish(detail);
  }

  @override
  void dispose() {
    if (identical(WorkoutScreenRegistry.current, this)) WorkoutScreenRegistry.current = null;
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _persistDraftNow();
    super.dispose();
  }

  // ---- Saved workout state (rest, pause, open exercise, typed values) ----

  LiveWorkoutService get _live => _liveService;

  /// A failed save of screen state never interrupts the workout (the logged sets are saved separately).
  void _persistSafe(Future<void> save) => unawaited(save.catchError((Object _) {}));

  bool get _canPersist => !_historical && _liveReady && !_liveClosed && _liveSessionId != null;

  void _persistRest() {
    if (!_canPersist) return;
    _persistSafe(_live.setRest(_liveSessionId!, _restEnd, _restTotal));
  }

  void _persistDraftNow() {
    _draftTimer?.cancel();
    if (!_canPersist) return;
    _persistSafe(
      _live.saveDraft(_liveSessionId!, kg: _kg, reps: _reps.isEmpty ? null : _reps, warmup: _warmup),
    );
  }

  /// Saves what is typed a moment after the last key (not on every key).
  void _draftChanged() {
    if (!_canPersist) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 600), _persistDraftNow);
  }

  void _scheduleRestAlarm() {
    final end = _restEnd;
    if (end == null || _historical) return;
    final prefs = ref.read(appPrefsProvider);
    _alarmArmed = true;
    _persistSafe(
      ref
          .read(notificationGatewayProvider)
          .scheduleRestEnd(
            end,
            title: 'Rest is over',
            body: 'Time for your next set.',
            sound: prefs.restSound,
            vibrate: prefs.restVibration,
          ),
    );
  }

  void _cancelRestAlarm() {
    _alarmArmed = false;
    _persistSafe(ref.read(notificationGatewayProvider).cancelRestEnd());
  }

  /// Starts a rest of [seconds] (call inside setState).
  void _beginRest(int seconds) {
    if (_historical || seconds <= 0) {
      _restEnd = null;
      return;
    }
    _restEnd = DateTime.now().add(Duration(seconds: seconds));
    _restTotal = seconds;
    _scheduleRestAlarm();
  }

  void _addRest(int seconds) {
    if (_restEnd == null) return;
    setState(() {
      _restEnd = _restEnd!.add(Duration(seconds: seconds));
      _restTotal += seconds;
    });
    _persistRest();
    if (_pausedAt == null) _scheduleRestAlarm();
  }

  void _skipRest() {
    setState(() => _restEnd = null);
    _cancelRestAlarm();
    _persistRest();
  }

  /// The workout was finished or thrown away here: its saved screen state and rest alert go, and nothing more is saved.
  void _closeLive() {
    _draftTimer?.cancel();
    final id = _liveSessionId;
    _liveClosed = true;
    _restEnd = null;
    _cancelRestAlarm();
    if (id != null) _persistSafe(_live.clear(id));
  }

  /// Reads what was saved for the running workout and applies it, once per screen: the open exercise, a pause, a running
  /// rest and typed-but-unconfirmed values. The logged sets themselves always come from the records.
  Future<void> _restoreLive(SessionDetail detail) async {
    LiveWorkout? live;
    try {
      live = await _live.load(detail.session.id);
    } catch (_) {
      live = null;
    }
    if (!mounted) return;
    setState(() {
      _liveReady = true;
      final saved = live;
      if (saved == null) return;
      final index = detail.exercises.indexWhere((e) => e.exercise.id == saved.currentExerciseId);
      if (index >= 0) _exercise = index;
      _savedExerciseId = saved.currentExerciseId;
      if (saved.pausedAt != null) {
        if (detail.session.status == 'paused') {
          _pausedAt = saved.pausedAt;
        } else {
          _persistSafe(_live.setPausedAt(detail.session.id, null)); // a pause that did not complete
        }
      }
      final end = saved.restEndAt;
      if (end != null) {
        if (_pausedAt != null || end.isAfter(DateTime.now())) {
          _restEnd = end;
          _restTotal = saved.restTotalSeconds ?? 0;
          if (_pausedAt == null) _scheduleRestAlarm();
        } else {
          _persistSafe(_live.setRest(detail.session.id, null, null));
          _cancelRestAlarm();
        }
      }
      if (saved.draftKg != null || saved.draftReps != null) {
        _kg = saved.draftKg;
        _reps = saved.draftReps ?? '';
        _warmup = saved.draftWarmup;
        _setKey = 'restored-${DateTime.now().microsecondsSinceEpoch}';
      }
    });
  }

  WorkoutSessionService get _service => ref.read(workoutSessionServiceProvider);

  /// Opened from the Workout Calendar for a chosen day (no clock, no pause, saved against that day).
  bool get _historical =>
      widget.args != null && widget.args!.mode != WorkoutLogMode.live;

  static String _clock(int seconds) {
    String two(int n) => n.toString().padLeft(2, '0');
    final s = seconds < 0 ? 0 : seconds;
    return '${two(s ~/ 3600)}:${two((s % 3600) ~/ 60)}:${two(s % 60)}';
  }

  static String _mmss(int seconds) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(seconds ~/ 60)}:${two(seconds % 60)}';
  }

  static String _kgText(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  int _elapsed(WorkoutSession s) {
    final until = _pausedAt ?? _now;
    return until.difference(s.startedAt).inSeconds - s.pausedSeconds;
  }

  void _toast(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } on ArgumentError catch (e) {
      if (mounted) _toast('${e.message}');
    } catch (e) {
      if (mounted) _toast('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _exit() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.home);
    }
  }

  Future<String?> _ask({
    required String title,
    required String body,
    required List<(String, String, ButtonKind)> choices,
    bool stacked = false,
  }) {
    return showDialog<String>(
      context: context,
      builder: (ctx) {
        final p = ctx.pal;
        Widget button((String, String, ButtonKind) c) => AppButton(
          c.$1,
          kind: c.$3,
          onPressed: () => Navigator.of(ctx).pop(c.$2),
        );
        final Widget actions =
            stacked
                ? Column(
                  children: [
                    for (final c in choices)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: SizedBox(
                          width: double.infinity,
                          child: button(c),
                        ),
                      ),
                  ],
                )
                : Row(
                  children: [
                    for (var i = 0; i < choices.length; i++) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(child: button(choices[i])),
                    ],
                  ],
                );
        return Dialog(
          backgroundColor: p.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.cardRadius),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppTheme.cardPadding),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: p.text,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                MutedText(body, size: 15),
                const SizedBox(height: 16),
                actions,
              ],
            ),
          ),
        );
      },
    );
  }

  /// Saves a calendar-day workout and leaves. Sets are already saved as they are confirmed; this notes the text, closes
  /// a new workout (linking the day's schedule entry) and shows where it was saved. A new workout with nothing logged
  /// is thrown away instead, so opening a day and backing out leaves nothing behind.
  Future<void> _saveHistorical(SessionDetail detail) async {
    final args = widget.args!;
    final messenger = ScaffoldMessenger.of(context);
    final id = detail.session.id;
    final logged = detail.exercises.any((e) => e.sets.isNotEmpty);
    if (!logged && args.mode == WorkoutLogMode.create) {
      await _run(() => _service.discardSession(id));
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Nothing was logged, so nothing was saved.'),
        ),
      );
      if (mounted) _exit();
      return;
    }
    var saved = false;
    await _run(() async {
      if (_workoutNote.trim().isNotEmpty) {
        await _service.setNotes(id, _workoutNote);
      }
      if (args.mode == WorkoutLogMode.create) {
        await _service.completeSession(id, endedAt: detail.session.startedAt);
      }
      saved = true;
    });
    if (!saved || !mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Workout saved for ${dateText(args.selectedDate)}. It will sync when online.',
        ),
      ),
    );
    _exit();
  }

  Future<void> _editSet(LoggedSet s, ExerciseType type) async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder:
          (_) => _EditSetDialog(
            type: type,
            kg: s.weightKg == null ? '' : _kgText(s.weightKg!),
            // For a timed exercise the second field holds the time.
            reps:
                type.usesDuration
                    ? (s.durationSeconds == null ? '' : durationText(s.durationSeconds!))
                    : (s.reps == null ? '' : '${s.reps}'),
          ),
    );
    if (result == null || !mounted) return;
    final kgText = result.$1.trim().replaceAll(',', '.');
    final kg = double.tryParse(kgText);
    final seconds = type.usesDuration ? parseDuration(result.$2) : null;
    final reps = type.usesDuration ? null : int.tryParse(result.$2.trim());
    final problem = setProblem(
      type,
      weightKg: type.loadRequired ? kg : null,
      reps: type.usesReps ? reps : 1,
      durationSeconds: seconds,
    );
    if (problem != null || (kgText.isNotEmpty && kg == null && type.usesLoad)) {
      _toast(problem ?? 'Enter the weight as a number.');
      return;
    }
    await _run(
      () => _service.editSet(
        s.id,
        weightKg: type.usesLoad ? kg : null,
        reps: reps,
        durationSeconds: seconds,
      ),
    );
  }

  Future<void> _leave(SessionDetail detail) async {
    if (_historical) return _saveHistorical(detail);
    final sets = detail.exercises.fold<int>(0, (a, e) => a + e.sets.length);
    final choice = await _ask(
      title: 'Leave workout?',
      body:
          'You have $sets sets recorded. They are saved on this phone and the workout stays open until you finish it.',
      stacked: true,
      choices: const [
        ('Keep going', 'keep', ButtonKind.primary),
        ('Save & exit', 'save', ButtonKind.tonal),
        ('Discard workout', 'discard', ButtonKind.danger),
      ],
    );
    if (!mounted) return;
    if (choice == 'save') {
      await _saveNote(detail.session.id);
      // A pause is only known while this screen is open, so it ends here: the time paused is added to the session
      // before leaving, and the saved workout is never left "paused" with an unknown start.
      if (_pausedAt != null) await _run(() => _resume(detail.session));
      if (!mounted) return;
      _exit();
    } else if (choice == 'discard') {
      final sure = await _ask(
        title: 'Discard this workout?',
        body: 'Its sets and exercises are removed. This cannot be undone.',
        choices: const [
          ('Keep it', 'keep', ButtonKind.tonal),
          ('Discard', 'discard', ButtonKind.danger),
        ],
      );
      if (!mounted || sure != 'discard') return;
      await _run(() => _service.discardSession(detail.session.id));
      _closeLive();
      if (mounted) _exit();
    }
  }

  Future<void> _saveNote(String sessionId) async {
    if (_workoutNote.trim().isEmpty) return;
    await _run(() => _service.setNotes(sessionId, _workoutNote));
  }

  Future<void> _finish(SessionDetail detail) async {
    final s = detail.summary;
    if (s.workingSets == 0) {
      // A workout with no logged sets never counts (not as a workout, a streak, a record or training volume), so it is
      // not finished. The person goes back to it, or throws it away.
      final choice = await _ask(
        title: 'No sets logged',
        body:
            'This workout has no logged sets, so it would not count. Go back and log a set, or discard it.',
        choices: const [
          ('Return to workout', 'keep', ButtonKind.primary),
          ('Discard workout', 'discard', ButtonKind.danger),
        ],
      );
      if (!mounted || choice != 'discard') return;
      await _run(() => _service.discardSession(detail.session.id));
      _closeLive();
      if (mounted) _exit();
      return;
    }
    final choice = await _ask(
      title: 'Confirm: finish workout?',
      body:
          '${detail.exercises.length} exercises · ${s.workingSets} working sets · ${_kgText(s.volumeKg)} kg',
      choices: const [
        ('Keep going', 'keep', ButtonKind.tonal),
        ('Finish', 'finish', ButtonKind.primary),
      ],
    );
    if (!mounted || choice != 'finish') return;
    await _run(() async {
      if (_pausedAt != null) await _resume(detail.session);
      await _service.completeSession(
        detail.session.id,
        postNotes: _workoutNote,
      );
      _closeLive();
      if (mounted) setState(() => _finishedId = detail.session.id);
    });
  }

  /// A session saved as `paused` by an earlier run (the app was closed while paused). The database has no pause start,
  /// so the paused time cannot be known. The session goes back to in progress and its clock keeps running; the pause is
  /// not guessed. Done once per screen.
  bool _orphanPauseHandled = false;

  void _endOrphanPause(WorkoutSession s) {
    if (!_liveReady || _orphanPauseHandled || _pausedAt != null || s.status != 'paused') {
      return;
    }
    _orphanPauseHandled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await _run(() => _service.setPaused(s.id, paused: false));
      if (mounted) {
        _toast(
          'This workout was paused when the app closed. The pause time was not recorded, so the clock kept running.',
        );
      }
    });
  }

  Future<void> _pause(WorkoutSession s) async {
    final at = DateTime.now();
    // The pause start is saved first: a pause that is recorded as paused always has its start.
    await _live.setPausedAt(s.id, at).catchError((Object _) {});
    await _service.setPaused(s.id, paused: true);
    if (_alarmArmed) _cancelRestAlarm();
    if (mounted) setState(() => _pausedAt = at);
  }

  Future<void> _resume(WorkoutSession s) async {
    final at = _pausedAt;
    final now = DateTime.now();
    final seconds = at == null ? 0 : now.difference(at).inSeconds;
    await _service.setPaused(s.id, paused: false, addPausedSeconds: seconds);
    await _live.setPausedAt(s.id, null).catchError((Object _) {});
    if (!mounted) return;
    setState(() {
      _pausedAt = null;
      // A rest that was running keeps the time it had left: it moves on by the length of the pause.
      final end = _restEnd;
      if (end != null && at != null) _restEnd = end.add(now.difference(at));
    });
    if (_restEnd != null) {
      _persistRest();
      _scheduleRestAlarm();
    }
  }

  void _resetDraft() {
    _draftChanged();
    _refocusReps = false;
    _kg = null;
    _reps = '';
    _setKey = '';
  }

  Future<void> _confirmSet(
    SessionExerciseDetail current, {
    required int restSeconds,
    required ExerciseType type,
    String? prefillKg,
  }) async {
    // Only the fields this type uses are read: a bodyweight set sends no weight, a timed set sends a time instead of reps.
    final kg =
        type.usesLoad
            ? double.tryParse((_kg ?? prefillKg ?? '').trim().replaceAll(',', '.'))
            : null;
    final seconds = type.usesDuration ? parseDuration(_reps) : null;
    final reps = type.usesReps ? int.tryParse(_reps.trim()) : null;
    final problem = setProblem(
      type,
      weightKg: kg,
      reps: reps,
      durationSeconds: seconds,
    );
    if (problem != null) {
      _toast(problem);
      return;
    }
    // A second tap while this set is still being saved is ignored, so a quick double tap cannot log it twice.
    if (_logging || _busy) return;
    _logging = true;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    try {
      await _service.logSet(
        current.exercise.id,
        weightKg: kg,
        reps: reps,
        durationSeconds: seconds,
        setType: _warmup ? 'warmup' : 'working',
        rir: _warmup ? null : _rir,
        rpe: _warmup ? null : _rpe,
        restSeconds: restSeconds,
      );
      // Wait for the screen's data to include the new set, so the list and the next draft change in one frame and
      // there is no flash of the old list.
      try {
        await ref.read(sessionDetailProvider(current.exercise.sessionId).future);
      } catch (_) {
        // The set is saved; the screen catches up on its own.
      }
      if (!mounted) return;
      setState(() {
        _beginRest(restSeconds);
        _kg = kg == null ? null : _kgText(kg);
        _reps = '';
        _setKey = 'after-${DateTime.now().microsecondsSinceEpoch}';
        _refocusReps = keyboardOpen;
      });
      if (_canPersist) {
        _persistSafe(
          _live.afterSet(
            _liveSessionId!,
            restEndAt: _restEnd,
            restTotalSeconds: _restTotal,
            kg: kg == null ? null : _kgText(kg),
            warmup: _warmup,
          ),
        );
      }
    } on ArgumentError catch (e) {
      if (mounted) _toast('${e.message}');
    } catch (e) {
      if (mounted) _toast('The set was not saved: $e');
    } finally {
      _logging = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final args = widget.args;
    if (args != null && args.mode != WorkoutLogMode.live) {
      return _historicalBuild(args);
    }
    final finished = _finishedId;
    if (finished != null) return _finishedView(finished);

    final active = ref.watch(activeSessionProvider);
    return active.when(
      skipLoadingOnReload: true,
      loading:
          () => const Scaffold(
            body: SafeArea(child: Center(child: CircularProgressIndicator())),
          ),
      error:
          (e, _) => _shell(null, [
            const MutedText('This workout could not be read from the phone.'),
          ]),
      data: (session) {
        if (session == null) return _picker();
        final detail = ref.watch(sessionDetailProvider(session.id));
        return detail.when(
          skipLoadingOnReload: true,
          loading:
              () => const Scaffold(
                body: SafeArea(
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
          error:
              (e, _) => _shell(null, [
                const MutedText(
                  'This workout could not be read from the phone.',
                ),
              ]),
          data: (d) => d == null ? _picker() : _activeView(d),
        );
      },
    );
  }

  /// Page frame shared by every state: back button, title and the list of cards.
  Widget _shell(
    SessionDetail? detail,
    List<Widget> children, {
    String title = 'Workout',
    String? subtitle,
    bool canPop = true,
  }) {
    return PopScope(
      canPop: canPop,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && detail != null) _leave(detail);
      },
      child: Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppTheme.pagePadding,
              14,
              AppTheme.pagePadding,
              28,
            ),
            children: [
              _header(
                title,
                subtitle,
                detail == null ? _exit : () => _leave(detail),
              ),
              const SizedBox(height: AppTheme.gap),
              ...children,
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(String title, String? subtitle, VoidCallback onBack) {
    final p = context.pal;
    return Row(
      children: [
        GestureDetector(
          key: const Key('session-back'),
          behavior: HitTestBehavior.opaque,
          onTap: onBack,
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(AppTheme.radius),
            ),
            child: Icon(Icons.chevron_left, color: p.text, size: 26),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: p.text,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(subtitle, style: TextStyle(color: p.muted, fontSize: 15)),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ---- No workout running: choose how to start ----

  Widget _picker() {
    return PopScope(
      canPop: true,
      child: WorkoutBuilder(
        subtitle: '${dateText(todayDate())} · new workout',
        startLabel: 'Start workout',
        onBack: _exit,
        onStart:
            (req) => _run(() async {
              final id = await _service.startSessionWith(
                req.exercises,
                name: req.name,
                scheduleEntryId: req.scheduleEntryId,
                splitVersionId: req.splitVersionId,
                splitDayId: req.splitDayId,
                templateVersionId: req.templateVersionId,
              );
              if (req.note.trim().isNotEmpty) {
                await _service.setNotes(id, req.note);
              }
            }),
      ),
    );
  }

  // ---- Finished: summary ----

  Widget _finishedView(String sessionId) {
    final detail = ref.watch(sessionDetailProvider(sessionId)).valueOrNull;
    final names = _exerciseNames();
    final types = _exerciseTypes();
    final s = detail?.summary;
    return PopScope(
      canPop: true,
      child: Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppTheme.pagePadding,
              14,
              AppTheme.pagePadding,
              28,
            ),
            children: [
              _header(
                detail?.session.name ?? 'Workout',
                s == null
                    ? null
                    : 'Finished · ${_clock(s.durationSeconds ?? 0)}',
                _exit,
              ),
              const SizedBox(height: AppTheme.gap),
              TitledCard(
                title: 'Workout complete',
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: StatBlock(
                          _clock(s?.durationSeconds ?? 0),
                          'Duration',
                        ),
                      ),
                      Expanded(
                        child: StatBlock(
                          '${_kgText(s?.volumeKg ?? 0)} kg',
                          'Volume',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: StatBlock(
                          '${s?.exercisesDone ?? 0}',
                          'Exercises done',
                        ),
                      ),
                      Expanded(
                        child: StatBlock(
                          '${s?.workingSets ?? 0}',
                          'Working sets',
                        ),
                      ),
                      Expanded(
                        child: StatBlock('${s?.totalReps ?? 0}', 'Reps'),
                      ),
                    ],
                  ),
                ],
              ),
              if (detail != null) ...[
                const SizedBox(height: AppTheme.gap),
                TitledCard(
                  title: 'What you did',
                  children: [
                    RowList([
                      for (final e in detail.exercises)
                        RowItem(
                          title: names[e.exercise.exerciseId] ?? 'Exercise',
                          subtitle:
                              e.exercise.isSkipped
                                  ? 'Skipped${e.exercise.skipReason == null ? '' : ' · ${e.exercise.skipReason}'}'
                                  : _setsLine(e.sets, types[e.exercise.exerciseId] ?? ExerciseType.weighted),
                        ),
                    ]),
                  ],
                ),
              ],
              const SizedBox(height: AppTheme.gap),
              const MutedText(
                'Saved on this phone. It will sync when online. Personal records appear once the backend has processed the workout.',
              ),
              const SizedBox(height: AppTheme.gap),
              AppButton.primary('Done', height: 56, onPressed: _exit),
            ],
          ),
        ),
      ),
    );
  }

  Map<String, String> _exerciseNames() => {
    for (final e
        in ref.watch(exerciseLibraryProvider).valueOrNull ?? const <Exercise>[])
      e.id: e.name,
  };

  Map<String, ExerciseType> _exerciseTypes() => {
    for (final e
        in ref.watch(exerciseLibraryProvider).valueOrNull ?? const <Exercise>[])
      e.id: e.exerciseType,
  };

  static String _setsLine(List<LoggedSet> sets, ExerciseType type) {
    final working = [
      for (final s in sets)
        if (s.isWorking) s,
    ];
    if (working.isEmpty) {
      return sets.isEmpty ? 'No sets logged' : '${sets.length} warm-up sets';
    }
    return working
        .map((s) => setShort(s, type))
        .join(' · ');
  }

  // ---- A day picked on the Workout Calendar ----

  Widget _historicalBuild(WorkoutLogArgs args) {
    final detail = ref.watch(sessionDetailProvider(args.sessionId));
    return detail.when(
      skipLoadingOnReload: true,
      loading:
          () => const Scaffold(
            body: SafeArea(child: Center(child: CircularProgressIndicator())),
          ),
      error:
          (e, _) => _shell(null, [
            const MutedText('This workout could not be read from the phone.'),
          ]),
      data:
          (d) =>
              d == null
                  ? _shell(null, [
                    const MutedText('This workout is not on this phone.'),
                  ])
                  : _historicalView(d, args),
    );
  }

  Widget _historicalView(SessionDetail detail, WorkoutLogArgs args) {
    final session = detail.session;
    final names = _exerciseNames();
    final exercises = detail.exercises;
    _followPin(exercises);
    if (_exercise >= exercises.length) {
      _exercise = exercises.isEmpty ? 0 : exercises.length - 1;
    }
    final current = exercises.isEmpty ? null : exercises[_exercise];
    final editing = args.mode == WorkoutLogMode.edit;
    final day = dateText(args.selectedDate);
    if (exercises.isEmpty) {
      // Nothing in the workout yet: the same start page as today's workout, dated to the chosen day.
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) _leave(detail);
        },
        child: WorkoutBuilder(
          date: args.selectedDate,
          subtitle: '$day · ${editing ? 'editing' : 'new log'}',
          startLabel: 'Add to log',
          onBack: () => _leave(detail),
          onStart:
              (req) => _run(() async {
                await _service.addPlannedExercises(session.id, req.exercises);
                if (req.note.trim().isNotEmpty) {
                  await _service.setNotes(session.id, req.note);
                }
              }),
        ),
      );
    }
    final subtitle = 'Exercise ${_exercise + 1} of ${exercises.length} · $day';

    return _shell(
      detail,
      canPop: false,
      title: session.name ?? 'Workout',
      subtitle: subtitle,
      [
        if (current == null)
          _addExerciseCard(session, names, empty: true)
        else
          ..._exerciseSection(detail, current, names),
        const SizedBox(height: AppTheme.gap),
        if (current != null) _addExerciseCard(session, names),
        const SizedBox(height: AppTheme.gap),
        TitledCard(
          title: 'Workout note',
          children: [
            FieldBox(
              key: ValueKey('note-${session.id}'),
              initial: session.notes ?? '',
              hint: 'How did it feel?',
              onChanged: (v) => _workoutNote = v,
            ),
          ],
        ),
        const SizedBox(height: AppTheme.gap),
        TitledCard(
          title: editing ? 'Save changes' : 'Save workout',
          children: [
            AppButton.primary(
              editing ? 'Save changes' : 'Save workout',
              key: const Key('save-historical'),
              height: 54,
              onPressed: _busy ? null : () => _saveHistorical(detail),
            ),
            const SizedBox(height: 12),
            MutedText(
              'Saved against $day. Sets are saved as you confirm them.',
              size: 14.5,
            ),
          ],
        ),
      ],
    );
  }

  // ---- Active workout ----

  Widget _activeView(SessionDetail detail) {
    final session = detail.session;
    final names = _exerciseNames();
    final exercises = detail.exercises;
    _followPin(exercises);
    if (_exercise >= exercises.length) {
      _exercise = exercises.isEmpty ? 0 : exercises.length - 1;
    }
    final current = exercises.isEmpty ? null : exercises[_exercise];
    if (!_liveClosed && !_historical) {
      _liveSessionId = session.id;
      if (!_liveStarted) {
        _liveStarted = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => _restoreLive(detail));
      }
      final id = current?.exercise.id;
      if (_liveReady && id != null && id != _savedExerciseId) {
        _savedExerciseId = id;
        _persistSafe(_live.setCurrentExercise(session.id, id));
      }
    }
    _endOrphanPause(session);
    // A Finish from the notification that arrived before this screen had the workout: show its confirmation now.
    if (!_historical && WorkoutScreenRegistry.takePendingFinish()) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_busy) _finish(detail);
      });
    }
    final paused = _pausedAt != null;

    final subtitle =
        exercises.isEmpty
            ? '${_clock(_elapsed(session))}${paused ? ' · paused' : ''}'
            : 'Exercise ${_exercise + 1} of ${exercises.length} · ${_clock(_elapsed(session))}${paused ? ' · paused' : ''}';

    return _shell(
      detail,
      canPop: false,
      title: session.name ?? 'Workout',
      subtitle: subtitle,
      [
        if (current == null)
          _addExerciseCard(session, names, empty: true)
        else
          ..._exerciseSection(detail, current, names),
        const SizedBox(height: AppTheme.gap),
        if (current != null) _addExerciseCard(session, names),
        const SizedBox(height: AppTheme.gap),
        TitledCard(
          title: 'Workout note',
          children: [
            FieldBox(
              key: ValueKey('note-${session.id}'),
              initial: session.notes ?? '',
              hint: 'How did it feel?',
              onChanged: (v) => _workoutNote = v,
            ),
            const SizedBox(height: 10),
            AppButton(
              'Save note',
              onPressed: _busy ? null : () => _saveNote(session.id),
            ),
          ],
        ),
        const SizedBox(height: AppTheme.gap),
        TitledCard(
          title: 'Pause or finish',
          children: [
            AppButton(
              paused ? 'Resume workout' : 'Pause workout',
              onPressed:
                  _busy
                      ? null
                      : () => _run(
                        () => paused ? _resume(session) : _pause(session),
                      ),
            ),
            const SizedBox(height: 12),
            AppButton.primary(
              'Finish workout',
              height: 54,
              onPressed: _busy ? null : () => _finish(detail),
            ),
            const SizedBox(height: 12),
            const MutedText(
              'Sets are saved as you confirm them. Pausing stops the clock. Leaving the screen ends the pause; if the app is closed while paused, the pause is kept.',
              size: 14.5,
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _exerciseSection(
    SessionDetail detail,
    SessionExerciseDetail current,
    Map<String, String> names,
  ) {
    final p = context.pal;
    final exercises = detail.exercises;
    final session = detail.session;
    final ex = current.exercise;
    final name = names[ex.exerciseId] ?? 'Exercise';
    final library =
        ref.watch(exerciseLibraryProvider).valueOrNull ?? const <Exercise>[];
    final info =
        [
          for (final e in library)
            if (e.id == ex.exerciseId) e,
        ].firstOrNull;
    final previous =
        ref
            .watch(
              previousPerformanceProvider((
                exerciseId: ex.exerciseId,
                beforeSessionId: session.id,
              )),
            )
            .valueOrNull;

    final prescription = ex.prescription;
    final target =
        prescription == null ? null : _prescriptionText(prescription);
    final restSeconds =
        (prescription?['rest_s'] as num?)?.toInt() ??
        ref.watch(appPrefsProvider).restSeconds;
    final prevWorking = previous?.workingSets ?? const <LoggedSet>[];
    final type = info?.exerciseType ?? ExerciseType.weighted;

    final working = [
      for (final s in current.sets)
        if (s.isWorking) s,
    ];
    final warm = [
      for (final s in current.sets)
        if (!s.isWorking) s,
    ];
    final nextNumber = _warmup ? warm.length + 1 : working.length + 1;
    final prevForNext =
        !_warmup && nextNumber <= prevWorking.length
            ? prevWorking[nextNumber - 1]
            : null;
    final prefillKg =
        !type.usesLoad || prevForNext?.weightKg == null
            ? null
            : _kgText(prevForNext!.weightKg!);
    final draftKey = ValueKey(
      'draft-${ex.id}-${current.sets.length}-$_setKey-$_warmup',
    );
    final nextName =
        _exercise + 1 < exercises.length
            ? names[exercises[_exercise + 1].exercise.exerciseId] ?? 'Next'
            : null;

    final rows = <Widget>[
      for (final s in [...warm, ...working])
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _DoneSetRow(
            label:
                s.isWorking
                    ? 'Working set ${s.setNumber}'
                    : 'Warm-up ${s.setNumber}',
            number: s.isWorking ? '${s.setNumber}' : 'W',
            text: '${setText(s, type)}${s.rir == null ? '' : ' · RIR ${s.rir}'}',
            onRemove: _busy ? null : () => _run(() => _service.deleteSet(s.id)),
            onEdit: _historical && !_busy ? () => _editSet(s, type) : null,
          ),
        ),
    ];

    return [
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              style: TextStyle(
                color: p.text,
                fontSize: 21,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              [
                if (target != null) target,
                'rest $restSeconds s',
                if (ex.isSkipped) 'skipped',
              ].join(' · '),
              style: TextStyle(color: p.muted, fontSize: 14.5),
            ),
            const SizedBox(height: 14),
            if (ex.isSkipped) ...[
              const MutedText(
                'This exercise is marked skipped. Log a set or restore it.',
              ),
              const SizedBox(height: 10),
              AppButton(
                'Restore exercise',
                onPressed:
                    _busy
                        ? null
                        : () => _run(() => _service.restoreExercise(ex.id)),
              ),
              const SizedBox(height: 14),
            ],
            ...rows,
            _DraftRow(
              key: draftKey,
              label:
                  _warmup
                      ? 'Warm-up $nextNumber · now'
                      : 'Working set $nextNumber · now',
              number: _warmup ? 'W' : '$nextNumber',
              previous:
                  prevForNext == null
                      ? 'No previous data'
                      : 'Previous ${setText(prevForNext, type)}',
              type: type,
              kg: _kg ?? prefillKg ?? '',
              reps: _reps,
              autofocusReps: _refocusReps,
              onKg: (v) {
                _kg = v;
                _draftChanged();
              },
              onReps: (v) {
                _reps = v;
                _draftChanged();
              },
              onConfirm:
                  _busy
                      ? null
                      : () => _confirmSet(
                        current,
                        restSeconds: restSeconds,
                        type: type,
                        prefillKg: prefillKg,
                      ),
            ),
            const SizedBox(height: 12),
            PillTabs(
              labels: const ['Working', 'Warm-up'],
              index: _warmup ? 1 : 0,
              onChanged:
                  (i) => setState(() {
                    _warmup = i == 1;
                    _resetDraft();
                  }),
            ),
          ],
        ),
      ),
      if (_restLeft > 0) ...[
        const SizedBox(height: AppTheme.gap),
        AppCard(
          color: p.tile,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Rest', style: TextStyle(color: p.muted, fontSize: 15)),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _mmss(_restLeft),
                      style: TextStyle(
                        color: p.text,
                        fontSize: 40,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => _addRest(15),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Text(
                        '+15 s',
                        style: TextStyle(
                          color: p.text,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  GestureDetector(
                    onTap: _skipRest,
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Text(
                        'Skip',
                        style: TextStyle(
                          color: p.text,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: AppTheme.gap),
      ButtonPair(
        AppButton(
          '‹ Prev',
          onPressed: _exercise > 0 ? () => _goTo(_exercise - 1) : null,
        ),
        AppButton.primary(
          nextName == null ? 'Last exercise' : 'Next: $nextName ›',
          onPressed: nextName == null ? null : () => _goTo(_exercise + 1),
        ),
      ),
      const SizedBox(height: 4),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          LinkText(
            ex.isSkipped ? 'Exercise skipped' : 'Skip exercise',
            onTap: ex.isSkipped ? () {} : () => _skip(ex),
          ),
          LinkText(
            'Remove exercise',
            color: p.red,
            onTap: () => _removeExercise(ex),
          ),
        ],
      ),
      if (exercises.length > 1) ...[
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            LinkText(
              'Do this later',
              key: const Key('do-later'),
              onTap: _busy || _exercise + 1 >= exercises.length ? null : () => _doLater(detail.session, exercises),
            ),
            LinkText(
              'Change order',
              key: const Key('change-order'),
              onTap: () => _openOrder(detail.session),
            ),
          ],
        ),
      ],
      const SizedBox(height: 4),
      const GroupLabel('Session tools'),
      const SizedBox(height: AppTheme.gap),
      TitledCard(
        title: 'Workout progress',
        children: [
          MeterBar(value: _progress(exercises)),
          const SizedBox(height: 12),
          MutedText(
            '${exercises.where((e) => e.sets.isNotEmpty || e.exercise.isSkipped).length} of ${exercises.length} exercises started · '
            '${detail.summary.workingSets} working sets · ${_kgText(detail.summary.volumeKg)} kg',
            size: 15,
          ),
        ],
      ),
      const SizedBox(height: AppTheme.gap),
      TitledCard(
        title: 'Set details',
        children: [
          const FieldLabel('RIR (reps in reserve) for the next working set'),
          PillTabs(
            labels: const ['–', '0', '1', '2', '3', '4+'],
            index: _rir == null ? 0 : (_rir! + 1).clamp(1, 5),
            onChanged:
                (i) =>
                    setState(() => _rir = i == 0 ? null : (i == 5 ? 4 : i - 1)),
          ),
          const SizedBox(height: 12),
          const FieldLabel('RPE (optional)'),
          PillTabs(
            labels: const ['–', '6', '7', '8', '9', '10'],
            index: _rpe == null ? 0 : (_rpe! - 5).round().clamp(1, 5),
            onChanged:
                (i) =>
                    setState(() => _rpe = i == 0 ? null : (i + 5).toDouble()),
          ),
        ],
      ),
      if (info?.notes != null && info!.notes!.trim().isNotEmpty) ...[
        const SizedBox(height: AppTheme.gap),
        TitledCard(
          title: 'Instructions',
          children: [MutedText(info.notes!, size: 15)],
        ),
      ],
    ];
  }

  double _progress(List<SessionExerciseDetail> exercises) {
    if (exercises.isEmpty) return 0;
    final started =
        exercises
            .where((e) => e.sets.isNotEmpty || e.exercise.isSkipped)
            .length;
    return started / exercises.length;
  }

  static String? _prescriptionText(Map<String, dynamic> p) {
    final sets = (p['target_sets'] as num?)?.toInt();
    final min = (p['rep_min'] as num?)?.toInt();
    final max = (p['rep_max'] as num?)?.toInt();
    if (sets == null) return null;
    if (min == null) return '$sets sets';
    return max == null || max == min ? '$sets × $min' : '$sets × $min–$max';
  }

  void _followPin(List<SessionExerciseDetail> exercises) {
    final id = _pinId;
    if (id == null) return;
    final i = exercises.indexWhere((e) => e.exercise.id == id);
    if (i >= 0) _exercise = i;
  }

  void _goTo(int index) {
    final hadRest = _restEnd != null;
    setState(() {
      _pinId = null;
      _exercise = index;
      _restEnd = null;
      _resetDraft();
    });
    if (hadRest) {
      _cancelRestAlarm();
      _persistRest();
    }
  }

  Future<void> _skip(SessionExercise ex) async {
    await _run(() => _service.skipExercise(ex.id, reason: 'Skipped'));
  }

  Future<void> _removeExercise(SessionExercise ex) async {
    final choice = await _ask(
      title: 'Remove this exercise?',
      body: 'Any sets logged for it are removed too.',
      choices: const [
        ('Keep it', 'keep', ButtonKind.tonal),
        ('Remove', 'remove', ButtonKind.danger),
      ],
    );
    if (!mounted || choice != 'remove') return;
    await _run(() => _service.removeExercise(ex.id));
    if (mounted && _exercise > 0) {
      setState(() {
        _pinId = null;
        _exercise--;
      });
    }
  }

  Widget _addExerciseCard(
    WorkoutSession session,
    Map<String, String> names, {
    bool empty = false,
  }) {
    return TitledCard(
      title: empty ? 'Add your first exercise' : 'Add exercise',
      children: [
        if (!empty) ...[
          PillTabs(
            labels: const ['Before this', 'After this', 'At start', 'At end'],
            index: _insertMode,
            container: true,
            onChanged: (i) => setState(() => _insertMode = i),
          ),
          const SizedBox(height: 10),
        ],
        AppButton(
          'Search exercises',
          key: const Key('open-picker-session'),
          onPressed: _busy ? null : () => _addMore(session),
        ),
      ],
    );
  }

  /// Opens the exercise picker and adds what was chosen to the end of this workout. Exercises already in the workout
  /// are not removed here (use Remove exercise on its page).
  Future<void> _addMore(WorkoutSession session) async {
    final have = [
      for (final e
          in ref
                  .read(sessionDetailProvider(session.id))
                  .valueOrNull
                  ?.exercises ??
              const <SessionExerciseDetail>[])
        e.exercise.exerciseId,
    ];
    final result = await pickExercises(context, selected: have);
    if (result == null || !mounted) return;
    final added = [
      for (final id in result)
        if (!have.contains(id)) id,
    ];
    if (added.isEmpty) return;
    // Where to put them, relative to the exercise that is open now. Nothing else about the workout changes.
    final list = ref.read(sessionDetailProvider(session.id)).valueOrNull?.exercises ?? const <SessionExerciseDetail>[];
    final open = list.isEmpty ? null : list[_exercise.clamp(0, list.length - 1)].exercise.id;
    await _run(() async {
      final ids = await _service.addExercisesAt(
        session.id,
        added,
        after: _insertMode == 1 ? open : null,
        before: _insertMode == 0 ? open : null,
        start: _insertMode == 2,
      );
      if (!mounted) return;
      if (_insertMode == 0 && ids.isNotEmpty) {
        // "Before this one" means do it now: open the first new exercise.
        _goTo(_exercise);
        setState(() => _pinId = ids.first);
      } else {
        // Anything else leaves the person where they are, whatever the numbering did.
        setState(() => _pinId = open);
      }
    });
  }

  /// Moves the open exercise behind the next one (a machine is taken): one change to one record, then the next
  /// exercise opens. Sets, status and timers of both are untouched.
  Future<void> _doLater(WorkoutSession session, List<SessionExerciseDetail> exercises) async {
    final mine = exercises[_exercise].exercise.id;
    final next = exercises[_exercise + 1].exercise.id;
    await _run(() async {
      await _service.moveExercise(session.id, mine, _exercise + 1);
      if (!mounted) return;
      _goTo(_exercise);
      setState(() => _pinId = next);
    });
  }

  /// Lists the exercises to drag into a new order. Everything here is for this workout only; saving the order to the
  /// template is its own button.
  Future<void> _openOrder(WorkoutSession session) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.pal.card,
      builder: (ctx) => Consumer(
        builder: (ctx, ref, _) {
          final p = ctx.pal;
          final list = ref.watch(sessionDetailProvider(session.id)).valueOrNull?.exercises ?? const <SessionExerciseDetail>[];
          final names = {
            for (final e in ref.watch(exerciseLibraryProvider).valueOrNull ?? const <Exercise>[]) e.id: e.name,
          };
          final open = list.isEmpty ? null : list[_exercise.clamp(0, list.length - 1)].exercise.id;
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Exercise order', style: TextStyle(color: p.text, fontSize: 17, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text(
                      'Hold and drag. This changes this workout only; your sets and timers stay as they are.',
                      style: TextStyle(color: p.muted, fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    Flexible(
                      child: ReorderableListView.builder(
                        key: const Key('order-list'),
                        shrinkWrap: true,
                        buildDefaultDragHandles: false,
                        itemCount: list.length,
                        onReorder: (from, to) async {
                          if (to > from) to -= 1;
                          if (to == from) return;
                          setState(() => _pinId = open);
                          try {
                            await _service.moveExercise(session.id, list[from].exercise.id, to);
                          } catch (e) {
                            if (mounted) _toast('$e');
                          }
                        },
                        itemBuilder: (_, i) {
                          final e = list[i];
                          final sets = e.sets.where((s) => s.completed).length;
                          return ListTile(
                            key: ValueKey(e.exercise.id),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              '${i + 1}. ${names[e.exercise.exerciseId] ?? 'Exercise'}',
                              style: TextStyle(color: p.text, fontWeight: e.exercise.id == open ? FontWeight.w800 : FontWeight.w600),
                            ),
                            subtitle: Text(
                              e.exercise.isSkipped ? 'Skipped' : (sets == 0 ? 'Not started' : '$sets sets logged'),
                              style: TextStyle(color: p.muted, fontSize: 12),
                            ),
                            trailing: ReorderableDragStartListener(
                              index: i,
                              child: Padding(padding: const EdgeInsets.all(8), child: Icon(Icons.drag_handle, color: p.muted)),
                            ),
                          );
                        },
                      ),
                    ),
                    if (session.templateVersionId != null) ...[
                      const SizedBox(height: 8),
                      AppButton(
                        'Save this order to the template',
                        key: const Key('save-order-template'),
                        kind: ButtonKind.tonal,
                        onPressed: () => _saveToTemplate(ctx, session),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _saveToTemplate(BuildContext sheet, WorkoutSession session) async {
    final choice = await _ask(
      title: 'Update the template?',
      body:
          'The template gets a new version with these exercises in this order. Workouts you already did keep the version they used. Leave it as it is to change this workout only.',
      choices: const [
        ('This workout only', 'no', ButtonKind.tonal),
        ('Update template', 'yes', ButtonKind.primary),
      ],
    );
    if (choice != 'yes' || !mounted) return;
    try {
      await ref.read(trainingManagementServiceProvider).saveSessionToTemplate(session.id);
      if (!mounted) return;
      if (sheet.mounted) Navigator.of(sheet).pop();
      _toast('Template updated.');
    } catch (e) {
      if (mounted) _toast('$e');
    }
  }
}

class _DoneSetRow extends StatelessWidget {
  const _DoneSetRow({
    required this.label,
    required this.number,
    required this.text,
    this.onRemove,
    this.onEdit,
  });

  final String label;
  final String number;
  final String text;
  final VoidCallback? onRemove;

  /// Tapping the row edits the set (only offered for a workout opened from the Workout Calendar).
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return GestureDetector(
      key: onEdit == null ? null : Key('edit-set-$number-$label'),
      behavior: HitTestBehavior.opaque,
      onTap: onEdit,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: p.tile,
          borderRadius: BorderRadius.circular(AppTheme.radius + 2),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: p.greenFill,
                shape: BoxShape.circle,
              ),
              child: Text(
                number,
                style: TextStyle(
                  color: p.green,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: p.text,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(text, style: TextStyle(color: p.muted, fontSize: 14)),
                ],
              ),
            ),
            GestureDetector(
              key: Key('remove-set-$number-$label'),
              onTap: onRemove,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(Icons.close, size: 20, color: p.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Weight and reps of one logged set, for correcting it.
class _EditSetDialog extends StatefulWidget {
  const _EditSetDialog({required this.type, required this.kg, required this.reps});

  final ExerciseType type;
  final String kg;
  final String reps;

  @override
  State<_EditSetDialog> createState() => _EditSetDialogState();
}

class _EditSetDialogState extends State<_EditSetDialog> {
  late String _kg = widget.kg;
  late String _reps = widget.reps;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Dialog(
      backgroundColor: p.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.cardPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Edit set',
              style: TextStyle(
                color: p.text,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                if (widget.type.usesLoad) ...[
                  Expanded(
                    child: FieldBox(
                      fieldKey: const Key('edit-kg-field'),
                      initial: _kg,
                      hint: widget.type.loadHint,
                      keyboard: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (v) => _kg = v,
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: FieldBox(
                    fieldKey: const Key('edit-reps-field'),
                    initial: _reps,
                    hint: widget.type.usesDuration ? 'time, like 1:30' : 'reps',
                    keyboard:
                        widget.type.usesDuration
                            ? TextInputType.datetime
                            : TextInputType.number,
                    onChanged: (v) => _reps = v,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    'Cancel',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AppButton.primary(
                    'Save',
                    key: const Key('edit-set-save'),
                    onPressed: () => Navigator.of(context).pop((_kg, _reps)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DraftRow extends StatelessWidget {
  const _DraftRow({
    super.key,
    required this.label,
    required this.number,
    required this.previous,
    required this.kg,
    required this.reps,
    this.type = ExerciseType.weighted,
    this.autofocusReps = false,
    required this.onKg,
    required this.onReps,
    required this.onConfirm,
  });

  final String label;
  final String number;
  final String previous;
  final String kg;
  final String reps;
  final ExerciseType type;
  final bool autofocusReps;
  final ValueChanged<String> onKg;
  final ValueChanged<String> onReps;
  final VoidCallback? onConfirm;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.bg.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(AppTheme.radius + 2),
        border: Border.all(color: p.primary, width: 1.6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p.primary,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  number,
                  style: TextStyle(
                    color: p.onPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        color: p.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      previous,
                      style: TextStyle(color: p.muted, fontSize: 14),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (type.usesLoad) ...[
                Expanded(
                  child: FieldBox(
                    fieldKey: const Key('kg-field'),
                    initial: kg,
                    hint: type.loadHint,
                    keyboard: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: onKg,
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: FieldBox(
                  fieldKey: Key(type.usesDuration ? 'duration-field' : 'reps-field'),
                  autofocus: autofocusReps,
                  initial: reps,
                  hint: type.usesDuration ? 'time, like 1:30' : 'reps',
                  keyboard:
                      type.usesDuration
                          ? TextInputType.datetime
                          : TextInputType.number,
                  onChanged: onReps,
                ),
              ),
              const SizedBox(width: 10),
              GestureDetector(
                key: const Key('confirm-set'),
                onTap: onConfirm,
                child: Container(
                  width: 64,
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: p.primary,
                    borderRadius: BorderRadius.circular(AppTheme.radius),
                  ),
                  child: Icon(Icons.check, size: 26, color: p.onPrimary),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
