# Attribution

Anatomical vector geometry adapted from **vulovix/body-muscles**
(https://github.com/vulovix/body-muscles), licensed under the **Apache License 2.0**.

## Modifications (Apache 2.0 section 4(b))
- Only the SVG path data and muscle definitions were kept; all TypeScript DOM code was removed.
- Front (anterior) view re-segmented: abs / obliques / serratus separated, biceps split into
  short head, long head and brachialis, deltoids split into anterior and lateral heads,
  quads split into rectus femoris, vastus lateralis and vastus medialis, and several
  mislabelled shapes renamed (see docs/MIGRATION.json).
- Shapes regrouped into 15 app-specific muscle groups and exported as assets/muscles.json.

## Bundled attribution status
- Upstream Apache License 2.0 text is bundled at `application/assets/licenses/body-muscles_LICENSE`.
- Upstream `NOTICE` text (`Copyright 2024 Ivan Vulović`) is bundled at `application/assets/licenses/body-muscles_NOTICE`.
- Both files and the modification line below are displayed in **Settings → About & licenses**:
  "Anatomical vector geometry adapted from vulovix/body-muscles (Apache License 2.0),
  with modified anterior muscle segmentations."
