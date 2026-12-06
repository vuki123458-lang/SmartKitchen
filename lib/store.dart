import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';

import 'domain.dart';
import 'pantry_counts.dart';

const dataTables = [
  'households',
  'family_members',
  'preferences',
  'ingredients',
  'recipes',
  'inventory',
  'meal_plans',
  'scheduled_meals',
  'shopping_lists',
  'shopping_items',
  'favorites',
  'cooking_history',
];
const settingTable = 'application_settings';
const tables = [...dataTables, settingTable];
const databaseVersion = 2;
const maxBackupBytes = 32 * 1024 * 1024;

typedef Records = Map<String, Map<String, Json>>;

final _random = Random.secure();
String uid() => List.generate(
  16,
  (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();

Records emptyRecords() => {for (final table in tables) table: {}};
Json defaults() => {
  'id': 'family',
  'members': 4,
  'servings': 4,
  'maxTime': 60,
  'budget': 0,
  'vegetarian': false,
  'allergies': <String>[],
  'dislikes': <String>[],
  'cuisines': <String>[],
};

Future<Database> openKitchenDatabase(String path, {DatabaseFactory? factory}) =>
    (factory ?? databaseFactory).openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: databaseVersion,
        onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) => _migrate(db, 0),
        onUpgrade: (db, oldVersion, newVersion) => _migrate(db, oldVersion),
      ),
    );

Future<void> _migrate(Database db, int oldVersion) async {
  if (oldVersion < 1) {
    for (final table in tables) {
      await db.execute(
        'CREATE TABLE $table (id TEXT PRIMARY KEY NOT NULL, data TEXT NOT NULL)',
      );
    }
    for (final table in ['recipe_ingredients', 'recipe_steps']) {
      await db.execute('''
        CREATE TABLE $table (
          recipe_id TEXT NOT NULL REFERENCES recipes(id) ON DELETE CASCADE,
          position INTEGER NOT NULL CHECK(position >= 0),
          data TEXT NOT NULL,
          PRIMARY KEY(recipe_id, position)
        )
      ''');
    }
  }
  if (oldVersion < 2) {
    await db.execute(
      'CREATE TABLE device_meta (id TEXT PRIMARY KEY NOT NULL, data TEXT NOT NULL)',
    );
  }
}

Json packageRecords(Records data) => {
  'format': 'smartkitchen',
  'version': 1,
  'tables': {
    for (final table in dataTables) table: data[table]!.values.toList(),
  },
};

Records decodeRecords(Object? value) {
  if (value is! Json ||
      value['format'] != 'smartkitchen' ||
      value['version'] != 1 ||
      value['tables'] is! Json) {
    throw const FormatException('Unsupported SmartKitchen backup');
  }
  final source = value['tables'] as Json;
  final result = emptyRecords();
  for (final table in dataTables) {
    final list = source[table];
    if (list is! List || list.length > 50000) {
      throw const FormatException('Invalid backup table');
    }
    for (final row in list) {
      if (row is! Json ||
          row['id'] is! String ||
          (row['id'] as String).isEmpty ||
          result[table]!.containsKey(row['id'])) {
        throw const FormatException('Invalid or duplicate record');
      }
      result[table]![row['id'] as String] = row;
    }
  }
  validateRecords(result);
  return result;
}

void validateRecords(Records data) {
  bool validQuantity(Object? value, {bool positive = false}) =>
      value is num &&
      value.isFinite &&
      value >= 0 &&
      value <= 1e10 &&
      (!positive || value > 0);
  bool integer(Object? value, int min, int max) =>
      value is int && value >= min && value <= max;
  bool text(Object? value) =>
      value is String && value.trim().isNotEmpty && value.length <= 20000;
  bool date(Object? value) => value is String && isDate(value);
  bool stringList(Object? value) =>
      value is List && value.every((item) => item is String);
  void check(bool condition, String issue) {
    if (!condition) throw FormatException(issue);
  }

  final profile = data['preferences']!['family'];
  check(
    profile != null &&
        integer(profile['servings'], 1, 50) &&
        integer(profile['members'], 1, 50) &&
        integer(profile['maxTime'], 1, 600) &&
        validQuantity(profile['budget']) &&
        stringList(profile['allergies']) &&
        stringList(profile['dislikes']) &&
        stringList(profile['cuisines']),
    'Invalid family preferences',
  );
  check(
    data['households']!.containsKey('home') &&
        data['shopping_lists']!.containsKey('main'),
    'Missing household or shopping list',
  );
  final ingredients = data['ingredients']!;
  final recipes = data['recipes']!;
  for (final item in ingredients.values) {
    check(
      text(item['sr']) &&
          text(item['en']) &&
          categories.contains(item['category']) &&
          stringList(item['aliases']) &&
          stringList(item['allergens']),
      'Invalid ingredient',
    );
  }
  for (final recipe in recipes.values) {
    check(
      text(recipe['sr']) &&
          text(recipe['en']) &&
          slots.contains(recipe['slot']) &&
          text(recipe['cuisine']) &&
          integer(recipe['servings'], 1, 50) &&
          integer(recipe['prep'], 0, 600) &&
          integer(recipe['cook'], 0, 1440) &&
          recipe['ingredients'] is List &&
          rows(recipe['ingredients']).isNotEmpty &&
          recipe['steps'] is List &&
          rows(recipe['steps']).isNotEmpty &&
          stringList(recipe['allergens']),
      'Invalid recipe',
    );
    final photo = recipe['photo'];
    check(
      photo == null ||
          (photo is String &&
              photo.length <= 7 * 1024 * 1024 &&
              (photo.startsWith('base64:') ||
                  RegExp(
                    r'^assets/photos/[a-z0-9_-]+\.(?:jpg|webp|png)$',
                  ).hasMatch(photo))),
      'Invalid photo',
    );
    for (final line in rows(recipe['ingredients'])) {
      check(
        ingredients.containsKey(line['ingredient']) &&
            units.contains(line['unit']) &&
            validQuantity(line['quantity'], positive: true) &&
            stringList(line['alternatives']) &&
            strings(line['alternatives']).every(ingredients.containsKey),
        'Invalid recipe quantity',
      );
    }
    for (final step in rows(recipe['steps'])) {
      check(text(step['sr']) && text(step['en']), 'Invalid recipe step');
    }
  }
  for (final lot in data['inventory']!.values) {
    check(
      ingredients.containsKey(lot['ingredient']) &&
          units.contains(lot['unit']) &&
          validQuantity(lot['quantity']) &&
          validQuantity(lot['minimum']) &&
          categories.contains(lot['location']) &&
          date(lot['purchased']) &&
          (lot['expiry'] == null || date(lot['expiry'])),
      'Invalid inventory lot',
    );
  }
  void checkMeal(Json meal) {
    check(
      recipes.containsKey(meal['recipe']) &&
          slots.contains(meal['slot']) &&
          integer(meal['servings'], 1, 50),
      'Invalid scheduled meal',
    );
  }

  for (final meal in data['scheduled_meals']!.values) {
    checkMeal(meal);
    check(
      date(meal['date']) &&
          meal['id'] == mealId(meal['date'] as String, meal['slot'] as String),
      'Invalid scheduled date',
    );
  }
  for (final plan in data['meal_plans']!.values) {
    check(text(plan['name']) && plan['meals'] is List, 'Invalid favorite plan');
    for (final meal in rows(plan['meals'])) {
      checkMeal(meal);
      check(integer(meal['offset'], 0, 6), 'Invalid favorite plan day');
    }
  }
  for (final item in data['shopping_items']!.values) {
    check(
      ingredients.containsKey(item['ingredient']) &&
          units.contains(item['unit']) &&
          validQuantity(item['quantity'], positive: true) &&
          validQuantity(item['price']),
      'Invalid shopping item',
    );
  }
  for (final favorite in data['favorites']!.values) {
    check(recipes.containsKey(favorite['id']), 'Invalid favorite recipe');
  }
  for (final member in data['family_members']!.values) {
    check(
      text(member['name']) &&
          stringList(member['allergies']) &&
          stringList(member['dislikes']),
      'Invalid family member',
    );
  }
}

class KitchenStore extends ChangeNotifier {
  KitchenStore(this.db);
  final Database db;
  Records _data = emptyRecords();
  Future<void> _pending = Future.value();
  final Set<String> _knownTables = tables.toSet();

  Map<String, Json> table(String name) => Map.unmodifiable(_data[name]!);
  Json get profile => _data['preferences']!['family']!;
  Json get settings => _data[settingTable]!['device'] ?? {};
  Map<String, Json> get ingredients => table('ingredients');
  Map<String, Json> get recipes => table('recipes');
  Iterable<Json> get stock => table('inventory').values;
  Iterable<Json> get meals => table('scheduled_meals').values;
  Iterable<Json> get shopping => table('shopping_items').values;
  Iterable<Json> get members => table('family_members').values;
  Set<String> get favorites => table('favorites').keys.toSet();
  int get servings => asInt(profile, 'servings', 4);
  bool get english => settings['language'] == 'en';
  String tr(String sr, String en) => bilingual(english, sr, en);
  String name(Json item) => localName(item, english);
  String ingredientName(String id) =>
      ingredients[id] == null ? id : name(ingredients[id]!);
  String? findIngredient(String query) => lookupIngredient(ingredients, query);
  Json? meal(DateTime date, String slot) =>
      table('scheduled_meals')[mealId(dateKey(date), slot)];

  Future<void> load({AssetBundle? assets, DateTime? current}) async {
    for (final table in tables) {
      for (final record in await db.query(table, orderBy: 'rowid')) {
        _data[table]![record['id'] as String] =
            jsonDecode(record['data'] as String) as Json;
      }
    }
    for (final recipe in _data['recipes']!.values) {
      for (final section in ['ingredients', 'steps']) {
        final lines = await db.query(
          'recipe_$section',
          where: 'recipe_id = ?',
          whereArgs: [recipe['id']],
          orderBy: 'position',
        );
        recipe[section] = lines
            .map((line) => jsonDecode(line['data'] as String) as Json)
            .toList();
      }
    }
    if (_data['households']!.isNotEmpty) return;
    final bundle = assets ?? rootBundle;
    final seedIngredients = rows(
      jsonDecode(await bundle.loadString('assets/ingredients.json')),
    );
    final seedRecipes = rows(
      jsonDecode(await bundle.loadString('assets/recipes.json')),
    );
    final today = current ?? DateTime.now();
    await change((data) {
      data['households']!['home'] = {'id': 'home', 'name': 'SmartKitchen'};
      data['shopping_lists']!['main'] = {'id': 'main', 'name': 'SmartKitchen'};
      data['preferences']!['family'] = defaults();
      for (final item in seedIngredients) {
        data['ingredients']![item['id'] as String] = item;
      }
      for (final recipe in seedRecipes) {
        data['recipes']![recipe['id'] as String] = recipe;
      }
      final week = makeWeek(
        start: monday(today),
        recipes: seedRecipes,
        existing: [],
        inventory: [],
        profile: defaults(),
        favorites: {},
        history: [],
      );
      for (final meal in week) {
        data['scheduled_meals']![meal['id'] as String] = meal;
      }
      data['meal_plans']!['sample'] = {
        'id': 'sample',
        'name': 'Primer jelovnika / Sample week',
        'meals': _template(week, monday(today)),
      };
    });
  }

  Future<T> _serial<T>(Future<T> Function() operation) {
    final result = _pending.then((_) => operation());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> change(void Function(Records) update) => _serial(() async {
    final next = {
      for (final table in tables) table: Map<String, Json>.of(_data[table]!),
    };
    update(next);
    await _commit(next);
  });

  Future<void> _commit(
    Records next, {
    Map<String, Json> meta = const {},
  }) async {
    validateRecords(next);
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final table in tables) {
        final previous = _data[table]!;
        final updated = next[table]!;
        for (final id in previous.keys.where(
          (id) => !updated.containsKey(id),
        )) {
          batch.delete(table, where: 'id = ?', whereArgs: [id]);
        }
        for (final entry in updated.entries) {
          final id = entry.key;
          final row = entry.value;
          if (identical(previous[id], row) ||
              jsonEncode(previous[id]) == jsonEncode(row)) {
            continue;
          }
          final payload = Map<String, dynamic>.of(row);
          if (table == 'recipes') {
            payload.remove('ingredients');
            payload.remove('steps');
          }
          final sqlRow = {'id': id, 'data': jsonEncode(payload)};
          if (previous.containsKey(id)) {
            batch.update(table, sqlRow, where: 'id = ?', whereArgs: [id]);
          } else {
            batch.insert(table, sqlRow);
          }
          if (table == 'recipes') {
            for (final section in ['ingredients', 'steps']) {
              final child = 'recipe_$section';
              batch.delete(child, where: 'recipe_id = ?', whereArgs: [id]);
              final lines = rows(row[section]);
              for (var i = 0; i < lines.length; i++) {
                batch.insert(child, {
                  'recipe_id': id,
                  'position': i,
                  'data': jsonEncode(lines[i]),
                });
              }
            }
          }
        }
      }
      for (final entry in meta.entries) {
        batch.insert('device_meta', {
          'id': entry.key,
          'data': jsonEncode(entry.value),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
    _data = next;
    notifyListeners();
  }

  Future<Json?> readMeta(String id) async {
    final rows = await db.query(
      'device_meta',
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty
        ? null
        : jsonDecode(rows.first['data'] as String) as Json;
  }

  Future<void> applySync(
    Records remote,
    String key,
    Json base, {
    required String expectedLocal,
  }) => _serial(() async {
    if (jsonEncode(export()) != expectedLocal) {
      throw StateError('Household data changed during sync');
    }
    remote[settingTable] = _data[settingTable]!;
    await _commit(remote, meta: {key: base});
  });

  Json export() => packageRecords(_data);
  Future<void> restore(Json document) async {
    final restored = decodeRecords(document);
    await change((data) {
      for (final table in dataTables) {
        data[table] = restored[table]!;
      }
    });
  }

  Future<void> put(String table, Json value) {
    if (!_knownTables.contains(table)) throw ArgumentError.value(table);
    return change((data) => data[table]![value['id'] as String] = value);
  }

  Future<void> remove(String table, String id) =>
      change((data) => data[table]!.remove(id));
  Future<void> setDevice(String key, Object? value) => change((data) {
    data[settingTable]!['device'] = {
      ...?data[settingTable]!['device'],
      'id': 'device',
      key: value,
    };
  });
  Future<void> setDevices(Json values) => change((data) {
    data[settingTable]!['device'] = {
      ...?data[settingTable]!['device'],
      ...values,
      'id': 'device',
    };
  });

  Future<void> toggleFavorite(String recipe) => change((data) {
    final favorites = data['favorites']!;
    if (favorites.remove(recipe) == null) favorites[recipe] = {'id': recipe};
  });

  Iterable<Json> safeRecipes({Records? data}) {
    final source = data ?? _data;
    return suitableRecipes(
      source['recipes']!.values,
      source['preferences']!['family']!,
      source['ingredients']!,
      source['family_members']!.values,
    );
  }

  Json forMatching(Json recipe) {
    final allowed = safeRecipes()
        .where((item) => item['id'] == recipe['id'])
        .firstOrNull;
    if (allowed != null) return allowed;
    return {
      ...recipe,
      'ingredients': [
        for (final line in rows(recipe['ingredients']))
          {...line, 'alternatives': <String>[]},
      ],
    };
  }

  MatchResult match(Json recipe, int servings, [DateTime? date]) =>
      matchRecipe(forMatching(recipe), servings, stock, date ?? DateTime.now());

  Future<void> generate(
    DateTime start, {
    required bool snacks,
    required int shuffle,
  }) => change((data) {
    final week = makeWeek(
      start: start,
      recipes: safeRecipes(data: data),
      existing: data['scheduled_meals']!.values,
      inventory: data['inventory']!.values,
      profile: data['preferences']!['family']!,
      favorites: data['favorites']!.keys.toSet(),
      history: data['cooking_history']!.values.toList().reversed.take(21),
      shuffle: shuffle,
      snacks: snacks,
    );
    final all = data['scheduled_meals']!;
    final from = dateKey(start);
    final until = dateKey(plusDays(start, 7));
    all.removeWhere(
      (_, meal) =>
          asText(meal, 'date').compareTo(from) >= 0 &&
          asText(meal, 'date').compareTo(until) < 0,
    );
    for (final meal in week) {
      all[meal['id'] as String] = meal;
    }
  });

  Future<void> schedule(
    DateTime date,
    String slot,
    Json recipe,
    int portions,
  ) => change((data) {
    final key = dateKey(date);
    final id = mealId(key, slot);
    final existing = data['scheduled_meals']![id];
    if (existing?['locked'] == true || existing?['cooked'] == true) {
      throw StateError('Meal is locked or cooked');
    }
    data['scheduled_meals']![id] = {
      'id': id,
      'date': key,
      'slot': slot,
      'recipe': recipe['id'],
      'servings': portions,
    };
  });

  Future<void> move(String id, DateTime destination, String slot) =>
      change((data) {
        final meals = data['scheduled_meals']!;
        final current = meals[id];
        if (current == null ||
            current['locked'] == true ||
            current['cooked'] == true) {
          throw StateError('Meal cannot be moved');
        }
        final date = dateKey(destination);
        final target = mealId(date, slot);
        if (id == target) return;
        final other = meals[target];
        if (other?['locked'] == true || other?['cooked'] == true) {
          throw StateError('Destination is locked');
        }
        meals.remove(id);
        meals[target] = {...current, 'id': target, 'date': date, 'slot': slot};
        if (other != null) {
          meals[id] = {
            ...other,
            'id': id,
            'date': current['date'],
            'slot': current['slot'],
          };
        }
      });

  List<Json> week(DateTime start) {
    final end = dateKey(plusDays(start, 7));
    final first = dateKey(start);
    return meals
        .where(
          (meal) =>
              asText(meal, 'date').compareTo(first) >= 0 &&
              asText(meal, 'date').compareTo(end) < 0,
        )
        .toList();
  }

  List<Json> _template(Iterable<Json> meals, DateTime start) => [
    for (var i = 0; i < 7; i++)
      for (final meal in meals.where(
        (item) => item['date'] == dateKey(plusDays(start, i)),
      ))
        {
          'offset': i,
          'slot': meal['slot'],
          'recipe': meal['recipe'],
          'servings': meal['servings'],
        },
  ];

  Future<void> savePlan(DateTime start, String name) => put('meal_plans', {
    'id': uid(),
    'name': name,
    'meals': _template(week(start), start),
  });

  Future<void> loadPlan(DateTime start, Json plan) => change((data) {
    final scheduled = data['scheduled_meals']!;
    for (final item in rows(plan['meals'])) {
      final date = dateKey(plusDays(start, item['offset'] as int));
      final slot = item['slot'] as String;
      final id = mealId(date, slot);
      if (scheduled[id]?['locked'] == true ||
          scheduled[id]?['cooked'] == true) {
        continue;
      }
      scheduled[id] = {
        'id': id,
        'date': date,
        'slot': slot,
        'recipe': item['recipe'],
        'servings': item['servings'],
      };
    }
  });

  Future<void> removeRecipe(String id) => change((data) {
    data['recipes']!.remove(id);
    data['favorites']!.remove(id);
    data['scheduled_meals']!.removeWhere((_, row) => row['recipe'] == id);
    data['meal_plans']!.updateAll(
      (_, row) => {
        ...row,
        'meals': rows(
          row['meals'],
        ).where((meal) => meal['recipe'] != id).toList(),
      },
    );
  });

  Iterable<Json> expiring(DateTime today) => stock.where(
    (lot) =>
        asText(lot, 'expiry', '9999').compareTo(dateKey(plusDays(today, 3))) <=
            0 &&
        asDouble(lot, 'quantity') > epsilon,
  );

  Future<void> savePantryCounts(
    List<PantryCountChange> reviewed, {
    DateTime? when,
  }) => change((data) {
    final today = when ?? DateTime.now();
    final inventory = data['inventory']!;
    final expected = {
      for (final change in reviewed) change.count.key: change.before,
    };
    final current = comparePantryCounts(
      reviewed.map((change) => change.count),
      inventory.values,
      today,
    );
    for (final entry in current.where((entry) => entry.changed)) {
      if ((expected[entry.count.key]! - entry.before).abs() > epsilon) {
        throw StateError('Stock changed after review');
      }
    }
    for (final lot in reconcilePantryCounts(
      inventory.values,
      current,
      today,
      (count, addition) => {
        'id': uid(),
        'ingredient': count.ingredient,
        'unit': baseUnit(count.unit),
        'quantity': addition,
        'minimum': 0,
        'location': data['ingredients']![count.ingredient]!['category'],
        'purchased': dateKey(today),
      },
    )) {
      inventory[lot['id'] as String] = lot;
    }
  });

  List<Demand> lowStock(DateTime today) {
    final minimums = <String, ({Json lot, double minimum, double available})>{};
    for (final lot in stock) {
      final key = stockKey(lot['ingredient'] as String, lot['unit'] as String);
      final previous = minimums[key];
      minimums[key] = (
        lot: lot,
        minimum: max(previous?.minimum ?? 0, asDouble(lot, 'minimum')),
        available:
            (previous?.available ?? 0) +
            (asText(lot, 'expiry', '9999').compareTo(dateKey(today)) >= 0
                ? asDouble(lot, 'quantity')
                : 0),
      );
    }
    return [
      for (final item in minimums.values)
        if (item.minimum - item.available > epsilon)
          Demand(
            item.lot['ingredient'] as String,
            item.minimum - item.available,
            baseUnit(item.lot['unit'] as String),
            const [],
          ),
    ];
  }

  Future<void> addMissing(Iterable<Demand> missing) => change((data) {
    final list = data['shopping_items']!;
    for (final need in mergeDemands(missing).values) {
      final existing = list.values
          .where(
            (item) =>
                item['bought'] != true &&
                item['source'] == 'manual' &&
                stockKey(
                      item['ingredient'] as String,
                      item['unit'] as String,
                    ) ==
                    need.key,
          )
          .firstOrNull;
      final id = asText(existing ?? {}, 'id').isEmpty
          ? uid()
          : existing!['id'] as String;
      final already = list.values
          .where(
            (item) =>
                item['bought'] != true &&
                stockKey(
                      item['ingredient'] as String,
                      item['unit'] as String,
                    ) ==
                    need.key,
          )
          .fold<double>(0, (sum, item) => sum + asDouble(item, 'quantity'));
      if (already >= need.quantity - epsilon) continue;
      list[id] = {
        ...?existing,
        'id': id,
        'ingredient': need.ingredient,
        'unit': need.unit,
        'quantity':
            asDouble(existing ?? {}, 'quantity') + need.quantity - already,
        'source': 'manual',
        'price': asDouble(existing ?? {}, 'price'),
        'bought': false,
      };
    }
  });

  Future<void> generateShopping(DateTime start) => change((data) {
    final first = dateKey(start);
    final source = 'week:$first';
    final end = dateKey(plusDays(start, 7));
    final schedule = data['scheduled_meals']!.values.where(
      (meal) =>
          asText(meal, 'date').compareTo(first) >= 0 &&
          asText(meal, 'date').compareTo(end) < 0,
    );
    final upcoming = planShortages(
      scheduled: schedule,
      recipes: {
        for (final recipe in data['recipes']!.values)
          recipe['id'] as String: forMatching(recipe),
      },
      inventory: data['inventory']!.values,
    );
    final list = data['shopping_items']!;
    final previous = Map<String, Json>.of(list);
    list.removeWhere(
      (_, row) => row['source'] == source && row['bought'] != true,
    );
    for (final item in upcoming.values) {
      final ordered = list.values
          .where(
            (row) =>
                stockKey(row['ingredient'] as String, row['unit'] as String) ==
                item.key,
          )
          .fold<double>(0, (sum, row) => sum + asDouble(row, 'quantity'));
      final need = item.quantity - ordered;
      if (need <= epsilon) continue;
      final baseId = '$source:${item.key}';
      final id = list.containsKey(baseId) ? uid() : baseId;
      final old = previous[id];
      list[id] = {
        'id': id,
        'ingredient': item.ingredient,
        'unit': item.unit,
        'source': source,
        'quantity': need,
        'bought': false,
        'price': asDouble(old ?? {}, 'price'),
      };
    }
  });

  Future<void> receiveShopping(Set<String> ids) => change((data) {
    for (final id in ids) {
      final item = data['shopping_items']![id];
      if (item == null || item['bought'] != true) continue;
      final lot = uid();
      final ingredient = data['ingredients']![item['ingredient']]!;
      data['inventory']![lot] = {
        'id': lot,
        'ingredient': item['ingredient'],
        'unit': item['unit'],
        'quantity': item['quantity'],
        'minimum': 0,
        'location': ingredient['category'],
        'purchased': dateKey(DateTime.now()),
      };
      data['shopping_items']!.remove(id);
    }
  });

  Future<void> cook(
    Json recipe,
    int portions,
    Map<String, double> deductions, {
    String? scheduledId,
  }) => change((data) {
    final scheduled = data['scheduled_meals']![scheduledId];
    if (scheduledId != null &&
        (scheduled == null ||
            scheduled['cooked'] == true ||
            scheduled['recipe'] != recipe['id'])) {
      throw StateError('Meal changed or was already cooked');
    }
    for (final entry in deductions.entries) {
      if (!entry.value.isFinite || entry.value < 0) {
        throw StateError('Invalid inventory deduction');
      }
      if (entry.value <= epsilon) continue;
      final lot = data['inventory']![entry.key];
      if (lot == null ||
          !entry.value.isFinite ||
          asText(lot, 'expiry', '9999').compareTo(dateKey(DateTime.now())) <
              0 ||
          entry.value - asDouble(lot, 'quantity') > epsilon) {
        throw StateError('Inventory changed. Review the available quantities');
      }
      data['inventory']![entry.key] = {
        ...lot,
        'quantity': max(0, asDouble(lot, 'quantity') - entry.value),
      };
    }
    final id = uid();
    data['cooking_history']![id] = {
      'id': id,
      'recipe': recipe['id'],
      'sr': recipe['sr'],
      'en': recipe['en'],
      'servings': portions,
      'at': DateTime.now().toIso8601String(),
      'used': deductions,
    };
    if (scheduled != null) {
      data['scheduled_meals']![scheduledId!] = {
        ...scheduled,
        'cooked': true,
        'servings': portions,
      };
    }
  });
}

String? lookupIngredient(Map<String, Json> ingredients, String query) {
  final key = normalized(query);
  if (key.isEmpty) return null;
  for (final item in ingredients.values) {
    final possible = [
      item['id'] as String,
      asText(item, 'sr'),
      asText(item, 'en'),
      ...strings(item['aliases']),
    ];
    if (possible.map(normalized).contains(key)) return item['id'] as String;
  }
  return null;
}

String ensureIngredient(Records data, String name, String category) {
  final existing = lookupIngredient(data['ingredients']!, name);
  if (existing != null) return existing;
  final id = uid();
  data['ingredients']![id] = {
    'id': id,
    'sr': name.trim(),
    'en': name.trim(),
    'category': category,
    'aliases': <String>[],
    'allergens': <String>[],
  };
  return id;
}
