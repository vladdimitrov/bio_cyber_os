import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

typedef Json = Map<String, dynamic>;

/// A small in-memory stand-in for the Supabase REST and Auth services: enough
/// of the query language for this app, plus the owner-only access rules.
class FakeSupabase {
  static const password = 'test-only-password';

  final Map<String, List<Json>> tables = {
    for (final t in [
      'daily_logs', 'medication_logs', 'symptom_logs', 'symptom_dictionary',
      'ingredients', 'supplements', 'medications', 'recipes',
      'recipe_ingredients', 'profiles', 'user_targets', //
    ])
      t: [],
  };

  /// `table.child -> (column here, column there)`, or a list relation when the
  /// link is on the other table.
  static const _one = {
    'daily_logs.ingredients': 'ingredient_id',
    'daily_logs.recipes': 'recipe_id',
    'daily_logs.supplements': 'supplement_id',
    'medication_logs.medications': 'medication_id',
    'recipe_ingredients.ingredients': 'ingredient_id',
  };
  static const _many = {'recipes.recipe_ingredients': 'recipe_id'};

  /// `METHOD table` -> status, to make a request fail.
  final Map<String, int> failures = {};
  final List<String> requests = [];
  Json Function(Json body)? analyzeMeal;
  int _seq = 0;

  late final client = MockClient((r) async => handle(r));

  static String uidFor(String email) =>
      '00000000-0000-4000-8000-${email.hashCode.toUnsigned(32).toRadixString(16).padLeft(12, '0')}';

  String newId() =>
      '10000000-0000-4000-8000-${(++_seq).toRadixString(16).padLeft(12, '0')}';

  Json add(String table, Json row) {
    final r = <String, dynamic>{
      'id': newId(),
      'created_at': DateTime.now().toUtc().toIso8601String(),
      ...row,
    };
    tables[table]!.add(r);
    return r;
  }

  http.Response _json(Object? body, [int status = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
    request: http.Request('GET', Uri.parse('http://x')),
  );

  Json _session(String email) {
    final exp = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 36000;
    String part(Object o) =>
        base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    final uid = uidFor(email);
    return {
      'access_token':
          '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': uid, 'exp': exp, 'email': email})}.c2ln',
      'token_type': 'bearer',
      'expires_in': 36000,
      'expires_at': exp,
      'refresh_token': email,
      'user': _user(email),
    };
  }

  Json _user(String email) => {
    'id': uidFor(email),
    'aud': 'authenticated',
    'role': 'authenticated',
    'email': email,
    'app_metadata': <String, dynamic>{},
    'user_metadata': <String, dynamic>{},
    'created_at': '2026-01-01T00:00:00Z',
  };

  http.Response handle(http.Request r) {
    final path = r.url.path;
    requests.add('${r.method} $path?${Uri.decodeFull(r.url.query)}');
    final body = r.body.isEmpty ? null : jsonDecode(r.body);
    if (path.startsWith('/auth/v1/')) {
      if (path.endsWith('/token')) {
        final b = body as Json;
        if (r.url.queryParameters['grant_type'] == 'refresh_token') {
          return _json(_session(b['refresh_token'] as String));
        }
        return b['password'] == password
            ? _json(_session(b['email'] as String))
            : _json({
                'code': 400,
                'error_code': 'invalid_credentials',
                'msg': 'Invalid login credentials',
              }, 400);
      }
      return _json(<String, dynamic>{});
    }
    if (path.startsWith('/functions/v1/')) {
      final f = analyzeMeal;
      return f == null ? _json({'error': 'off'}, 503) : _json(f(body as Json));
    }
    if (!path.startsWith('/rest/v1/')) return _json({'message': 'no'}, 404);
    final uid = _uidOf(r);
    final table = path.split('/').last;
    if (uid == null) return _json({'message': 'no jwt', 'code': '42501'}, 401);
    final fail = failures['${r.method} $table'];
    if (fail != null) return _json({'message': 'forced', 'code': '$fail'}, fail);
    final rows = tables[table];
    if (rows == null) {
      return _json({'message': 'no table $table', 'code': '42P01'}, 404);
    }
    return _rest(r, table, rows, uid, body);
  }

  String? _uidOf(http.Request r) {
    final parts = (r.headers['authorization'] ?? r.headers['Authorization'] ?? '')
        .split('.');
    if (parts.length != 3) return null;
    final p = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    return (p as Json)['sub'] as String?;
  }

  bool _owns(String table, Json row, String uid) => switch (table) {
    'profiles' => row['id'] == uid,
    'recipe_ingredients' => tables['recipes']!.any(
      (x) => x['id'] == row['recipe_id'] && x['user_id'] == uid,
    ),
    _ => row['user_id'] == uid,
  };

  static const _shared = {
    'ingredients', 'supplements', 'medications', 'recipes',
    'symptom_dictionary', //
  };

  bool _reads(String table, Json row, String uid) =>
      _owns(table, row, uid) ||
      (_shared.contains(table) && row['user_id'] == null);

  http.Response _rest(
    http.Request r,
    String table,
    List<Json> rows,
    String uid,
    Object? body,
  ) {
    final q = r.url.queryParametersAll;
    final prefer = r.headers['prefer'] ?? r.headers['Prefer'] ?? '';
    final select = q['select']?.first ?? '*';
    Iterable<Json> matching(bool Function(Json) allowed) =>
        rows.where((x) => allowed(x) && _matches(x, q));

    List<Json> result;
    switch (r.method) {
      case 'GET':
        result = matching((x) => _reads(table, x, uid)).toList();
        final order = q['order']?.first.split('.');
        if (order != null) {
          result.sort((a, b) => _compare(a[order[0]], b[order[0]]));
          if (order.contains('desc')) result = result.reversed.toList();
        }
        final limit = int.tryParse(q['limit']?.first ?? '');
        if (limit != null) result = result.take(limit).toList();
        return _reply(r, result, table, select);
      case 'POST':
        final list = body is List ? body.cast<Json>() : [body as Json];
        final merge = prefer.contains('merge-duplicates');
        final keys = (q['on_conflict']?.first ?? 'id').split(',');
        result = [];
        for (final input in list) {
          // The `user_id` column defaults to the signed-in user.
          final row = {
            if (table != 'profiles' && table != 'recipe_ingredients')
              'user_id': uid,
            ...input,
          };
          if (!_owns(table, row, uid)) {
            return _json({
              'code': '42501',
              'message': 'new row violates row-level security policy',
            }, 403);
          }
          final same = merge
              ? rows.where((x) => keys.every((k) => x[k] == row[k])).firstOrNull
              : null;
          if (table == 'symptom_dictionary' &&
              rows.any(
                (x) => x['name'] == row['name'] && x['user_id'] == uid,
              )) {
            return _json({'code': '23505', 'message': 'duplicate'}, 409);
          }
          if (same != null) {
            same.addAll(row);
            result.add(same);
          } else {
            result.add(add(table, row));
          }
        }
        return prefer.contains('return=representation')
            ? _reply(r, result, table, select, 201)
            : _empty(201);
      case 'PATCH':
        result = matching((x) => _owns(table, x, uid)).toList();
        for (final x in result) {
          x.addAll(body as Json);
        }
      case 'DELETE':
        result = matching((x) => _owns(table, x, uid)).toList();
        final ids = {for (final x in result) x['id']};
        final used = _one.entries.any((e) {
          final [from, to] = e.key.split('.');
          return to == table && tables[from]!.any((x) => ids.contains(x[e.value]));
        });
        if (used) {
          return _json({
            'code': '23503',
            'message': 'violates foreign key constraint',
          }, 409);
        }
        rows.removeWhere((x) => ids.contains(x['id']));
        if (table == 'recipes') {
          tables['recipe_ingredients']!.removeWhere(
            (x) => ids.contains(x['recipe_id']),
          );
        }
      default:
        return _json({'message': 'method'}, 405);
    }
    return prefer.contains('return=representation')
        ? _reply(r, result, table, select)
        : _empty(204);
  }

  http.Response _empty(int status) => http.Response(
    '',
    status,
    request: http.Request('GET', Uri.parse('http://x')),
  );

  http.Response _reply(
    http.Request r,
    List<Json> rows,
    String table,
    String select, [
    int status = 200,
  ]) {
    final out = [for (final x in rows) _pick(x, table, select)];
    final accept = r.headers['accept'] ?? r.headers['Accept'] ?? '';
    if (!accept.contains('vnd.pgrst.object')) return _json(out, status);
    if (out.length == 1) return _json(out.single, status);
    return _json({
      'code': 'PGRST116',
      'message': 'JSON object requested, multiple (or no) rows returned',
      'details': 'Results contain ${out.length} rows',
    }, 406);
  }

  Json _pick(Json row, String table, String select) {
    final out = <String, dynamic>{};
    for (final part in _split(select)) {
      if (part == '*') {
        out.addAll(row);
      } else if (part.contains('(')) {
        final child = part.substring(0, part.indexOf('('));
        final inner = part.substring(part.indexOf('(') + 1, part.length - 1);
        final key = '$table.$child';
        if (_one[key] case final column?) {
          final hit = tables[child]!
              .where((x) => x['id'] == row[column] && row[column] != null)
              .firstOrNull;
          out[child] = hit == null ? null : _pick(hit, child, inner);
        } else if (_many[key] case final column?) {
          out[child] = [
            for (final x in tables[child]!)
              if (x[column] == row['id']) _pick(x, child, inner),
          ];
        } else {
          throw StateError('Unknown relation $key');
        }
      } else {
        out[part] = row[part];
      }
    }
    return out;
  }

  static List<String> _split(String s) {
    final out = <String>[];
    var depth = 0, start = 0;
    for (var i = 0; i < s.length; i++) {
      if (s[i] == '(') depth++;
      if (s[i] == ')') depth--;
      if (s[i] == ',' && depth == 0) {
        out.add(s.substring(start, i).trim());
        start = i + 1;
      }
    }
    return out..add(s.substring(start).trim());
  }

  bool _matches(Json row, Map<String, List<String>> q) => q.entries.every((e) {
    if (const {
      'select', 'order', 'limit', 'offset', 'on_conflict', 'columns', //
    }.contains(e.key)) {
      return true;
    }
    return e.value.every((v) {
      if (e.key != 'or') return _test(row[e.key], v);
      return _split(v.substring(1, v.length - 1)).any((c) {
        final dot = c.indexOf('.');
        return _test(row[c.substring(0, dot)], c.substring(dot + 1));
      });
    });
  });

  static bool _test(Object? value, String filter) {
    final dot = filter.indexOf('.');
    final op = filter.substring(0, dot), arg = filter.substring(dot + 1);
    if (op == 'is') return arg == 'null' ? value == null : '$value' == arg;
    if (value == null) return false;
    return switch (op) {
      'eq' => '$value' == arg,
      'gt' => _compare(value, arg) > 0,
      'gte' => _compare(value, arg) >= 0,
      'lt' => _compare(value, arg) < 0,
      'lte' => _compare(value, arg) <= 0,
      'in' => _split(
        arg.substring(1, arg.length - 1),
      ).map((x) => x.replaceAll('"', '')).contains('$value'),
      _ => throw StateError('Unknown filter $filter'),
    };
  }

  static int _compare(Object? a, Object? b) {
    if (a == null || b == null) return a == b ? 0 : (a == null ? 1 : -1);
    if (a is num && b is num) return a.compareTo(b);
    final da = DateTime.tryParse('$a'), db = DateTime.tryParse('$b');
    if (da != null && db != null) return da.compareTo(db);
    return '$a'.compareTo('$b');
  }
}
