import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'devices.dart';
import 'domain.dart';
import 'pantry_suggestions.dart';
import 'recipes.dart';
import 'store.dart';
import 'ui.dart';

class Dashboard extends StatelessWidget {
  const Dashboard(this.store, this.now, this.navigate, {super.key});
  final KitchenStore store;
  final DateTime now;
  final void Function(int) navigate;

  @override
  Widget build(BuildContext context) {
    final s = store;
    final colors = Theme.of(context).colorScheme;
    final hour = now.hour;
    final greeting = hour < 11
        ? s.tr('Dobro jutro', 'Good morning')
        : hour < 18
        ? s.tr('Dobar dan', 'Good afternoon')
        : s.tr('Dobro veče', 'Good evening');
    final upcoming =
        s.meals
            .where(
              (meal) =>
                  (meal['date'] as String).compareTo(dateKey(now)) > 0 &&
                  meal['cooked'] != true,
            )
            .toList()
          ..sort((a, b) {
            final dates = (a['date'] as String).compareTo(b['date'] as String);
            return dates != 0
                ? dates
                : slots
                      .indexOf(a['slot'] as String)
                      .compareTo(slots.indexOf(b['slot'] as String));
          });
    final expiry = s.expiring(now).toList()
      ..sort((a, b) => asText(a, 'expiry').compareTo(asText(b, 'expiry')));
    final bought = s.shopping.where((item) => item['bought'] == true).length;
    final total = s.shopping.length;
    return PageBody(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(23),
          child: ColoredBox(
            color: colors.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 23),
              child: LayoutBuilder(
                builder: (context, box) {
                  final isWide = box.maxWidth >= 510;
                  final hello = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.calendar_today_outlined,
                            size: 15,
                            color: colors.onPrimaryContainer,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              friendlyDate(s, now),
                              style: Theme.of(context).textTheme.labelLarge
                                  ?.copyWith(
                                    color: colors.onPrimaryContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        greeting,
                        style: Theme.of(context).textTheme.headlineLarge
                            ?.copyWith(
                              color: colors.onPrimaryContainer,
                              fontSize: isWide ? 39 : 31,
                            ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        s.tr(
                          'Porodični jelovnik za danas',
                          'Your family’s menu for today',
                        ),
                        style: TextStyle(color: colors.onPrimaryContainer),
                      ),
                    ],
                  );
                  final clock = Text(
                    clockText(now),
                    style: TextStyle(
                      color: colors.onPrimaryContainer,
                      height: 1,
                      fontWeight: FontWeight.w300,
                      letterSpacing: -3,
                      fontSize: isWide ? 64 : 48,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  );
                  return isWide
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(child: hello),
                            const SizedBox(width: 14),
                            clock,
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [hello, const SizedBox(height: 12), clock],
                        );
                },
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              icon: const Icon(Icons.kitchen_outlined),
              onPressed: () => openPantrySuggestions(context, s),
              label: Text(pantryLabel(s)),
            ),
          ),
        ),
        SectionHeading(
          s.tr('Danas na meniju', 'On the menu today'),
          action: TextButton.icon(
            onPressed: () => navigate(1),
            icon: const Icon(Icons.date_range_outlined),
            label: Text(s.tr('Nedeljni plan', 'Weekly plan')),
          ),
        ),
        ResponsiveCards(
          minCard: 205,
          children: [
            for (final slot in slots.take(3)) _TodayMeal(s, now, slot),
          ],
        ),
        SectionHeading(s.tr('U kuhinji', 'In the kitchen')),
        ResponsiveCards(
          minCard: 218,
          children: [
            KitchenPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _summaryTitle(
                    context,
                    Icons.event_available_outlined,
                    s.tr('Predstojeći obroci', 'Coming up'),
                  ),
                  if (upcoming.isEmpty)
                    Text(s.tr('Plan je prazan.', 'The plan is empty.')),
                  for (final meal in upcoming.take(3))
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '${friendlyDate(s, DateTime.parse(meal['date'] as String), short: true)} · ${s.name(s.recipes[meal['recipe']]!)}',
                      ),
                    ),
                  TextButton(
                    onPressed: () => navigate(1),
                    child: Text(s.tr('Otvori jelovnik', 'Open planner')),
                  ),
                ],
              ),
            ),
            KitchenPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _summaryTitle(
                    context,
                    Icons.spa_outlined,
                    s.tr('Rokovi trajanja', 'Use soon'),
                  ),
                  if (expiry.isEmpty)
                    Text(
                      s.tr(
                        'Nema namirnica pred istekom.',
                        'No ingredients close to expiration.',
                      ),
                    ),
                  for (final item in expiry.take(3))
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '${s.ingredientName(item['ingredient'] as String)} · ${friendlyDate(s, DateTime.parse(item['expiry'] as String), short: true)}',
                      ),
                    ),
                  TextButton(
                    onPressed: () => navigate(3),
                    child: Text(s.tr('Otvori zalihe', 'Open inventory')),
                  ),
                ],
              ),
            ),
            KitchenPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _summaryTitle(
                    context,
                    Icons.shopping_basket_outlined,
                    s.tr('Spisak za kupovinu', 'Shopping list'),
                  ),
                  Text(
                    total > 0
                        ? s.tr(
                            '$bought od $total kupljeno',
                            '$bought of $total purchased',
                          )
                        : s.tr('Spisak je prazan.', 'Your list is empty.'),
                  ),
                  if (total > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 9),
                      child: LinearProgressIndicator(value: bought / total),
                    ),
                  TextButton(
                    onPressed: () => navigate(4),
                    child: Text(s.tr('Otvori spisak', 'Open shopping list')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _summaryTitle(BuildContext context, IconData icon, String title) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: Row(
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
      );
}

class _TodayMeal extends StatelessWidget {
  const _TodayMeal(this.s, this.date, this.slot);
  final KitchenStore s;
  final DateTime date;
  final String slot;
  @override
  Widget build(BuildContext context) {
    final meal = s.meal(date, slot);
    final recipe = s.recipes[meal?['recipe']];
    if (recipe == null || meal == null) {
      return emptyPanel(
        context,
        slotIcon(slot),
        slotLabel(s, slot),
        detail: s.tr('Obrok još nije izabran.', 'No meal planned yet.'),
        action: OutlinedButton(
          onPressed: () => chooseMeal(context, s, date, slot),
          child: Text(s.tr('Dodaj obrok', 'Add meal')),
        ),
      );
    }
    final servings = asInt(meal, 'servings', s.servings);
    final match = s.match(recipe, servings, date);
    final done = meal['cooked'] == true;
    final locked = meal['locked'] == true;
    return KitchenPanel(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(13),
            child: Stack(
              children: [
                GestureDetector(
                  onTap: () => showRecipe(context, s, recipe, meal: meal),
                  child: RecipePhoto(recipe, height: 158),
                ),
                Positioned(
                  left: 9,
                  top: 8,
                  child: LabelPill(slotLabel(s, slot), icon: slotIcon(slot)),
                ),
                if (done || locked)
                  Positioned(
                    right: 8,
                    top: 8,
                    child: LabelPill(
                      done
                          ? s.tr('Skuvano', 'Cooked')
                          : s.tr('Zaključano', 'Locked'),
                      icon: done ? Icons.check : Icons.lock_outline,
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(5, 8, 5, 3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.name(recipe),
                  style: Theme.of(context).textTheme.titleLarge,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  s.tr(
                    '${minutes(recipe)} min  ·  $servings porcija',
                    '${minutes(recipe)} min  ·  $servings servings',
                  ),
                ),
                const SizedBox(height: 6),
                if (!done)
                  LabelPill(
                    '${match.percent}% · ${matchLabel(s, match)}',
                    icon: Icons.kitchen_outlined,
                    attention: match.missing.isNotEmpty,
                  ),
                if (!done && match.missing.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      s.tr('Nedostaje: ', 'Missing: ') +
                          match.missing
                              .map((item) => s.ingredientName(item.ingredient))
                              .join(', '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: () => showRecipe(
                          context,
                          s,
                          recipe,
                          meal: meal,
                          preparationFirst: true,
                        ),
                        child: Text(
                          s.tr('Kako se sprema', 'How to make it'),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                    if (!done)
                      PopupMenuButton<String>(
                        tooltip: s.tr('Opcije obroka', 'Meal options'),
                        onSelected: (value) async {
                          if (value == 'cook') {
                            await confirmCook(
                              context,
                              s,
                              recipe,
                              servings,
                              scheduled: meal,
                            );
                          } else if (value == 'replace') {
                            await chooseMeal(context, s, date, slot);
                          } else if (value == 'shuffle') {
                            await replaceMeal(context, s, date, slot);
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'cook',
                            child: Text(
                              s.tr('Označi kao skuvano', 'Mark cooked'),
                            ),
                          ),
                          if (!locked)
                            PopupMenuItem(
                              value: 'replace',
                              child: Text(
                                s.tr(
                                  'Izaberi drugi obrok',
                                  'Choose another meal',
                                ),
                              ),
                            ),
                          if (!locked)
                            PopupMenuItem(
                              value: 'shuffle',
                              child: Text(
                                s.tr(
                                  'Predloži drugi obrok',
                                  'Suggest another meal',
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> replaceMeal(
  BuildContext context,
  KitchenStore s,
  DateTime date,
  String slot,
) async {
  final old = s.meal(date, slot);
  final servings = asInt(old ?? {}, 'servings', s.servings);
  final eligible =
      s
          .safeRecipes()
          .where((row) => row['slot'] == slot && row['id'] != old?['recipe'])
          .map(
            (row) => (
              recipe: row,
              score:
                  s.match(row, servings, date).percent +
                  (s.favorites.contains(row['id']) ? 7 : 0) -
                  s
                          .week(monday(date))
                          .where((meal) => meal['recipe'] == row['id'])
                          .length *
                      115 -
                  math.max(0, minutes(row) - asInt(s.profile, 'maxTime', 60)),
            ),
          )
          .toList()
        ..sort((a, b) => b.score.compareTo(a.score));
  if (eligible.isEmpty) {
    notifyUser(
      context,
      s.tr(
        'Nema drugog recepta prema porodičnim podešavanjima.',
        'No alternative matches the household preferences.',
      ),
    );
    return;
  }
  await runChange(
    context,
    s,
    () => s.schedule(date, slot, eligible.first.recipe, servings),
  );
}

Future<void> chooseMeal(
  BuildContext context,
  KitchenStore s,
  DateTime date,
  String slot,
) async {
  final old = s.meal(date, slot);
  final suitable = s.safeRecipes().map((r) => r['id']).toSet();
  final choices = s.recipes.values.toList()
    ..sort((a, b) {
      final first = (b['slot'] == slot ? 1 : 0).compareTo(
        a['slot'] == slot ? 1 : 0,
      );
      if (first != 0) return first;
      return s.name(a).compareTo(s.name(b));
    });
  var query = '';
  var onlyFamily = true;
  final pick = await showDialog<Json>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, setState) {
        final found = choices
            .where(
              (row) =>
                  (!onlyFamily || suitable.contains(row['id'])) &&
                  normalized(
                    '${row['sr']} ${row['en']}',
                  ).contains(normalized(query)),
            )
            .toList();
        return AlertDialog(
          title: Text(
            '${slotLabel(s, slot)} · ${friendlyDate(s, date, short: true)}',
          ),
          content: SizedBox(
            width: 475,
            height: 445,
            child: Column(
              children: [
                TextField(
                  onChanged: (value) => setState(() => query = value),
                  decoration: InputDecoration(
                    hintText: s.tr('Pretraži recepte', 'Search recipes'),
                    prefixIcon: const Icon(Icons.search),
                  ),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: onlyFamily,
                  title: Text(
                    s.tr(
                      'Primeni porodične preference',
                      'Apply household preferences',
                    ),
                  ),
                  onChanged: (value) =>
                      setState(() => onlyFamily = value ?? true),
                ),
                Expanded(
                  child: found.isEmpty
                      ? Center(child: Text(s.tr('Nema recepata', 'No recipes')))
                      : ListView.builder(
                          itemCount: found.length,
                          itemBuilder: (context, i) {
                            final row = found[i];
                            return ListTile(
                              title: Text(s.name(row)),
                              subtitle: Text(
                                '${slotLabel(s, row['slot'] as String)} · ${minutes(row)} min',
                              ),
                              trailing: suitable.contains(row['id'])
                                  ? null
                                  : const Icon(Icons.info_outline),
                              onTap: () => Navigator.pop(dialog, row),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: Text(s.tr('Otkaži', 'Cancel')),
            ),
          ],
        );
      },
    ),
  );
  if (pick == null || !context.mounted) return;
  if (!suitable.contains(pick['id'])) {
    final proceed = await confirm(
      context,
      s,
      s.tr('Proveri porodične preference', 'Review household preferences'),
      s.tr(
        'Ovaj recept ne prolazi porodični filter. Proveri sastojke i alergene pre izbora.',
        'This recipe falls outside the household filter. Verify ingredients and allergen details before choosing.',
      ),
    );
    if (!proceed || !context.mounted) return;
  }
  await runChange(
    context,
    s,
    () =>
        s.schedule(date, slot, pick, asInt(old ?? {}, 'servings', s.servings)),
  );
}

class WeekPlanner extends StatefulWidget {
  const WeekPlanner(this.store, {super.key});
  final KitchenStore store;
  @override
  State<WeekPlanner> createState() => _WeekPlannerState();
}

class _WeekPlannerState extends State<WeekPlanner> {
  late DateTime start = monday(DateTime.now());
  bool snack = false;
  bool generating = false;
  int shuffle = 0;
  late final KitchenStore s = widget.store;
  @override
  Widget build(BuildContext context) {
    final week = s.week(start);
    final showSnacks = snack || week.any((meal) => meal['slot'] == 'snack');
    return PageBody(
      children: [
        PageHeading(
          s.tr('Nedeljni jelovnik', 'Weekly meal planner'),
          detail: s.tr(
            'Zadrži prst na obroku da ga prevučeš na drugi dan.',
            'Touch and hold a meal to drag it to another day.',
          ),
          actions: [
            FilledButton.icon(
              onPressed: generating
                  ? null
                  : () async {
                      setState(() => generating = true);
                      await runChange(
                        context,
                        s,
                        () => s.generate(
                          start,
                          snacks: showSnacks,
                          shuffle: ++shuffle,
                        ),
                        success: s.tr(
                          'Jelovnik je ažuriran.',
                          'The meal plan was updated.',
                        ),
                      );
                      if (mounted) setState(() => generating = false);
                    },
              icon: const Icon(Icons.auto_awesome),
              label: Text(s.tr('Napravi jelovnik', 'Generate week')),
            ),
            OutlinedButton.icon(
              onPressed: week.isEmpty
                  ? null
                  : () => runChange(
                      context,
                      s,
                      () => s.generateShopping(start),
                      success: s.tr(
                        'Spisak je ažuriran.',
                        'Shopping list updated.',
                      ),
                    ),
              icon: const Icon(Icons.add_shopping_cart),
              label: Text(s.tr('Napravi spisak', 'Generate shopping list')),
            ),
            OutlinedButton.icon(
              onPressed: week.isEmpty ? null : saveFavorite,
              icon: const Icon(Icons.bookmark_add_outlined),
              label: Text(s.tr('Sačuvaj nedelju', 'Save week')),
            ),
            OutlinedButton.icon(
              onPressed: pickFavorite,
              icon: const Icon(Icons.bookmarks_outlined),
              label: Text(s.tr('Sačuvani planovi', 'Saved plans')),
            ),
          ],
        ),
        KitchenPanel(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            children: [
              IconButton(
                tooltip: s.tr('Prethodna nedelja', 'Previous week'),
                onPressed: () => setState(() => start = plusDays(start, -7)),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  '${friendlyDate(s, start, short: true)} – ${friendlyDate(s, plusDays(start, 6), short: true)} ${plusDays(start, 6).year}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: s.tr('Naredna nedelja', 'Next week'),
                onPressed: () => setState(() => start = plusDays(start, 7)),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          children: [
            ActionChip(
              avatar: const Icon(Icons.today, size: 18),
              label: Text(s.tr('Ova nedelja', 'This week')),
              onPressed: () => setState(() => start = monday(DateTime.now())),
            ),
            FilterChip(
              label: Text(s.tr('Prikaži užine', 'Show snacks')),
              selected: showSnacks,
              onSelected: (value) => setState(() => snack = value),
            ),
            LabelPill(
              s.tr(
                '${s.servings} porcija po obroku',
                '${s.servings} servings per meal',
              ),
              icon: Icons.groups_outlined,
            ),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, box) {
            final days = [
              for (var i = 0; i < 7; i++) _day(plusDays(start, i), showSnacks),
            ];
            if (box.maxWidth < 675) {
              return ResponsiveCards(
                minCard: 235,
                maxColumns: 2,
                children: days,
              );
            }
            final width = math.max(139.0, (box.maxWidth - 60) / 7);
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < days.length; i++)
                    Padding(
                      padding: EdgeInsets.only(right: i == 6 ? 0 : 10),
                      child: SizedBox(width: width, child: days[i]),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _day(DateTime date, bool snacks) {
    final colors = Theme.of(context).colorScheme;
    final today = dateKey(date) == dateKey(DateTime.now());
    return KitchenPanel(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
            child: Text(
              friendlyDate(s, date),
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: today ? colors.primary : null,
              ),
            ),
          ),
          for (final slot in slots.take(snacks ? 4 : 3))
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: _dropTarget(date, slot),
            ),
        ],
      ),
    );
  }

  Widget _dropTarget(DateTime date, String slot) {
    final meal = s.meal(date, slot);
    final unavailable = meal?['locked'] == true || meal?['cooked'] == true;
    return DragTarget<String>(
      onWillAcceptWithDetails: (drag) =>
          !unavailable && drag.data != meal?['id'],
      onAcceptWithDetails: (drag) =>
          runChange(context, s, () => s.move(drag.data, date, slot)),
      builder: (context, candidates, _) {
        final tile = _tile(date, slot, meal, candidates.isNotEmpty);
        if (meal == null || unavailable) return tile;
        return LongPressDraggable<String>(
          data: meal['id'] as String,
          feedback: Material(
            color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.all(11),
              child: Text(s.name(s.recipes[meal['recipe']]!)),
            ),
          ),
          childWhenDragging: Opacity(opacity: .35, child: tile),
          child: tile,
        );
      },
    );
  }

  Widget _tile(DateTime date, String slot, Json? meal, bool hover) {
    final recipe = s.recipes[meal?['recipe']];
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: hover ? colors.primaryContainer : colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: meal == null
            ? () => chooseMeal(context, s, date, slot)
            : () => _mealOptions(date, slot, meal, recipe!),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(slotIcon(slot), size: 14, color: colors.primary),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      slotLabel(s, slot),
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                  if (meal?['locked'] == true)
                    const Icon(Icons.lock_outline, size: 13),
                  if (meal?['cooked'] == true)
                    const Icon(Icons.check, size: 15),
                  if (meal == null) const Icon(Icons.add, size: 16),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                recipe == null
                    ? s.tr('Dodaj obrok', 'Add meal')
                    : s.name(recipe),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _mealOptions(
    DateTime date,
    String slot,
    Json meal,
    Json recipe,
  ) async {
    final cooked = meal['cooked'] == true;
    final locked = meal['locked'] == true;
    final id = meal['id'] as String;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(s.name(recipe)),
                subtitle: Text(
                  s.tr(
                    '${meal['servings']} porcija',
                    '${meal['servings']} servings',
                  ),
                ),
              ),
              _action(
                sheet,
                'recipe',
                Icons.menu_book_outlined,
                s.tr('Otvori recept', 'View recipe'),
              ),
              if (!cooked)
                _action(
                  sheet,
                  'cook',
                  Icons.check,
                  s.tr('Označi kao skuvano', 'Mark cooked'),
                ),
              if (!cooked)
                _action(
                  sheet,
                  'lock',
                  locked ? Icons.lock_open : Icons.lock_outline,
                  locked
                      ? s.tr('Otključaj', 'Unlock')
                      : s.tr('Zaključaj', 'Lock'),
                ),
              if (!locked && !cooked) ...[
                _action(
                  sheet,
                  'replace',
                  Icons.swap_horiz,
                  s.tr('Zameni', 'Replace'),
                ),
                _action(
                  sheet,
                  'portions',
                  Icons.groups_outlined,
                  s.tr('Izmeni porcije', 'Edit servings'),
                ),
                _action(
                  sheet,
                  'move',
                  Icons.event_outlined,
                  s.tr('Premesti na drugi dan', 'Move to another date'),
                ),
                _action(
                  sheet,
                  'delete',
                  Icons.delete_outline,
                  s.tr('Ukloni iz plana', 'Remove from plan'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'recipe':
        await showRecipe(context, s, recipe, meal: meal);
      case 'cook':
        await confirmCook(
          context,
          s,
          recipe,
          meal['servings'] as int,
          scheduled: meal,
        );
      case 'lock':
        await runChange(
          context,
          s,
          () => s.put('scheduled_meals', {...meal, 'locked': !locked}),
        );
      case 'replace':
        await chooseMeal(context, s, date, slot);
      case 'portions':
        final answer = await promptText(
          context,
          s,
          s.tr('Porcije', 'Servings'),
          s.tr('Od 1 do 50', 'From 1 to 50'),
          initial: '${meal['servings']}',
          keyboardType: TextInputType.number,
        );
        final number = int.tryParse(answer ?? '');
        if (number != null && number >= 1 && number <= 50 && mounted) {
          await runChange(
            context,
            s,
            () => s.schedule(date, slot, recipe, number),
          );
        }
      case 'move':
        final answer = await showDatePicker(
          context: context,
          initialDate: date,
          firstDate: DateTime(2000),
          lastDate: DateTime(2100),
        );
        if (answer != null && mounted) {
          await runChange(context, s, () => s.move(id, answer, slot));
        }
      case 'delete':
        await runChange(context, s, () => s.remove('scheduled_meals', id));
    }
  }

  Widget _action(
    BuildContext context,
    String value,
    IconData icon,
    String title,
  ) => ListTile(
    leading: Icon(icon),
    title: Text(title),
    onTap: () => Navigator.pop(context, value),
  );

  Future<void> saveFavorite() async {
    final name = await promptText(
      context,
      s,
      s.tr('Sačuvaj nedelju', 'Save week'),
      s.tr('Naziv plana', 'Plan name'),
    );
    if (name != null && name.isNotEmpty && mounted) {
      await runChange(context, s, () => s.savePlan(start, name));
    }
  }

  Future<void> pickFavorite() async {
    final value = await showDialog<Json>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(s.tr('Sačuvani planovi', 'Saved plans')),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final row in s.table('meal_plans').values)
                  ListTile(
                    title: Text(asText(row, 'name')),
                    subtitle: Text(
                      s.tr(
                        '${rows(row['meals']).length} obroka',
                        '${rows(row['meals']).length} meals',
                      ),
                    ),
                    onTap: () => Navigator.pop(dialog, row),
                    trailing: row['id'] == 'sample'
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              final yes = await confirm(
                                dialog,
                                s,
                                s.tr(
                                  'Obrisati sačuvani plan?',
                                  'Delete saved plan?',
                                ),
                                asText(row, 'name'),
                              );
                              if (yes &&
                                  dialog.mounted &&
                                  await runChange(
                                    dialog,
                                    s,
                                    () => s.remove(
                                      'meal_plans',
                                      row['id'] as String,
                                    ),
                                  ) &&
                                  dialog.mounted) {
                                Navigator.pop(dialog);
                              }
                            },
                          ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(s.tr('Zatvori', 'Close')),
          ),
        ],
      ),
    );
    if (value != null && mounted) {
      await runChange(context, s, () => s.loadPlan(start, value));
    }
  }
}

String nextMealLabel(KitchenStore s, DateTime now) {
  for (final offset in [0, 1]) {
    final date = plusDays(now, offset);
    for (final slot in slots) {
      final plan = s.meal(date, slot);
      if (plan == null ||
          plan['cooked'] == true ||
          atMinute(
            date,
            asInt(s.settings, 'mealTime:$slot', mealReminderMinute[slot]!),
          ).isBefore(now)) {
        continue;
      }
      final recipe = s.recipes[plan['recipe']];
      if (recipe != null) return s.name(recipe);
    }
  }
  return '';
}
