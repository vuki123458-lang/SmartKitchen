import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sqflite/sqflite.dart';

import 'assistant.dart';
import 'devices.dart';
import 'domain.dart';
import 'inventory.dart';
import 'online.dart';
import 'planner.dart';
import 'recipes.dart';
import 'settings.dart';
import 'store.dart';
import 'ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SmartKitchenBootstrap());
}

class SmartKitchenBootstrap extends StatefulWidget {
  const SmartKitchenBootstrap({super.key});
  @override
  State<SmartKitchenBootstrap> createState() => _SmartKitchenBootstrapState();
}

class _SmartKitchenBootstrapState extends State<SmartKitchenBootstrap> {
  late Future<KitchenStore> initial = _load();
  Future<KitchenStore> _load() async {
    final db = await openKitchenDatabase(
      '${await getDatabasesPath()}/smartkitchen.sqlite3',
    );
    final store = KitchenStore(db);
    try {
      await store.load();
      return store;
    } catch (_) {
      await db.close();
      store.dispose();
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<KitchenStore>(
    future: initial,
    builder: (context, result) {
      if (result.hasData) return SmartKitchenApp(result.data!);
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: kitchenTheme(Brightness.light),
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: result.hasError
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.kitchen_outlined, size: 42),
                          const SizedBox(height: 12),
                          const Text(
                            'SmartKitchen nije mogao da otvori lokalne podatke.\nSmartKitchen couldn’t open the local data.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: () => setState(() => initial = _load()),
                            child: const Text('Pokušaj ponovo · Retry'),
                          ),
                        ],
                      )
                    : const CircularProgressIndicator(),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class SmartKitchenApp extends StatefulWidget {
  const SmartKitchenApp(this.store, {super.key});
  final KitchenStore store;
  @override
  State<SmartKitchenApp> createState() => _SmartKitchenAppState();
}

class _SmartKitchenAppState extends State<SmartKitchenApp>
    with WidgetsBindingObserver {
  late final KitchenStore s = widget.store;
  late final FamilySync sync = FamilySync(s);
  late int page = _initialPage();
  late bool dashboard = s.settings['dashboard'] == true;
  DateTime now = DateTime.now(), lastTouch = DateTime.now();
  late final Timer clock;
  late final Timer syncClock;
  Timer? deferredAlarms;
  ({bool on, double brightness, bool boot, bool immersive})? display;
  bool foreground = true, authenticating = false;
  DateTime? pinHold;
  int rejectedPins = 0;

  int _initialPage() {
    final saved = asInt(s.settings, 'page', 0);
    return saved >= 0 &&
            saved < 7 &&
            (saved != 6 || s.settings['pinEnabled'] != true)
        ? saved
        : 0;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    s.addListener(_changed);
    clock = Timer.periodic(const Duration(seconds: 3), (_) => _tick());
    syncClock = Timer.periodic(
      const Duration(seconds: 35),
      (_) => unawaited(_sync()),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _changed();
    });
  }

  void _tick() {
    if (!mounted || !foreground) return;
    final updated = DateTime.now();
    final dateChanged = dateKey(updated) != dateKey(now);
    if (clockText(updated) != clockText(now) || dateChanged) {
      setState(() => now = updated);
    }
    if (dateChanged) unawaited(scheduleReminders(s, updated));
    unawaited(_display());
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (!foreground) return;
    unawaited(_display());
    deferredAlarms?.cancel();
    deferredAlarms = Timer(const Duration(milliseconds: 400), () {
      if (mounted) unawaited(scheduleReminders(s, DateTime.now()));
    });
  }

  Future<void> _sync() async {
    if (!foreground ||
        s.settings['autoSync'] != true ||
        s.settings['syncEnabled'] != true) {
      return;
    }
    try {
      await sync.sync();
    } catch (_) {
      // Local edits remain available and manual sync exposes conflicts.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (foreground) {
      display = null;
      _tick();
      _changed();
      unawaited(_sync());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    s.removeListener(_changed);
    clock.cancel();
    syncClock.cancel();
    deferredAlarms?.cancel();
    super.dispose();
  }

  bool get _night {
    if (!dashboard || s.settings['night'] != true) return false;
    final start = asInt(s.settings, 'nightStart', 1260);
    final end = asInt(s.settings, 'nightEnd', 420);
    final minute = now.hour * 60 + now.minute;
    return start < end
        ? minute >= start && minute < end
        : minute >= start || minute < end;
  }

  Future<void> _display() async {
    if (!foreground) return;
    final idle =
        DateTime.now().difference(lastTouch) >= const Duration(minutes: 2);
    final brightness = !dashboard
        ? -1.0
        : (idle && s.settings['dim'] != false) || _night
        ? .12
        : asDouble(s.settings, 'brightness', .77);
    final desired = (
      on: NativeKitchen.cooking || (dashboard && s.settings['awake'] == true),
      brightness: brightness,
      boot: s.settings['boot'] == true,
      immersive: dashboard || NativeKitchen.cooking,
    );
    if (display == desired) return;
    display = desired;
    try {
      await NativeKitchen.display(
        keepOn: desired.on,
        brightness: desired.brightness,
        boot: desired.boot,
      );
      await NativeKitchen.immersive(desired.immersive);
    } catch (_) {
      // The Android window is absent in application widget tests.
    }
  }

  Future<void> _nav(BuildContext context, int next) async {
    if (next == page && !dashboard || authenticating) return;
    if (next == 6 && s.settings['pinEnabled'] == true) {
      if (pinHold?.isAfter(DateTime.now()) == true) {
        notifyUser(
          context,
          s.tr(
            'Sačekaj 30 sekundi i pokušaj ponovo.',
            'Wait 30 seconds before trying again.',
          ),
        );
        return;
      }
      authenticating = true;
      try {
        final provided = await promptText(
          context,
          s,
          s.tr('Podešavanja su zaključana', 'Settings are locked'),
          'PIN',
          secret: true,
          keyboardType: TextInputType.number,
        );
        if (provided == null || !mounted) return;
        final expected = await NativeKitchen.secret('settingsPin');
        if (!context.mounted) return;
        if (expected == null || provided != expected) {
          if (++rejectedPins >= 5) {
            rejectedPins = 0;
            pinHold = DateTime.now().add(const Duration(seconds: 30));
          }
          notifyUser(context, s.tr('PIN nije tačan.', 'Incorrect PIN.'));
          return;
        }
        rejectedPins = 0;
      } catch (_) {
        if (context.mounted) {
          notifyUser(
            context,
            s.tr(
              'PIN nije dostupan na uređaju.',
              'The PIN is unavailable on this device.',
            ),
          );
        }
        return;
      } finally {
        authenticating = false;
      }
    }
    if (!mounted) return;
    setState(() {
      page = next;
      dashboard = false;
    });
    await s.setDevices({'page': next, 'dashboard': false});
  }

  Future<void> _dashboard(bool value) async {
    setState(() {
      dashboard = value;
      page = 0;
      lastTouch = DateTime.now();
    });
    unawaited(_display());
    await s.setDevices({'dashboard': value, 'page': 0});
  }

  @override
  Widget build(BuildContext context) {
    final mode = _night
        ? ThemeMode.dark
        : switch (s.settings['theme']) {
            'dark' => ThemeMode.dark,
            'light' => ThemeMode.light,
            _ => ThemeMode.system,
          };
    return MaterialApp(
      title: 'SmartKitchen',
      debugShowCheckedModeBanner: false,
      theme: kitchenTheme(Brightness.light),
      darkTheme: kitchenTheme(Brightness.dark),
      themeMode: mode,
      locale: s.english
          ? const Locale('en')
          : const Locale.fromSubtags(languageCode: 'sr', scriptCode: 'Latn'),
      supportedLocales: const [
        Locale('en'),
        Locale.fromSubtags(languageCode: 'sr', scriptCode: 'Latn'),
      ],
      // ignore: deprecated_member_use
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Builder(
        builder: (context) {
          final destinations = [
            (Icons.space_dashboard_outlined, s.tr('Početna', 'Home')),
            (Icons.calendar_month_outlined, s.tr('Jelovnik', 'Meal planner')),
            (Icons.menu_book_outlined, s.tr('Recepti', 'Recipes')),
            (Icons.kitchen_outlined, s.tr('Moje namirnice', 'My ingredients')),
            (Icons.shopping_basket_outlined, s.tr('Kupovina', 'Shopping list')),
            (Icons.auto_awesome_outlined, s.tr('AI pomoćnik', 'AI assistant')),
            (Icons.settings_outlined, s.tr('Podešavanja', 'Settings')),
          ];
          final content = switch (dashboard ? 0 : page) {
            1 => WeekPlanner(s),
            2 => RecipeLibrary(s),
            3 => InventoryPage(s),
            4 => ShoppingPage(s),
            5 => AssistantPage(s),
            6 => SettingsPage(s, sync, () => _dashboard(true)),
            _ => Dashboard(s, now, (next) => _nav(context, next)),
          };
          return PopScope(
            canPop: !dashboard && page == 0,
            onPopInvokedWithResult: (popped, _) {
              if (popped) return;
              if (dashboard) {
                unawaited(_dashboard(false));
              } else {
                unawaited(_nav(context, 0));
              }
            },
            child: Scaffold(
              body: Listener(
                onPointerDown: (_) {
                  lastTouch = DateTime.now();
                  if (dashboard) unawaited(_display());
                },
                child: SafeArea(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      if (dashboard) {
                        return Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 3, 16, 0),
                              child: Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'SmartKitchen',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  TextButton.icon(
                                    icon: const Icon(Icons.fullscreen_exit),
                                    onPressed: () => _dashboard(false),
                                    label: Text(
                                      s.tr(
                                        'Napusti prikaz preko celog ekrana',
                                        'Exit full screen',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(child: content),
                          ],
                        );
                      }
                      if (box.maxWidth >= 820) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              width: box.maxWidth >= 1120 ? 228 : 199,
                              child: _sidebar(context, destinations),
                            ),
                            Expanded(child: content),
                          ],
                        );
                      }
                      return Column(
                        children: [
                          _mobileBar(context, destinations),
                          Expanded(child: content),
                          _mobileNavigation(context, destinations),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _brand(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 39,
          height: 39,
          decoration: BoxDecoration(
            color: colors.primary,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            Icons.soup_kitchen_outlined,
            color: colors.onPrimary,
            size: 23,
          ),
        ),
        const SizedBox(width: 9),
        Flexible(
          child: Text(
            'SmartKitchen',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(letterSpacing: -.45),
          ),
        ),
      ],
    );
  }

  Widget _sidebar(BuildContext context, List<(IconData, String)> destinations) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(right: BorderSide(color: colors.outlineVariant)),
        ),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(11, 20, 11, 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(5, 4, 3, 25),
              child: _brand(context),
            ),
            for (var i = 0; i < destinations.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Material(
                  color: i == page
                      ? colors.primaryContainer
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  child: ListTile(
                    minTileHeight: 48,
                    minLeadingWidth: 20,
                    horizontalTitleGap: 11,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    selected: i == page,
                    selectedColor: colors.onPrimaryContainer,
                    leading: Icon(destinations[i].$1, size: 20),
                    title: Text(
                      destinations[i].$2,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: i == page
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                    onTap: () => _nav(context, i),
                  ),
                ),
              ),
            const SizedBox(height: 13),
            const Divider(),
            ListTile(
              minTileHeight: 46,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              horizontalTitleGap: 11,
              minLeadingWidth: 20,
              leading: const Icon(Icons.fullscreen, size: 20),
              title: Text(
                s.tr('Prikaz na frižideru', 'Fridge display'),
                style: const TextStyle(fontSize: 13),
              ),
              onTap: () => _dashboard(true),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mobileBar(
    BuildContext context,
    List<(IconData, String)> destinations,
  ) => Material(
    color: Theme.of(context).colorScheme.surface,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: _brand(context),
            ),
          ),
          IconButton(
            tooltip: s.tr('Prikaz na frižideru', 'Fridge display'),
            onPressed: () => _dashboard(true),
            icon: const Icon(Icons.fullscreen),
          ),
          PopupMenuButton<int>(
            tooltip: s.tr('Meni', 'Menu'),
            icon: const Icon(Icons.menu),
            onSelected: (i) => _nav(context, i),
            itemBuilder: (_) => [
              for (var i = 0; i < destinations.length; i++)
                PopupMenuItem(
                  value: i,
                  child: Row(
                    children: [
                      Icon(destinations[i].$1, size: 20),
                      const SizedBox(width: 10),
                      Text(destinations[i].$2),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _mobileNavigation(
    BuildContext context,
    List<(IconData, String)> destinations,
  ) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: Row(
          children: [
            for (var i = 0; i < destinations.length; i++)
              TextButton(
                onPressed: () => _nav(context, i),
                style: TextButton.styleFrom(
                  backgroundColor: i == page ? colors.primaryContainer : null,
                  foregroundColor: i == page
                      ? colors.onPrimaryContainer
                      : colors.onSurfaceVariant,
                  minimumSize: const Size(74, 52),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(destinations[i].$1, size: 20),
                    Text(
                      destinations[i].$2,
                      style: const TextStyle(fontSize: 10),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
