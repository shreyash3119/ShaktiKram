import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/app_theme.dart';
import 'settings_common.dart';

/// One third-party component the app incorporates or distributes.
class ThirdPartyNotice {
  const ThirdPartyNotice({
    required this.name,
    required this.licenceName,
    required this.sourceUrl,
    required this.usage,
    required this.licenceAsset,
    this.noticeAsset,
    this.shipped = true,
  });

  final String name;
  final String licenceName;
  final String sourceUrl;

  /// What the app actually takes from it, stated as in the repository notices.
  final String usage;

  /// Verbatim upstream licence text, bundled under `assets/licenses/`. The file is shown exactly as supplied; the
  /// screen never writes licence or copyright wording of its own.
  final String licenceAsset;

  /// Optional verbatim upstream NOTICE file (e.g., Apache 2.0 section 4(d)), bundled under `assets/licenses/`.
  final String? noticeAsset;

  /// False while nothing from this project is incorporated or distributed. Such an entry is not shown.
  final bool shipped;
}

/// Add an entry here only when its content really ships. `Exercise_Muscle_Volume` (MIT) is listed but hidden: no
/// repository file, asset or notice incorporates it, so it must not appear. Set [shipped] to true, and add its
/// verbatim licence file, if that ever changes.
const kThirdPartyNotices = <ThirdPartyNotice>[
  ThirdPartyNotice(
    name: 'vulovix/body-muscles',
    licenceName: 'Apache License 2.0',
    sourceUrl: 'https://github.com/vulovix/body-muscles',
    usage:
        'The body map\'s muscle vector geometry is adapted from this project. The anterior muscle segmentation was '
        'modified for this app.',
    licenceAsset: 'assets/licenses/body-muscles_LICENSE',
    noticeAsset: 'assets/licenses/body-muscles_NOTICE',
  ),
  ThirdPartyNotice(
    name: 'OpenProgression',
    licenceName: 'MIT License',
    sourceUrl: 'https://github.com/OpenProgression/openprogression',
    usage:
        'A single reference value (air squat, 20 reps) is used in the Skills data, with attribution. No bulk import.',
    licenceAsset: 'assets/licenses/OpenProgression_MIT_LICENSE',
  ),
  ThirdPartyNotice(
    name: 'Exercise_Muscle_Volume',
    licenceName: 'MIT License',
    sourceUrl: '',
    usage: '',
    licenceAsset: 'assets/licenses/Exercise_Muscle_Volume_LICENSE',
    shipped: false,
  ),
];

/// The bundled licence text, or null while the file has not been supplied.
final licenceTextProvider = FutureProvider.family<String?, String>((
  ref,
  asset,
) async {
  try {
    return await rootBundle.loadString(asset);
  } catch (_) {
    return null;
  }
});

/// Settings > About & licenses: attribution for third-party material. It supplements, and never replaces, the licence
/// and notice files kept in the repository.
class AboutLicensesPage extends StatelessWidget {
  const AboutLicensesPage({super.key, this.notices = kThirdPartyNotices});

  final List<ThirdPartyNotice> notices;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SettingsPage(
      title: 'About & licenses',
      subtitle: 'Third-party notices',
      children: [
        SettingsCard(
          children: [
            Text(
              'Personal Fitness Manager v${AppConfig.appVersion}',
              style: TextStyle(color: p.text, fontSize: 19),
            ),
            const SizedBox(height: 6),
            Text(
              'This app includes the open-source material below. Each licence applies to that material only.',
              style: TextStyle(color: p.muted, fontSize: 15),
            ),
          ],
        ),
        for (final n in notices.where((n) => n.shipped)) _NoticeCard(n),
      ],
    );
  }
}

class _NoticeCard extends ConsumerWidget {
  const _NoticeCard(this.notice);

  final ThirdPartyNotice notice;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final text = ref.watch(licenceTextProvider(notice.licenceAsset));
    final noticeText =
        notice.noticeAsset == null
            ? null
            : ref.watch(licenceTextProvider(notice.noticeAsset!));
    final key =
        notice.name.replaceAll(RegExp(r'[^A-Za-z0-9]'), '-').toLowerCase();
    return SettingsCard(
      title: notice.name,
      children: [
        Text(
          notice.licenceName,
          style: TextStyle(
            color: p.text,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Text(notice.usage, style: TextStyle(color: p.muted, fontSize: 15)),
        const SizedBox(height: 8),
        SelectableText(
          notice.sourceUrl,
          style: TextStyle(color: p.link, fontSize: 15),
        ),
        if (noticeText != null)
          noticeText.when(
            loading: () => const SizedBox.shrink(),
            error: (_, __) => const SizedBox.shrink(),
            data:
                (nt) =>
                    nt == null
                        ? const SizedBox.shrink()
                        : Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: SelectableText(
                            nt.trim(),
                            key: Key('notice-$key'),
                            style: TextStyle(color: p.muted, fontSize: 13),
                          ),
                        ),
          ),
        const SizedBox(height: 8),
        Divider(height: 1, color: p.divider),
        text.when(
          loading: () => const SizedBox(height: 8),
          error: (_, __) => _Missing(notice),
          data:
              (t) =>
                  t == null
                      ? _Missing(notice)
                      : Theme(
                        data: Theme.of(
                          context,
                        ).copyWith(dividerColor: Colors.transparent),
                        child: ExpansionTile(
                          key: Key('licence-$key'),
                          tilePadding: EdgeInsets.zero,
                          title: Text(
                            'Licence text',
                            style: TextStyle(color: p.text, fontSize: 17),
                          ),
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: SelectableText(
                                t,
                                style: TextStyle(color: p.muted, fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ),
        ),
      ],
    );
  }
}

class _Missing extends StatelessWidget {
  const _Missing(this.notice);

  final ThirdPartyNotice notice;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      key: const Key('licence-missing'),
      padding: const EdgeInsets.only(top: 10),
      child: Text(
        'The full licence text has not been added to this build yet. See the upstream project above and the '
        'repository notice. Expected file: ${notice.licenceAsset}',
        style: TextStyle(color: p.muted, fontSize: 14),
      ),
    );
  }
}
