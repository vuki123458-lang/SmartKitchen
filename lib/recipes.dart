import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'devices.dart';
import 'domain.dart';
import 'pantry_match.dart';
import 'store.dart';
import 'ui.dart';

class RecipeLibrary extends StatefulWidget {
  const RecipeLibrary(this.store, {super.key});
  final KitchenStore store;
  @override
  State<RecipeLibrary> createState() => _RecipeLibraryState();
}

class _RecipeLibraryState extends State<RecipeLibrary> {
  String query = '',
      meal = '',
      cuisine = '',
      difficulty = '',
      availability = '';
  int maxTime = 0;
  bool budget = false, veggie = false, favorite = false, family = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    final suitable = family
        ? s.safeRecipes().map((row) => row['id']).toSet()
        : null;
    final matches = <({Json recipe, MatchResult available})>[];
    for (final recipe in s.recipes.values) {
      if (meal.isNotEmpty && recipe['slot'] != meal ||
          cuisine.isNotEmpty && recipe['cuisine'] != cuisine ||
          difficulty.isNotEmpty && recipe['difficulty'] != difficulty ||
          maxTime > 0 && minutes(recipe) > maxTime ||
          budget && recipe['budget'] != true ||
          veggie && recipe['vegetarian'] != true ||
          favorite && !s.favorites.contains(recipe['id']) ||
          suitable != null && !suitable.contains(recipe['id'])) {
        continue;
      }
      final searchable = [
        recipe['sr'],
        recipe['en'],
        recipe['descSr'],
        recipe['descEn'],
        for (final ingredient in rows(recipe['ingredients']))
          s.ingredientName(ingredient['ingredient'] as String),
      ].join(' ');
      if (!normalized(searchable).contains(normalized(query))) continue;
      final available = s.match(recipe, s.servings);
      if (availability.isEmpty || available.status == availability) {
        matches.add((recipe: recipe, available: available));
      }
    }
    if (availability.isNotEmpty || family) {
      matches.sort(
        (a, b) => b.available.percent.compareTo(a.available.percent),
      );
    }
    return PageBody(
      children: [
        PageHeading(
          s.tr('Recepti', 'Recipe library'),
          detail: s.tr(
            '${matches.length} recepata',
            '${matches.length} recipes',
          ),
          actions: [
            FilledButton.icon(
              onPressed: () => editRecipe(context, s),
              icon: const Icon(Icons.add),
              label: Text(s.tr('Novi recept', 'New recipe')),
            ),
          ],
        ),
        TextField(
          onChanged: (value) => setState(() => query = value),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: s.tr(
              'Pretraži recepte ili sastojke',
              'Search recipes or ingredients',
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            filterMenu(s.tr('Obrok', 'Meal'), meal, {
              for (final id in slots) id: slotLabel(s, id),
            }, (v) => setState(() => meal = v)),
            filterMenu(s.tr('Kuhinja', 'Cuisine'), cuisine, {
              for (final id in cuisines) id: cuisineLabel(s, id),
            }, (v) => setState(() => cuisine = v)),
            filterMenu(s.tr('Težina', 'Difficulty'), difficulty, {
              for (final id in ['easy', 'medium', 'advanced'])
                id: difficultyLabel(s, id),
            }, (v) => setState(() => difficulty = v)),
            filterMenu(
              s.tr('Vreme', 'Time'),
              maxTime == 0 ? '' : '$maxTime',
              const {'20': '≤ 20 min', '35': '≤ 35 min', '60': '≤ 60 min'},
              (v) => setState(() => maxTime = int.tryParse(v) ?? 0),
            ),
            filterMenu(s.tr('Dostupnost', 'Availability'), availability, {
              'ready': s.tr('Spremno za kuvanje', 'Ready to cook'),
              'almost': s.tr('Skoro spremno', 'Almost ready'),
              'shopping': s.tr('Potrebna kupovina', 'Requires shopping'),
            }, (v) => setState(() => availability = v)),
            FilterChip(
              selected: veggie,
              label: Text(s.tr('Vegetarijansko', 'Vegetarian')),
              onSelected: (v) => setState(() => veggie = v),
            ),
            FilterChip(
              selected: budget,
              label: Text(s.tr('Povoljno', 'Budget-friendly')),
              onSelected: (v) => setState(() => budget = v),
            ),
            FilterChip(
              selected: family,
              label: Text(s.tr('Za našu porodicu', 'Fits household')),
              onSelected: (v) => setState(() => family = v),
            ),
            FilterChip(
              selected: favorite,
              label: Text(s.tr('Omiljeni', 'Favorites')),
              onSelected: (v) => setState(() => favorite = v),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (matches.isEmpty)
          emptyPanel(
            context,
            Icons.search_off,
            s.tr(
              'Nema recepata za ove filtere',
              'No recipes match these filters',
            ),
          ),
        ResponsiveCards(
          minCard: 226,
          maxColumns: 4,
          children: [
            for (final match in matches)
              RecipeCard(
                store: s,
                recipe: match.recipe,
                available: match.available,
              ),
          ],
        ),
      ],
    );
  }
}

Widget filterMenu(
  String title,
  String selected,
  Map<String, String> choices,
  ValueChanged<String> change,
) => PopupMenuButton<String>(
  tooltip: title,
  onSelected: change,
  itemBuilder: (context) => [
    PopupMenuItem(value: '', child: Text(title)),
    for (final entry in choices.entries)
      PopupMenuItem(value: entry.key, child: Text(entry.value)),
  ],
  child: Chip(
    label: Text(choices[selected] ?? title),
    avatar: const Icon(Icons.expand_more, size: 16),
  ),
);

class RecipeCard extends StatelessWidget {
  const RecipeCard({
    required this.store,
    required this.recipe,
    required this.available,
    super.key,
  });
  final KitchenStore store;
  final Json recipe;
  final MatchResult available;
  @override
  Widget build(BuildContext context) {
    final s = store;
    final theme = Theme.of(context);
    final starred = s.favorites.contains(recipe['id']);
    return KitchenPanel(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              GestureDetector(
                onTap: () => showRecipe(context, s, recipe),
                child: RecipePhoto(recipe),
              ),
              Positioned(
                top: 7,
                right: 7,
                child: IconButton.filledTonal(
                  tooltip: s.tr('Omiljeni recept', 'Favorite recipe'),
                  icon: Icon(starred ? Icons.favorite : Icons.favorite_border),
                  onPressed: () => runChange(
                    context,
                    s,
                    () => s.toggleFavorite(recipe['id'] as String),
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  onTap: () => showRecipe(context, s, recipe),
                  child: Text(
                    s.name(recipe),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Text(
                  '${minutes(recipe)} min  ·  ${cuisineLabel(s, asText(recipe, 'cuisine'))}',
                ),
                const SizedBox(height: 7),
                LabelPill(
                  '${available.percent}% · ${matchLabel(s, available)}',
                  icon: Icons.kitchen_outlined,
                  attention: available.status != 'ready',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> showRecipe(
  BuildContext context,
  KitchenStore store,
  Json recipe, {
  Json? meal,
  int? initialPortions,
  PantrySelection? pantry,
  bool preparationFirst = false,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => RecipeDetail(
      store,
      recipe,
      meal,
      initialPortions: initialPortions,
      pantry: pantry,
      preparationFirst: preparationFirst,
    ),
  ),
);

class RecipeDetail extends StatefulWidget {
  const RecipeDetail(
    this.store,
    this.recipe,
    this.meal, {
    this.initialPortions,
    this.pantry,
    this.preparationFirst = false,
    super.key,
  });
  final KitchenStore store;
  final Json recipe;
  final Json? meal;
  final int? initialPortions;
  final PantrySelection? pantry;
  final bool preparationFirst;
  @override
  State<RecipeDetail> createState() => _RecipeDetailState();
}

class _RecipeDetailState extends State<RecipeDetail> {
  final preparationKey = GlobalKey();
  late int portions = asInt(
    widget.meal ?? {},
    'servings',
    widget.initialPortions ?? widget.store.servings,
  );
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) {
      final s = widget.store;
      final recipe = s.recipes[widget.recipe['id']] ?? widget.recipe;
      final quick = widget.pantry?.compare(
        s.forMatching(recipe),
        portions,
        DateTime.now(),
      );
      final match = quick?.match ?? s.match(recipe, portions);
      final missing = quick?.missing ?? match.missing;
      final required = requiredIngredients(recipe, portions);
      final scheduled = s.table('scheduled_meals')[widget.meal?['id']];
      final theme = Theme.of(context);
      final starred = s.favorites.contains(recipe['id']);
      final preparation = [
        SectionHeading(
          s.tr('Priprema korak po korak', 'Step-by-step preparation'),
          key: preparationKey,
        ),
        for (final entry in rows(recipe['steps']).asMap().entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: KitchenPanel(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(radius: 14, child: Text('${entry.key + 1}')),
                  const SizedBox(width: 11),
                  Expanded(child: Text(s.name(entry.value))),
                ],
              ),
            ),
          ),
      ];
      return Scaffold(
        appBar: AppBar(
          title: Text(s.tr('Recept', 'Recipe')),
          actions: [
            IconButton(
              tooltip: s.tr('Omiljeni', 'Favorite'),
              icon: Icon(starred ? Icons.favorite : Icons.favorite_border),
              onPressed: () => runChange(
                context,
                s,
                () => s.toggleFavorite(recipe['id'] as String),
              ),
            ),
            IconButton(
              tooltip: s.tr('Uredi recept', 'Edit recipe'),
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => editRecipe(context, s, original: recipe),
            ),
            if (recipe['starter'] != true)
              IconButton(
                tooltip: s.tr('Obriši recept', 'Delete recipe'),
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  final yes = await confirm(
                    context,
                    s,
                    s.tr('Obrisati recept?', 'Delete recipe?'),
                    s.tr(
                      'Recept će biti uklonjen i iz jelovnika.',
                      'This also removes the recipe from planned meals.',
                    ),
                  );
                  if (yes &&
                      context.mounted &&
                      await runChange(
                        context,
                        s,
                        () => s.removeRecipe(recipe['id'] as String),
                      ) &&
                      context.mounted) {
                    Navigator.pop(context);
                  }
                },
              ),
          ],
        ),
        body: SafeArea(
          child: PageBody(
            children: [
              RecipePhoto(
                recipe,
                height: widget.preparationFirst
                    ? 145
                    : (MediaQuery.sizeOf(context).width >= 760 ? 320 : 230),
                radius: 20,
              ),
              const SizedBox(height: 16),
              PageHeading(
                s.name(recipe),
                detail: asText(recipe, s.english ? 'descEn' : 'descSr'),
                actions: [
                  FilledButton.icon(
                    onPressed: () =>
                        startCooking(context, s, recipe, portions, scheduled),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(s.tr('Započni kuvanje', 'Start cooking')),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      final target = preparationKey.currentContext;
                      if (target != null) {
                        Scrollable.ensureVisible(
                          target,
                          duration: const Duration(milliseconds: 280),
                        );
                      }
                    },
                    icon: const Icon(Icons.format_list_numbered),
                    label: Text(s.tr('Pročitaj korake', 'Read the steps')),
                  ),
                  if (missing.isNotEmpty)
                    OutlinedButton.icon(
                      icon: const Icon(Icons.add_shopping_cart),
                      onPressed: () => runChange(
                        context,
                        s,
                        () => s.addMissing(missing),
                        success: s.tr(
                          'Dodato na spisak.',
                          'Added to the shopping list.',
                        ),
                      ),
                      label: Text(
                        s.tr('Dodaj što nedostaje', 'Shop missing ingredients'),
                      ),
                    ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  LabelPill(
                    s.tr(
                      'Priprema ${recipe['prep']} min',
                      'Prep ${recipe['prep']} min',
                    ),
                    icon: Icons.timer_outlined,
                  ),
                  LabelPill(
                    s.tr(
                      'Kuvanje ${recipe['cook']} min',
                      'Cook ${recipe['cook']} min',
                    ),
                    icon: Icons.outdoor_grill,
                  ),
                  if (asInt(recipe, 'rest', 0) > 0)
                    LabelPill(
                      s.tr(
                        'Odmor ${recipe['rest']} min',
                        'Rest ${recipe['rest']} min',
                      ),
                    ),
                  LabelPill(difficultyLabel(s, asText(recipe, 'difficulty'))),
                  LabelPill(cuisineLabel(s, asText(recipe, 'cuisine'))),
                ],
              ),
              const SizedBox(height: 18),
              KitchenPanel(
                child: Row(
                  children: [
                    const Icon(Icons.groups_outlined),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.tr('$portions porcija', '$portions servings'),
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: s.tr('Manje', 'Fewer'),
                      onPressed: portions > 1
                          ? () => setState(() => portions--)
                          : null,
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    IconButton(
                      tooltip: s.tr('Više', 'More'),
                      onPressed: portions < 50
                          ? () => setState(() => portions++)
                          : null,
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                  ],
                ),
              ),
              if (widget.preparationFirst) ...preparation,
              SectionHeading(
                s.tr('Sastojci', 'Ingredients'),
                action: LabelPill(
                  quick == null
                      ? '${match.percent}% · ${matchLabel(s, match)}'
                      : pantryStatus(s, quick),
                ),
              ),
              KitchenPanel(
                child: Column(
                  children: [
                    for (var i = 0; i < required.length; i++)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(s.ingredientName(required[i].ingredient)),
                        subtitle: Text(
                          [
                            if (quick?.checkAmounts[i]
                                case final String ingredient)
                              s.tr(
                                'Proveri količinu: ${s.ingredientName(ingredient)}',
                                'Check amount: ${s.ingredientName(ingredient)}',
                              )
                            else if (match.filled[i] <
                                required[i].quantity - epsilon)
                              s.tr(
                                'Nedostaje ${amountText(required[i].quantity - match.filled[i], required[i].unit, s.english)}',
                                'Missing ${amountText(required[i].quantity - match.filled[i], required[i].unit, s.english)}',
                              ),
                            if (required[i].alternatives.isNotEmpty)
                              s.tr('Zamene: ', 'Substitutes: ') +
                                  required[i].alternatives
                                      .map(s.ingredientName)
                                      .join(', '),
                          ].join(' · '),
                        ),
                        leading: Icon(
                          match.filled[i] >= required[i].quantity - epsilon
                              ? Icons.check_circle_outline
                              : Icons.inventory_2_outlined,
                        ),
                        trailing: Text(
                          _lineAmount(recipe, i, portions, s.english),
                        ),
                      ),
                  ],
                ),
              ),
              SectionHeading(
                s.tr('Oprema i alergeni', 'Equipment and allergens'),
              ),
              KitchenPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (strings(recipe['equipment']).isNotEmpty)
                      Text(
                        strings(
                          recipe['equipment'],
                        ).map((id) => equipmentLabel(s, id)).join(', '),
                      ),
                    if (recipe['reviewed'] != true)
                      Text(
                        s.tr(
                          'Podaci o alergenima nisu pregledani.',
                          'Allergen details have not been reviewed.',
                        ),
                      ),
                    if (strings(recipe['allergens']).isNotEmpty)
                      Text(
                        s.tr('Navedeni alergeni: ', 'Listed allergens: ') +
                            strings(
                              recipe['allergens'],
                            ).map((id) => allergenLabel(s, id)).join(', '),
                      ),
                    const SizedBox(height: 5),
                    Text(
                      s.tr(
                        'Proveri deklaracije sastojaka, zamene i moguć unakrsni kontakt.',
                        'Check package labels, substitutions, and possible cross-contact.',
                      ),
                    ),
                  ],
                ),
              ),
              if (!widget.preparationFirst) ...preparation,
            ],
          ),
        ),
      );
    },
  );
}

String _lineAmount(Json recipe, int index, int portions, bool english) {
  final line = rows(recipe['ingredients'])[index];
  return '${quantityText(asDouble(line, 'quantity') * portions / asInt(recipe, 'servings', 4))} ${unitText(line['unit'] as String, english)}';
}

Future<void> editRecipe(
  BuildContext context,
  KitchenStore s, {
  Json? original,
}) => Navigator.of(
  context,
).push<void>(MaterialPageRoute(builder: (_) => RecipeEditor(s, original)));

class RecipeEditor extends StatefulWidget {
  const RecipeEditor(this.store, this.original, {super.key});
  final KitchenStore store;
  final Json? original;
  @override
  State<RecipeEditor> createState() => _RecipeEditorState();
}

class _RecipeEditorState extends State<RecipeEditor> {
  final controls = <String, TextEditingController>{};
  late final KitchenStore s = widget.store;
  late final Json recipe = widget.original ?? {};
  late String slot = asText(recipe, 'slot', 'dinner');
  late String cuisine = asText(recipe, 'cuisine', 'international');
  late String difficulty = asText(recipe, 'difficulty', 'easy');
  late String photo = asText(recipe, 'photo');
  late bool vegetarian = recipe['vegetarian'] == true;
  late bool budget = recipe['budget'] == true;
  late final Set<String> allergy = strings(recipe['allergens']).toSet();
  bool saving = false;

  TextEditingController field(String key, [String fallback = '']) =>
      controls.putIfAbsent(
        key,
        () => TextEditingController(text: '${recipe[key] ?? fallback}'),
      );

  @override
  void dispose() {
    for (final controller in controls.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (saving) return;
    setState(() => saving = true);
    try {
      final name = field('sr').text.trim();
      final en = field('en').text.trim();
      final portions = int.tryParse(field('servings').text.trim());
      final prep = int.tryParse(field('prep').text.trim());
      final cook = int.tryParse(field('cook').text.trim());
      if ((name.isEmpty && en.isEmpty) ||
          portions == null ||
          prep == null ||
          cook == null) {
        throw const FormatException();
      }
      final ingredientLines = field(
        'lines',
      ).text.split('\n').where((line) => line.trim().isNotEmpty).toList();
      final instructionLines = field(
        'instructions',
      ).text.split('\n').where((line) => line.trim().isNotEmpty).toList();
      if (ingredientLines.isEmpty || instructionLines.isEmpty) {
        throw const FormatException();
      }
      await s.change((data) {
        final items = <Json>[];
        for (final line in ingredientLines) {
          final parts = line.split('|').map((p) => p.trim()).toList();
          if (parts.length < 3 ||
              parts[0].isEmpty ||
              !units.contains(parts[2])) {
            throw const FormatException();
          }
          final quantity = parseQuantity(parts[1]);
          if (quantity == null || quantity <= 0) throw const FormatException();
          final ingredient = ensureIngredient(data, parts[0], 'other');
          final alternatives = parts.length < 4
              ? <String>[]
              : parts[3]
                    .split(',')
                    .where((part) => part.trim().isNotEmpty)
                    .map((part) => ensureIngredient(data, part, 'other'))
                    .toSet()
                    .toList();
          items.add({
            'ingredient': ingredient,
            'quantity': quantity,
            'unit': parts[2],
            'alternatives': alternatives,
          });
        }
        final steps = <Json>[];
        for (final line in instructionLines) {
          final parts = line.split('|').map((part) => part.trim()).toList();
          final indexes = parts.length > 3
              ? parts[3]
                    .split(',')
                    .map((value) => (int.tryParse(value.trim()) ?? 0) - 1)
                    .where((index) => index >= 0 && index < items.length)
                    .toList()
              : <int>[];
          steps.add({
            'sr': parts.first,
            'en': parts.length > 1 && parts[1].isNotEmpty
                ? parts[1]
                : parts.first,
            'timer': parts.length > 2
                ? (int.tryParse(parts[2]) ?? 0).clamp(0, 360)
                : 0,
            'uses': indexes,
          });
        }
        final id = asText(recipe, 'id', uid());
        data['recipes']![id] = {
          ...recipe,
          'id': id,
          'sr': name.isEmpty ? en : name,
          'en': en.isEmpty ? name : en,
          'descSr': field('descSr').text.trim(),
          'descEn': field('descEn').text.trim(),
          'slot': slot,
          'cuisine': cuisine,
          'difficulty': difficulty,
          'servings': portions,
          'prep': prep,
          'cook': cook,
          'ingredients': items,
          'steps': steps,
          'vegetarian': vegetarian,
          'budget': budget,
          'reviewed': false,
          'equipment': field('equipment').text
              .split(',')
              .map((v) => v.trim())
              .where((v) => v.isNotEmpty)
              .toList(),
          'allergens': {
            ...allergy,
            for (final item in items)
              ...strings(
                data['ingredients']![item['ingredient']]?['allergens'],
              ),
          }.toList()..sort(),
          if (photo.isNotEmpty) 'photo': photo else 'photo': null,
        };
      });
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        notifyUser(
          context,
          s.tr(
            'Proveri naziv, vremena, porcije, sastojke i korake.',
            'Check the title, times, servings, ingredient lines, and steps.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.original == null
            ? s.tr('Novi recept', 'New recipe')
            : s.tr('Uredi recept', 'Edit recipe'),
      ),
    ),
    body: SafeArea(
      child: PageBody(
        children: [
          if (photo.isNotEmpty) RecipePhoto({'photo': photo}, height: 190),
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                icon: const Icon(Icons.add_a_photo_outlined),
                label: Text(s.tr('Izaberi fotografiju', 'Choose a photo')),
                onPressed: () async {
                  try {
                    final result = await ImagePicker().pickImage(
                      source: ImageSource.gallery,
                      maxWidth: 1280,
                      imageQuality: 80,
                    );
                    if (result == null) return;
                    final bytes = await result.readAsBytes();
                    if (bytes.length > 4 * 1024 * 1024) {
                      throw const FormatException();
                    }
                    if (mounted) {
                      setState(() => photo = 'base64:${base64Encode(bytes)}');
                    }
                  } catch (_) {
                    if (context.mounted) {
                      notifyUser(
                        context,
                        s.tr(
                          'Fotografija nije dostupna ili je prevelika.',
                          'The photo is unavailable or too large.',
                        ),
                      );
                    }
                  }
                },
              ),
              if (photo.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() => photo = ''),
                  child: Text(s.tr('Ukloni sliku', 'Remove photo')),
                ),
            ],
          ),
          ResponsiveCards(
            minCard: 240,
            maxColumns: 2,
            children: [
              input('sr', s.tr('Naziv na srpskom', 'Serbian title')),
              input('en', s.tr('Naziv na engleskom', 'English title')),
              input('descSr', s.tr('Opis na srpskom', 'Serbian description')),
              input('descEn', s.tr('Opis na engleskom', 'English description')),
              input(
                'servings',
                s.tr('Porcije', 'Servings'),
                fallback: '4',
                numeric: true,
              ),
              input(
                'prep',
                s.tr('Priprema (min)', 'Prep (min)'),
                fallback: '10',
                numeric: true,
              ),
              input(
                'cook',
                s.tr('Kuvanje (min)', 'Cooking (min)'),
                fallback: '10',
                numeric: true,
              ),
              input(
                'equipment',
                s.tr('Oprema, odvojena zarezima', 'Equipment, comma separated'),
                fallback: strings(recipe['equipment']).join(', '),
              ),
              dropdown(s.tr('Obrok', 'Meal'), slot, {
                for (final id in slots) id: slotLabel(s, id),
              }, (v) => setState(() => slot = v)),
              dropdown(s.tr('Kuhinja', 'Cuisine'), cuisine, {
                for (final id in cuisines) id: cuisineLabel(s, id),
              }, (v) => setState(() => cuisine = v)),
              dropdown(s.tr('Težina', 'Difficulty'), difficulty, {
                for (final id in ['easy', 'medium', 'advanced'])
                  id: difficultyLabel(s, id),
              }, (v) => setState(() => difficulty = v)),
            ],
          ),
          SectionHeading(s.tr('Sastojci', 'Ingredients')),
          Text(
            s.tr(
              'Jedan sastojak po redu. Format je naziv | količina | g, kg, ml, l ili pcs | opcione zamene.',
              'One ingredient per line. Use name | quantity | g, kg, ml, l or pcs | optional alternatives.',
            ),
          ),
          const SizedBox(height: 8),
          input(
            'lines',
            s.tr('Stavke', 'Ingredient lines'),
            lines: 5,
            fallback: rows(recipe['ingredients'])
                .map(
                  (item) =>
                      '${s.ingredientName(item['ingredient'] as String)} | ${item['quantity']} | ${item['unit']} | ${strings(item['alternatives']).map(s.ingredientName).join(', ')}',
                )
                .join('\n'),
          ),
          SectionHeading(s.tr('Priprema', 'Instructions')),
          Text(
            s.tr(
              'Jedan korak po redu. Dodaj prevod, tajmer i brojeve sastojaka po želji.',
              'One step per line. You can add a translation, timer minutes, and ingredient numbers.',
            ),
          ),
          const SizedBox(height: 8),
          input(
            'instructions',
            s.tr(
              'Korak | prevod | minuti | redovi sastojaka',
              'Step | translation | minutes | ingredient rows',
            ),
            lines: 5,
            fallback: rows(recipe['steps'])
                .map(
                  (item) =>
                      '${item['sr']} | ${item['en']} | ${asInt(item, 'timer', 0)} | ${(item['uses'] as List? ?? []).map((i) => (i as int) + 1).join(',')}',
                )
                .join('\n'),
          ),
          SectionHeading(s.tr('Oznake', 'Tags')),
          Wrap(
            spacing: 8,
            runSpacing: 5,
            children: [
              FilterChip(
                label: Text(s.tr('Vegetarijansko', 'Vegetarian')),
                selected: vegetarian,
                onSelected: (v) => setState(() => vegetarian = v),
              ),
              FilterChip(
                label: Text(s.tr('Povoljno', 'Budget-friendly')),
                selected: budget,
                onSelected: (v) => setState(() => budget = v),
              ),
              for (final id in allergens)
                FilterChip(
                  label: Text(allergenLabel(s, id)),
                  selected: allergy.contains(id),
                  onSelected: (v) => setState(() {
                    if (v) {
                      allergy.add(id);
                    } else {
                      allergy.remove(id);
                    }
                  }),
                ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: saving ? null : save,
            child: Text(s.tr('Sačuvaj recept', 'Save recipe')),
          ),
        ],
      ),
    ),
  );

  Widget input(
    String key,
    String label, {
    String fallback = '',
    bool numeric = false,
    int lines = 1,
  }) => TextField(
    controller: field(key, fallback),
    maxLines: lines,
    keyboardType: numeric
        ? TextInputType.number
        : (lines > 1 ? TextInputType.multiline : TextInputType.text),
    decoration: InputDecoration(
      labelText: label,
      alignLabelWithHint: lines > 1,
    ),
  );
}

Widget dropdown(
  String label,
  String value,
  Map<String, String> values,
  ValueChanged<String> update,
) => DropdownButtonFormField<String>(
  initialValue: value,
  isExpanded: true,
  decoration: InputDecoration(labelText: label),
  items: [
    for (final entry in values.entries)
      DropdownMenuItem(
        value: entry.key,
        child: Text(entry.value, overflow: TextOverflow.ellipsis),
      ),
  ],
  onChanged: (value) {
    if (value != null) update(value);
  },
);

Future<void> startCooking(
  BuildContext context,
  KitchenStore s,
  Json recipe,
  int servings,
  Json? scheduled,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => CookingScreen(
      s,
      recipe,
      servings,
      scheduled?['cooked'] == true ? null : scheduled,
    ),
  ),
);

Future<bool> confirmCook(
  BuildContext context,
  KitchenStore s,
  Json recipe,
  int servings, {
  Json? scheduled,
}) async {
  final match = s.match(recipe, servings);
  final used = <String, ({Json lot, double quantity})>{};
  for (final item in match.used) {
    final id = item.stock['id'] as String;
    used[id] = (
      lot: item.stock,
      quantity: (used[id]?.quantity ?? 0) + item.quantity,
    );
  }
  final inputs = {
    for (final entry in used.entries)
      entry.key: TextEditingController(
        text: quantityText(
          displayQuantity(
            entry.value.quantity,
            entry.value.lot['unit'] as String,
          ),
        ),
      ),
  };
  try {
    final deductions = await showDialog<Map<String, double>>(
      context: context,
      builder: (dialog) {
        String? error;
        return StatefulBuilder(
          builder: (context, refresh) => AlertDialog(
            title: Text(
              s.tr('Potvrdi utrošene namirnice', 'Confirm ingredient use'),
            ),
            content: SizedBox(
              width: 500,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      s.tr(
                        'Ove količine će biti oduzete sa zaliha. Unesi stvarno utrošene količine.',
                        'These amounts will be deducted from inventory. Enter the quantities you actually used.',
                      ),
                    ),
                    if (used.isEmpty)
                      Text(
                        s.tr(
                          'Nema raspoloživih zaliha za oduzimanje.',
                          'There is no available inventory to deduct.',
                        ),
                      ),
                    if (match.missing.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 7),
                        child: Text(
                          s.tr(
                                'Van evidencije zaliha: ',
                                'Untracked quantities: ',
                              ) +
                              match.missing
                                  .map(
                                    (line) =>
                                        '${s.ingredientName(line.ingredient)} ${amountText(line.quantity, line.unit, s.english)}',
                                  )
                                  .join(', '),
                        ),
                      ),
                    for (final entry in used.entries)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: TextField(
                          controller: inputs[entry.key],
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: s.ingredientName(
                              entry.value.lot['ingredient'] as String,
                            ),
                            suffixText: unitText(
                              entry.value.lot['unit'] as String,
                              s.english,
                            ),
                            helperText:
                                s.tr('Na stanju: ', 'In stock: ') +
                                amountText(
                                  asDouble(entry.value.lot, 'quantity'),
                                  entry.value.lot['unit'] as String,
                                  s.english,
                                ),
                          ),
                        ),
                      ),
                    if (error != null)
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: Text(s.tr('Otkaži', 'Cancel')),
              ),
              FilledButton(
                onPressed: () {
                  final quantities = <String, double>{};
                  for (final entry in used.entries) {
                    final raw = parseQuantity(inputs[entry.key]!.text);
                    final lot = entry.value.lot;
                    final amount = raw == null
                        ? null
                        : baseQuantity(raw, lot['unit'] as String);
                    if (amount == null ||
                        amount > asDouble(lot, 'quantity') + epsilon) {
                      refresh(
                        () => error = s.tr(
                          'Količina mora biti između nule i stanja.',
                          'Enter an amount between zero and the stock on hand.',
                        ),
                      );
                      return;
                    }
                    quantities[entry.key] = amount;
                  }
                  Navigator.pop(dialog, quantities);
                },
                child: Text(s.tr('Označi kao skuvano', 'Mark cooked')),
              ),
            ],
          ),
        );
      },
    );
    if (deductions == null || !context.mounted) return false;
    return await runChange(
      context,
      s,
      () => s.cook(
        recipe,
        servings,
        deductions,
        scheduledId: scheduled?['id'] as String?,
      ),
      success: s.tr(
        'Obrok je zabeležen u istoriji.',
        'Meal saved to cooking history.',
      ),
      error: s.tr(
        'Obrok ili zalihe su se promenili. Proveri količine ponovo.',
        'The meal or stock changed. Review the amounts again.',
      ),
    );
  } finally {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final controller in inputs.values) {
        controller.dispose();
      }
    });
  }
}

class CookingScreen extends StatefulWidget {
  const CookingScreen(
    this.store,
    this.recipe,
    this.servings,
    this.meal, {
    super.key,
  });
  final KitchenStore store;
  final Json recipe;
  final int servings;
  final Json? meal;
  @override
  State<CookingScreen> createState() => _CookingScreenState();
}

class _CookingScreenState extends State<CookingScreen> {
  late final KitchenStore s = widget.store;
  int index = 0;
  bool finishing = false;
  late final Timer ticker;
  DateTime now = DateTime.now();
  final alerted = <int>{};

  @override
  void initState() {
    super.initState();
    s.addListener(refresh);
    unawaited(_display(true));
    ticker = Timer.periodic(const Duration(seconds: 1), (_) => refresh());
  }

  void refresh() {
    if (!mounted) return;
    setState(() => now = DateTime.now());
    for (final timer in rows(s.settings['timers'])) {
      final id = timer['id'] as int;
      if (asInt(timer, 'when', 0) <= now.millisecondsSinceEpoch &&
          alerted.add(id) &&
          now.millisecondsSinceEpoch - asInt(timer, 'when', 0) < 2500) {
        notifyUser(
          context,
          '${s.tr('Tajmer je istekao', 'Timer finished')}: ${timer['label']}',
        );
      }
    }
  }

  Future<void> _display(bool cooking) async {
    NativeKitchen.cooking = cooking;
    try {
      final board = s.settings['dashboard'] == true;
      await NativeKitchen.display(
        keepOn: cooking || (board && s.settings['awake'] == true),
        brightness: board ? asDouble(s.settings, 'brightness', .77) : -1,
        boot: s.settings['boot'] == true,
      );
      await NativeKitchen.immersive(cooking || board);
    } catch (_) {
      // The controls depend on the Android window.
    }
  }

  @override
  void dispose() {
    ticker.cancel();
    s.removeListener(refresh);
    unawaited(_display(false));
    unawaited(NativeKitchen.stopSpeech().catchError((Object _) {}));
    super.dispose();
  }

  Future<void> addTimer(int howLong, String label) async {
    final stamp = DateTime.now();
    final id = 10000 + stamp.microsecondsSinceEpoch % 2000000000;
    final when = stamp.add(Duration(minutes: howLong)).millisecondsSinceEpoch;
    final timer = {'id': id, 'when': when, 'label': label};
    final saved = await runChange(
      context,
      s,
      () => s.setDevice('timers', [
        ...rows(s.settings['timers']).where(
          (v) => asInt(v, 'when', 0) > stamp.millisecondsSinceEpoch - 86400000,
        ),
        timer,
      ]),
    );
    if (!saved || !reminderEnabled(s, 'timers')) return;
    try {
      await NativeKitchen.alarm({
        ...timer,
        'category': 'timers',
        'title': s.tr('Tajmer je istekao', 'Timer finished'),
        'body': label,
      });
    } catch (_) {
      if (mounted) {
        notifyUser(
          context,
          s.tr(
            'Odbrojavanje je aktivno u aplikaciji.',
            'The countdown is running in the app.',
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final steps = rows(widget.recipe['steps']);
    final step = steps[index];
    final theme = Theme.of(context);
    final lines = rows(widget.recipe['ingredients']);
    final indexes = (step['uses'] as List? ?? []).whereType<int>().where(
      (i) => i >= 0 && i < lines.length,
    );
    final suggested = asInt(step, 'timer', 0);
    final completed = index == steps.length - 1;
    return Scaffold(
      appBar: AppBar(
        title: Text(s.name(widget.recipe)),
        actions: [
          IconButton(
            tooltip: s.tr('Pročitaj korak', 'Read step aloud'),
            icon: const Icon(Icons.volume_up_outlined),
            onPressed: () async {
              try {
                await NativeKitchen.say(s.name(step), s.english);
              } catch (_) {
                if (context.mounted) {
                  notifyUser(
                    context,
                    s.tr(
                      'Glas za ovaj jezik nije dostupan na uređaju.',
                      'A voice for this language is unavailable on the device.',
                    ),
                  );
                }
              }
            },
          ),
        ],
      ),
      body: SafeArea(
        child: PageBody(
          children: [
            RecipePhoto(
              widget.recipe,
              height: MediaQuery.sizeOf(context).height > 710 ? 255 : 165,
              radius: 20,
            ),
            const SizedBox(height: 20),
            Text(
              s.tr(
                'Korak ${index + 1} od ${steps.length}',
                'Step ${index + 1} of ${steps.length}',
              ),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: (index + 1) / steps.length,
              minHeight: 6,
              borderRadius: BorderRadius.circular(5),
            ),
            const SizedBox(height: 18),
            Text(s.name(step), style: theme.textTheme.headlineMedium),
            if (indexes.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final i in indexes)
                    LabelPill(
                      '${s.ingredientName(lines[i]['ingredient'] as String)} · ${_lineAmount(widget.recipe, i, widget.servings, s.english)}',
                    ),
                ],
              ),
            ],
            const SizedBox(height: 18),
            Wrap(
              spacing: 9,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: index > 0 ? () => setState(() => index--) : null,
                  icon: const Icon(Icons.arrow_back),
                  label: Text(s.tr('Prethodni', 'Previous')),
                ),
                if (!completed)
                  FilledButton.icon(
                    onPressed: () => setState(() => index++),
                    icon: const Icon(Icons.arrow_forward),
                    label: Text(s.tr('Sledeći', 'Next')),
                  ),
                if (completed)
                  FilledButton.icon(
                    onPressed: finishing
                        ? null
                        : () async {
                            setState(() => finishing = true);
                            final saved = await confirmCook(
                              context,
                              s,
                              widget.recipe,
                              widget.servings,
                              scheduled: widget.meal,
                            );
                            if (!context.mounted) return;
                            if (saved) {
                              Navigator.pop(context);
                            } else {
                              setState(() => finishing = false);
                            }
                          },
                    icon: const Icon(Icons.check),
                    label: Text(s.tr('Završi kuvanje', 'Finish cooking')),
                  ),
              ],
            ),
            SectionHeading(s.tr('Tajmeri', 'Cooking timers')),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (suggested > 0)
                  FilledButton.tonalIcon(
                    onPressed: () => addTimer(
                      suggested,
                      s.tr('Korak ${index + 1}', 'Step ${index + 1}'),
                    ),
                    icon: const Icon(Icons.timer_outlined),
                    label: Text('$suggested min'),
                  ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.add_alarm),
                  label: Text(s.tr('Novi tajmer', 'New timer')),
                  onPressed: () async {
                    final value = await promptText(
                      context,
                      s,
                      s.tr('Novi tajmer', 'New timer'),
                      s.tr('Minuti', 'Minutes'),
                      initial: '5',
                      keyboardType: TextInputType.number,
                    );
                    final minutes = int.tryParse(value ?? '');
                    if (minutes != null &&
                        minutes >= 1 &&
                        minutes <= 360 &&
                        mounted) {
                      await addTimer(minutes, s.tr('Kuvanje', 'Cooking'));
                    }
                  },
                ),
              ],
            ),
            for (final timer in rows(s.settings['timers']))
              ListTile(
                leading: const Icon(Icons.hourglass_bottom),
                title: Text(asText(timer, 'label')),
                subtitle: Text(_countdown(asInt(timer, 'when', 0), now)),
                trailing: IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: s.tr('Ukloni tajmer', 'Remove timer'),
                  onPressed: () async {
                    await runChange(
                      context,
                      s,
                      () => s.setDevice(
                        'timers',
                        rows(
                          s.settings['timers'],
                        ).where((value) => value['id'] != timer['id']).toList(),
                      ),
                    );
                    await NativeKitchen.cancel(
                      timer['id'] as int,
                    ).catchError((Object _) {});
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _countdown(int milliseconds, DateTime today) {
    final seconds = ((milliseconds - today.millisecondsSinceEpoch) / 1000)
        .ceil();
    if (seconds <= 0) return s.tr('Završeno', 'Finished');
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }
}
