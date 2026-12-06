// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartkitchen/main.dart';
import 'package:smartkitchen/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late KitchenStore store;
  setUp(() async {
    sqfliteFfiInit();
    db = await openKitchenDatabase(
      inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    store = KitchenStore(db);
    await store.load();
  });
  tearDown(() async {
    await db.close();
    store.dispose();
  });

  testWidgets(
    'tablet dashboard and all seven destinations lay out in Serbian',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1240, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(SmartKitchenApp(store));
      await tester.pump(const Duration(milliseconds: 420));
      expect(find.text('Danas na meniju'), findsOneWidget);
      final screens = {
        'Jelovnik': 'Nedeljni jelovnik',
        'Recepti': 'Novi recept',
        'Moje namirnice': 'Dodaj namirnicu',
        'Kupovina': 'Dodaj stavku',
        'AI pomoćnik': 'Pomoćnik za kuvanje',
        'Podešavanja': 'Porodica',
      };
      for (final nav in screens.entries) {
        final item = find.text(nav.key).first;
        await tester.ensureVisible(item);
        await tester.runAsync(() async {
          await tester.tap(item);
          await store.change((_) {});
        });
        await tester.pump();
        expect(find.text(nav.value), findsWidgets);
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'portrait phone opens the dashboard and shows a safe immersive exit',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.runAsync(() => store.setDevice('language', 'en'));
      await tester.pumpWidget(SmartKitchenApp(store));
      await tester.pump();
      expect(find.text('On the menu today'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Fridge display').first);
        await store.change((_) {});
      });
      await tester.pump();
      expect(find.text('Exit full screen'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.text('Exit full screen'));
        await store.change((_) {});
      });
      await tester.pump();
      expect(find.text('Exit full screen'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('paste groceries from Home and open the preparation steps', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(() => store.setDevice('language', 'en'));
    await tester.pumpWidget(SmartKitchenApp(store));
    await tester.pump();
    final shortcut = find.text('Cook with what I have');
    await tester.ensureVisible(shortcut);
    await tester.tap(shortcut);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('pantry-groceries')),
      '2 bananas, 2 eggs, 220 ml milk, 200 g flour, baking powder 8 g, '
      '12 ml sunflower oil, 25 g honey',
    );
    final search = find.byKey(const Key('pantry-find'));
    await tester.ensureVisible(search);
    await tester.tap(search);
    await tester.pumpAndSettle();
    expect(find.text('Groceries matched: 7'), findsOneWidget);
    expect(find.text('Ready to cook'), findsWidgets);
    final ready = find.text('Ready now');
    await tester.ensureVisible(ready);
    await tester.tap(ready);
    await tester.pumpAndSettle();
    expect(find.text('Banana pancakes'), findsOneWidget);
    expect(find.text('Shop missing items'), findsNothing);
    final preparation = find.text('How to make it').first;
    await tester.ensureVisible(preparation);
    await tester.tap(preparation);
    await tester.pumpAndSettle();
    expect(find.text('Banana pancakes'), findsOneWidget);
    expect(find.text('Step-by-step preparation'), findsOneWidget);
    expect(
      find.text('Mash bananas and whisk with the eggs and milk.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('review confirms quantities before saving to the pantry', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(() => store.setDevice('language', 'en'));
    await tester.pumpWidget(SmartKitchenApp(store));
    await tester.pump();
    final shortcut = find.text('Cook with what I have');
    await tester.ensureVisible(shortcut);
    await tester.tap(shortcut);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('pantry-groceries')),
      '6 eggs, rice',
    );
    final review = find.text('Review and save groceries');
    await tester.ensureVisible(review);
    await tester.runAsync(() => tester.tap(review));
    await tester.pumpAndSettle();
    expect(find.text('0 pcs → 6 pcs'), findsOneWidget);
    expect(store.stock, isEmpty);
    await tester.runAsync(() async {
      await tester.tap(find.text('Save pantry'));
      await store.change((_) {});
    });
    await tester.pumpAndSettle();
    final saved = store.stock.single;
    expect(saved['ingredient'], 'egg');
    expect(saved['quantity'], 6);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
