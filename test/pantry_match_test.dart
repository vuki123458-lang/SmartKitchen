import 'package:flutter_test/flutter_test.dart';
import 'package:smartkitchen/domain.dart';
import 'package:smartkitchen/pantry_match.dart';

String? lookup(String query) => const {
  'rice': 'rice',
  'pirinac': 'rice',
  'rice grains': 'rice',
  'jaja': 'egg',
  'eggs': 'egg',
  'milk': 'milk',
  'yogurt': 'yogurt',
}[normalized(query)];

const example = <String, dynamic>{
  'servings': 2,
  'ingredients': [
    {
      'ingredient': 'rice',
      'quantity': 250,
      'unit': 'g',
      'alternatives': <String>[],
    },
    {
      'ingredient': 'milk',
      'quantity': 400,
      'unit': 'ml',
      'alternatives': ['yogurt'],
    },
  ],
};
final today = DateTime(2026, 12, 6);

void main() {
  test(
    'pasted list supports counts, metric quantities, commas, lines, and aliases',
    () {
      final result = parseGroceries(
        '6 jaja, 0,5 kg pirinač\n- Milk | 700 | ml; and yogurt',
        lookup,
      );
      expect(result.recognized, 4);
      expect(
        result.lots.map(
          (lot) => (lot['ingredient'], lot['unit'], lot['quantity']),
        ),
        [('egg', 'pcs', 6), ('rice', 'g', 500), ('milk', 'ml', 700)],
      );
      expect(result.unmeasured, {'yogurt'});
      expect(result.unrecognized, isEmpty);
    },
  );

  test(
    'typed amounts take precedence over saved amounts in the same unit family',
    () {
      final result = parseGroceries(
        'rice, 100 g rice grains, 50g rice, 400 ml milk',
        lookup,
      );
      final selection = result.selection([
        {'id': 'saved', 'ingredient': 'rice', 'unit': 'kg', 'quantity': 700},
      ]);
      final suggestion = selection.compare(example, 2, today);
      expect(result.unmeasured, isEmpty);
      expect(suggestion.ready, false);
      expect(suggestion.missing.single.quantity, 100);
    },
  );

  test(
    'name-only ingredients appear as quantity checks and never confirmed stock',
    () {
      final result = parseGroceries('rice, yogurt', lookup);
      final suggestion = result.selection([]).compare(example, 2, today);
      expect(suggestion.ready, false);
      expect(suggestion.hasOverlap, true);
      expect(suggestion.checkAmounts, {0: 'rice', 1: 'yogurt'});
      expect(suggestion.missing, isEmpty);
    },
  );

  test('confirmed substitutions use compatible units and respect servings', () {
    final result = parseGroceries(
      '0.25kg rice, .ignored, yogurt 0.4 l',
      lookup,
    );
    expect(result.unrecognized, ['.ignored']);
    final selection = result.selection([]);
    expect(selection.compare(example, 2, today).ready, true);
    expect(selection.compare(example, 4, today).ready, false);
  });

  test(
    'typed stock counts keep existing dates and highlight usable groceries expiring soon',
    () {
      final input = parseGroceries('500 g rice, 400 ml milk', lookup);
      final selection = input.selection([
        {
          'id': 'fresh',
          'ingredient': 'rice',
          'unit': 'g',
          'quantity': 250,
          'expiry': '2026-12-08',
        },
        {
          'id': 'expired',
          'ingredient': 'milk',
          'unit': 'ml',
          'quantity': 400,
          'expiry': '2026-12-05',
        },
      ], when: today);
      final suggestion = selection.compare(example, 2, today);
      expect(suggestion.ready, true);
      expect(suggestion.useSoon, {'rice'});
      expect(
        suggestion.match.used.any((item) => item.stock['id'] == 'expired'),
        false,
      );
    },
  );

  test(
    'unspecified groceries are excluded and empty lists have no matching recipes',
    () {
      final input = parseGroceries('1 carton milk, -2 eggs, unknown', lookup);
      expect(input.recognized, 0);
      expect(input.unrecognized, ['1 carton milk', '-2 eggs', 'unknown']);
      expect(input.selection([]).compare(example, 2, today).hasOverlap, false);
    },
  );
}
