import 'domain.dart';
import 'pantry_counts.dart';

const _unitNames = {
  'g': 'g',
  'grams': 'g',
  'gram': 'g',
  'kg': 'kg',
  'ml': 'ml',
  'l': 'l',
  'pcs': 'pcs',
  'pieces': 'pcs',
  'piece': 'pcs',
  'kom': 'pcs',
};

final _separators = RegExp(r'[;\r\n]|(?<!\d),|,(?!\d)');
final _leadingAmount = RegExp(
  r'^(-?\d+(?:[.,]\d+)?)\s*(?:(grams?|kg|ml|g|l|pcs|pieces?|kom)\.?\s+|\s+)(.+)$',
  caseSensitive: false,
);
final _trailingAmount = RegExp(
  r'^(.+?)\s+(-?\d+(?:[.,]\d+)?)\s*(grams?|kg|ml|g|l|pcs|pieces?|kom)\.?$',
  caseSensitive: false,
);

class GroceryInput {
  const GroceryInput(this.lots, this.unmeasured, this.unrecognized);

  final List<Json> lots;
  final Set<String> unmeasured;
  final List<String> unrecognized;

  int get recognized => {
    ...unmeasured,
    for (final lot in lots) lot['ingredient'] as String,
  }.length;

  Iterable<PantryCount> get counts => lots.map(
    (lot) => PantryCount(
      lot['ingredient'] as String,
      lot['unit'] as String,
      asDouble(lot, 'quantity'),
    ),
  );

  PantrySelection selection(Iterable<Json> saved, {DateTime? when}) {
    if (lots.isEmpty) return PantrySelection(saved, unmeasured);
    final today = when ?? DateTime.now();
    final changes = comparePantryCounts(counts, saved, today);
    return PantrySelection(
      reconcilePantryCounts(
        saved,
        changes,
        today,
        (count, addition) => {
          'id': 'typed:${count.key}',
          'ingredient': count.ingredient,
          'unit': count.unit,
          'quantity': addition,
        },
      ),
      unmeasured,
    );
  }
}

GroceryInput parseGroceries(String text, String? Function(String) lookup) {
  String? resolve(String raw) {
    final exact = lookup(raw);
    if (exact != null) return exact;
    final name = normalized(raw);
    if (name.endsWith('ies')) {
      return lookup('${name.substring(0, name.length - 3)}y');
    }
    if (name.endsWith('s') && name.length > 3) {
      return lookup(name.substring(0, name.length - 1)) ??
          (name.endsWith('es')
              ? lookup(name.substring(0, name.length - 2))
              : null);
    }
    return null;
  }

  final measured = <String, Json>{};
  final named = <String>{};
  final unrecognized = <String>{};
  for (final raw in text.split(_separators)) {
    final entry = raw
        .trim()
        .replaceFirst(RegExp(r'^[-*•]\s+'), '')
        .replaceFirst(RegExp(r'^(?:and|i)\s+', caseSensitive: false), '')
        .trim();
    if (entry.isEmpty) continue;
    final direct = resolve(entry);
    if (direct != null) {
      named.add(direct);
      continue;
    }
    final plain = entry.replaceAll('|', ' ').replaceAll(RegExp(r'\s+'), ' ');
    final leading = _leadingAmount.firstMatch(plain);
    final trailing = leading == null ? _trailingAmount.firstMatch(plain) : null;
    final ingredient = resolve(leading?.group(3) ?? trailing?.group(1) ?? '');
    final quantity = parseQuantity(
      leading?.group(1) ?? trailing?.group(2) ?? '',
    );
    if (ingredient == null || quantity == null) {
      unrecognized.add(entry);
      continue;
    }
    final unit =
        _unitNames[(leading?.group(2) ?? trailing?.group(3))?.toLowerCase()] ??
        'pcs';
    final key = stockKey(ingredient, unit);
    measured[key] = {
      'id': 'typed:$key',
      'ingredient': ingredient,
      'unit': baseUnit(unit),
      'quantity':
          asDouble(measured[key] ?? {}, 'quantity') +
          baseQuantity(quantity, unit),
    };
  }
  named.removeAll(measured.values.map((lot) => lot['ingredient'] as String));
  return GroceryInput(measured.values.toList(), named, unrecognized.toList());
}

class PantrySelection {
  const PantrySelection(this.stock, this.unmeasured);
  final Iterable<Json> stock;
  final Set<String> unmeasured;

  PantrySuggestion compare(Json recipe, int servings, DateTime today) {
    final match = matchRecipe(recipe, servings, stock, today);
    final checkAmounts = <int, String>{};
    final missing = <Demand>[];
    for (var i = 0; i < match.demands.length; i++) {
      final item = match.demands[i];
      final shortage = item.quantity - match.filled[i];
      if (shortage <= epsilon) continue;
      final candidate = [
        item.ingredient,
        ...item.alternatives,
      ].where(unmeasured.contains).firstOrNull;
      if (candidate != null) {
        checkAmounts[i] = candidate;
      } else {
        missing.add(Demand(item.ingredient, shortage, item.unit, const []));
      }
    }
    final cutoff = dateKey(plusDays(today, 3));
    return PantrySuggestion(match, checkAmounts, missing, {
      for (final allocation in match.used)
        if (asText(allocation.stock, 'expiry', '9999').compareTo(cutoff) <= 0)
          allocation.stock['ingredient'] as String,
    });
  }
}

class PantrySuggestion {
  const PantrySuggestion(
    this.match,
    this.checkAmounts,
    this.missing,
    this.useSoon,
  );
  final MatchResult match;
  final Map<int, String> checkAmounts;
  final List<Demand> missing;
  final Set<String> useSoon;

  int get found => match.demands.length - missing.length;
  bool get hasOverlap => checkAmounts.isNotEmpty || match.used.isNotEmpty;
  bool get ready => missing.isEmpty && checkAmounts.isEmpty;
  int get rank => ready
      ? 0
      : missing.isEmpty
      ? 1
      : 2;
  double get coverage => match.demands.isEmpty
      ? 0
      : (match.demands.length - missing.length) / match.demands.length;
}
