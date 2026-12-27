import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/user_facing_error.dart';
import '../../../core/sync/sync_status.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/section_widgets.dart';
import '../../../core/widgets/state_views.dart';
import '../engine/skills_engine.dart';
import 'skills_format.dart';

/// Shows [value] with the shared loading and error states. [onRetry] usually invalidates the provider.
class AsyncBody<T> extends StatelessWidget {
  const AsyncBody({super.key, required this.value, required this.builder, this.onRetry});

  final AsyncValue<T> value;
  final Widget Function(T data) builder;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return value.when(
      data: builder,
      loading: () => const Padding(padding: EdgeInsets.symmetric(vertical: 48), child: LoadingView()),
      error: (e, _) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: ErrorView(message: skillsErrorText(e), onRetry: onRetry),
      ),
    );
  }
}

/// Text for an error: a message written for the owner is shown as it is; the rest gets a plain sentence.
String skillsErrorText(Object e) {
  if (e is UserFacingError) return e.message;
  if (e is KbValidationException) return 'The skills data bundled with the app is invalid: ${e.toString()}';
  if (e is StateError) return e.message;
  if (e is ArgumentError) return e.message?.toString() ?? 'That is not possible right now.';
  return 'Something went wrong. Your data is safe on this phone. Try again.';
}

void showSkillsSnack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// Runs [action], shows [errorPrefix]-free error text on failure, and [done] on success. Returns success.
Future<bool> runSkillsAction(BuildContext context, Future<void> Function() action, {String? done}) async {
  try {
    await action();
    if (context.mounted && done != null) showSkillsSnack(context, done);
    return true;
  } catch (e) {
    if (context.mounted) showSkillsSnack(context, skillsErrorText(e));
    return false;
  }
}

/// Back button used on pages opened from the Skills tab.
class SkillsBack extends StatelessWidget {
  const SkillsBack({super.key});

  @override
  Widget build(BuildContext context) =>
      HeaderIconButton(icon: Icons.arrow_back_rounded, tooltip: 'Back', onTap: () => context.pop());
}

/// A single line shown while the phone is offline: Skills works from phone data, so nothing is blocked.
class OfflineNote extends ConsumerWidget {
  const OfflineNote({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phase = ref.watch(syncStatusProvider.select((s) => s.phase));
    if (phase != SyncPhase.offline) return const SizedBox.shrink();
    return const Padding(
      padding: EdgeInsets.only(bottom: AppTheme.gap),
      child: AppCard(child: MutedText('Offline. Skills uses the data on this phone, and your changes sync later.', size: 13)),
    );
  }
}

Color toneColor(BuildContext context, StageTone t) {
  final p = context.pal;
  switch (t) {
    case StageTone.verified:
      return p.green;
    case StageTone.selfConfirmed:
      return p.link;
    case StageTone.implied:
      return p.muted;
    case StageTone.inProgress:
      return p.amber;
    case StageTone.none:
      return p.faint;
  }
}

IconData toneIcon(StageTone t) {
  switch (t) {
    case StageTone.verified:
      return Icons.check_circle_rounded;
    case StageTone.selfConfirmed:
      return Icons.person_rounded;
    case StageTone.implied:
      return Icons.subdirectory_arrow_right_rounded;
    case StageTone.inProgress:
      return Icons.timelapse_rounded;
    case StageTone.none:
      return Icons.radio_button_unchecked_rounded;
  }
}

/// A status as colour AND words (colour is never the only signal).
class ToneBadge extends StatelessWidget {
  const ToneBadge(this.tone, {super.key, this.label});

  final StageTone tone;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = toneColor(context, tone);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(toneIcon(tone), size: 16, color: c),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            label ?? toneLabel(tone),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: c, fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

/// One numbered segment per stage. The segment that is the current estimate is outlined; every segment carries a
/// semantic label with its status in words.
class StageSegments extends StatelessWidget {
  const StageSegments({super.key, required this.skill, required this.assessment, this.onTapStage});

  final SkillDef skill;
  final Assessment assessment;
  final ValueChanged<String>? onTapStage;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final placed = hasPlacement(assessment);
    return Row(
      children: [
        for (var i = 0; i < skill.stages.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(child: _segment(context, p, i, placed)),
        ],
      ],
    );
  }

  Widget _segment(BuildContext context, AppPalette p, int i, bool placed) {
    final stage = skill.stages[i];
    final result = assessment.stages.where((s) => s.key == stage.key).firstOrNull;
    final tone = result == null ? StageTone.none : toneOf(result);
    final current = placed && assessment.estimatedStageKey == stage.key;
    final color = toneColor(context, tone);
    final bar = Column(
      children: [
        Container(
          height: 8,
          decoration: BoxDecoration(
            color: tone == StageTone.none ? p.tile : color,
            borderRadius: BorderRadius.circular(4),
            border: current ? Border.all(color: p.text, width: 1.5) : null,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '${i + 1}',
          style: TextStyle(
            color: current ? p.text : p.muted,
            fontSize: 12,
            fontWeight: current ? FontWeight.w800 : FontWeight.w500,
          ),
        ),
      ],
    );
    return Semantics(
      button: onTapStage != null,
      label: 'Stage ${i + 1}, ${stage.name}, ${toneLabel(tone)}${current ? ', current estimate' : ''}',
      child: onTapStage == null
          ? ExcludeSemantics(child: bar)
          : InkWell(onTap: () => onTapStage!(stage.key), child: ExcludeSemantics(child: bar)),
    );
  }
}

/// Little legend for the colours above, always with words.
class StageLegend extends StatelessWidget {
  const StageLegend({super.key});

  @override
  Widget build(BuildContext context) {
    return const Wrap(
      spacing: 14,
      runSpacing: 6,
      children: [
        ToneBadge(StageTone.verified),
        ToneBadge(StageTone.selfConfirmed),
        ToneBadge(StageTone.implied),
        ToneBadge(StageTone.inProgress),
      ],
    );
  }
}

/// Soft caution used on assessment screens (numbers are provisional coaching conventions, not medical advice).
class SkillsDisclaimer extends StatelessWidget {
  const SkillsDisclaimer({super.key});

  @override
  Widget build(BuildContext context) {
    return const InfoLine(
      'Targets are provisional coaching conventions, not a clearance. Stop if anything hurts.',
    );
  }
}
