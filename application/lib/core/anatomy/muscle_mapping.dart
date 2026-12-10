/// Which part of the body map each muscle in the app's own list (the `muscles` reference table) belongs to. Training
/// (exercise sheet) and Progress (muscles) both go through this, so they always agree.
///
/// Group ids and sub-head ids are the ones in `assets/anatomy/muscles.json`. A few app muscles have no separate shape
/// on the map (marked below); they are drawn with the nearest one and still listed by name in the text.
library;

/// app muscle key -> body-map group id.
const Map<String, String> anatomyGroupByMuscle = {
  'upper_chest': 'chest',
  'middle_chest': 'chest',
  'lower_chest': 'chest',
  'front_delts': 'shoulders',
  'side_delts': 'shoulders',
  'rear_delts': 'shoulders',
  'upper_traps': 'traps',
  'middle_traps': 'traps',
  'lower_traps': 'traps',
  'lats': 'back',
  'rhomboids': 'back', // no rhomboid shape: drawn with the mid back
  'spinal_erectors': 'back',
  'biceps': 'biceps',
  'brachialis': 'biceps',
  'triceps_long_head': 'triceps',
  'triceps_lateral_head': 'triceps',
  'triceps_medial_head': 'triceps', // drawn with the lateral head
  'forearms': 'forearms',
  'quadriceps': 'quads',
  'hamstrings': 'hamstrings',
  'glutes': 'glutes',
  'calves': 'calves-shins',
  'abductors': 'glutes', // gluteus medius
  'upper_abs': 'abs',
  'lower_abs': 'abs',
  'transverse_abdominis': 'abs', // deep core: drawn with the abs
  'external_obliques': 'obliques-serratus',
  'internal_obliques': 'obliques-serratus',
  // 'adductors': no shape on this map.
};

/// app muscle key -> sub-head ids inside its group (for the per-sub-head sets the Muscles view works with).
const Map<String, List<String>> anatomySubHeadsByMuscle = {
  'upper_chest': ['chest-upper'],
  'middle_chest': ['chest-upper', 'chest-lower'],
  'lower_chest': ['chest-lower'],
  'front_delts': ['deltoid-anterior'],
  'side_delts': ['deltoid-lateral'],
  'rear_delts': ['deltoid-rear'],
  'upper_traps': ['traps-upper'],
  'middle_traps': ['traps-mid'],
  'lower_traps': ['traps-lower'],
  'lats': ['lats-upper', 'lats-mid', 'lats-lower'],
  'rhomboids': ['lats-mid'],
  'spinal_erectors': ['lower-back-erectors'],
  'biceps': ['biceps-short', 'biceps-long'],
  'brachialis': ['brachialis'],
  'triceps_long_head': ['triceps-long'],
  'triceps_lateral_head': ['triceps-lateral'],
  'triceps_medial_head': ['triceps-lateral'],
  'forearms': ['forearm'],
  'quadriceps': ['quads-rectus-femoris', 'quads-vastus-lateralis', 'quads-vastus-medialis'],
  'hamstrings': ['hamstrings-medial', 'hamstrings-lateral'],
  'glutes': ['gluteus-maximus'],
  'calves': ['calves-gastroc-medial', 'calves-gastroc-lateral', 'calves-soleus'],
  'abductors': ['gluteus-medius'],
  'upper_abs': ['abs-upper'],
  'lower_abs': ['abs-lower'],
  'transverse_abdominis': ['abs-lower'],
  'external_obliques': ['obliques'],
  'internal_obliques': ['obliques'],
};

/// The body-map group for an app muscle key, or null when the map has no shape for it.
String? anatomyGroupFor(String muscleKey) => anatomyGroupByMuscle[muscleKey];

/// The first view ('front' or 'back') a group is best seen from, for the groups in [anatomyGroupByMuscle].
const Map<String, String> anatomyViewByGroup = {
  'shoulders': 'front',
  'traps': 'back',
  'biceps': 'front',
  'triceps': 'back',
  'forearms': 'front',
  'chest': 'front',
  'back': 'back',
  'abs': 'front',
  'obliques-serratus': 'front',
  'glutes': 'back',
  'quads': 'front',
  'hamstrings': 'back',
  'calves-shins': 'back',
};
