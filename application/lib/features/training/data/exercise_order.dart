import 'dart:math' as math;

/// One exercise of a workout in its place: the record id and its `position`.
typedef OrderRow = ({String id, int position});

/// Where to put new or moved exercises, worked out so that **every change is to a position no other exercise holds**.
///
/// The server allows one live exercise per position in a workout. Shifting the exercises after an insertion (3→4, 4→5…)
/// or swapping two of them would, step by step, ask for a position that is still taken, and the server refuses it. So
/// positions are only ever *chosen*, never shifted: a new or moved exercise takes a free position between its two
/// neighbours. Positions are whole numbers that only have to sort, so a workout that has been numbered 1, 2, 3 gets
/// room once ([respaced]: every exercise is numbered 1000 apart, always above everything in use, so those changes cannot
/// collide in any order) and moves after that touch one exercise each.
class OrderPlan {
  const OrderPlan(this.slots, this.moved);

  /// The positions for the new or moved exercises, in order.
  final List<int> slots;

  /// Existing exercises that get a new position (only when there was no room), by record id.
  final Map<String, int> moved;

  bool get respaced => moved.isNotEmpty;
}

const _gap = 1000;

/// Plans [count] positions to go before `rows[index]` (after the last row when [index] is `rows.length`).
///
/// [rows] are the exercises that stay where they are, in position order. [taken] is every position that must not be used:
/// the ones in use now, and the ones a change that is not on the server yet still holds or still has to release.
OrderPlan planPositions({
  required List<OrderRow> rows,
  required Set<int> taken,
  required int index,
  int count = 1,
}) {
  assert(index >= 0 && index <= rows.length);
  final n = rows.length;
  final highest = [0, ...taken, ...rows.map((r) => r.position)].reduce(math.max);
  final lo = index == 0 ? 0 : rows[index - 1].position;

  if (index == n) {
    // At the end: above everything. A workout nobody has reordered keeps counting 1, 2, 3.
    final start = math.max(lo, highest);
    final step = start >= _gap ? _gap : 1;
    return OrderPlan([for (var i = 1; i <= count; i++) start + step * i], const {});
  }

  final hi = rows[index].position;
  final slots = <int>[];
  var previous = lo;
  var fits = true;
  for (var i = 1; i <= count && fits; i++) {
    var x = math.max(lo + ((hi - lo) * i) ~/ (count + 1), previous + 1);
    while (x < hi && taken.contains(x)) {
      x++;
    }
    if (x >= hi) {
      fits = false;
    } else {
      slots.add(x);
      previous = x;
    }
  }
  if (fits) return OrderPlan(slots, const {});

  // No room between the neighbours: number everything again, far above anything in use.
  final base = highest + _gap;
  final moved = <String, int>{};
  final out = <int>[];
  var k = 0;
  for (var i = 0; i <= n; i++) {
    if (i == index) {
      for (var c = 0; c < count; c++) {
        out.add(base + _gap * (++k));
      }
    }
    if (i < n) moved[rows[i].id] = base + _gap * (++k);
  }
  return OrderPlan(out, moved);
}
