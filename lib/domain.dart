import 'dart:math' as math;

typedef Json = Map<String, dynamic>;

String asText(Json row, String key, [String fallback = '']) =>
    row[key] is String ? row[key] as String : fallback;
int asInt(Json row, String key, int fallback) =>
    (row[key] as num?)?.toInt() ?? fallback;
double asDouble(Json row, String key, [double fallback = 0]) =>
    (row[key] as num?)?.toDouble() ?? fallback;
List<String> strings(Object? value) =>
    value is List ? value.cast<String>() : const [];
List<Json> rows(Object? value) => value is List ? value.cast<Json>() : const [];
String bilingual(bool en, String sr, String english) => en ? english : sr;
String localName(Json row, bool en) =>
    en ? asText(row, 'en', asText(row, 'sr')) : asText(row, 'sr');

const slots = ['breakfast', 'lunch', 'dinner', 'snack'];
const categories = [
  'fridge',
  'freezer',
  'pantry',
  'produce',
  'meat',
  'dairy',
  'spices',
  'drinks',
  'other',
];
const allergens = [
  'gluten',
  'milk',
  'egg',
  'soy',
  'fish',
  'nuts',
  'peanuts',
  'sesame',
  'mustard',
  'celery',
  'shellfish',
  'sulfites',
  'lupin',
  'molluscs',
];

String normalized(String value) {
  const accents = {'č': 'c', 'ć': 'c', 'š': 's', 'ž': 'z', 'đ': 'dj'};
  return value
      .toLowerCase()
      .trim()
      .replaceAllMapped(RegExp('[čćšžđ]'), (match) => accents[match[0]]!)
      .replaceAll(RegExp(r'\s+'), ' ');
}

DateTime day(DateTime value) => DateTime(value.year, value.month, value.day);
DateTime plusDays(DateTime value, int count) =>
    DateTime(value.year, value.month, value.day + count);
DateTime monday(DateTime value) => plusDays(value, 1 - value.weekday);
String dateKey(DateTime value) => day(value).toIso8601String().substring(0, 10);
DateTime atMinute(DateTime date, int minute) =>
    DateTime(date.year, date.month, date.day, minute ~/ 60, minute % 60);
bool isDate(String value) {
  final parsed = DateTime.tryParse(value);
  return parsed != null && dateKey(parsed) == value;
}

const units = ['g', 'kg', 'ml', 'l', 'pcs'];
String baseUnit(String unit) => switch (unit) {
  'g' || 'kg' => 'g',
  'ml' || 'l' => 'ml',
  'pcs' => 'pcs',
  _ => throw FormatException('Invalid unit'),
};
double baseQuantity(double quantity, String unit) =>
    quantity * (unit == 'kg' || unit == 'l' ? 1000 : 1);
double displayQuantity(double quantity, String unit) =>
    quantity / (unit == 'kg' || unit == 'l' ? 1000 : 1);
String quantityText(double value) =>
    value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
String unitText(String unit, bool en) => unit == 'pcs' && !en ? 'kom' : unit;
String amountText(double amount, String unit, bool en) =>
    '${quantityText(displayQuantity(amount, unit))} ${unitText(unit, en)}';
double? parseQuantity(String raw) {
  final number = double.tryParse(raw.trim().replaceAll(',', '.'));
  return number != null && number.isFinite && number >= 0 && number <= 1e7
      ? number
      : null;
}

String stockKey(String ingredient, String unit) =>
    '$ingredient:${baseUnit(unit)}';
const epsilon = 0.000001;

class Demand {
  const Demand(this.ingredient, this.quantity, this.unit, this.alternatives);
  factory Demand.fromJson(Json row, double multiplier) => Demand(
    row['ingredient'] as String,
    baseQuantity(asDouble(row, 'quantity') * multiplier, row['unit'] as String),
    baseUnit(row['unit'] as String),
    strings(row['alternatives']),
  );
  final String ingredient;
  final double quantity;
  final String unit;
  final List<String> alternatives;
  String get key => stockKey(ingredient, unit);
}

class Allocation {
  const Allocation(this.stock, this.demand, this.quantity);
  final Json stock;
  final Demand demand;
  final double quantity;
}

class MatchResult {
  const MatchResult(this.demands, this.used, this.missing, this.filled);
  final List<Demand> demands;
  final List<Allocation> used;
  final List<Demand> missing;
  final List<double> filled;
  int get percent => demands.isEmpty
      ? 0
      : (100 *
                List.generate(
                  demands.length,
                  (i) => filled[i] / demands[i].quantity,
                ).reduce((a, b) => a + b) /
                demands.length)
            .round();
  String get status => missing.isEmpty && demands.isNotEmpty
      ? 'ready'
      : missing.length <= 2
      ? 'almost'
      : 'shopping';
}

List<Demand> requiredIngredients(Json recipe, int portions) =>
    rows(recipe['ingredients'])
        .map(
          (line) =>
              Demand.fromJson(line, portions / asInt(recipe, 'servings', 4)),
        )
        .toList();
int minutes(Json recipe) =>
    asInt(recipe, 'prep', 0) +
    asInt(recipe, 'cook', 0) +
    asInt(recipe, 'rest', 0);

class PantryPool {
  PantryPool(Iterable<Json> stock)
    : lots = stock.toList()
        ..sort((a, b) {
          final expiry = asText(
            a,
            'expiry',
            '9999',
          ).compareTo(asText(b, 'expiry', '9999'));
          return expiry != 0
              ? expiry
              : asText(a, 'purchased').compareTo(asText(b, 'purchased'));
        }),
      remaining = {
        for (final lot in stock) lot['id'] as String: asDouble(lot, 'quantity'),
      };

  final List<Json> lots;
  final Map<String, double> remaining;

  List<Allocation> take(
    Demand demand,
    String ingredient,
    double quantity,
    DateTime when,
  ) {
    final result = <Allocation>[];
    for (final lot in lots) {
      if (quantity <= epsilon) break;
      final id = lot['id'] as String;
      final available = remaining[id]!;
      if (lot['ingredient'] != ingredient ||
          baseUnit(lot['unit'] as String) != demand.unit ||
          available <= epsilon ||
          asText(lot, 'expiry', '9999').compareTo(dateKey(when)) < 0) {
        continue;
      }
      final used = math.min(quantity, available);
      result.add(Allocation(lot, demand, used));
      remaining[id] = available - used;
      quantity -= used;
    }
    return result;
  }
}

typedef TimedDemand = ({Demand demand, DateTime when});

MatchResult allocate(List<TimedDemand> needs, PantryPool pool) {
  final used = <Allocation>[];
  final filled = List<double>.filled(needs.length, 0);
  void reserve(int index, String ingredient) {
    final entry = needs[index];
    final portion = pool.take(
      entry.demand,
      ingredient,
      entry.demand.quantity - filled[index],
      entry.when,
    );
    used.addAll(portion);
    for (final item in portion) {
      filled[index] += item.quantity;
    }
  }

  for (var i = 0; i < needs.length; i++) {
    reserve(i, needs[i].demand.ingredient);
  }
  for (var i = 0; i < needs.length; i++) {
    for (final alternative in needs[i].demand.alternatives) {
      if (filled[i] >= needs[i].demand.quantity - epsilon) break;
      reserve(i, alternative);
    }
  }
  return MatchResult(needs.map((item) => item.demand).toList(), used, [
    for (var i = 0; i < needs.length; i++)
      if (needs[i].demand.quantity - filled[i] > epsilon)
        Demand(
          needs[i].demand.ingredient,
          needs[i].demand.quantity - filled[i],
          needs[i].demand.unit,
          const [],
        ),
  ], filled);
}

MatchResult matchRecipe(
  Json recipe,
  int portions,
  Iterable<Json> inventory,
  DateTime when,
) => allocate(
  requiredIngredients(
    recipe,
    portions,
  ).map((demand) => (demand: demand, when: when)).toList(),
  PantryPool(inventory),
);

Map<String, Demand> mergeDemands(Iterable<Demand> demands) {
  final result = <String, Demand>{};
  for (final demand in demands) {
    final previous = result[demand.key]?.quantity ?? 0;
    result[demand.key] = Demand(
      demand.ingredient,
      previous + demand.quantity,
      demand.unit,
      const [],
    );
  }
  return result;
}

Map<String, Demand> planShortages({
  required Iterable<Json> scheduled,
  required Map<String, Json> recipes,
  required Iterable<Json> inventory,
  DateTime? today,
}) {
  final needs = <TimedDemand>[];
  final earliest = day(today ?? DateTime.now());
  final sorted = scheduled.toList()
    ..sort((a, b) => asText(a, 'date').compareTo(asText(b, 'date')));
  for (final meal in sorted) {
    if (meal['cooked'] == true) continue;
    final recipe = recipes[meal['recipe']];
    if (recipe == null) continue;
    final date = DateTime.parse(meal['date'] as String);
    for (final demand in requiredIngredients(
      recipe,
      asInt(meal, 'servings', 4),
    )) {
      needs.add((
        demand: demand,
        when: date.isBefore(earliest) ? earliest : date,
      ));
    }
  }
  return mergeDemands(allocate(needs, PantryPool(inventory)).missing);
}

bool fitsFamily(
  Json recipe,
  Json profile,
  Map<String, Json> ingredients, {
  Iterable<Json> members = const [],
}) {
  final avoids = {
    ...strings(profile['allergies']),
    for (final member in members) ...strings(member['allergies']),
  }.map(normalized).toSet();
  final dislikes = {
    ...strings(profile['dislikes']),
    for (final member in members) ...strings(member['dislikes']),
  }.map(normalized).toSet();
  if ((profile['vegetarian'] == true ||
          members.any((member) => member['vegetarian'] == true)) &&
      recipe['vegetarian'] != true) {
    return false;
  }
  if (strings(recipe['allergens']).map(normalized).any(avoids.contains)) {
    return false;
  }
  if (avoids.isNotEmpty && recipe['reviewed'] != true) return false;
  for (final line in rows(recipe['ingredients'])) {
    final item = ingredients[line['ingredient']];
    if (item == null) return false;
    if (strings(item['allergens']).map(normalized).any(avoids.contains)) {
      return false;
    }
    if ([
      item['id'] as String,
      asText(item, 'sr'),
      asText(item, 'en'),
      ...strings(item['aliases']),
    ].map(normalized).any(dislikes.contains)) {
      return false;
    }
  }
  return true;
}

Iterable<Json> suitableRecipes(
  Iterable<Json> recipes,
  Json profile,
  Map<String, Json> ingredients,
  Iterable<Json> members,
) sync* {
  final allergies = {
    ...strings(profile['allergies']),
    for (final member in members) ...strings(member['allergies']),
  }.map(normalized).toSet();
  for (final recipe in recipes) {
    if (!fitsFamily(recipe, profile, ingredients, members: members)) continue;
    if (allergies.isEmpty) {
      yield recipe;
    } else {
      yield {
        ...recipe,
        'ingredients': [
          for (final line in rows(recipe['ingredients']))
            {
              ...line,
              'alternatives': strings(line['alternatives'])
                  .where(
                    (id) =>
                        ingredients.containsKey(id) &&
                        !strings(
                          ingredients[id]!['allergens'],
                        ).map(normalized).any(allergies.contains),
                  )
                  .toList(),
            },
        ],
      };
    }
  }
}

String mealId(String date, String slot) => '$date:$slot';

List<Json> makeWeek({
  required DateTime start,
  required Iterable<Json> recipes,
  required Iterable<Json> existing,
  required Iterable<Json> inventory,
  required Json profile,
  required Set<String> favorites,
  required Iterable<Json> history,
  int shuffle = 0,
  bool snacks = false,
}) {
  final startKey = dateKey(start);
  final endKey = dateKey(plusDays(start, 7));
  final saved = {for (final meal in existing) meal['id'] as String: meal};
  final week = saved.values.where((meal) {
    final date = meal['date'] as String;
    return date.compareTo(startKey) >= 0 && date.compareTo(endKey) < 0;
  });
  final reserved = week.where(
    (meal) => meal['locked'] == true || meal['cooked'] == true,
  );
  final used = <String, int>{};
  final frequentlyUsed = <String, int>{};
  final recent = history.map((row) => row['recipe']).toSet();
  final recipeMap = {
    for (final recipe in recipes) recipe['id'] as String: recipe,
  };
  final pool = PantryPool(inventory);
  for (final meal in reserved) {
    final recipe = recipeMap[meal['recipe']];
    final id = meal['recipe'] as String;
    used[id] = (used[id] ?? 0) + 1;
    if (recipe != null && meal['cooked'] != true) {
      final date = DateTime.parse(meal['date'] as String);
      allocate(
        requiredIngredients(
          recipe,
          asInt(meal, 'servings', 4),
        ).map((demand) => (demand: demand, when: date)).toList(),
        pool,
      );
    }
  }
  final result = <Json>[];
  final portions = asInt(profile, 'servings', 4);
  final cuisines = strings(profile['cuisines']);
  final time = asInt(profile, 'maxTime', 90);
  final lowBudget =
      profile['budgetFriendly'] == true || asDouble(profile, 'budget') > 0;
  for (var offset = 0; offset < 7; offset++) {
    final current = plusDays(start, offset);
    final date = dateKey(current);
    for (final slot in slots) {
      final id = mealId(date, slot);
      final old = saved[id];
      if (old != null && (old['locked'] == true || old['cooked'] == true)) {
        result.add(old);
        continue;
      }
      if (slot == 'snack' && !snacks) {
        if (old != null) result.add(old);
        continue;
      }
      Json? best;
      var bestScore = -double.infinity;
      final random = math.Random(
        current.millisecondsSinceEpoch ~/ 60000 +
            shuffle * 851 +
            slots.indexOf(slot),
      );
      for (final recipe in recipeMap.values.where(
        (item) => item['slot'] == slot,
      )) {
        final rid = recipe['id'] as String;
        final preview = PantryPool(pool.lots)..remaining.addAll(pool.remaining);
        final demand = requiredIngredients(recipe, portions);
        final matchup = allocate(
          demand.map((item) => (demand: item, when: current)).toList(),
          preview,
        );
        final expires = matchup.used.where((allocation) {
          final date = asText(allocation.stock, 'expiry', '9999');
          return date.compareTo(dateKey(plusDays(current, 3))) <= 0;
        }).length;
        final reuse = demand
            .where((item) => frequentlyUsed.containsKey(item.ingredient))
            .length;
        final score =
            matchup.percent * .35 +
            expires * 10 +
            reuse * 2 +
            (favorites.contains(rid) ? 9 : 0) +
            (cuisines.contains(recipe['cuisine']) ? 13 : 0) +
            (lowBudget && recipe['budget'] == true ? 16 : 0) -
            math.max(0, minutes(recipe) - time) * .5 -
            (used[rid] ?? 0) * 120 -
            (recent.contains(rid) ? 10 : 0) -
            (old?['recipe'] == rid && shuffle > 0 ? 18 : 0) +
            random.nextDouble() * 8;
        if (score > bestScore) {
          best = recipe;
          bestScore = score;
        }
      }
      if (best == null) continue;
      final rid = best['id'] as String;
      used[rid] = (used[rid] ?? 0) + 1;
      final demand = requiredIngredients(best, portions);
      for (final item in demand) {
        frequentlyUsed[item.ingredient] =
            (frequentlyUsed[item.ingredient] ?? 0) + 1;
      }
      allocate(
        demand.map((item) => (demand: item, when: current)).toList(),
        pool,
      );
      result.add({
        'id': id,
        'date': date,
        'slot': slot,
        'recipe': rid,
        'servings': portions,
      });
    }
  }
  return result;
}
