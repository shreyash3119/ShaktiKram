import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../training/presentation/training_format.dart';
import '../data/lifestyle_models.dart';
import '../data/lifestyle_providers.dart';

/// "Energy 4 · Sleep 3 · Soreness 2 ..." for the ratings that were given.
String checkinSummaryText(DailyCheckin c) {
  final parts = <String>[
    if (c.energy != null) 'Energy ${c.energy}',
    if (c.sleepQuality != null) 'Sleep ${c.sleepQuality}',
    if (c.soreness != null) 'Soreness ${c.soreness}',
    if (c.fatigue != null) 'Fatigue ${c.fatigue}',
    if (c.motivation != null) 'Motivation ${c.motivation}',
    if (c.stress != null) 'Stress ${c.stress}',
  ];
  return parts.isEmpty ? 'No ratings' : parts.join(' · ');
}

/// "Today", "Yesterday" or `Sat, Nov 14`.
String checkinDayLabel(String localDate, String today) {
  if (localDate == today) return 'Today';
  if (localDate == datePlus(today, -1)) return 'Yesterday';
  return dateText(localDate);
}

/// Saved check-ins, newest first. Today's is marked, so it is never mistaken for an earlier day.
class CheckinHistoryCard extends ConsumerWidget {
  const CheckinHistoryCard({super.key, this.days = 7});

  final int days;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final today = todayDate();
    final all = ref.watch(recentCheckinsProvider).valueOrNull ?? const <DailyCheckin>[];
    final shown = all.take(days).toList();
    final hasToday = shown.any((c) => c.localDate == today);
    return TitledCard(
      title: 'Check-in history',
      children: [
        if (shown.isEmpty)
          const MutedText('No check-ins saved yet. Save one above and it appears here.')
        else ...[
          if (!hasToday)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'No check-in saved for today yet.',
                key: const Key('checkin-not-today'),
                style: TextStyle(color: p.amber, fontSize: 15),
              ),
            ),
          RowList([
            for (final c in shown)
              Padding(
                key: Key('checkin-history-${c.localDate}'),
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          checkinDayLabel(c.localDate, today),
                          style: TextStyle(color: p.text, fontSize: 17, fontWeight: FontWeight.w700),
                        ),
                        if (c.localDate == today) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(color: p.primary, borderRadius: BorderRadius.circular(999)),
                            child: Text(
                              'Today',
                              style: TextStyle(color: p.onPrimary, fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                        const Spacer(),
                        if (c.localDate != today && c.localDate != datePlus(today, -1))
                          const SizedBox.shrink()
                        else
                          Text(dateText(c.localDate), style: TextStyle(color: p.muted, fontSize: 14)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(checkinSummaryText(c), style: TextStyle(color: p.muted, fontSize: 15, height: 1.3)),
                    if (c.notes != null && c.notes!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(c.notes!, style: TextStyle(color: p.muted, fontSize: 14)),
                    ],
                  ],
                ),
              ),
          ]),
        ],
      ],
    );
  }
}
