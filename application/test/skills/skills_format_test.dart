import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/skills/engine/skills_engine.dart';
import 'package:shaktikram/features/skills/presentation/skills_format.dart';

StageResult _stage(String status, String basis) =>
    StageResult(key: 's', status: status, basis: basis, checkpoints: <CheckpointResult>[]);

void main() {
  test('humanize turns keys into labels', () {
    expect(humanize('hanging_leg_raise'), 'Hanging leg raise');
  });

  test('stage tones keep verified, self-confirmed and implied apart', () {
    expect(toneOf(_stage('verified', 'logged_complete')), StageTone.verified);
    expect(toneOf(_stage('attested', 'self_attested_complete')), StageTone.selfConfirmed);
    expect(toneOf(_stage('verified', 'implied_by_higher_stage')), StageTone.implied);
    expect(toneOf(_stage('partially_verified', 'engaged_incomplete')), StageTone.inProgress);
    expect(toneOf(_stage('not_started', 'none')), StageTone.none);
  });

  test('missing checkpoint evidence is not a failure tone', () {
    expect(checkpointTone(null), StageTone.none);
    expect(checkpointStatusLabel(CheckpointResult(key: 'c', status: 'unverified')), 'No evidence yet');
  });
}
