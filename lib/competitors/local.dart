import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'scan.dart';

class History {
  Future<Directory> _folder() async {
    final base = await getApplicationDocumentsDirectory();
    return Directory('${base.path}/competitor-studies').create(recursive: true);
  }

  Future<List<({String path, String name, DateTime date, int count})>>
  entries() async {
    final dir = await _folder();
    final values = <({String path, String name, DateTime date, int count})>[];
    await for (final file in dir.list()) {
      if (file is! File || !file.path.endsWith('.index')) continue;
      try {
        final data = jsonDecode(await file.readAsString()) as Map;
        values.add((
          path: file.path.replaceFirst(RegExp(r'\.index$'), '.json'),
          name: data['name'] as String,
          date: DateTime.parse(data['date'] as String),
          count: data['count'] as int,
        ));
      } catch (_) {
        continue;
      }
    }
    values.sort((a, b) => b.date.compareTo(a.date));
    return values;
  }

  Future<void> store(Result result) async {
    final dir = await _folder();
    final base = '${dir.path}/${result.time.microsecondsSinceEpoch}';
    final serialized = await compute(_serialize, result);
    await _replace('$base.json', serialized);
    await _replace(
      '$base.index',
      jsonEncode({
        'name': result.scope.title,
        'date': result.time.toIso8601String(),
        'count': result.venues.length,
      }),
    );
  }

  Future<Result> load(String path) async =>
      compute(_deserialize, await File(path).readAsString());
  Future<void> _replace(String path, String data) async {
    final target = File('$path.tmp');
    await target.writeAsString(data, flush: true);
    await target.rename(path);
  }

  static String _serialize(Result result) => jsonEncode(result.toJson());
  static Result _deserialize(String str) =>
      Result.fromJson(jsonDecode(str) as Map<String, dynamic>);
}
