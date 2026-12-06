import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'domain.dart';
import 'pantry_suggestions.dart';
import 'recipes.dart';
import 'store.dart';
import 'ui.dart';

class InventoryPage extends StatefulWidget {
  const InventoryPage(this.store, {super.key});
  final KitchenStore store;
  @override
  State<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends State<InventoryPage> {
  String query = '', category = '';
  bool expiring = false, low = false;
  late final KitchenStore s = widget.store;
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final soon = s.expiring(now).map((item) => item['id']).toSet();
    final shortages = s.lowStock(now);
    final scarce = shortages.map((item) => item.key).toSet();
    final stock =
        s.stock.where((item) {
          final ingredient = s.ingredients[item['ingredient']]!;
          if (category.isNotEmpty &&
              category != ingredient['category'] &&
              category != item['location']) {
            return false;
          }
          if (expiring && !soon.contains(item['id'])) return false;
          if (low &&
              !scarce.contains(
                stockKey(item['ingredient'] as String, item['unit'] as String),
              )) {
            return false;
          }
          return normalized(
            [
              ingredient['sr'],
              ingredient['en'],
              ...strings(ingredient['aliases']),
              asText(item, 'barcode'),
            ].join(' '),
          ).contains(normalized(query));
        }).toList()..sort(
          (a, b) => s
              .ingredientName(a['ingredient'] as String)
              .compareTo(s.ingredientName(b['ingredient'] as String)),
        );
    return PageBody(
      children: [
        PageHeading(
          s.tr('Moje namirnice', 'My ingredients'),
          detail: s.tr(
            '${s.stock.length} stavki u zalihama',
            '${s.stock.length} inventory lots',
          ),
          actions: [
            FilledButton.icon(
              onPressed: () => _editLot(context, s),
              icon: const Icon(Icons.add),
              label: Text(s.tr('Dodaj namirnicu', 'Add ingredient')),
            ),
            OutlinedButton.icon(
              onPressed: scan,
              icon: const Icon(Icons.qr_code_scanner),
              label: Text(s.tr('Skeniraj barkod', 'Scan barcode')),
            ),
            OutlinedButton.icon(
              onPressed: () => _bulk(context, s),
              icon: const Icon(Icons.playlist_add),
              label: Text(s.tr('Dodaj više', 'Bulk add')),
            ),
            OutlinedButton.icon(
              onPressed: () => openPantrySuggestions(context, s),
              icon: const Icon(Icons.restaurant_menu_outlined),
              label: Text(pantryLabel(s)),
            ),
          ],
        ),
        TextField(
          onChanged: (value) => setState(() => query = value),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: s.tr('Pretraži namirnice', 'Search inventory'),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            filterMenu(s.tr('Kategorija', 'Category'), category, {
              for (final id in categories) id: categoryLabel(s, id),
            }, (value) => setState(() => category = value)),
            FilterChip(
              label: Text(
                s.tr(
                  'Ističu uskoro (${soon.length})',
                  'Expiring (${soon.length})',
                ),
              ),
              selected: expiring,
              onSelected: (value) => setState(() => expiring = value),
            ),
            FilterChip(
              label: Text(
                s.tr(
                  'Male zalihe (${scarce.length})',
                  'Low stock (${scarce.length})',
                ),
              ),
              selected: low,
              onSelected: (value) => setState(() => low = value),
            ),
            if (shortages.isNotEmpty)
              ActionChip(
                avatar: const Icon(Icons.add_shopping_cart, size: 17),
                label: Text(
                  s.tr('Dodaj male zalihe na spisak', 'Shop low-stock items'),
                ),
                onPressed: () => runChange(
                  context,
                  s,
                  () => s.addMissing(shortages),
                  success: s.tr(
                    'Spisak je ažuriran.',
                    'Shopping list updated.',
                  ),
                ),
              ),
          ],
        ),
        if (stock.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: emptyPanel(
              context,
              Icons.kitchen_outlined,
              s.tr('Nema namirnica za prikaz', 'No ingredients to show'),
              detail: s.tr(
                'Dodaj namirnice da proveriš šta možeš da skuvaš.',
                'Add ingredients to see what you can cook.',
              ),
            ),
          ),
        for (final location in categories)
          if (stock.any((item) => item['location'] == location)) ...[
            SectionHeading(categoryLabel(s, location)),
            ResponsiveCards(
              minCard: 255,
              maxColumns: 3,
              children: [
                for (final item in stock.where(
                  (row) => row['location'] == location,
                ))
                  _lotCard(
                    context,
                    s,
                    item,
                    now,
                    soon.contains(item['id']),
                    scarce.contains(
                      stockKey(
                        item['ingredient'] as String,
                        item['unit'] as String,
                      ),
                    ),
                  ),
              ],
            ),
          ],
      ],
    );
  }

  Future<void> scan() async {
    final code = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => BarcodeScreen(s)));
    if (!mounted || code == null) return;
    final previous = s.ingredients.values
        .where((item) => strings(item['barcodes']).contains(code))
        .firstOrNull;
    await _editLot(context, s, barcode: code, known: previous);
  }
}

Widget _lotCard(
  BuildContext context,
  KitchenStore s,
  Json lot,
  DateTime now,
  bool soon,
  bool low,
) {
  final ingredient = s.ingredients[lot['ingredient']]!;
  final color = Theme.of(context).colorScheme;
  final unit = lot['unit'] as String;
  final expired = asText(lot, 'expiry', '9999').compareTo(dateKey(now)) < 0;
  return KitchenPanel(
    padding: const EdgeInsets.fromLTRB(13, 11, 9, 11),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          backgroundColor: color.primaryContainer,
          foregroundColor: color.onPrimaryContainer,
          child: Icon(categoryIcon(ingredient['category'] as String), size: 21),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.name(ingredient),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(amountText(asDouble(lot, 'quantity'), unit, s.english)),
              if (lot['expiry'] != null)
                Text(
                  '${expired ? s.tr('Isteklo', 'Expired') : s.tr('Rok', 'Expires')} · ${asText(lot, 'expiry')}',
                  style: TextStyle(
                    color: expired ? color.error : color.onSurfaceVariant,
                  ),
                ),
              if (soon || low)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      if (soon)
                        LabelPill(
                          expired
                              ? s.tr('Isteklo', 'Expired')
                              : s.tr('Uskoro ističe', 'Use soon'),
                          attention: true,
                        ),
                      if (low)
                        LabelPill(
                          s.tr('Mala zaliha', 'Low stock'),
                          attention: true,
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        IconButton(
          icon: const Icon(Icons.edit_outlined),
          tooltip: s.tr('Uredi namirnicu', 'Edit ingredient'),
          onPressed: () => _editLot(context, s, lot: lot),
        ),
      ],
    ),
  );
}

class BarcodeScreen extends StatefulWidget {
  const BarcodeScreen(this.store, {super.key});
  final KitchenStore store;
  @override
  State<BarcodeScreen> createState() => _BarcodeScreenState();
}

class _BarcodeScreenState extends State<BarcodeScreen> {
  final camera = MobileScannerController(
    formats: [
      BarcodeFormat.ean8,
      BarcodeFormat.ean13,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
      BarcodeFormat.code128,
      BarcodeFormat.itf14,
    ],
  );
  bool found = false;
  @override
  void dispose() {
    camera.dispose();
    super.dispose();
  }

  void finish(String value) {
    if (found || !mounted) return;
    final text = value.trim();
    if (text.length > 32 ||
        text.isEmpty ||
        !RegExp(r'^[A-Za-z0-9-]+$').hasMatch(text)) {
      return;
    }
    found = true;
    Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    return Scaffold(
      appBar: AppBar(title: Text(s.tr('Skeniraj barkod', 'Scan barcode'))),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: MobileScanner(
                controller: camera,
                onDetect: (capture) {
                  final barcode = capture.barcodes
                      .map((b) => b.rawValue)
                      .whereType<String>()
                      .firstOrNull;
                  if (barcode != null) finish(barcode);
                },
                errorBuilder: (context, error) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      s.tr(
                        'Kamera nije dostupna. Barkod možeš uneti ručno.',
                        'Camera unavailable. You can enter the barcode manually.',
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: OutlinedButton(
                onPressed: () async {
                  final text = await promptText(
                    context,
                    s,
                    s.tr('Unesi barkod', 'Enter barcode'),
                    s.tr('Barkod proizvoda', 'Product barcode'),
                  );
                  if (text != null) finish(text);
                },
                child: Text(s.tr('Unesi ručno', 'Enter manually')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _editLot(
  BuildContext context,
  KitchenStore s, {
  Json? lot,
  Json? known,
  String? barcode,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(builder: (_) => _ItemEditor(s, false, lot, known, barcode)),
);

class _ItemEditor extends StatefulWidget {
  const _ItemEditor(
    this.store,
    this.shopping,
    this.item,
    this.known,
    this.barcode,
  );
  final KitchenStore store;
  final bool shopping;
  final Json? item, known;
  final String? barcode;
  @override
  State<_ItemEditor> createState() => _ItemEditorState();
}

class _ItemEditorState extends State<_ItemEditor> {
  late final KitchenStore s = widget.store;
  late final Json row = widget.item ?? {};
  late final Json? previous = s.ingredients[row['ingredient']] ?? widget.known;
  late final name = TextEditingController(
    text: previous == null ? '' : s.name(previous!),
  );
  late final focus = FocusNode();
  late String unit = asText(
    row,
    'unit',
    asText(previous ?? {}, 'defaultUnit', 'g'),
  );
  late String category = asText(previous ?? {}, 'category', 'pantry');
  late String location = asText(row, 'location', category);
  late final quantity = TextEditingController(
    text: widget.item == null
        ? ''
        : quantityText(displayQuantity(asDouble(row, 'quantity'), unit)),
  );
  late final minimum = TextEditingController(
    text: quantityText(displayQuantity(asDouble(row, 'minimum'), unit)),
  );
  late final price = TextEditingController(
    text: quantityText(asDouble(row, 'price')),
  );
  late DateTime purchased =
      DateTime.tryParse(asText(row, 'purchased')) ?? DateTime.now();
  late DateTime? expiry = DateTime.tryParse(asText(row, 'expiry'));
  bool saving = false;

  @override
  void dispose() {
    name.dispose();
    focus.dispose();
    quantity.dispose();
    minimum.dispose();
    price.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (saving) return;
    final parsed = parseQuantity(quantity.text);
    final min = widget.shopping ? 0.0 : parseQuantity(minimum.text);
    final estimate = widget.shopping
        ? parseQuantity(price.text.isEmpty ? '0' : price.text)
        : 0.0;
    if (name.text.trim().isEmpty ||
        parsed == null ||
        min == null ||
        estimate == null ||
        (widget.shopping && parsed == 0) ||
        (expiry != null && day(expiry!).isBefore(day(purchased)))) {
      notifyUser(
        context,
        s.tr(
          'Proveri naziv, količinu i datume.',
          'Check the name, quantity, and dates.',
        ),
      );
      return;
    }
    setState(() => saving = true);
    final ok = await runChange(
      context,
      s,
      () => s.change((data) {
        final ingredient = ensureIngredient(data, name.text, category);
        final item = data['ingredients']![ingredient]!;
        final barcode = widget.barcode ?? row['barcode'] as String?;
        data['ingredients']![ingredient] = {
          ...item,
          'category': category,
          'defaultUnit': unit,
          if (barcode != null)
            'barcodes': {...strings(item['barcodes']), barcode}.toList(),
        };
        final id = asText(row, 'id', uid());
        final quantity = baseQuantity(parsed, unit);
        if (widget.shopping) {
          final list = data['shopping_items']!;
          final same = widget.item != null
              ? null
              : list.values
                    .where(
                      (value) =>
                          value['source'] == 'manual' &&
                          value['bought'] != true &&
                          stockKey(
                                value['ingredient'] as String,
                                value['unit'] as String,
                              ) ==
                              stockKey(ingredient, unit),
                    )
                    .firstOrNull;
          final key = same == null ? id : same['id'] as String;
          list[key] = {
            ...?same,
            ...row,
            'id': key,
            'ingredient': ingredient,
            'unit': unit,
            'quantity': quantity + asDouble(same ?? {}, 'quantity'),
            'source': asText(row, 'source', 'manual'),
            'price': estimate + asDouble(same ?? {}, 'price'),
            'bought': row['bought'] == true,
          };
        } else {
          data['inventory']![id] = {
            ...row,
            'id': id,
            'ingredient': ingredient,
            'unit': unit,
            'quantity': quantity,
            'minimum': baseQuantity(min, unit),
            'location': location,
            'purchased': dateKey(purchased),
            'expiry': expiry == null ? null : dateKey(expiry!),
            'barcode': ?barcode,
          };
        }
      }),
    );
    if (mounted) {
      if (ok) {
        Navigator.pop(context);
      } else {
        setState(() => saving = false);
      }
    }
  }

  void selectUnit(String value) {
    if (baseUnit(unit) == baseUnit(value)) {
      final amount = parseQuantity(quantity.text);
      if (amount != null) {
        quantity.text = quantityText(
          displayQuantity(baseQuantity(amount, unit), value),
        );
      }
      final min = parseQuantity(minimum.text);
      if (min != null) {
        minimum.text = quantityText(
          displayQuantity(baseQuantity(min, unit), value),
        );
      }
    }
    setState(() => unit = value);
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.item != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          editing
              ? s.tr('Izmeni stavku', 'Edit item')
              : widget.shopping
              ? s.tr('Dodaj za kupovinu', 'Add to shopping')
              : s.tr('Dodaj namirnicu', 'Add ingredient'),
        ),
      ),
      body: SafeArea(
        child: PageBody(
          children: [
            if (widget.barcode != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: LabelPill(widget.barcode!, icon: Icons.qr_code_scanner),
              ),
            RawAutocomplete<Json>(
              textEditingController: name,
              focusNode: focus,
              displayStringForOption: s.name,
              optionsBuilder: (value) {
                final query = normalized(value.text);
                if (query.length < 2) return const Iterable<Json>.empty();
                return s.ingredients.values
                    .where(
                      (item) => normalized(
                        [
                          item['sr'],
                          item['en'],
                          ...strings(item['aliases']),
                        ].join(' '),
                      ).contains(query),
                    )
                    .take(10);
              },
              onSelected: (item) => setState(() {
                category = asText(item, 'category', category);
                if (!editing) {
                  location = category;
                  unit = asText(item, 'defaultUnit', unit);
                }
              }),
              fieldViewBuilder: (context, controller, focusNode, submit) =>
                  TextField(
                    controller: controller,
                    focusNode: focusNode,
                    onSubmitted: (_) => submit(),
                    decoration: InputDecoration(
                      labelText: s.tr('Naziv namirnice', 'Ingredient name'),
                    ),
                  ),
              optionsViewBuilder: (context, choose, options) => Align(
                alignment: Alignment.topLeft,
                child: Material(
                  elevation: 7,
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: math.min(340, MediaQuery.sizeOf(context).width - 32),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 250),
                      child: ListView(
                        padding: EdgeInsets.zero,
                        shrinkWrap: true,
                        children: [
                          for (final item in options)
                            ListTile(
                              title: Text(s.name(item)),
                              onTap: () => choose(item),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            ResponsiveCards(
              minCard: 228,
              maxColumns: 2,
              children: [
                numeric(quantity, s.tr('Količina', 'Quantity')),
                dropdown(s.tr('Jedinica', 'Unit'), unit, {
                  for (final unit in units) unit: unitText(unit, s.english),
                }, selectUnit),
                dropdown(s.tr('Kategorija', 'Category'), category, {
                  for (final id in categories) id: categoryLabel(s, id),
                }, (v) => setState(() => category = v)),
                if (widget.shopping)
                  numeric(
                    price,
                    s.tr(
                      'Cena za ovu količinu (RSD)',
                      'Price for this quantity (RSD)',
                    ),
                  ),
                if (!widget.shopping) ...[
                  dropdown(
                    s.tr('Mesto čuvanja', 'Storage location'),
                    location,
                    {for (final id in categories) id: categoryLabel(s, id)},
                    (v) => setState(() => location = v),
                  ),
                  numeric(
                    minimum,
                    s.tr('Minimalna željena zaliha', 'Minimum desired stock'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => chooseDate(false),
                    icon: const Icon(Icons.event_outlined),
                    label: Text(
                      s.tr(
                        'Kupljeno ${dateKey(purchased)}',
                        'Purchased ${dateKey(purchased)}',
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => chooseDate(true),
                    icon: const Icon(Icons.event_outlined),
                    label: Text(
                      expiry == null
                          ? s.tr(
                              'Rok trajanja (opciono)',
                              'Expiration date (optional)',
                            )
                          : dateKey(expiry!),
                    ),
                  ),
                  if (expiry != null)
                    TextButton(
                      onPressed: () => setState(() => expiry = null),
                      child: Text(
                        s.tr('Ukloni rok trajanja', 'Clear expiration date'),
                      ),
                    ),
                ],
              ],
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: saving ? null : save,
              child: Text(s.tr('Sačuvaj', 'Save')),
            ),
            if (editing)
              TextButton.icon(
                icon: const Icon(Icons.delete_outline),
                label: Text(s.tr('Ukloni stavku', 'Remove item')),
                onPressed: saving
                    ? null
                    : () async {
                        final yes = await confirm(
                          context,
                          s,
                          s.tr('Ukloniti stavku?', 'Remove item?'),
                          name.text,
                        );
                        if (!yes || !context.mounted) return;
                        final ok = await runChange(
                          context,
                          s,
                          () => s.remove(
                            widget.shopping ? 'shopping_items' : 'inventory',
                            row['id'] as String,
                          ),
                        );
                        if (ok && context.mounted) Navigator.pop(context);
                      },
              ),
          ],
        ),
      ),
    );
  }

  Widget numeric(TextEditingController c, String title) => TextField(
    controller: c,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(labelText: title),
  );

  Future<void> chooseDate(bool expiration) async {
    final result = await showDatePicker(
      context: context,
      initialDate: expiration ? (expiry ?? purchased) : purchased,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (result != null && mounted) {
      setState(() {
        if (expiration) {
          expiry = result;
        } else {
          purchased = result;
        }
      });
    }
  }
}

Future<void> _bulk(BuildContext context, KitchenStore s) async {
  final input = TextEditingController();
  try {
    final raw = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(s.tr('Dodaj više namirnica', 'Add multiple ingredients')),
        content: SizedBox(
          width: 470,
          child: TextField(
            controller: input,
            maxLines: 7,
            decoration: InputDecoration(
              alignLabelWithHint: true,
              labelText: s.tr(
                'Naziv | količina | g, kg, ml, l ili pcs',
                'Name | quantity | g, kg, ml, l or pcs',
              ),
              hintText: s.tr(
                'Pirinač | 1 | kg\nJaja | 10 | pcs',
                'Rice | 1 | kg\nEggs | 10 | pcs',
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(s.tr('Otkaži', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, input.text),
            child: Text(s.tr('Dodaj', 'Add')),
          ),
        ],
      ),
    );
    if (raw == null || raw.trim().isEmpty || !context.mounted) return;
    await runChange(
      context,
      s,
      () => s.change((data) {
        for (final line in raw.split('\n').where((v) => v.trim().isNotEmpty)) {
          final parts = line.split('|').map((part) => part.trim()).toList();
          if (parts.length != 3 ||
              parts[0].isEmpty ||
              !units.contains(parts[2])) {
            throw const FormatException();
          }
          final amount = parseQuantity(parts[1]);
          if (amount == null || amount <= 0) throw const FormatException();
          final ingredient = ensureIngredient(data, parts[0], 'pantry');
          final id = uid();
          data['inventory']![id] = {
            'id': id,
            'ingredient': ingredient,
            'unit': parts[2],
            'quantity': baseQuantity(amount, parts[2]),
            'minimum': 0,
            'location': data['ingredients']![ingredient]!['category'],
            'purchased': dateKey(DateTime.now()),
          };
        }
      }),
      error: s.tr(
        'Proveri format i količinu u svakom redu.',
        'Check each line’s format and quantity.',
      ),
    );
  } finally {
    WidgetsBinding.instance.addPostFrameCallback((_) => input.dispose());
  }
}

class ShoppingPage extends StatefulWidget {
  const ShoppingPage(this.store, {super.key});
  final KitchenStore store;
  @override
  State<ShoppingPage> createState() => _ShoppingPageState();
}

class _ShoppingPageState extends State<ShoppingPage> {
  late final KitchenStore s = widget.store;
  late DateTime week = monday(DateTime.now());
  bool price = true;
  @override
  Widget build(BuildContext context) {
    final items = s.shopping.toList()
      ..sort((a, b) {
        if ((a['bought'] == true) != (b['bought'] == true)) {
          return a['bought'] == true ? 1 : -1;
        }
        return s
            .ingredientName(a['ingredient'] as String)
            .compareTo(s.ingredientName(b['ingredient'] as String));
      });
    final bought = items
        .where((item) => item['bought'] == true)
        .map((item) => item['id'] as String)
        .toSet();
    final total = items.fold<double>(
      0,
      (sum, item) => sum + asDouble(item, 'price'),
    );
    return PageBody(
      children: [
        PageHeading(
          s.tr('Spisak za kupovinu', 'Shopping list'),
          detail: s.tr(
            '${bought.length} od ${items.length} kupljeno',
            '${bought.length} of ${items.length} purchased',
          ),
          actions: [
            FilledButton.icon(
              onPressed: () => edit(context),
              icon: const Icon(Icons.add),
              label: Text(s.tr('Dodaj stavku', 'Add item')),
            ),
            OutlinedButton.icon(
              onPressed: chooseWeek,
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text(
                s.tr(
                  'Nedelja od ${friendlyDate(s, week, short: true)}',
                  'Week of ${friendlyDate(s, week, short: true)}',
                ),
              ),
            ),
            OutlinedButton.icon(
              onPressed: s.week(week).isEmpty
                  ? null
                  : () => runChange(
                      context,
                      s,
                      () => s.generateShopping(week),
                      success: s.tr(
                        'Spisak je ažuriran.',
                        'Shopping list updated.',
                      ),
                    ),
              icon: const Icon(Icons.auto_awesome),
              label: Text(s.tr('Iz jelovnika', 'Generate from plan')),
            ),
          ],
        ),
        if (items.isNotEmpty)
          KitchenPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LinearProgressIndicator(
                  value: bought.length / items.length,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(4),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    s.tr('Prikaži procenjenu cenu', 'Show estimated cost'),
                  ),
                  subtitle: price
                      ? Text(
                          total > 0
                              ? '${quantityText(total)} RSD'
                              : s.tr(
                                  'Dodaj procenu cene u stavkama.',
                                  'Add a price estimate to your items.',
                                ),
                        )
                      : null,
                  value: price,
                  onChanged: (value) => setState(() => price = value),
                ),
                if (bought.isNotEmpty)
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.move_to_inbox_outlined),
                    label: Text(
                      s.tr(
                        'Prenesi kupljeno u zalihe',
                        'Move purchased items to inventory',
                      ),
                    ),
                    onPressed: () async {
                      final yes = await confirm(
                        context,
                        s,
                        s.tr(
                          'Dodati kupljene namirnice?',
                          'Add purchased ingredients?',
                        ),
                        s.tr(
                          '${bought.length} kupljenih stavki biće dodato u zalihe.',
                          '${bought.length} purchased items will be added to inventory.',
                        ),
                      );
                      if (yes && context.mounted) {
                        await runChange(
                          context,
                          s,
                          () => s.receiveShopping(bought),
                        );
                      }
                    },
                  ),
              ],
            ),
          ),
        if (items.isEmpty)
          emptyPanel(
            context,
            Icons.shopping_basket_outlined,
            s.tr('Spisak je prazan', 'Your list is empty'),
            detail: s.tr(
              'Dodaj stavku ili napravi spisak iz jelovnika.',
              'Add an item or generate a list from the meal plan.',
            ),
          ),
        for (final category in categories)
          if (items.any(
            (item) =>
                s.ingredients[item['ingredient']]?['category'] == category,
          )) ...[
            SectionHeading(categoryLabel(s, category)),
            KitchenPanel(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Column(
                children: [
                  for (final item in items.where(
                    (item) =>
                        s.ingredients[item['ingredient']]?['category'] ==
                        category,
                  ))
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 3),
                      leading: Checkbox(
                        value: item['bought'] == true,
                        onChanged: (value) => runChange(
                          context,
                          s,
                          () => s.put('shopping_items', {
                            ...item,
                            'bought': value == true,
                          }),
                        ),
                      ),
                      title: Text(
                        s.ingredientName(item['ingredient'] as String),
                        style: TextStyle(
                          decoration: item['bought'] == true
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      subtitle: Text(
                        [
                          amountText(
                            asDouble(item, 'quantity'),
                            item['unit'] as String,
                            s.english,
                          ),
                          if (price && asDouble(item, 'price') > 0)
                            '${quantityText(asDouble(item, 'price'))} RSD',
                        ].join(' · '),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.edit_outlined),
                        tooltip: s.tr('Izmeni', 'Edit'),
                        onPressed: () => edit(context, item),
                      ),
                    ),
                ],
              ),
            ),
          ],
      ],
    );
  }

  Future<void> edit(BuildContext context, [Json? item]) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => _ItemEditor(s, true, item, null, null),
        ),
      );
  Future<void> chooseWeek() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: week,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) setState(() => week = monday(picked));
  }
}
