import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// Maps a skill key to its bundled artwork. Files live under `assets/skills/icons/` (blue exercise icons, PNG) and
/// `assets/skills/illustrations/` (full-colour anatomy, PNG) and share one basename per skill. A skill with no entry
/// here simply has no artwork: every widget below falls back quietly.
class SkillAssets {
  const SkillAssets._();

  static const _basenames = <String, String>{
    'strict_bar_muscle_up': '01-strict-bar-muscle-up',
    'l_sit': '02-l-sit',
    'freestanding_handstand': '03-freestanding-handstand',
    'handstand_push_up': '04-handstand-push-up',
    'full_planche': '05-full-planche',
    'front_lever': '06-front-lever',
    'dragon_flag': '07-dragon-flag',
    'pistol_squat': '08-pistol-squat',
  };

  static String? icon(String skillKey) {
    final b = _basenames[skillKey];
    return b == null ? null : 'assets/skills/icons/$b.png';
  }

  static String? illustration(String skillKey) {
    final b = _basenames[skillKey];
    return b == null ? null : 'assets/skills/illustrations/$b.png';
  }
}

/// An asset image decoded no larger than the box it is drawn in (device pixels), so the large illustrations do not
/// sit in memory at full size. [fit] keeps the picture's proportions inside the box.
class _BoundedAsset extends StatelessWidget {
  const _BoundedAsset({required this.path, required this.width, required this.height, required this.fallback});

  final String path;
  final double width;
  final double height;
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Image(
      image: ResizeImage(
        AssetImage(path),
        width: (width * dpr).round(),
        height: (height * dpr).round(),
        policy: ResizeImagePolicy.fit,
      ),
      width: width,
      height: height,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
      errorBuilder: (_, __, ___) => fallback,
    );
  }
}

/// The 48 dp rounded tile used on skill cards, with the skill's blue icon centred at 38 dp. Without an icon (unknown
/// skill, or the file is missing) it shows the generic badge that was used before.
class SkillIconTile extends StatelessWidget {
  const SkillIconTile(this.skillKey, {super.key});

  final String skillKey;

  static const double tile = 48;
  static const double glyph = 38;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final generic = Icon(Icons.workspace_premium_rounded, color: p.link);
    final path = SkillAssets.icon(skillKey);
    return Container(
      width: tile,
      height: tile,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: p.tile, borderRadius: BorderRadius.circular(AppTheme.radius)),
      child: path == null ? generic : _BoundedAsset(path: path, width: glyph, height: glyph, fallback: generic),
    );
  }
}

/// The anatomy picture of a skill in a fixed-height area: centred, never stretched or cropped. Takes no space when
/// there is no picture for the skill or the file is missing.
class SkillIllustration extends StatelessWidget {
  const SkillIllustration(this.skillKey, {super.key, this.height = 220});

  final String skillKey;
  final double height;

  @override
  Widget build(BuildContext context) {
    final path = SkillAssets.illustration(skillKey);
    if (path == null) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth.isFinite ? c.maxWidth : MediaQuery.sizeOf(context).width;
        // The picture itself is the fixed-height box (contain-fitted), so a missing file leaves no empty gap.
        return Center(child: _BoundedAsset(path: path, width: w, height: height, fallback: const SizedBox.shrink()));
      },
    );
  }
}
