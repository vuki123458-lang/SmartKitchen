import 'dart:async';

import 'package:flutter/services.dart';

import 'domain.dart';
import 'store.dart';

class NativeKitchen {
  static const _channel = MethodChannel('smartkitchen/device');
  static bool cooking = false;
  static Future<void> immersive(bool value) =>
      _channel.invokeMethod<void>('immersive', value);
  static Future<void> exactAlarmSettings() =>
      _channel.invokeMethod<void>('exactAlarmSettings');
  static Future<void> display({
    required bool keepOn,
    required double brightness,
    required bool boot,
  }) => _channel.invokeMethod<void>('display', {
    'keepOn': keepOn,
    'brightness': brightness,
    'boot': boot,
  });
  static Future<void> say(String text, bool english) =>
      _channel.invokeMethod<void>('speak', {
        'text': text,
        'locale': english ? 'en-US' : 'sr-Latn-RS',
      });
  static Future<void> stopSpeech() => _channel.invokeMethod<void>('stopSpeech');
  static Future<bool> notifications() async =>
      await _channel.invokeMethod<bool>('notifications') ?? false;
  static Future<void> alarms(List<Json> alarms) =>
      _channel.invokeMethod<void>('alarms', alarms);
  static Future<void> alarm(Json alarm) =>
      _channel.invokeMethod<void>('alarm', alarm);
  static Future<void> cancel(int id) =>
      _channel.invokeMethod<void>('cancel', id);
  static Future<String?> secret(String id) =>
      _channel.invokeMethod<String>('getSecret', id);
  static Future<void> saveSecret(String id, String? value) =>
      _channel.invokeMethod<void>('setSecret', {'id': id, 'value': value});
}

const reminderCategories = [
  'expiry',
  'stock',
  'meals',
  'timers',
  'planning',
  'shopping',
];
const mealReminderMinute = {
  'breakfast': 480,
  'lunch': 720,
  'dinner': 1080,
  'snack': 930,
};
String reminderLabel(KitchenStore store, String category) => switch (category) {
  'expiry' => store.tr('Rok trajanja', 'Expiration dates'),
  'stock' => store.tr('Male zalihe', 'Low stock'),
  'meals' => store.tr('Predstojeći obroci', 'Upcoming meals'),
  'timers' => store.tr('Tajmeri za kuvanje', 'Cooking timers'),
  'planning' => store.tr('Nedeljno planiranje', 'Weekly meal planning'),
  _ => store.tr('Kupovina', 'Shopping'),
};
bool reminderEnabled(KitchenStore store, String key) =>
    store.settings['notifications'] == true &&
    strings(store.settings['reminders']).contains(key);

Future<void> scheduleReminders(KitchenStore s, DateTime now) async {
  final desired = <Json>[];
  final today = day(now);
  void add(String category, int id, DateTime when, String detail) {
    if (!reminderEnabled(s, category) || !when.isAfter(now)) return;
    desired.add({
      'id': id,
      'when': when.millisecondsSinceEpoch,
      'category': category,
      'title': reminderLabel(s, category),
      'body': detail,
    });
  }

  for (var offset = 0; offset < 7; offset++) {
    final date = plusDays(today, offset);
    if (offset < 3) {
      final expiring = s
          .expiring(date)
          .where((lot) => asText(lot, 'expiry').compareTo(dateKey(date)) >= 0);
      if (expiring.isNotEmpty) {
        add(
          'expiry',
          100 + offset,
          atMinute(date, asInt(s.settings, 'expiryTime', 540)),
          expiring
              .take(4)
              .map((item) => s.ingredientName(item['ingredient'] as String))
              .join(', '),
        );
      }
    }
    for (final slot in slots) {
      final meal = s.meal(date, slot);
      if (meal == null || meal['cooked'] == true) continue;
      final recipe = s.recipes[meal['recipe']];
      if (recipe != null) {
        final scheduled = atMinute(
          date,
          asInt(s.settings, 'mealTime:$slot', mealReminderMinute[slot]!),
        ).subtract(const Duration(minutes: 20));
        add(
          'meals',
          200 + 4 * offset + slots.indexOf(slot),
          scheduled,
          s.name(recipe),
        );
      }
    }
    if (date.weekday == DateTime.sunday) {
      add(
        'planning',
        300,
        atMinute(date, asInt(s.settings, 'planningTime', 1050)),
        s.tr(
          'Isplaniraj obroke za narednih sedam dana.',
          'Plan meals for the next seven days.',
        ),
      );
    }
    if (date.weekday == DateTime.saturday &&
        s.shopping.any((item) => item['bought'] != true)) {
      add(
        'shopping',
        301,
        atMinute(date, asInt(s.settings, 'shoppingTime', 600)),
        s.tr(
          'Na spisku su proizvodi za kupovinu.',
          'There are items on the shopping list.',
        ),
      );
    }
  }
  final low = s.lowStock(today);
  if (low.isNotEmpty) {
    final minute = asInt(s.settings, 'stockTime', 600);
    final first = atMinute(today, minute);
    add(
      'stock',
      302,
      first.isAfter(now) ? first : atMinute(plusDays(today, 1), minute),
      low.take(4).map((item) => s.ingredientName(item.ingredient)).join(', '),
    );
  }
  for (final timer in rows(s.settings['timers'])) {
    final stamp = asInt(timer, 'when', 0);
    if (stamp > now.millisecondsSinceEpoch) {
      add(
        'timers',
        asInt(timer, 'id', 0),
        DateTime.fromMillisecondsSinceEpoch(stamp),
        asText(timer, 'label'),
      );
    }
  }
  try {
    await NativeKitchen.alarms(desired);
  } on PlatformException {
    // The system may restrict alarm scheduling.
  } on MissingPluginException {
    // Tests can run without an Android host.
  }
}
