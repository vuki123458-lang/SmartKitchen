import 'domain.dart';

class PantryCount {
  const PantryCount(this.ingredient, this.unit, this.quantity);

  final String ingredient;
  final String unit;
  final double quantity;
  String get key => stockKey(ingredient, unit);
}

class PantryCountChange {
  const PantryCountChange(this.count, this.before);

  final PantryCount count;
  final double before;
  bool get changed => (count.quantity - before).abs() > epsilon;
}

List<PantryCountChange> comparePantryCounts(
  Iterable<PantryCount> counts,
  Iterable<Json> inventory,
  DateTime today,
) {
  final totals = <String, double>{};
  final date = dateKey(today);
  for (final lot in inventory) {
    if (asText(lot, 'expiry', '9999').compareTo(date) < 0) continue;
    final key = stockKey(lot['ingredient'] as String, lot['unit'] as String);
    totals[key] = (totals[key] ?? 0) + asDouble(lot, 'quantity');
  }
  return [
    for (final count in counts)
      PantryCountChange(count, totals[count.key] ?? 0),
  ];
}

List<Json> reconcilePantryCounts(
  Iterable<Json> inventory,
  Iterable<PantryCountChange> changes,
  DateTime today,
  Json Function(PantryCount count, double addition) createLot,
) {
  final original = inventory.toList();
  final pool = PantryPool(original);
  final added = <Json>[];
  for (final change in changes.where((change) => change.changed)) {
    final count = change.count;
    final difference = count.quantity - change.before;
    if (difference > 0) {
      added.add(createLot(count, difference));
    } else {
      pool.take(
        Demand(count.ingredient, -difference, baseUnit(count.unit), const []),
        count.ingredient,
        -difference,
        today,
      );
    }
  }
  return [
    for (final lot in original)
      if (pool.remaining[lot['id']] == asDouble(lot, 'quantity'))
        lot
      else
        {...lot, 'quantity': pool.remaining[lot['id']]},
    ...added,
  ];
}
