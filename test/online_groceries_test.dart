import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartkitchen/domain.dart';
import 'package:smartkitchen/online.dart';
import 'package:smartkitchen/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _LocalHttp extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'online grocery request uses the input and only the selected inventory',
    () async {
      const channel = MethodChannel('smartkitchen/device');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'getSecret');
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      late Json requestBody;
      late String requestPath;
      server.listen((request) async {
        requestPath = request.uri.path;
        requestBody =
            jsonDecode(await utf8.decoder.bind(request).join()) as Json;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'message': {'content': 'Rice with eggs\n1. Cook rice.'},
          }),
        );
        await request.response.close();
      });

      sqfliteFfiInit();
      final db = await openKitchenDatabase(
        inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      final store = KitchenStore(db);
      addTearDown(() async {
        await db.close();
        store.dispose();
      });
      await store.load();
      await store.put('inventory', {
        'id': 'saved-milk',
        'ingredient': 'milk',
        'unit': 'ml',
        'quantity': 450,
        'minimum': 0,
        'location': 'fridge',
        'purchased': dateKey(DateTime.now()),
      });
      await store.setDevices({
        'aiProvider': 'ollama',
        'aiUrl': 'http://127.0.0.1:${server.port}',
        'aiModel': 'test-model',
      });

      final answer = await HttpOverrides.runWithHttpOverrides(
        () => askProvider(
          store,
          'Give preparation steps.',
          groceries: (
            groceryList: 'rice and 4 eggs',
            inventory: const [],
            portions: 2,
            meal: 'dinner',
          ),
        ),
        _LocalHttp(),
      );
      expect(answer, 'Rice with eggs\n1. Cook rice.');
      expect(requestPath, '/api/chat');
      final message = rows(requestBody['messages']).last['content'] as String;
      final context = jsonDecode(message.split('\n\n').first) as Json;
      expect(context['groceryList'], 'rice and 4 eggs');
      expect(context['servings'], 2);
      expect(context['mealType'], 'dinner');
      expect(context['inventory'], isEmpty);
      expect(context.containsKey('recentMeals'), false);
    },
  );
}
