import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'devices.dart';
import 'domain.dart';
import 'online.dart';
import 'recipes.dart';
import 'store.dart';
import 'ui.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage(this.store, this.sync, this.enterDashboard, {super.key});
  final KitchenStore store;
  final FamilySync sync;
  final VoidCallback enterDashboard;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final KitchenStore s = widget.store;
  late final FamilySync sync = widget.sync;
  bool syncing = false;
  bool conflict = false;
  @override
  Widget build(BuildContext context) {
    final family = s.profile;
    final settings = s.settings;
    final reminders = strings(settings['reminders']);
    return PageBody(
      children: [
        PageHeading(s.tr('Podešavanja', 'Settings')),
        SectionHeading(s.tr('Prikaz', 'Appearance')),
        KitchenPanel(
          child: ResponsiveCards(
            minCard: 235,
            maxColumns: 2,
            children: [
              dropdown(
                s.tr('Jezik', 'Language'),
                s.english ? 'en' : 'sr',
                const {'sr': 'Srpski (latinica)', 'en': 'English'},
                (v) => s.setDevice('language', v),
              ),
              dropdown(
                s.tr('Tema', 'Theme'),
                asText(settings, 'theme', 'system'),
                {
                  'system': s.tr('Kao na uređaju', 'System'),
                  'light': s.tr('Svetla', 'Light'),
                  'dark': s.tr('Tamna', 'Dark'),
                },
                (v) => s.setDevice('theme', v),
              ),
            ],
          ),
        ),
        SectionHeading(s.tr('Porodica', 'Household')),
        KitchenPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.groups_outlined),
                title: Text(asText(s.table('households')['home']!, 'name')),
                subtitle: Text(
                  s.tr(
                    '${family['members']} članova · ${s.servings} porcija po obroku',
                    '${family['members']} members · ${s.servings} servings per meal',
                  ),
                ),
                trailing: IconButton(
                  tooltip: s.tr('Uredi porodicu', 'Edit household'),
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => openFamily(context, s),
                ),
                onTap: () => openFamily(context, s),
              ),
              if (s.members.isNotEmpty) const Divider(),
              for (final member in s.members)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.person_outline),
                  title: Text(asText(member, 'name')),
                  subtitle: Text(
                    [
                      if (member['vegetarian'] == true)
                        s.tr('Vegetarijansko', 'Vegetarian'),
                      ...strings(
                        member['allergies'],
                      ).map((id) => allergenLabel(s, id)),
                    ].join(' · '),
                  ),
                  onTap: () => openFamily(context, s, member: member),
                ),
              OutlinedButton.icon(
                onPressed: () => openFamily(context, s, member: {}),
                icon: const Icon(Icons.person_add_alt_1),
                label: Text(s.tr('Dodaj člana', 'Add family member')),
              ),
            ],
          ),
        ),
        SectionHeading(s.tr('Tabla na frižideru', 'Fridge dashboard')),
        KitchenPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s.tr('Drži ekran uključenim', 'Keep screen on')),
                value: settings['awake'] == true,
                onChanged: (v) => s.setDevice('awake', v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  s.tr('Pokretanje sa uređajem', 'Open after device restart'),
                ),
                subtitle: Text(
                  s.tr(
                    'Kada Android blokira pokretanje, prikaži obaveštenje za otvaranje.',
                    'When Android restricts automatic launch, show a notification to open the dashboard.',
                  ),
                ),
                value: settings['boot'] == true,
                onChanged: (v) async {
                  if (v) {
                    await NativeKitchen.notifications().catchError(
                      (Object _) => false,
                    );
                  }
                  await s.setDevice('boot', v);
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s.tr('Automatsko zatamnjenje', 'Dim when idle')),
                subtitle: Text(
                  s.tr(
                    'Posle dva minuta bez dodira',
                    'After two minutes without touch',
                  ),
                ),
                value: settings['dim'] != false,
                onChanged: (v) => s.setDevice('dim', v),
              ),
              Text(s.tr('Osvetljenje table', 'Dashboard brightness')),
              Slider(
                value: asDouble(settings, 'brightness', .77),
                min: .12,
                max: 1,
                divisions: 22,
                label:
                    '${(asDouble(settings, 'brightness', .77) * 100).round()}%',
                onChanged: (v) => s.setDevice('brightness', v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  s.tr('Zakazana tamna tema', 'Scheduled night mode'),
                ),
                value: settings['night'] == true,
                onChanged: (v) => s.setDevice('night', v),
              ),
              if (settings['night'] == true)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    timeButton('nightStart', s.tr('Od', 'From'), 1260),
                    timeButton('nightEnd', s.tr('Do', 'Until'), 420),
                  ],
                ),
              const SizedBox(height: 9),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: widget.enterDashboard,
                    icon: const Icon(Icons.fullscreen),
                    label: Text(
                      s.tr(
                        'Otvori tablu preko celog ekrana',
                        'Open full-screen dashboard',
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: setPin,
                    icon: const Icon(Icons.pin_outlined),
                    label: Text(
                      settings['pinEnabled'] == true
                          ? s.tr('Promeni PIN', 'Change PIN')
                          : s.tr('Postavi PIN', 'Set PIN'),
                    ),
                  ),
                  if (settings['pinEnabled'] == true)
                    OutlinedButton(
                      onPressed: clearPin,
                      child: Text(s.tr('Ukloni PIN', 'Remove PIN')),
                    ),
                ],
              ),
            ],
          ),
        ),
        SectionHeading(s.tr('Obaveštenja', 'Notifications')),
        KitchenPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  s.tr('Omogući obaveštenja', 'Enable notifications'),
                ),
                value: settings['notifications'] == true,
                onChanged: (v) async {
                  if (v) {
                    final ok = await NativeKitchen.notifications().catchError(
                      (Object _) => false,
                    );
                    if (!context.mounted) return;
                    if (!ok) {
                      notifyUser(
                        context,
                        s.tr(
                          'Dozvoli obaveštenja u Android podešavanjima.',
                          'Allow notifications in Android settings.',
                        ),
                      );
                      return;
                    }
                  }
                  await s.setDevices({
                    'notifications': v,
                    'reminders': settings['reminders'] ?? reminderCategories,
                  });
                },
              ),
              if (settings['notifications'] == true) ...[
                Wrap(
                  spacing: 7,
                  runSpacing: 6,
                  children: [
                    for (final category in reminderCategories)
                      FilterChip(
                        label: Text(reminderLabel(s, category)),
                        selected: reminders.contains(category),
                        onSelected: (v) => s.setDevice('reminders', [
                          for (final item in reminderCategories)
                            if (item == category ? v : reminders.contains(item))
                              item,
                        ]),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (reminders.contains('expiry'))
                      timeButton('expiryTime', reminderLabel(s, 'expiry'), 540),
                    if (reminders.contains('stock'))
                      timeButton('stockTime', reminderLabel(s, 'stock'), 600),
                    if (reminders.contains('planning'))
                      timeButton(
                        'planningTime',
                        reminderLabel(s, 'planning'),
                        1050,
                      ),
                    if (reminders.contains('shopping'))
                      timeButton(
                        'shoppingTime',
                        reminderLabel(s, 'shopping'),
                        600,
                      ),
                    if (reminders.contains('meals'))
                      for (final slot in slots)
                        timeButton(
                          'mealTime:$slot',
                          slotLabel(s, slot),
                          mealReminderMinute[slot]!,
                        ),
                  ],
                ),
                if (reminders.contains('timers'))
                  TextButton(
                    onPressed: () async {
                      try {
                        await NativeKitchen.exactAlarmSettings();
                      } catch (_) {
                        /* Device capability. */
                      }
                    },
                    child: Text(
                      s.tr(
                        'Precizni tajmeri u pozadini',
                        'Exact background timers',
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
        SectionHeading(s.tr('AI provajder', 'AI provider')),
        KitchenPanel(
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.auto_awesome_outlined),
            title: Text(
              settings['aiEnabled'] == true
                  ? asText(settings, 'aiModel')
                  : s.tr('Lokalni pomoćnik', 'Local assistant'),
            ),
            subtitle: Text(
              s.tr(
                'OpenAI-kompatibilan servis ili Ollama',
                'OpenAI-compatible endpoint or Ollama',
              ),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _openOnline(context, s, sync, false),
          ),
        ),
        SectionHeading(s.tr('Porodična sinhronizacija', 'Family sync')),
        KitchenPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.cloud_outlined),
                title: Text(s.tr('Supabase veza', 'Supabase connection')),
                subtitle: Text(
                  asText(
                    settings,
                    'syncUrl',
                    s.tr('Radi lokalno', 'Local only'),
                  ),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: syncing
                    ? null
                    : () => _openOnline(context, s, sync, true),
              ),
              if (settings['syncEnabled'] == true)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: syncing ? null : () => syncNow(),
                      icon: const Icon(Icons.sync),
                      label: Text(s.tr('Sinhronizuj sada', 'Sync now')),
                    ),
                    if (conflict) ...[
                      OutlinedButton(
                        onPressed: syncing
                            ? null
                            : () => syncNow(useRemote: true),
                        child: Text(
                          s.tr('Preuzmi porodične podatke', 'Use shared copy'),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: syncing
                            ? null
                            : () => syncNow(useLocal: true),
                        child: Text(
                          s.tr(
                            'Pošalji podatke sa ovog uređaja',
                            'Use this device’s copy',
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
            ],
          ),
        ),
        SectionHeading(s.tr('Podaci', 'Data')),
        KitchenPanel(
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: export,
                icon: const Icon(Icons.file_download_outlined),
                label: Text(s.tr('Izvezi JSON', 'Export JSON backup')),
              ),
              OutlinedButton.icon(
                onPressed: restore,
                icon: const Icon(Icons.file_upload_outlined),
                label: Text(s.tr('Uvezi JSON', 'Restore JSON backup')),
              ),
              OutlinedButton.icon(
                onPressed: history,
                icon: const Icon(Icons.history),
                label: Text(s.tr('Istorija kuvanja', 'Cooking history')),
              ),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(
                  context,
                ).push<void>(MaterialPageRoute(builder: (_) => _Credits(s))),
                icon: const Icon(Icons.photo_library_outlined),
                label: Text(s.tr('Autori fotografija', 'Photo credits')),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget timeButton(String key, String title, int fallback) {
    final minute = asInt(s.settings, key, fallback);
    return OutlinedButton(
      onPressed: () async {
        final picked = await showTimePicker(
          context: context,
          initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
        );
        if (picked != null) {
          await s.setDevice(key, picked.hour * 60 + picked.minute);
        }
      },
      child: Text('$title · ${clockText(atMinute(DateTime.now(), minute))}'),
    );
  }

  Future<void> setPin() async {
    final pin = await promptText(
      context,
      s,
      s.tr('Postavi PIN', 'Set PIN'),
      s.tr('4–8 cifara', '4–8 digits'),
      secret: true,
      keyboardType: TextInputType.number,
    );
    if (pin == null || !mounted) return;
    if (!RegExp(r'^\d{4,8}$').hasMatch(pin)) {
      notifyUser(
        context,
        s.tr('PIN mora imati od 4 do 8 cifara.', 'Use a 4–8 digit PIN.'),
      );
      return;
    }
    await runChange(context, s, () async {
      await NativeKitchen.saveSecret('settingsPin', pin);
      await s.setDevice('pinEnabled', true);
    });
  }

  Future<void> clearPin() => runChange(context, s, () async {
    await s.setDevice('pinEnabled', false);
    await NativeKitchen.saveSecret('settingsPin', null);
  });

  Future<void> syncNow({bool useRemote = false, bool useLocal = false}) async {
    if (useRemote || useLocal) {
      final yes = await confirm(
        context,
        s,
        s.tr('Zameniti podatke?', 'Replace household data?'),
        useRemote
            ? s.tr(
                'Deljena kopija zameniće podatke na ovom uređaju.',
                'The shared copy will replace data on this device.',
              )
            : s.tr(
                'Podaci sa ovog uređaja zameniće deljenu kopiju.',
                'This device’s copy will replace the shared copy.',
              ),
      );
      if (!yes || !mounted) return;
    }
    setState(() => syncing = true);
    try {
      await sync.sync(useRemote: useRemote, useLocal: useLocal);
      if (mounted) {
        setState(() => conflict = false);
        notifyUser(context, s.tr('Sinhronizovano.', 'Synchronized.'));
      }
    } on SyncConflict {
      if (mounted) {
        setState(() => conflict = true);
        notifyUser(
          context,
          s.tr(
            'Kopije se razlikuju. Izaberi koju želiš da zadržiš.',
            'The copies differ. Choose which copy to keep.',
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        notifyUser(
          context,
          s.tr(
            'Sinhronizacija nije uspela. Proveri vezu i prijavu.',
            'Sync failed. Check the connection and sign-in.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => syncing = false);
    }
  }

  Future<void> export() async {
    try {
      final bytes = Uint8List.fromList(
        utf8.encode(const JsonEncoder.withIndent('  ').convert(s.export())),
      );
      if (bytes.length > maxBackupBytes) throw const FormatException();
      final result = await FilePicker.platform.saveFile(
        dialogTitle: s.tr('Izvezi rezervnu kopiju', 'Export backup'),
        fileName: 'SmartKitchen-${dateKey(DateTime.now())}.json',
        bytes: bytes,
      );
      if (result != null && mounted) {
        notifyUser(
          context,
          s.tr('Rezervna kopija je sačuvana.', 'Backup saved.'),
        );
      }
    } catch (_) {
      if (mounted) {
        notifyUser(
          context,
          s.tr('Izvoz nije uspeo.', 'The backup could not be exported.'),
        );
      }
    }
  }

  Future<void> restore() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (result == null || !mounted) return;
      final file = result.files.single;
      if (file.size > maxBackupBytes || file.path == null) {
        throw const FormatException();
      }
      final text = await File(file.path!).readAsString();
      final decoded = jsonDecode(text);
      decodeRecords(decoded);
      if (!mounted) return;
      if (await confirm(
            context,
            s,
            s.tr('Vratiti rezervnu kopiju?', 'Restore this backup?'),
            s.tr(
              'Uvezena kopija zameniće jelovnike, recepte, zalihe i spisak na uređaju.',
              'The backup will replace the meal plans, recipes, inventory, and shopping list on this device.',
            ),
          ) &&
          mounted) {
        await runChange(
          context,
          s,
          () => s.restore(decoded as Json),
          success: s.tr('Kopija je vraćena.', 'Backup restored.'),
        );
      }
    } catch (_) {
      if (mounted) {
        notifyUser(
          context,
          s.tr(
            'Datoteka nije važeća SmartKitchen kopija.',
            'The file is not a valid SmartKitchen backup.',
          ),
        );
      }
    }
  }

  Future<void> history() => showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(s.tr('Istorija kuvanja', 'Cooking history')),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (s.table('cooking_history').isEmpty)
                Text(
                  s.tr(
                    'Još nema zabeleženih obroka.',
                    'No meals have been recorded.',
                  ),
                ),
              for (final row
                  in s.table('cooking_history').values.toList().reversed)
                ListTile(
                  title: Text(s.name(row)),
                  leading: const Icon(Icons.restaurant),
                  subtitle: Text(
                    '${asText(row, 'at').split('T').first} · ${s.tr('${row['servings']} porcija', '${row['servings']} servings')}',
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
}

Future<void> openFamily(BuildContext context, KitchenStore s, {Json? member}) =>
    Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => _FamilyEditor(s, member)));

class _FamilyEditor extends StatefulWidget {
  const _FamilyEditor(this.store, this.member);
  final KitchenStore store;
  final Json? member;
  @override
  State<_FamilyEditor> createState() => _FamilyEditorState();
}

class _FamilyEditorState extends State<_FamilyEditor> {
  late final KitchenStore s = widget.store;
  late final bool single = widget.member != null;
  late final Json profile = widget.member ?? s.profile;
  late final name = TextEditingController(
    text: single
        ? asText(profile, 'name')
        : asText(s.table('households')['home']!, 'name'),
  );
  late final people = TextEditingController(
    text: '${asInt(profile, 'members', 4)}',
  );
  late final portions = TextEditingController(
    text: '${asInt(profile, 'servings', 4)}',
  );
  late final minutes = TextEditingController(
    text: '${asInt(profile, 'maxTime', 60)}',
  );
  late final budget = TextEditingController(
    text: quantityText(asDouble(profile, 'budget')),
  );
  late final dislikes = TextEditingController(
    text: strings(profile['dislikes']).join(', '),
  );
  late bool vegetarian = profile['vegetarian'] == true;
  late bool budgetFriendly = profile['budgetFriendly'] == true;
  late final Set<String> allergy = strings(profile['allergies']).toSet();
  late final Set<String> preferred = strings(profile['cuisines']).toSet();
  bool resizePlan = false;
  bool saving = false;
  @override
  void dispose() {
    for (final control in [name, people, portions, minutes, budget, dislikes]) {
      control.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (name.text.trim().isEmpty) {
      notifyUser(context, s.tr('Unesi naziv.', 'Enter a name.'));
      return;
    }
    setState(() => saving = true);
    final rejected = dislikes.text
        .split(',')
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty)
        .toList();
    final status = await runChange(
      context,
      s,
      () => s.change((data) {
        if (single) {
          final id = asText(profile, 'id', uid());
          data['family_members']![id] = {
            'id': id,
            'name': name.text.trim(),
            'vegetarian': vegetarian,
            'allergies': allergy.toList(),
            'dislikes': rejected,
          };
        } else {
          final serving = int.tryParse(portions.text.trim());
          data['households']!['home'] = {
            'id': 'home',
            'name': name.text.trim(),
          };
          data['preferences']!['family'] = {
            'id': 'family',
            'members': int.tryParse(people.text.trim()),
            'servings': serving,
            'maxTime': int.tryParse(minutes.text.trim()),
            'budget': parseQuantity(budget.text),
            'vegetarian': vegetarian,
            'budgetFriendly': budgetFriendly,
            'allergies': allergy.toList(),
            'dislikes': rejected,
            'cuisines': preferred.toList(),
          };
          if (resizePlan && serving != null) {
            final now = dateKey(DateTime.now());
            data['scheduled_meals']!.updateAll(
              (_, meal) =>
                  asText(meal, 'date').compareTo(now) >= 0 &&
                      meal['locked'] != true &&
                      meal['cooked'] != true
                  ? {...meal, 'servings': serving}
                  : meal,
            );
          }
        }
      }),
      error: s.tr(
        'Proveri naziv, broj članova, porcije, vreme i budžet.',
        'Check the name, member count, servings, time, and budget.',
      ),
    );
    if (!mounted) return;
    if (status) {
      Navigator.pop(context);
    } else {
      setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        single
            ? s.tr('Član porodice', 'Family member')
            : s.tr('Porodične preference', 'Household preferences'),
      ),
    ),
    body: SafeArea(
      child: PageBody(
        children: [
          ResponsiveCards(
            minCard: 240,
            maxColumns: 2,
            children: [
              _field(
                name,
                single
                    ? s.tr('Ime', 'Name')
                    : s.tr('Naziv porodice', 'Household name'),
              ),
              _field(
                dislikes,
                s.tr(
                  'Neželjeni sastojci, odvojeni zarezima',
                  'Disliked ingredients, comma separated',
                ),
              ),
              if (!single) ...[
                _field(
                  people,
                  s.tr('Broj članova', 'Household size'),
                  numeric: true,
                ),
                _field(
                  portions,
                  s.tr('Uobičajene porcije', 'Default servings'),
                  numeric: true,
                ),
                _field(
                  minutes,
                  s.tr(
                    'Poželjno vreme kuvanja (min)',
                    'Preferred cooking time (min)',
                  ),
                  numeric: true,
                ),
                _field(
                  budget,
                  s.tr('Budžet za kupovinu (RSD)', 'Grocery budget (RSD)'),
                  numeric: true,
                ),
              ],
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(s.tr('Vegetarijansko', 'Vegetarian')),
            value: vegetarian,
            onChanged: (v) => setState(() => vegetarian = v),
          ),
          if (!single) ...[
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                s.tr(
                  'Daj prednost povoljnim jelima',
                  'Prefer budget-friendly meals',
                ),
              ),
              value: budgetFriendly,
              onChanged: (v) => setState(() => budgetFriendly = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                s.tr(
                  'Primeni porcije na predstojeće obroke',
                  'Apply servings to upcoming meals',
                ),
              ),
              subtitle: Text(
                s.tr(
                  'Zaključani obroci se čuvaju.',
                  'Locked meals are preserved.',
                ),
              ),
              value: resizePlan,
              onChanged: (v) => setState(() => resizePlan = v),
            ),
            SectionHeading(s.tr('Omiljene kuhinje', 'Preferred cuisines')),
            _chips(cuisines, preferred, (id) => cuisineLabel(s, id)),
          ],
          SectionHeading(s.tr('Alergije', 'Allergies')),
          _chips(allergens, allergy, (id) => allergenLabel(s, id)),
          const SizedBox(height: 8),
          Text(
            s.tr(
              'Ove postavke filtriraju predloge. Proveri stvarne deklaracije i sastojke.',
              'These settings filter suggestions. Verify actual ingredients and package labels.',
            ),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: saving ? null : save,
            child: Text(s.tr('Sačuvaj', 'Save')),
          ),
          if (single && profile['id'] != null)
            TextButton(
              onPressed: () async {
                final yes = await confirm(
                  context,
                  s,
                  s.tr('Ukloniti člana?', 'Remove member?'),
                  name.text,
                );
                if (!yes || !context.mounted) return;
                final ok = await runChange(
                  context,
                  s,
                  () => s.remove('family_members', profile['id'] as String),
                );
                if (ok && context.mounted) Navigator.pop(context);
              },
              child: Text(s.tr('Ukloni člana', 'Remove member')),
            ),
        ],
      ),
    ),
  );
  Widget _chips(
    List<String> ids,
    Set<String> selected,
    String Function(String) label,
  ) => Wrap(
    spacing: 8,
    runSpacing: 6,
    children: [
      for (final id in ids)
        FilterChip(
          label: Text(label(id)),
          selected: selected.contains(id),
          onSelected: (v) => setState(() {
            if (v) {
              selected.add(id);
            } else {
              selected.remove(id);
            }
          }),
        ),
    ],
  );
}

Widget _field(
  TextEditingController controller,
  String label, {
  bool numeric = false,
  bool secret = false,
}) => TextField(
  controller: controller,
  obscureText: secret,
  keyboardType: numeric
      ? const TextInputType.numberWithOptions(decimal: true)
      : secret
      ? TextInputType.visiblePassword
      : TextInputType.text,
  decoration: InputDecoration(labelText: label),
);

Future<void> _openOnline(
  BuildContext context,
  KitchenStore s,
  FamilySync sync,
  bool family,
) => Navigator.of(
  context,
).push<void>(MaterialPageRoute(builder: (_) => _OnlineConfig(s, sync, family)));

class _OnlineConfig extends StatefulWidget {
  const _OnlineConfig(this.store, this.sync, this.family);
  final KitchenStore store;
  final FamilySync sync;
  final bool family;
  @override
  State<_OnlineConfig> createState() => _OnlineConfigState();
}

class _OnlineConfigState extends State<_OnlineConfig> {
  late final KitchenStore s = widget.store;
  late final String prefix = widget.family ? 'sync' : 'ai';
  late final url = TextEditingController(
    text: asText(s.settings, '${prefix}Url'),
  );
  late final model = TextEditingController(text: asText(s.settings, 'aiModel'));
  late final projectKey = TextEditingController(
    text: asText(s.settings, 'syncPublicKey'),
  );
  late final household = TextEditingController(
    text: asText(s.settings, 'syncHousehold'),
  );
  final secret = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();
  late String provider = asText(s.settings, 'aiProvider', 'compatible');
  late bool active = s.settings['${prefix}Enabled'] == true;
  bool auto = false;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    auto = s.settings['autoSync'] == true;
  }

  @override
  void dispose() {
    for (final item in [
      url,
      model,
      projectKey,
      household,
      secret,
      email,
      password,
    ]) {
      item.dispose();
    }
    super.dispose();
  }

  Future<void> save({bool signIn = false}) async {
    setState(() => busy = true);
    try {
      if (!active && !signIn) {
        await s.setDevice('${prefix}Enabled', false);
      } else {
        final uri = endpoint(url.text, local: !widget.family);
        if (widget.family) {
          final key = projectKey.text.trim();
          final id = household.text.trim();
          if (!_public(key) ||
              !RegExp(
                r'^[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$',
              ).hasMatch(id)) {
            throw const FormatException();
          }
          await s.setDevices({
            'syncEnabled': active || signIn,
            'syncUrl': uri.toString(),
            'syncPublicKey': key,
            'syncHousehold': id.toLowerCase(),
            'autoSync': auto,
          });
          if (signIn) {
            await widget.sync.signIn(email.text.trim(), password.text);
          }
        } else {
          final name = model.text.trim();
          if (name.isEmpty ||
              (secret.text.isNotEmpty && uri.scheme != 'https')) {
            throw const FormatException();
          }
          final changed = asText(s.settings, 'aiUrl') != uri.toString();
          if (changed || secret.text.isNotEmpty) {
            await NativeKitchen.saveSecret(
              'aiKey',
              secret.text.isEmpty ? null : secret.text.trim(),
            );
          }
          await s.setDevices({
            'aiEnabled': true,
            'aiUrl': uri.toString(),
            'aiModel': name,
            'aiProvider': provider,
          });
        }
      }
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        notifyUser(
          context,
          s.tr(
            'Proveri adresu, podešavanja i podatke za prijavu.',
            'Check the endpoint, settings, and sign-in details.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  bool _public(String key) {
    if (key.startsWith('sb_publishable_')) return true;
    try {
      final pieces = key.split('.');
      return pieces.length == 3 &&
          (jsonDecode(
                    utf8.decode(
                      base64Url.decode(base64Url.normalize(pieces[1])),
                    ),
                  )
                  as Json)['role'] ==
              'anon';
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.family
            ? s.tr('Porodična sinhronizacija', 'Family sync')
            : s.tr('AI provajder', 'AI provider'),
      ),
    ),
    body: SafeArea(
      child: PageBody(
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: active,
            onChanged: busy ? null : (v) => setState(() => active = v),
            title: Text(s.tr('Omogući vezu', 'Enable connection')),
          ),
          if (widget.family)
            Text(
              s.tr(
                'Koristi javni ključ projekta i nalog člana domaćinstva. SQL podešavanje je u README datoteci.',
                'Use a publishable project key and an account with household membership. SQL setup is in the README.',
              ),
            ),
          if (!widget.family)
            Text(
              s.tr(
                'U pomoćniku posebno uključi slanje pitanja provajderu. Lokalni predlozi rade bez veze.',
                'You can enable provider requests from the assistant. Local suggestions work offline.',
              ),
            ),
          const SizedBox(height: 12),
          if (!widget.family) ...[
            dropdown(s.tr('Provajder', 'Provider'), provider, const {
              'compatible': 'OpenAI-compatible',
              'ollama': 'Ollama',
            }, (v) => setState(() => provider = v)),
            const SizedBox(height: 12),
          ],
          _field(
            url,
            widget.family
                ? 'https://project.supabase.co'
                : provider == 'ollama'
                ? 'http://192.168.1.20:11434'
                : 'https://endpoint.example/v1',
          ),
          const SizedBox(height: 12),
          if (widget.family) ...[
            _field(
              projectKey,
              s.tr('Javni ključ projekta', 'Publishable / anon key'),
            ),
            const SizedBox(height: 12),
            _field(household, s.tr('UUID domaćinstva', 'Household UUID')),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                s.tr(
                  'Sinhronizuj dok je aplikacija otvorena',
                  'Sync while the app is open',
                ),
              ),
              value: auto,
              onChanged: (v) => setState(() => auto = v),
            ),
            SectionHeading(s.tr('Prijava člana', 'Member sign-in')),
            _field(email, s.tr('E-adresa', 'Email address')),
            const SizedBox(height: 12),
            _field(password, s.tr('Lozinka', 'Password'), secret: true),
          ] else ...[
            _field(model, s.tr('Naziv modela', 'Model name')),
            const SizedBox(height: 12),
            _field(
              secret,
              s.tr('API ključ (opciono)', 'API key (optional)'),
              secret: true,
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => runChange(
                      context,
                      s,
                      () => NativeKitchen.saveSecret('aiKey', null),
                      success: s.tr('Ključ je uklonjen.', 'Key removed.'),
                    ),
              child: Text(s.tr('Ukloni sačuvani ključ', 'Remove saved key')),
            ),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: busy ? null : () => save(),
                child: Text(s.tr('Sačuvaj', 'Save')),
              ),
              if (widget.family) ...[
                OutlinedButton(
                  onPressed: busy ? null : () => save(signIn: true),
                  child: Text(s.tr('Sačuvaj i prijavi se', 'Save and sign in')),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => runChange(
                          context,
                          s,
                          widget.sync.signOut,
                          success: s.tr('Odjavljeno.', 'Signed out.'),
                        ),
                  child: Text(s.tr('Odjavi se', 'Sign out')),
                ),
              ],
            ],
          ),
        ],
      ),
    ),
  );
}

class _Credits extends StatelessWidget {
  const _Credits(this.store);
  final KitchenStore store;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(store.tr('Autori fotografija', 'Photo credits')),
    ),
    body: FutureBuilder<String>(
      future: rootBundle.loadString('assets/photos/credits.json'),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Text(
              store.tr('Izvori nisu dostupni.', 'Credits are unavailable.'),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final credits = jsonDecode(snapshot.data!) as Json;
        return SafeArea(
          child: PageBody(
            children: [
              Text(
                store.tr(
                  'Fotografije su ilustrativne. Prikaz serviranja može da se razlikuje od recepta.',
                  'Photos illustrate the dishes. Serving details may vary from the recipes.',
                ),
              ),
              const SizedBox(height: 12),
              for (final entry in credits.entries)
                if (store.recipes[entry.key] != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: KitchenPanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            store.name(store.recipes[entry.key]!),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          SelectableText(
                            [
                              '${entry.value['author']} · ${entry.value['license']}',
                              if (entry.value['source'] != null)
                                '${entry.value['source']}',
                              if (entry.value['licenseUrl'] != null &&
                                  entry.value['licenseUrl'] != '')
                                '${entry.value['licenseUrl']}',
                            ].join('\n'),
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          ),
        );
      },
    ),
  );
}
