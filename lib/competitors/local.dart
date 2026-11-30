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
  String _jobFile(Directory dir, DateTime time) =>
      '${dir.path}/${time.microsecondsSinceEpoch}.job';

  Future<void> storeJob(ScanJob job) async {
    final folder = await _folder();
    final encoded = await compute(_serializeJob, job);
    await _replace(_jobFile(folder, job.time), encoded);
  }

  Future<void> removeJob(DateTime time) async {
    final file = File(_jobFile(await _folder(), time));
    if (await file.exists()) await file.delete();
  }

  Future<
    List<({DateTime time, String name, int complete, int failed, int pending})>
  >
  unfinished() async {
    final found =
        <
          ({DateTime time, String name, int complete, int failed, int pending})
        >[];
    await for (final entry in (await _folder()).list()) {
      if (entry is! File || !entry.path.endsWith('.job')) continue;
      try {
        final record = await compute(
          _readJobSummary,
          await entry.readAsString(),
        );
        found.add(record);
      } catch (_) {
        continue;
      }
    }
    found.sort((a, b) => b.time.compareTo(a.time));
    return found;
  }

  Future<ScanJob> loadJob(DateTime time) async {
    final filename = _jobFile(await _folder(), time);
    return compute(_deserializeJob, await File(filename).readAsString());
  }

  Future<Map<String, int>> loadBuildings() async {
    final file = File('${(await _folder()).path}/buildings.json');
    if (!await file.exists()) return {};
    return (jsonDecode(await file.readAsString()) as Map<String, dynamic>)
        .cast<String, int>();
  }

  Future<void> storeBuildings(Map<String, int> counts) async =>
      _replace('${(await _folder()).path}/buildings.json', jsonEncode(counts));

  static String _serializeJob(ScanJob job) => jsonEncode(job.toJson());
  static ScanJob _deserializeJob(String str) =>
      ScanJob.fromJson(jsonDecode(str) as Map<String, dynamic>);

  static ({DateTime time, String name, int complete, int failed, int pending})
  _readJobSummary(String text) {
    final data = jsonDecode(text) as Map<String, dynamic>;
    final states = (data['batches'] as List).map((b) => b['s']).toList();
    return (
      time: DateTime.parse(data['time'] as String),
      name: data['scope']['title'] as String,
      complete: states.where((s) => s == 'complete').length,
      failed: states.where((s) => s == 'failed').length,
      pending: states.where((s) => s == 'pending').length,
    );
  }

  Future<void> _replace(String path, String data) async {
    final target = File('$path.tmp');
    await target.writeAsString(data, flush: true);
    await target.rename(path);
  }

  static String _serialize(Result result) => jsonEncode(result.toJson());
  static Result _deserialize(String str) =>
      Result.fromJson(jsonDecode(str) as Map<String, dynamic>);
}
