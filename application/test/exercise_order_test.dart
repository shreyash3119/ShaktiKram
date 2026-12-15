import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/training/data/exercise_order.dart';

List<OrderRow> _rows(List<int> positions) => [for (var i = 0; i < positions.length; i++) (id: 'r$i', position: positions[i])];

void main() {
  group('planPositions', () {
    test('adding at the end of a workout nobody reordered keeps counting 1, 2, 3', () {
      final plan = planPositions(rows: _rows([1, 2, 3]), taken: {1, 2, 3}, index: 3);
      expect(plan.slots, [4]);
      expect(plan.respaced, isFalse);
    });

    test('an empty workout starts at 1', () {
      expect(planPositions(rows: const [], taken: const {}, index: 0).slots, [1]);
    });

    test('the end never reuses a position the server still holds for a change that has not been sent', () {
      // A row moved away from 9, but the server still has it there.
      final plan = planPositions(rows: _rows([1, 2, 3]), taken: {1, 2, 3, 9}, index: 3);
      expect(plan.slots.single, greaterThan(9));
    });

    test('between neighbours that have room only the new exercise gets a position', () {
      final plan = planPositions(rows: _rows([1000, 2000, 3000]), taken: {1000, 2000, 3000}, index: 1);
      expect(plan.slots.single, inInclusiveRange(1001, 1999));
      expect(plan.respaced, isFalse);
    });

    test('a position that is free here but still held on the server is skipped', () {
      final plan = planPositions(rows: _rows([10, 12]), taken: {10, 12, 11}, index: 1);
      // 11 is taken, and there is nothing else between 10 and 12: everything is numbered again.
      expect(plan.respaced, isTrue);
    });

    test('several new exercises get increasing positions between the same neighbours', () {
      final plan = planPositions(rows: _rows([1000, 2000]), taken: {1000, 2000}, index: 1, count: 3);
      expect(plan.slots.length, 3);
      expect(plan.slots, [...plan.slots]..sort());
      expect(plan.slots.first, greaterThan(1000));
      expect(plan.slots.last, lessThan(2000));
      expect(plan.slots.toSet().length, 3);
    });

    test('a workout numbered 1, 2, 3 has no room in the middle: everything is numbered again, above all in use', () {
      final plan = planPositions(rows: _rows([1, 2, 3]), taken: {1, 2, 3, 40}, index: 1);
      expect(plan.respaced, isTrue);
      final all = [...plan.moved.values, ...plan.slots];
      expect(all.toSet().length, all.length, reason: 'all different');
      expect(all.every((p) => p > 40), isTrue, reason: 'above everything in use, so no order of changes can collide');
      // And the order is the wanted one: r0, new, r1, r2.
      expect(plan.moved['r0']!, lessThan(plan.slots.single));
      expect(plan.slots.single, lessThan(plan.moved['r1']!));
      expect(plan.moved['r1']!, lessThan(plan.moved['r2']!));
    });

    test('at the start of a numbered 1, 2, 3 workout also needs room', () {
      final plan = planPositions(rows: _rows([1, 2, 3]), taken: {1, 2, 3}, index: 0);
      expect(plan.respaced, isTrue);
      expect(plan.slots.single, lessThan(plan.moved['r0']!));
    });

    test('many insertions at the same place keep finding room, or number again, and keep the order', () {
      var rows = _rows([1, 2, 3, 4]);
      final taken = {1, 2, 3, 4};
      final order = ['r0', 'r1', 'r2', 'r3'];
      var n = 0;
      for (var i = 0; i < 60; i++) {
        final at = 2; // always between the same two exercises
        final plan = planPositions(rows: rows, taken: taken, index: at);
        final id = 'n${n++}';
        final next = [
          for (final r in rows) (id: r.id, position: plan.moved[r.id] ?? r.position),
        ];
        next.insert(at, (id: id, position: plan.slots.single));
        order.insert(at, id);
        taken
          ..addAll(next.map((r) => r.position))
          ..addAll(plan.moved.keys.map((_) => 0));
        final positions = next.map((r) => r.position).toList();
        expect(positions.toSet().length, positions.length);
        expect(positions, [...positions]..sort(), reason: 'still in the wanted order after $i insertions');
        rows = next;
      }
      expect([for (final r in rows) r.id], order);
    });
  });
}
