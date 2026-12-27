// Loads the bundled Skills knowledge base from Flutter assets. Thin wrapper over the pure loader.
// Uses AssetManifest.loadFromAssetBundle (supported on Flutter >= 3.10, including 3.32+/3.38+ where
// raw AssetManifest.json is deprecated/removed).
import 'package:flutter/services.dart' show AssetBundle, AssetManifest, rootBundle;

import '../engine/skills_engine.dart';

/// Skill files are discovered from the asset manifest, so a new skill JSON needs no code change.
Future<KnowledgeBase> loadBundledKnowledgeBase({
  AssetBundle? bundle,
  String root = 'assets/skills/',
}) async {
  final b = bundle ?? rootBundle;
  final manifest = await AssetManifest.loadFromAssetBundle(b);
  final skillFiles = [
    for (final k in manifest.listAssets())
      if (k.startsWith('${root}skills/') && k.endsWith('.json'))
        k.substring(root.length),
  ]..sort();
  return loadKnowledgeBase(
    (p) => b.loadString(p),
    skillFiles: skillFiles,
    root: root,
  );
}
