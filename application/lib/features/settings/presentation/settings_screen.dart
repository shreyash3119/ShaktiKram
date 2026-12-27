import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/app_config.dart';
import '../../../core/routing/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../lifestyle/data/lifestyle_models.dart' show BodyMeasurement;
import '../../progress/data/progress_providers.dart' show measurementsProvider, progressTabRequestProvider;
import '../data/profile.dart';
import 'profile_dialog.dart';
import 'settings_common.dart';

/// Settings hub: profile summary (editable, stored on the phone), six pages (training, notifications, appearance,
/// data & sync, security, account) and the sync state. Sign out and the danger zone live on the Account page.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final profile = ref.watch(profileProvider).valueOrNull;
    final age = profile?.ageOn(DateTime.now());
    String num(double? v) => v == null ? '–' : (v == v.roundToDouble() ? '${v.toInt()}' : '$v');
    final level = profile?.level;
    return ScreenFrame(
      title: 'Settings',
      subtitle: 'Profile, sync and data',
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      profile?.name ?? 'Profile',
                      key: const Key('profile-title'),
                      style: TextStyle(color: p.text, fontSize: 21, fontWeight: FontWeight.w800),
                    ),
                  ),
                  InkWell(
                    key: const Key('profile-edit'),
                    onTap: () => showProfileDialog(context, profile),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Text('Edit', style: TextStyle(color: p.link, fontSize: 16)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // Equal columns on one top line; the weight's date sits under its number like the other labels.
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: StatBlock(age == null ? '–' : '$age', 'Age', size: 28)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: StatBlock(profile?.heightCm == null ? '–' : '${num(profile?.heightCm)} cm', 'Height', size: 28),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(child: _LinkedWeight()),
                ],
              ),
              const SizedBox(height: 12),
              Divider(height: 1, color: p.divider),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      level == null ? 'Tap Edit to add your details.' : 'Level: ${level[0].toUpperCase()}${level.substring(1)}',
                      style: TextStyle(color: p.muted, fontSize: 15),
                    ),
                  ),
                  const _ProgressLink(),
                ],
              ),
            ],
          ),
        ),
        SettingsCard(
          children: [
            RowList([
              NavRow('Workout & training', onTap: () => context.push(AppRoutes.settingsTraining)),
              NavRow('Notifications', onTap: () => context.push(AppRoutes.settingsNotifications)),
              NavRow('Appearance', onTap: () => context.push(AppRoutes.settingsAppearance)),
              NavRow('Data & sync', onTap: () => context.push(AppRoutes.settingsData)),
              NavRow('Security', onTap: () => context.push(AppRoutes.settingsSecurity)),
              NavRow('Account', onTap: () => context.push(AppRoutes.settingsAccount)),
              NavRow('About & licenses', onTap: () => context.push(AppRoutes.settingsAbout)),
            ]),
          ],
        ),
        const SyncCard(),
        Center(
          child: Text('Personal Fitness Manager v${AppConfig.appVersion}', style: TextStyle(color: p.muted, fontSize: 15)),
        ),
      ],
    );
  }
}

String _lastWeightDate(BodyMeasurement m) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final d = DateTime.tryParse(m.localDate);
  return d == null ? m.localDate : '${months[d.month - 1]} ${d.day}';
}

String _kgText(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

BodyMeasurement? _latestWeight(WidgetRef ref) {
  final weights = ref.watch(measurementsProvider('weight')).valueOrNull ?? const <BodyMeasurement>[];
  return weights.isEmpty ? null : weights.first;
}

void _openProgressBody(BuildContext context, WidgetRef ref) {
  ref.read(progressTabRequestProvider.notifier).state = 2;
  context.go(AppRoutes.progress);
}

/// The weight shown in the profile card. It is not typed here: it is the latest weigh-in saved from Home or
/// Progress > Body, so it always has a date and cannot drift away from the trend. Same shape as Age and Height.
class _LinkedWeight extends ConsumerWidget {
  const _LinkedWeight();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final w = _latestWeight(ref);
    return InkWell(
      key: const Key('profile-weight-link'),
      onTap: () => _openProgressBody(context, ref),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            w == null ? '–' : '${_kgText(w.value)} kg',
            key: const Key('profile-weight-value'),
            style: TextStyle(color: p.text, fontSize: 28, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(w == null ? 'Weight' : 'Weight · ${_lastWeightDate(w)}', style: TextStyle(color: p.muted, fontSize: 13)),
        ],
      ),
    );
  }
}

/// Footer link of the profile card: where the weight is logged and trended.
class _ProgressLink extends ConsumerWidget {
  const _ProgressLink();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final w = _latestWeight(ref);
    return InkWell(
      key: const Key('profile-progress-link'),
      onTap: () => _openProgressBody(context, ref),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(w == null ? 'Log in Progress ›' : 'View in Progress ›', style: TextStyle(color: p.link, fontSize: 15)),
      ),
    );
  }
}
