import 'dart:typed_data';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/intelligence/engine/common/artifact_integrity.dart';
import 'package:shaktikram/features/intelligence/engine/common/canonical_json.dart';
import 'package:shaktikram/features/intelligence/engine/common/causal_window.dart';
import 'package:shaktikram/features/intelligence/engine/common/local_date.dart';
import 'package:shaktikram/features/intelligence/engine/common/normalized_inputs.dart';

class _Item implements Observed {
  _Item(this.name, String date, [this.at]) : date = LocalDate.parse(date);
  final String name;
  final LocalDate date;
  final DateTime? at;
  @override
  ObservationStamp get observation => ObservationStamp(localDate: date, occurredAtUtc: at);
}

void main() {
  group('causal filtering', () {
    final asOf = AsOf(instantUtc: DateTime.utc(2026, 12, 10, 12), localDate: LocalDate.parse('2026-12-10'));
    final items = [
      _Item('old', '2026-12-01'),
      _Item('sameDayNoTime', '2026-12-10'),
      _Item('sameDayEarlier', '2026-12-10', DateTime.utc(2026, 12, 10, 6)),
      _Item('sameDayLater', '2026-12-10', DateTime.utc(2026, 12, 10, 18)),
      _Item('future', '2026-12-11'),
    ];
    List<String> names(DayResolutionPolicy p, {HistoryWindow? w}) =>
        causalFilter(items, asOf: asOf, dayResolutionPolicy: p, window: w).map((e) => e.name).toList();

    test('instant-resolution records ignore the day policy', () {
      expect(names(const PriorDaysOnlyPolicy()), ['old', 'sameDayEarlier']);
      expect(names(const ThroughAsOfDatePolicy()), ['old', 'sameDayNoTime', 'sameDayEarlier']);
    });
    test('omitting day policy defaults to prior-days-only', () {
      expect(causalFilter(items, asOf: asOf).map((e) => e.name).toList(), ['old', 'sameDayEarlier']);
    });
    test('timestamp equal to as-of is eligible', () {
      final exact = _Item('exact', '2026-12-10', DateTime.utc(2026, 12, 10, 12));
      expect(causalFilter([exact], asOf: asOf).length, 1);
    });
    test('historical check-ins require a completed local day even with an inclusive policy', () {
      final yesterday = CheckinInput(localDate: asOf.localDate.addDays(-1));
      final today = CheckinInput(localDate: asOf.localDate);
      final tomorrow = CheckinInput(localDate: asOf.localDate.addDays(1));
      final now = CheckinInput(localDate: asOf.localDate, occurredAtUtc: asOf.instantUtc, tzOffsetMinutes: 330);
      expect(causalFilter([yesterday, today, tomorrow, now], asOf: asOf,
          dayResolutionPolicy: const ThroughAsOfDatePolicy()), [yesterday, now]);
    });
    test('window is inclusive on both ends', () {
      final w = HistoryWindow.endingAt(LocalDate.parse('2026-12-10'), inclusiveDays: 10);
      expect(w.start.toString(), '2026-12-01');
      expect(names(const ThroughAsOfDatePolicy(), w: w), ['old', 'sameDayNoTime', 'sameDayEarlier']);
      final narrow = HistoryWindow.endingAt(LocalDate.parse('2026-12-10'), inclusiveDays: 9);
      expect(names(const ThroughAsOfDatePolicy(), w: narrow), ['sameDayNoTime', 'sameDayEarlier']);
    });
  });

  group('selectProfileVersion', () {
    final v1 = ProfileInput(
      versionId: 'pv_01',
      effectiveFromUtc: DateTime.utc(2026, 9, 1),
      effectiveToUtc: DateTime.utc(2026, 12, 9, 9, 59, 13),
      heightCm: 172,
    );
    final v2 = ProfileInput(versionId: 'pv_02', effectiveFromUtc: DateTime.utc(2026, 12, 9, 9, 59, 13), heightCm: 174);
    test('uses the version in force at the instant, never a later one', () {
      expect(selectProfileVersion([v1, v2], DateTime.utc(2026, 11, 1))!.versionId, 'pv_01');
      expect(selectProfileVersion([v2, v1], DateTime.utc(2026, 12, 9, 9, 59, 13))!.versionId, 'pv_02');
      expect(selectProfileVersion([v1, v2], DateTime.utc(2026, 8, 1)), isNull);
    });
    test('selectProfileVersionForDay uses 00:00 local start of day', () {
      final d1 = ProfileInput(
        versionId: 'a',
        effectiveFromUtc: DateTime.utc(2026, 9, 1),
        effectiveToUtc: DateTime.utc(2026, 12, 9, 10),
        dateOfBirth: LocalDate.parse('2004-12-20'),
      );
      final d2 = ProfileInput(
        versionId: 'b',
        effectiveFromUtc: DateTime.utc(2026, 12, 9, 10),
        dateOfBirth: LocalDate.parse('2005-12-20'),
      );
      final none = ProfileInput(versionId: 'c', effectiveFromUtc: DateTime.utc(2026, 1, 1));
      expect(selectProfileVersionForDay([d1, d2], LocalDate.parse('2026-12-09'), tzOffsetMinutes: 330)!.versionId, 'a');
      expect(selectProfileVersionForDay([d1, d2], LocalDate.parse('2026-12-10'), tzOffsetMinutes: 330)!.versionId, 'b');
      expect(d1.ageOn(LocalDate.parse('2026-12-09')), 21);
      expect(d2.ageOn(LocalDate.parse('2026-12-10')), 20);
      expect(none.ageOn(LocalDate.parse('2026-12-10')), isNull);
    });
    test('overlap resolves deterministically to latest start, then greater version id', () {
      final x = ProfileInput(versionId: 'x', effectiveFromUtc: DateTime.utc(2026, 1, 1));
      final y = ProfileInput(versionId: 'y', effectiveFromUtc: DateTime.utc(2026, 1, 1));
      expect(selectProfileVersion([x, y], DateTime.utc(2026, 2, 1))!.versionId, 'y');
      expect(selectProfileVersion([y, x], DateTime.utc(2026, 2, 1))!.versionId, 'y');
    });
  });

  group('exercise type', () {
    test('legacy default is not a confirmation', () {
      const e = ExerciseInput(exerciseId: 'x', typeConfirmed: false, declaredType: ExerciseKind.weighted);
      expect(e.effectiveType, ExerciseKind.unknown);
      const c = ExerciseInput(exerciseId: 'x', typeConfirmed: true, declaredType: ExerciseKind.weighted);
      expect(c.effectiveType, ExerciseKind.weighted);
    });
  });

  group('canonical JSON and inputs hash', () {
    String h(Object? inputs, {String mv = '1', String cv = 'c'}) =>
        computeInputsHash(methodId: 'm', methodVersion: mv, configVersion: cv, inputs: inputs);

    test('map key order does not matter; list order does', () {
      expect(h({'a': 1, 'b': 2}), h({'b': 2, 'a': 1}));
      expect(h([1, 2]), isNot(h([2, 1])));
    });
    test('hash is stable and 64 hex characters', () {
      expect(h({'a': 1}), h({'a': 1}));
      expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(h({'a': 1})), isTrue);
    });
    test('method or config version change changes the hash', () {
      expect(h({'a': 1}), isNot(h({'a': 1}, mv: '2')));
      expect(h({'a': 1}), isNot(h({'a': 1}, cv: 'd')));
    });
    test('integral doubles equal ints; null differs from zero', () {
      expect(h({'a': 1.0}), h({'a': 1}));
      expect(h(1000000000000000.0), h(1000000000000000));
      expect(h({'a': null}), isNot(h({'a': 0})));
    });
    test('non-finite numbers are rejected', () {
      expect(() => h({'a': double.nan}), throwsArgumentError);
      expect(() => h({'a': double.infinity}), throwsArgumentError);
    });
  });

  group('artifact integrity', () {
    final abc = Uint8List.fromList(utf8.encode('abc'));
    const abcSha = 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';

    test('correct checksum passes (case-insensitive)', () {
      expect(verifyArtifactBytes(abc, abcSha).ok, isTrue);
      expect(verifyArtifactBytes(abc, abcSha.toUpperCase()).ok, isTrue);
    });
    test('wrong checksum is an explicit mismatch', () {
      final c = verifyArtifactBytes(abc, '0' * 64);
      expect(c.ok, isFalse);
      expect(c.failure, ArtifactFailure.checksumMismatch);
      expect(c.failure!.reasonCode, 'ARTIFACT_CHECKSUM_MISMATCH');
      expect(c.failure!.registeredReasonCode, 'ARTIFACT_CHECKSUM_MISMATCH');
      expect(c.failure!.registeredReasonCodes, ['ARTIFACT_CHECKSUM_MISMATCH']);
      expect(c.failure!.diagnosticCode, 'artifact_checksum_mismatch');
      expect(c.failure!.dataSufficiency, {'artifact_diagnostic': 'artifact_checksum_mismatch'});
      expect(ArtifactFailure.malformed.registeredReasonCode, isNull);
      expect(ArtifactFailure.malformed.registeredReasonCodes, isEmpty);
      expect(ArtifactFailure.malformed.diagnosticCode, 'artifact_malformed');
      expect(ArtifactFailure.malformed.dataSufficiency, {'artifact_diagnostic': 'artifact_malformed'});
    });
    test('malformed expected hash and empty bytes fail', () {
      expect(verifyArtifactBytes(abc, 'xyz').failure, ArtifactFailure.invalidExpectedHash);
      expect(verifyArtifactBytes(Uint8List(0), abcSha).ok, isFalse);
    });
    test('JSON artifact: decodes after a good checksum, fails on malformed content', () {
      Uint8List b(String s) => Uint8List.fromList(utf8.encode(s));
      String sha(Uint8List x) => sha256Hex(x);
      final good = b('{"a":{"b":2.5}}');
      final r = verifyAndDecodeJsonArtifact(good, expectedSha256: sha(good));
      expect(r.ok, isTrue);
      final bad = b('{oops');
      final rb = verifyAndDecodeJsonArtifact(bad, expectedSha256: sha(bad));
      expect(rb.ok, isFalse);
      expect(rb.check.failure!.reasonCode, isNull);
      expect(rb.check.failure, ArtifactFailure.malformed);
      final arr = b('[1]');
      expect(verifyAndDecodeJsonArtifact(arr, expectedSha256: sha(arr)).ok, isFalse);
    });
    test('non-finite and missing numeric values are rejected', () {
      expect(requireFiniteNumberAt({'a': {'b': 2.5}}, ['a', 'b']).value, 2.5);
      expect(requireFiniteNumberAt({'a': {'b': double.infinity}}, ['a', 'b']).failure, ArtifactFailure.nonFiniteValue);
      expect(requireFiniteNumberAt({'a': {}}, ['a', 'b']).failure, ArtifactFailure.missingValue);
    });
  });
}
