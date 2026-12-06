// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'domain.dart';
import 'online.dart';
import 'planner.dart';
import 'recipes.dart';
import 'store.dart';
import 'ui.dart';

class AssistantPage extends StatefulWidget {
  const AssistantPage(this.store, {super.key});
  final KitchenStore store;
  @override
  State<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends State<AssistantPage> {
  final input = TextEditingController();
  final conversation =
      <({String? question, String text, List<Json> recipes})>[];
  bool busy = false;
  bool online = false;
  late final KitchenStore s = widget.store;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = s.settings['aiEnabled'] == true;
    final examples = [
      s.tr(
        'Šta mogu da spremim od onoga što imam?',
        'What can I cook with what I have?',
      ),
      s.tr(
        'Predloži večeru za manje od 20 minuta',
        'Suggest dinner in under 20 minutes',
      ),
      s.tr(
        'Napravi jelovnik za narednih sedam dana',
        'Plan meals for the next seven days',
      ),
      s.tr(
        'Napravi spisak za kupovinu za celu nedelju',
        'Make a shopping list for the whole week',
      ),
      s.tr('Zameni sutrašnji ručak', 'Replace tomorrow’s lunch'),
    ];
    return PageBody(
      children: [
        PageHeading(
          s.tr('Pomoćnik za kuvanje', 'Cooking assistant'),
          detail: s.tr(
            'Predlozi iz tvoje kuhinje i porodičnog jelovnika.',
            'Suggestions from your pantry and family meal plan.',
          ),
        ),
        KitchenPanel(
          color: Theme.of(context).colorScheme.primaryContainer,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.auto_awesome_outlined),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      s.tr(
                        'Kako mogu da pomognem?',
                        'What would you like to cook?',
                      ),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 5,
                children: [
                  for (final command in examples)
                    ActionChip(
                      label: Text(command),
                      onPressed: busy ? null : () => submit(command),
                    ),
                ],
              ),
            ],
          ),
        ),
        if (enabled)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: online,
            onChanged: busy ? null : (v) => setState(() => online = v),
            title: Text(
              s.tr(
                'Koristi podešenog AI provajdera',
                'Use configured AI provider',
              ),
            ),
            subtitle: Text(
              s.tr(
                'Šalje pitanje i podatke o zalihama i preferencijama provajderu.',
                'Sends the question, pantry details, and preferences to the provider.',
              ),
            ),
          ),
        if (!enabled) const SizedBox(height: 14),
        TextField(
          controller: input,
          enabled: !busy,
          textInputAction: TextInputAction.send,
          maxLines: 1,
          onSubmitted: submit,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.chat_bubble_outline),
            hintText: s.tr(
              'Pitaj za obrok, sastojke ili plan',
              'Ask about a meal, ingredients, or a plan',
            ),
            suffixIcon: IconButton(
              tooltip: s.tr('Pošalji', 'Send'),
              icon: const Icon(Icons.send_rounded),
              onPressed: busy ? null : () => submit(input.text),
            ),
          ),
        ),
        if (busy)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: LinearProgressIndicator(),
          ),
        for (final entry in conversation.reversed)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: KitchenPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (entry.question != null)
                    Text(
                      entry.question!,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  const SizedBox(height: 6),
                  SelectableText(entry.text),
                  if (entry.recipes.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: ResponsiveCards(
                        minCard: 215,
                        children: [
                          for (final recipe in entry.recipes)
                            RecipeCard(
                              store: s,
                              recipe: recipe,
                              available: s.match(recipe, s.servings),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Future<void> submit(String raw) async {
    final question = raw.trim();
    if (question.isEmpty || busy) return;
    input.clear();
    setState(() => busy = true);
    var recipes = <Json>[];
    var answer = '';
    try {
      final query = normalized(question);
      final today = DateTime.now();
      final tomorrow = plusDays(today, 1);
      final slot = query.contains('rucak') || query.contains('lunch')
          ? 'lunch'
          : query.contains('vecer') || query.contains('dinner')
          ? 'dinner'
          : query.contains('doruc') || query.contains('breakfast')
          ? 'breakfast'
          : query.contains('uzin') || query.contains('snack')
          ? 'snack'
          : null;
      final selected = query.contains('sutra') || query.contains('tomorrow')
          ? tomorrow
          : today;
      if (query.contains('kupovin') || query.contains('shopping list')) {
        final start = monday(selected);
        if (s.week(start).isEmpty) {
          answer = s.tr(
            'Najpre napravi jelovnik za izabranu nedelju.',
            'Generate a meal plan for the selected week first.',
          );
        } else if (await confirm(
          context,
          s,
          s.tr('Napravi spisak?', 'Generate shopping list?'),
          s.tr(
            'Izračunaću količine koje nedostaju za ovu nedelju.',
            'I’ll calculate the missing quantities for this week.',
          ),
        )) {
          await s.generateShopping(start);
          answer = s.tr(
            'Spisak je ažuriran.',
            'The shopping list was updated.',
          );
        }
      } else if (slot != null &&
          (query.contains('zamen') ||
              query.contains('replace') ||
              query.contains('swap'))) {
        final target = slot;
        if (s.meal(selected, target)?['locked'] == true ||
            s.meal(selected, target)?['cooked'] == true) {
          answer = s.tr(
            'Taj obrok je zaključan ili već skuvan.',
            'That meal is locked or already cooked.',
          );
        } else if (await confirm(
          context,
          s,
          s.tr('Zameniti obrok?', 'Replace this meal?'),
          '${slotLabel(s, target)} · ${friendlyDate(s, selected)}',
        )) {
          final old = s.meal(selected, target)?['recipe'];
          if (!mounted) return;
          await replaceMeal(context, s, selected, target);
          final next = s.recipes[s.meal(selected, target)?['recipe']];
          answer = next != null && next['id'] != old
              ? s.tr(
                  'Novi obrok je ${s.name(next)}.',
                  'The new meal is ${s.name(next)}.',
                )
              : s.tr('Obrok nije promenjen.', 'The meal was unchanged.');
        }
      } else if (query.contains('jelovnik') ||
          query.contains('meal plan') ||
          query.contains('plan meals')) {
        final start = query.contains('nared') || query.contains('next')
            ? day(today)
            : monday(today);
        if (await confirm(
          context,
          s,
          s.tr('Napravi sedmodnevni plan?', 'Generate a seven-day plan?'),
          s.tr(
            'Popuniću obroke od ${friendlyDate(s, start, short: true)}. Zaključani i skuvani obroci se čuvaju.',
            'I’ll fill meals starting ${friendlyDate(s, start, short: true)}. Locked and cooked meals are preserved.',
          ),
        )) {
          await s.generate(
            start,
            snacks: false,
            shuffle: DateTime.now().minute,
          );
          final count = s.week(start).length;
          answer = s.tr(
            'U planu je $count obroka.',
            '$count meals are on the plan.',
          );
        }
      } else {
        if (online && s.settings['aiEnabled'] == true) {
          try {
            answer = await askProvider(s, question);
          } catch (_) {
            answer = s.tr(
              'AI provajder trenutno nije dostupan. Koristim lokalne predloge.\n\n',
              'The AI provider is unavailable. Showing local suggestions.\n\n',
            );
          }
        }
        if (answer.isEmpty || answer.endsWith('\n\n')) {
          if (query.contains('zamenu') || query.contains('substitut')) {
            final identified = _ingredientsIn(question);
            final suggestions = <String, Set<String>>{};
            for (final recipe in s.safeRecipes()) {
              for (final line in rows(recipe['ingredients'])) {
                if (!identified.contains(line['ingredient'])) continue;
                suggestions
                    .putIfAbsent(line['ingredient'] as String, () => {})
                    .addAll(strings(line['alternatives']));
              }
            }
            final found = suggestions.entries.where(
              (entry) => entry.value.isNotEmpty,
            );
            answer += found.isEmpty
                ? s.tr(
                    'Navedi sastojak za koji tražiš zamenu.',
                    'Name the ingredient you want to substitute.',
                  )
                : found
                      .map(
                        (entry) =>
                            '${s.ingredientName(entry.key)} → ${entry.value.map(s.ingredientName).join(', ')}',
                      )
                      .join('\n');
            if (found.isNotEmpty) {
              answer += s.tr(
                '\nProveri deklaracije i alergene zamene.',
                '\nCheck labels and allergens for any substitute.',
              );
            }
          } else {
            final matchMinutes = RegExp(
              r'(\d{1,3})\s*(?:min|minute)',
            ).firstMatch(query);
            final value = int.tryParse(matchMinutes?.group(1) ?? '');
            final limit = value == null
                ? null
                : (query.contains('manje od') ||
                      query.contains('under') ||
                      query.contains('less than'))
                ? value - 1
                : value;
            final chosen = _ingredientsIn(question);
            final found =
                s
                    .safeRecipes()
                    .where(
                      (recipe) =>
                          (slot == null || recipe['slot'] == slot) &&
                          (limit == null || minutes(recipe) <= limit),
                    )
                    .map((recipe) {
                      final includes = rows(recipe['ingredients'])
                          .where((line) => chosen.contains(line['ingredient']))
                          .length;
                      return (
                        recipe: recipe,
                        includes: includes,
                        score:
                            includes * 28 +
                            s.match(recipe, s.servings).percent +
                            (s.favorites.contains(recipe['id']) ? 8 : 0) +
                            (strings(
                                  s.profile['cuisines'],
                                ).contains(recipe['cuisine'])
                                ? 8
                                : 0) +
                            (asDouble(s.profile, 'budget') > 0 &&
                                    recipe['budget'] == true
                                ? 8
                                : 0),
                      );
                    })
                    .where((row) => chosen.isEmpty || row.includes > 0)
                    .toList()
                  ..sort((a, b) => b.score.compareTo(a.score));
            recipes = found.take(3).map((entry) => entry.recipe).toList();
            answer += recipes.isEmpty
                ? s.tr(
                    'Nema recepata za te uslove. Pokušaj sa drugim sastojkom ili dužim vremenom.',
                    'No recipes match. Try another ingredient or a longer cooking time.',
                  )
                : s.tr(
                    'Predlozi prema zalihama i porodičnim preferencijama. Otvori recept za količine i sastojke koji nedostaju.',
                    'Suggestions based on stock and household preferences. Open a recipe for amounts and missing ingredients.',
                  );
          }
        }
      }
    } catch (_) {
      answer = s.tr(
        'Zahtev trenutno nije mogao da se izvrši.',
        'The request could not be completed.',
      );
    }
    if (mounted) {
      setState(() {
        if (answer.isNotEmpty) {
          conversation.add((
            question: question,
            text: answer,
            recipes: recipes,
          ));
        }
        busy = false;
      });
    }
  }

  Set<String> _ingredientsIn(String raw) {
    final query = ' ${normalized(raw).replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')} ';
    const forms = {
      'chicken': ['piletine', 'piletinom'],
      'egg': ['jaja', 'jajima'],
      'rice': ['pirinca', 'pirincem'],
      'milk': ['mleka', 'mlekom'],
      'flour': ['brasna'],
      'potato': ['krompira', 'krompirom'],
      'onion': ['luka'],
      'tomato': ['paradajza'],
    };
    return {
      for (final item in s.ingredients.values)
        if ([
              asText(item, 'sr'),
              asText(item, 'en'),
              ...strings(item['aliases']),
              ...?forms[item['id']],
            ]
            .map(normalized)
            .any((alias) => alias.isNotEmpty && query.contains(' $alias ')))
          item['id'] as String,
    };
  }
}
