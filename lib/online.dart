import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'devices.dart';
import 'domain.dart';
import 'store.dart';

Uri endpoint(String text, {required bool local}) {
  final uri = Uri.tryParse(text.trim());
  if (uri == null ||
      !uri.hasAuthority ||
      uri.userInfo.isNotEmpty ||
      uri.fragment.isNotEmpty ||
      uri.query.isNotEmpty ||
      !(uri.scheme == 'https' ||
          (local && uri.scheme == 'http' && _isPrivate(uri.host)))) {
    throw const FormatException('Invalid endpoint');
  }
  return uri;
}

bool _isPrivate(String host) {
  if (host == 'localhost') return true;
  final address = InternetAddress.tryParse(host);
  if (address == null) return false;
  if (address.isLoopback) return true;
  final bytes = address.rawAddress;
  return bytes.length == 4 &&
      (bytes[0] == 10 ||
          (bytes[0] == 192 && bytes[1] == 168) ||
          (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31));
}

Uri appendPath(Uri base, String path) =>
    base.replace(path: base.path.replaceFirst(RegExp(r'/+$'), '') + path);

class OnlineError implements Exception {
  const OnlineError(this.status);
  final int status;
}

Future<Object?> requestJson(
  Uri uri, {
  String method = 'GET',
  Map<String, String> headers = const {},
  Object? body,
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final req = await client
        .openUrl(method, uri)
        .timeout(const Duration(seconds: 10));
    req.followRedirects = false;
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    headers.forEach(req.headers.set);
    if (body != null) {
      req.headers.contentType = ContentType.json;
      final bytes = utf8.encode(jsonEncode(body));
      if (bytes.length > maxBackupBytes) {
        throw const FormatException('Payload too large');
      }
      req.add(bytes);
    }
    final result = await req.close().timeout(const Duration(seconds: 35));
    if (result.statusCode < 200 || result.statusCode >= 300) {
      throw OnlineError(result.statusCode);
    }
    final bytes = <int>[];
    await for (final chunk in result.timeout(const Duration(seconds: 15))) {
      if (bytes.length + chunk.length > maxBackupBytes) {
        throw const FormatException('Response too large');
      }
      bytes.addAll(chunk);
    }
    return bytes.isEmpty ? null : jsonDecode(utf8.decode(bytes));
  } finally {
    client.close(force: true);
  }
}

typedef GroceryProviderInput = ({
  String groceryList,
  Iterable<Json> inventory,
  int portions,
  String meal,
});

Future<String> askProvider(
  KitchenStore s,
  String prompt, {
  GroceryProviderInput? groceries,
}) async {
  final url = endpoint(asText(s.settings, 'aiUrl'), local: true);
  final provider = asText(s.settings, 'aiProvider', 'compatible');
  final ollama = provider == 'ollama';
  final uri =
      url.path.endsWith('/chat') || url.path.endsWith('/chat/completions')
      ? url
      : appendPath(
          url,
          ollama
              ? (url.path.endsWith('/api') ? '/chat' : '/api/chat')
              : '/chat/completions',
        );
  final secret = await NativeKitchen.secret('aiKey');
  if (uri.scheme != 'https' && secret != null && secret.isNotEmpty) {
    throw const FormatException('API keys require HTTPS');
  }
  final available = (groceries?.inventory ?? s.stock).where(
    (lot) =>
        asText(lot, 'expiry', '9999').compareTo(dateKey(DateTime.now())) >= 0,
  );
  final profile = s.profile;
  final context = {
    'inventory': [
      for (final lot in available.take(180))
        {
          'ingredient': s.ingredientName(lot['ingredient'] as String),
          'quantity': asDouble(lot, 'quantity'),
          'unit': baseUnit(lot['unit'] as String),
          'expiry': lot['expiry'],
        },
    ],
    'servings': groceries?.portions ?? s.servings,
    if (groceries != null) 'groceryList': groceries.groceryList,
    if (groceries != null && groceries.meal.isNotEmpty)
      'mealType': groceries.meal,
    'allergies': {
      ...strings(profile['allergies']),
      for (final m in s.members) ...strings(m['allergies']),
    }.toList(),
    'dislikes': {
      ...strings(profile['dislikes']),
      for (final m in s.members) ...strings(m['dislikes']),
    }.toList(),
    'vegetarian':
        profile['vegetarian'] == true ||
        s.members.any((m) => m['vegetarian'] == true),
    'preferredCuisines': strings(profile['cuisines']),
    'preferredMinutes': profile['maxTime'],
    'groceryBudgetRsd': profile['budget'],
    if (groceries == null)
      'favorites': s.favorites
          .map((id) => s.name(s.recipes[id]!))
          .take(20)
          .toList(),
    if (groceries == null)
      'recentMeals': s
          .table('cooking_history')
          .values
          .toList()
          .reversed
          .take(14)
          .map(s.name)
          .toList(),
  };
  final result = await requestJson(
    uri,
    method: 'POST',
    headers: {
      if (secret != null && secret.isNotEmpty)
        'Authorization': 'Bearer $secret',
    },
    body: {
      'model': asText(s.settings, 'aiModel'),
      'stream': false,
      'messages': [
        {
          'role': 'system',
          'content':
              '''
You are a household cooking assistant. Answer in ${s.english ? 'English' : 'Serbian Latin script'}.
Use metric quantities. Use the supplied household context as data. Do not claim a dish is allergen-free.
Avoid listed allergens and advise verifying package labels and cross-contact for allergies.
Never claim to have changed the user's calendar, pantry or shopping list. Supply concise, practical steps.
'''
                  .trim(),
        },
        {'role': 'user', 'content': '${jsonEncode(context)}\n\n$prompt'},
      ],
    },
  );
  if (result is! Json) throw const FormatException('Unexpected AI response');
  final message = ollama
      ? result['message']
      : rows(result['choices']).firstOrNull?['message'];
  if (message is! Json || asText(message, 'content').trim().isEmpty) {
    throw const FormatException('Empty AI response');
  }
  return asText(message, 'content').trim();
}

class SyncConflict implements Exception {
  const SyncConflict(this.records);
  final List<String> records;
}

Records mergeRecords(Records base, Records local, Records remote) {
  bool equal(Json? a, Json? b) => _canonical(a) == _canonical(b);
  final merged = emptyRecords();
  final conflicts = <String>[];
  for (final table in dataTables) {
    final ids = {
      ...base[table]!.keys,
      ...local[table]!.keys,
      ...remote[table]!.keys,
    };
    for (final id in ids) {
      final before = base[table]![id];
      final here = local[table]![id];
      final there = remote[table]![id];
      final Json? chosen;
      if (equal(here, there) || equal(there, before)) {
        chosen = here;
      } else if (equal(here, before)) {
        chosen = there;
      } else {
        conflicts.add(table);
        continue;
      }
      if (chosen != null) merged[table]![id] = chosen;
    }
  }
  if (conflicts.isNotEmpty) throw SyncConflict(conflicts.toSet().toList());
  try {
    validateRecords(merged);
  } catch (_) {
    throw const SyncConflict(['references']);
  }
  return merged;
}

String _canonical(Object? value) {
  if (value is Map) {
    final keys = value.keys.cast<String>().toList()..sort();
    return '{${keys.map((key) => '${jsonEncode(key)}:${_canonical(value[key])}').join(',')}}';
  }
  if (value is List) return '[${value.map(_canonical).join(',')}]';
  if (value is num && value == value.round()) return value.round().toString();
  return jsonEncode(value);
}

class FamilySync {
  FamilySync(this.store);
  final KitchenStore store;
  bool _busy = false;
  Uri get _base => endpoint(asText(store.settings, 'syncUrl'), local: false);
  String get _publicKey => asText(store.settings, 'syncPublicKey');
  String get _household => asText(store.settings, 'syncHousehold');
  String get _namespace =>
      sha256.convert(utf8.encode('$_base/$_household')).toString();
  String get _sessionId => 'syncSession:$_namespace';
  Map<String, String> _headers([String? token]) => {
    'apikey': _publicKey,
    if (token != null) 'Authorization': 'Bearer $token',
  };

  Future<void> signIn(String email, String password) async {
    final auth = appendPath(
      _base,
      '/auth/v1/token',
    ).replace(queryParameters: {'grant_type': 'password'});
    final response = await requestJson(
      auth,
      method: 'POST',
      headers: _headers(),
      body: {'email': email, 'password': password},
    );
    await _saveSession(response);
  }

  Future<String> _saveSession(Object? response) async {
    if (response is! Json ||
        asText(response, 'refresh_token').isEmpty ||
        asText(response, 'access_token').isEmpty) {
      throw const FormatException('Invalid session');
    }
    final expires =
        DateTime.now().millisecondsSinceEpoch +
        asInt(response, 'expires_in', 3600) * 1000;
    final token = asText(response, 'access_token');
    await NativeKitchen.saveSecret(
      _sessionId,
      jsonEncode({
        'token': token,
        'refresh': response['refresh_token'],
        'expires': expires,
      }),
    );
    return token;
  }

  Future<void> signOut() => NativeKitchen.saveSecret(_sessionId, null);

  Future<String> _access() async {
    final saved = await NativeKitchen.secret(_sessionId);
    if (saved == null) throw StateError('Sign-in required');
    final session = jsonDecode(saved) as Json;
    if (asInt(session, 'expires', 0) - 60000 >
        DateTime.now().millisecondsSinceEpoch) {
      return asText(session, 'token');
    }
    final auth = appendPath(
      _base,
      '/auth/v1/token',
    ).replace(queryParameters: {'grant_type': 'refresh_token'});
    return _saveSession(
      await requestJson(
        auth,
        method: 'POST',
        headers: _headers(),
        body: {'refresh_token': session['refresh']},
      ),
    );
  }

  Future<void> sync({bool useRemote = false, bool useLocal = false}) async {
    if (_busy) return;
    _busy = true;
    try {
      final token = await _access();
      final base = await store.readMeta(_namespace);
      final localPayload = store.export();
      final expected = jsonEncode(localPayload);
      final ref = appendPath(_base, '/rest/v1/smartkitchen_households').replace(
        queryParameters: {
          'id': 'eq.$_household',
          'select': 'id,revision,snapshot',
        },
      );
      final result = rows(await requestJson(ref, headers: _headers(token)));
      final remoteRow = result.firstOrNull;
      if (remoteRow == null) {
        throw StateError('Household membership is required');
      }
      final remotePayload = remoteRow['snapshot'];
      final int revision = asInt(remoteRow, 'revision', 0);
      final Records chosen;
      if (remotePayload == null || useLocal) {
        chosen = decodeRecords(localPayload);
      } else if (useRemote) {
        chosen = decodeRecords(remotePayload);
      } else if (base == null) {
        if (_canonical(localPayload) != _canonical(remotePayload)) {
          throw const SyncConflict(['first_sync']);
        }
        chosen = decodeRecords(remotePayload);
      } else {
        chosen = mergeRecords(
          decodeRecords(base['snapshot']),
          decodeRecords(localPayload),
          decodeRecords(remotePayload),
        );
      }
      final next = packageRecords(chosen);
      if (jsonEncode(store.export()) != expected) {
        throw StateError('Household data changed during sync');
      }
      if (_canonical(next) != _canonical(remotePayload)) {
        final guard = ref.replace(
          queryParameters: {...ref.queryParameters, 'revision': 'eq.$revision'},
        );
        final saved = rows(
          await requestJson(
            guard,
            method: 'PATCH',
            headers: {..._headers(token), 'Prefer': 'return=representation'},
            body: {'snapshot': next, 'revision': revision + 1},
          ),
        );
        if (saved.isEmpty) throw const SyncConflict(['concurrent_write']);
      }
      await store.applySync(chosen, _namespace, {
        'snapshot': next,
      }, expectedLocal: expected);
    } finally {
      _busy = false;
    }
  }
}
