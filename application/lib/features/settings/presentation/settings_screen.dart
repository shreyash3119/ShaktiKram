import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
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
              Row(
                children: [
                  Expanded(child: StatBlock(age == null ? '–' : '$age', 'Age', size: 28)),
                  Expanded(
                    child: StatBlock(profile?.heightCm == null ? '–' : '${num(profile?.heightCm)} cm', 'Height', size: 28),
                  ),
                  Expanded(
                    child: StatBlock(profile?.weightKg == null ? '–' : '${num(profile?.weightKg)} kg', 'Weight', size: 28),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                level == null ? 'Tap Edit to add your details.' : 'Level: ${level[0].toUpperCase()}${level.substring(1)}',
                style: TextStyle(color: p.muted, fontSize: 15),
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
            ]),
          ],
        ),
        const SyncCard(),
        Center(
          child: Text('Personal Fitness Manager v1.0.0', style: TextStyle(color: p.muted, fontSize: 15)),
        ),
      ],
    );
  }
}
