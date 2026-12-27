import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// A pretend Supabase for testing whole screens. Like the real one, it
// never sends more than 1000 rows at once. It doesn't filter: a table
// always answers with every row the test gave it.
//
//   setUpAll(startPretendSupabase);
//   setUp(clearPretendSupabase);

/// The rows of each table.
final tables = <String, List<Map<String, dynamic>>>{};

/// What each database function answers; an [Exception] makes it fail, and
/// a function gets what the app sent.
final functions = <String, Object?>{};

/// Every call to a database function, in order, with what the app sent.
final calls = <({String name, Map<String, dynamic> sent})>[];

/// The database functions the app called, in order.
List<String> get called => [for (final c in calls) c.name];

/// What the app sent with its last call to each database function.
Map<String, Map<String, dynamic>> get sent => {
  for (final c in calls) c.name: c.sent,
};

/// The web address of every table request.
final reads = <Uri>[];

Future<void> startPretendSupabase() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: 'http://localhost',
    publishableKey: 'test',
    httpClient: MockClient(_answer),
    debug: false,
    authOptions: const FlutterAuthClientOptions(
      localStorage: EmptyLocalStorage(),
      pkceAsyncStorage: _NoStorage(),
      detectSessionInUri: false,
      autoRefreshToken: false,
    ),
  );
}

void clearPretendSupabase() {
  tables.clear();
  functions.clear();
  calls.clear();
  reads.clear();
}

/// Lets the pretend server answer, then draws the screen again.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
}

Future<http.Response> _answer(http.Request request) async {
  http.Response json(Object? body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    request: request,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
  final name = request.url.pathSegments.last;
  if (request.url.path.contains('/rpc/')) {
    // A function called without details sends nothing at all.
    final body =
        (request.body.isEmpty ? null : jsonDecode(request.body))
            as Map<String, dynamic>? ??
        {};
    calls.add((name: name, sent: body));
    var answer = functions[name];
    if (answer is Object? Function(Map<String, dynamic>)) {
      answer = answer(body);
    }
    if (answer is Exception) {
      return json({'message': '$name is broken', 'code': 'XX000'}, 500);
    }
    return json(answer);
  }
  reads.add(request.url);
  final query = request.url.queryParameters;
  final offset = int.parse(query['offset'] ?? '0');
  final limit = int.parse(query['limit'] ?? '1000').clamp(0, 1000);
  return json((tables[name] ?? const []).skip(offset).take(limit).toList());
}

class _NoStorage extends GotrueAsyncStorage {
  const _NoStorage();
  @override
  Future<String?> getItem({required String key}) async => null;
  @override
  Future<void> removeItem({required String key}) async {}
  @override
  Future<void> setItem({required String key, required String value}) async {}
}
