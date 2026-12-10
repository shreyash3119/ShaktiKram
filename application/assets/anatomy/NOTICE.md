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

## Still to do before you ship
- Copy the upstream repository's `LICENSE` file (Apache-2.0 text) and any upstream `NOTICE`
  file into your project. They were not part of the files used to build this folder.
- Show this line in your app's About / Licenses screen:
  "Anatomical vector geometry adapted from vulovix/body-muscles (Apache License 2.0),
  with modified anterior muscle segmentations."
