import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smartkitchen/domain.dart';
import 'package:smartkitchen/online.dart';
import 'package:smartkitchen/pantry_counts.dart';
import 'package:smartkitchen/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Json demand(
  String id,
  double amount,
  String unit, [
  List<String> alternatives = const [],
]) => {
  'ingredient': id,
  'quantity': amount,
  'unit': unit,
  'alternatives': alternatives,
};

Json lot(
  String id,
  String ingredient,
  double quantity,
  String unit, {
  String? expiry,
}) => {
  'id': id,
  'ingredient': ingredient,
  'quantity': quantity,
  'unit': unit,
  'minimum': 0,
  'location': 'pantry',
  'purchased': '2026-12-01',
  'expiry': expiry,
};

Json meal(DateTime date, String slot, String recipe, int servings) => {
  'id': mealId(dateKey(date), slot),
  'date': dateKey(date),
  'slot': slot,
  'recipe': recipe,
  'servings': servings,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final week = DateTime(2026, 12, 7);
  const example = {
    'id': 'example',
    'servings': 4,
    'slot': 'dinner',
    'ingredients': [
      {'ingredient': 'rice', 'quantity': .4, 'unit': 'kg', 'alternatives': []},
      {
        'ingredient': 'milk',
        'quantity': .5,
        'unit': 'l',
        'alternatives': ['yogurt'],
      },
    ],
  };

  test(
    'metric units and portions affect the actual quantities, with no cross-unit conversion',
    () {
      final stock = [
        lot('1', 'rice', 220, 'g'),
        lot('2', 'milk', 200, 'ml'),
        lot('3', 'milk', 1000, 'g'),
      ];
      final preview = matchRecipe(example, 2, stock, week);
      expect(preview.percent, 90);
      expect(preview.missing.single.quantity, 50);
      expect(preview.missing.single.unit, 'ml');
      expect(baseQuantity(.5, 'kg'), 500);
      expect(displayQuantity(750, 'l'), .75);
      expect(parseQuantity('0,25'), .25);
      expect(parseQuantity('NaN'), isNull);
      expect(parseQuantity('-2'), isNull);
    },
  );

  test('expired stock is excluded and soonest expiry is used first', () {
    final inventory = [
      lot('later', 'rice', 400, 'g', expiry: '2026-12-12'),
      lot('expired', 'rice', 4000, 'g', expiry: '2026-12-06'),
      lot('today', 'rice', 150, 'g', expiry: '2026-12-07'),
    ];
    final preview = matchRecipe(example, 4, inventory, week);
    expect(preview.used.map((row) => row.stock['id']), ['today', 'later']);
    expect(preview.used.map((row) => row.quantity), [150, 250]);
  });

  test(
    'substitutions reserve an original ingredient for its own recipe line',
    () {
      final sample = {
        ...example,
        'ingredients': [
          demand('milk', 200, 'ml', ['yogurt']),
          demand('yogurt', 160, 'ml'),
        ],
      };
      final preview = matchRecipe(sample, 4, [
        lot('1', 'yogurt', 200, 'ml'),
      ], week);
      expect(preview.filled, [40, 160]);
      expect(preview.missing.single.quantity, 160);
    },
  );

  test(
    'shopping aggregates separate meals, reserves stock once, and skips cooked meals',
    () {
      final schedule = [
        meal(week, 'lunch', 'example', 2),
        meal(plusDays(week, 1), 'lunch', 'example', 4),
        {...meal(plusDays(week, 2), 'lunch', 'example', 4), 'cooked': true},
      ];
      final missing = planShortages(
        scheduled: schedule,
        recipes: {'example': example},
        inventory: [
          lot('1', 'rice', 500, 'g'),
          lot('2', 'milk', 250, 'ml', expiry: dateKey(week)),
        ],
        today: week,
      );
      expect(missing['rice:g']?.quantity, 100);
      expect(missing['milk:ml']?.quantity, 500);
    },
  );

  group('SQLite and the bundled catalog', () {
    late Database db;
    late KitchenStore store;

    setUp(() async {
      sqfliteFfiInit();
      db = await openKitchenDatabase(
        inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      store = KitchenStore(db);
      await store.load(current: week);
    });

    tearDown(() async {
      await db.close();
      store.dispose();
    });

    test(
      'every starter has bilingual steps, a real asset, and matching credit; week has variety',
      () async {
        expect(store.recipes.length, 55);
        final credits =
            jsonDecode(File('assets/photos/credits.json').readAsStringSync())
                as Json;
        for (final recipe in store.recipes.values) {
          expect(recipe['en'], isNotEmpty);
          expect(recipe['sr'], isNotEmpty);
          expect(rows(recipe['ingredients']), isNotEmpty);
          expect(
            rows(
              recipe['ingredients'],
            ).any((line) => strings(line['alternatives']).isNotEmpty),
            true,
          );
          expect(rows(recipe['steps']).length, greaterThanOrEqualTo(3));
          expect(File(recipe['photo'] as String).existsSync(), true);
          expect(credits[recipe['id']], isNotNull);
        }
        final schedule = store.week(week);
        expect(schedule.length, 21);
        expect(schedule.map((row) => row['recipe']).toSet().length, 21);
        expect(store.findIngredient('Jaja'), 'egg');
        expect(store.findIngredient('brasno'), 'flour');
        expect(await db.query('recipe_steps'), isNotEmpty);
      },
    );

    test(
      'locks and servings are applied across weekly regeneration and optional snacks',
      () async {
        final original = store.meal(week, 'lunch')!;
        await store.put('scheduled_meals', {...original, 'locked': true});
        await store.put('preferences', {...store.profile, 'servings': 6});
        await store.generate(week, snacks: true, shuffle: 1);
        expect(store.week(week).length, 28);
        expect(store.meal(week, 'lunch')!['recipe'], original['recipe']);
        expect(store.meal(week, 'lunch')!['servings'], 4);
        expect(store.meal(week, 'dinner')!['servings'], 6);
      },
    );

    test(
      'cooking is atomic, rejects overdrafts and records the scheduled meal once',
      () async {
        final planned = store.meal(week, 'lunch')!;
        final recipe = store.recipes[planned['recipe']]!;
        final id = planned['id'] as String;
        await store.put('inventory', lot('1', 'rice', 700, 'g'));
        await store.put('inventory', lot('2', 'milk', 300, 'ml'));
        await expectLater(
          store.cook(recipe, 4, {'1': 400, '2': 301}, scheduledId: id),
          throwsStateError,
        );
        expect(store.stock.first['quantity'], 700);
        expect(store.table('cooking_history'), isEmpty);
        await store.cook(recipe, 4, {'1': 400, '2': 300}, scheduledId: id);
        await expectLater(
          store.cook(recipe, 4, {}, scheduledId: id),
          throwsStateError,
        );
        expect(store.stock.map((row) => row['quantity']), [300, 0]);
        expect(store.table('cooking_history').length, 1);
        expect(store.table('scheduled_meals')[id]!['cooked'], true);
      },
    );

    test(
      'buying moves an item to one pantry lot even if the action is repeated',
      () async {
        await store.addMissing([const Demand('rice', 600, 'g', [])]);
        await store.addMissing([const Demand('rice', 400, 'g', [])]);
        final item = store.shopping.single;
        expect(item['quantity'], 600);
        final id = item['id'] as String;
        await store.put('shopping_items', {...item, 'bought': true});
        await Future.wait([
          store.receiveShopping({id}),
          store.receiveShopping({id}),
        ]);
        expect(store.shopping, isEmpty);
        expect(store.stock.single['quantity'], 600);
      },
    );

    test('allergens filter suggestions and unsafe substitutions', () async {
      await store.put('family_members', {
        'id': 'member',
        'name': 'Tester',
        'allergies': ['milk'],
        'dislikes': [],
      });
      expect(
        store.safeRecipes().any((recipe) => recipe['id'] == 'crepes'),
        false,
      );
      expect(
        store.safeRecipes().any((recipe) => recipe['id'] == 'pasulj'),
        true,
      );
    });

    test(
      'reviewed counts preserve expiry dates and retries do not duplicate stock',
      () async {
        await store.put(
          'inventory',
          lot('expired', 'milk', 450, 'ml', expiry: '2026-12-06'),
        );
        await store.put('inventory', {
          ...lot('first', 'milk', 200, 'l', expiry: '2026-12-08'),
          'minimum': 80,
        });
        await store.put(
          'inventory',
          lot('later', 'milk', 300, 'ml', expiry: '2026-12-13'),
        );
        final review = comparePantryCounts(
          const [PantryCount('milk', 'ml', 350), PantryCount('rice', 'g', 500)],
          store.stock,
          week,
        );
        expect(review.first.before, 500);
        await store.savePantryCounts(review, when: week);
        await store.savePantryCounts(review, when: week);
        final stock = store.table('inventory');
        expect(stock['expired']!['quantity'], 450);
        expect(stock['first']!['quantity'], 50);
        expect(stock['first']!['expiry'], '2026-12-08');
        expect(stock['first']!['minimum'], 80);
        expect(stock['later']!['quantity'], 300);
        expect(
          stock.values
              .where((row) => row['ingredient'] == 'rice')
              .single['quantity'],
          500,
        );
      },
    );

    test('a stale count review leaves every grocery unchanged', () async {
      await store.put('inventory', lot('rice', 'rice', 200, 'g'));
      final review = comparePantryCounts(
        const [PantryCount('milk', 'ml', 500), PantryCount('rice', 'g', 300)],
        store.stock,
        week,
      );
      await store.put('inventory', lot('rice', 'rice', 250, 'g'));
      await expectLater(
        store.savePantryCounts(review, when: week),
        throwsStateError,
      );
      expect(store.stock.single['quantity'], 250);
      expect(store.stock.single['ingredient'], 'rice');
    });

    test(
      'invalid restore is rejected, valid backup survives reload and keeps device preferences',
      () async {
        await store.setDevice('language', 'en');
        final backup = store.export();
        await store.remove(
          'scheduled_meals',
          store.meal(week, 'lunch')!['id'] as String,
        );
        expect(store.week(week).length, 20);
        await expectLater(
          store.restore({'format': 'bad'}),
          throwsFormatException,
        );
        await store.restore(backup);
        final reopened = KitchenStore(db);
        await reopened.load();
        expect(reopened.week(week).length, 21);
        expect(reopened.english, true);
        expect(reopened.recipes['crepes']!['steps'], isNotEmpty);
        reopened.dispose();
      },
    );

    test('sync merges independent edits and reports same-record conflicts', () {
      final base = decodeRecords(store.export());
      final local = decodeRecords(store.export());
      final remote = decodeRecords(store.export());
      local['inventory']!['lot1'] = lot('lot1', 'rice', 500, 'g');
      remote['inventory']!['lot2'] = lot('lot2', 'milk', 400, 'ml');
      expect(mergeRecords(base, local, remote)['inventory']!.keys.toSet(), {
        'lot1',
        'lot2',
      });
      remote['inventory']!['lot1'] = lot('lot1', 'rice', 720, 'g');
      expect(
        () => mergeRecords(base, local, remote),
        throwsA(isA<SyncConflict>()),
      );
    });
  });
}
