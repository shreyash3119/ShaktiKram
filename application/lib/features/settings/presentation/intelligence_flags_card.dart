import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/notifications/reminder_settings.dart'
    show reminderStoreProvider;
import '../../../core/theme/app_theme.dart';
import '../../intelligence/data/intelligence_composer_providers.dart'
    show intelligenceFeatureFlagsProvider, savePersistedIntelligenceFlags;
import '../../intelligence/insights/intelligence_feature_flags.dart';
import 'settings_common.dart';

/// Collapsed-by-default runtime control for the seven independent Intelligence
/// rollout switches. Changes persist locally via [reminderStoreProvider] without
/// rebuilding the APK. Switches never override scientific gates, licensing, or
/// engine `deployment_flags`.
class IntelligenceFlagsCard extends ConsumerStatefulWidget {
  const IntelligenceFlagsCard({super.key});

  @override
  ConsumerState<IntelligenceFlagsCard> createState() =>
      _IntelligenceFlagsCardState();
}

class _IntelligenceFlagsCardState extends ConsumerState<IntelligenceFlagsCard> {
  bool _open = false;

  Future<void> _setFlags(IntelligenceFeatureFlags next) async {
    await savePersistedIntelligenceFlags(ref.read(reminderStoreProvider), next);
    ref.read(intelligenceFeatureFlagsProvider.notifier).state = next;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final flags = ref.watch(intelligenceFeatureFlagsProvider);
    final activeCount =
        flags.toJson().values.where((enabled) => enabled).length;

    Widget row({
      required String keyName,
      required String title,
      required String subtitle,
      required bool value,
      required IntelligenceFeatureFlags Function(bool) update,
    }) => SwitchListTile(
      key: Key(keyName),
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(title, style: TextStyle(color: p.text, fontSize: 14)),
      subtitle: Text(subtitle, style: TextStyle(color: p.muted, fontSize: 12)),
      value: value,
      onChanged: (v) => _setFlags(update(v)),
    );

    return SettingsCard(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Intelligence flags',
                style: TextStyle(
                  color: p.text,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            TextButton.icon(
              key: const Key('intel-flags-toggle'),
              onPressed: () => setState(() => _open = !_open),
              icon: Text(
                activeCount == 0 ? 'All off' : '$activeCount on',
                style: TextStyle(color: p.link),
              ),
              label: Icon(
                _open ? Icons.expand_less : Icons.expand_more,
                color: p.link,
                size: 20,
              ),
            ),
          ],
        ),
        Text(
          'Local rollout switches (saved on this phone only)',
          style: TextStyle(color: p.muted, fontSize: 14),
        ),
        if (_open) ...[
          const SizedBox(height: 8),
          Text(
            'Switches never bypass scientific gates, licensing, or missing-data restrictions.',
            style: TextStyle(color: p.muted, fontSize: 12),
          ),
          Divider(height: 16, color: p.divider),
          row(
            keyName: 'intel-flag-shadow',
            title: 'Stage 0 · Shadow mode',
            subtitle: 'Evaluates silently; zero visible UI change',
            value: flags.shadowModeEnabled,
            update: (v) => flags.copyWith(shadowModeEnabled: v),
          ),
          row(
            keyName: 'intel-flag-m2',
            title: 'Stage 1 · M2 descriptive wellness',
            subtitle: 'Native 1–5 log summary only (gate-clear)',
            value: flags.m2DescriptiveWellness,
            update: (v) => flags.copyWith(m2DescriptiveWellness: v),
          ),
          row(
            keyName: 'intel-flag-m4-body',
            title: 'Stage 2 · M4 body metrics',
            subtitle: 'BMI, WHtR and descriptive weight trend (gate-clear)',
            value: flags.m4BodyMetrics,
            update: (v) => flags.copyWith(m4BodyMetrics: v),
          ),
          row(
            keyName: 'intel-flag-m1',
            title: 'Stage 3 · M1 strength analytics',
            subtitle: '214/225 confirmed; 11 abstain (Back extension + 10 P2; f14/O3 disabled)',
            value: flags.m1StrengthAnalytics,
            update: (v) => flags.copyWith(m1StrengthAnalytics: v),
          ),
          row(
            keyName: 'intel-flag-m4-rfm',
            title: 'Stage 4 · M4 RFM estimates',
            subtitle: 'F5 disclosures accepted; live inputs verified (separate from Navy)',
            value: flags.m4RfmEstimates,
            update: (v) => flags.copyWith(m4RfmEstimates: v),
          ),
          row(
            keyName: 'intel-flag-m3-exp',
            title: 'Stage 5 · M3 exposure analytics',
            subtitle: 'Gated by D-F06 phone verification and M3-012',
            value: flags.m3ExposureAnalytics,
            update: (v) => flags.copyWith(m3ExposureAnalytics: v),
          ),
          row(
            keyName: 'intel-flag-m3-rec',
            title: 'Stage 6 · M3 recommendations',
            subtitle: 'Blocked by D-F06, M3-012 and M3-013 (stays inactive)',
            value: flags.m3Recommendations,
            update: (v) => flags.copyWith(m3Recommendations: v),
          ),
        ],
      ],
    );
  }
}
