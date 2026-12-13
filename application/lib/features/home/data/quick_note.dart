import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/sync/change_writer.dart';
import '../../training/data/training_models.dart';
import '../../training/data/training_providers.dart';
import '../../training/data/training_repository.dart';

/// The tags offered under Quick note.
const List<String> kQuickTags = ['Felt strong', 'PR energy', 'Tight / sore', 'Low sleep', 'Deload / easy'];

/// How long the written part of a note may be.
const int kQuickNoteLimit = 140;

/// A note as stored: an optional first line `Tags: a, b` followed by the text. The workout's own note field holds it,
/// so the Workout Calendar shows it without any change to the data model.
class QuickNoteText {
  const QuickNoteText(this.tags, this.body);
  final List<String> tags;
  final String body;
}

QuickNoteText parseQuickNote(String? stored) {
  final text = (stored ?? '').trim();
  if (!text.startsWith('Tags: ')) return QuickNoteText(const [], text);
  final lines = text.split('\n');
  final tags = [
    for (final t in lines.first.substring(6).split(','))
      if (t.trim().isNotEmpty) t.trim(),
  ];
  return QuickNoteText(tags, lines.skip(1).join('\n').trim());
}

/// The text to store, or null when there is nothing to keep (a cleared note).
String? composeQuickNote(Iterable<String> tags, String body) {
  final list = tags.toList();
  final text = body.trim();
  if (list.isEmpty && text.isEmpty) return null;
  return [if (list.isNotEmpty) 'Tags: ${list.join(', ')}', if (text.isNotEmpty) text].join('\n');
}

enum NoteTargetKind { session, entry, none }

/// Where the note for a day lives.
class NoteTarget {
  const NoteTarget(this.kind, {this.id, this.label, this.stored, this.canCreate = false});

  final NoteTargetKind kind;
  final String? id;

  /// The workout it belongs to ("Back + Abs"), when there is one.
  final String? label;

  /// What is stored there now.
  final String? stored;

  /// With no session or schedule entry on the day: a new entry can be made (today and later only).
  final bool canCreate;

  bool get canSave => kind != NoteTargetKind.none || canCreate;
}

class QuickNoteService {
  QuickNoteService({required this.writer, required this.repository});
  final ChangeWriter writer;
  final TrainingRepository repository;

  /// The finished workout of the day when there is one (one with logged sets first), else a running one, else the
  /// day's schedule entry, else nothing.
  Future<NoteTarget> resolve(String date, {String today = ''}) async {
    final days = await repository.splitDayLabels();
    final finished = await repository.finishedSessions();
    final ofDay = [for (final f in finished) if (f.session.localDate == date) f];
    ofDay.sort((a, b) => (b.counted ? 1 : 0).compareTo(a.counted ? 1 : 0));
    final active = await repository.activeSession();
    final entry = await repository.scheduleFor(date);
    String? labelFor(WorkoutSession? s) {
      if (s?.name != null && s!.name!.isNotEmpty) return s.name;
      final dayId = s?.splitDayId ?? entry?.splitDayId;
      return dayId == null ? null : days[dayId];
    }

    if (ofDay.isNotEmpty) {
      final s = ofDay.first.session;
      return NoteTarget(NoteTargetKind.session, id: s.id, label: labelFor(s), stored: s.notes);
    }
    if (active != null && active.localDate == date) {
      return NoteTarget(NoteTargetKind.session, id: active.id, label: labelFor(active), stored: active.notes);
    }
    if (entry != null) {
      return NoteTarget(
        NoteTargetKind.entry,
        id: entry.id,
        label: entry.isRestDay ? 'Rest day' : labelFor(null),
        stored: entry.notes,
      );
    }
    return NoteTarget(NoteTargetKind.none, canCreate: today.isNotEmpty && date.compareTo(today) >= 0);
  }

  /// Saves the note for [date]. Returns false when there is nowhere to put it (a past day with no workout).
  Future<bool> save(String date, NoteTarget target, String? text, {String today = ''}) async {
    switch (target.kind) {
      case NoteTargetKind.session:
        await writer.upsert('workout_sessions', {'notes': text}, id: target.id);
        return true;
      case NoteTargetKind.entry:
        await writer.upsert('schedule_entries', {'notes': text}, id: target.id);
        return true;
      case NoteTargetKind.none:
        if (!target.canCreate || text == null) return target.canCreate;
        await writer.upsert('schedule_entries', {
          'local_date': date,
          'is_rest_day': false,
          'status': 'planned',
          'notes': text,
        });
        return true;
    }
  }
}

final quickNoteServiceProvider = Provider<QuickNoteService>(
  (ref) => QuickNoteService(writer: ref.read(changeWriterProvider), repository: ref.read(trainingRepositoryProvider)),
);
