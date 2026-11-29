import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'workbook.dart';

class LocalStorage {
  const LocalStorage();
  Future<File> _file(String name) async =>
      File('${(await getApplicationDocumentsDirectory()).path}/$name');
  Future<Workbook> workbook() async {
    final file = await _file('master.xlsx');
    return await file.exists()
        ? compute(Workbook.read, await file.readAsBytes())
        : const Workbook();
  }

  Future<Workbook> import(Uint8List bytes) async {
    final book = await compute(Workbook.read, bytes);
    final target = await _file('master.xlsx');
    final temp = File('${target.path}.tmp');
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(target.path);
    return book;
  }

  Future<void> removeWorkbook() async {
    final file = await _file('master.xlsx');
    if (await file.exists()) await file.delete();
  }

  Future<List<Map<String, dynamic>>> saved() async {
    final file = await _file('studies.json');
    if (!await file.exists()) return [];
    return (jsonDecode(await file.readAsString()) as List)
        .cast<Map<String, dynamic>>();
  }

  Future<void> save(List<Map<String, dynamic>> data) async {
    final target = await _file('studies.json');
    final temp = File('${target.path}.tmp');
    await temp.writeAsString(jsonEncode(data), flush: true);
    await temp.rename(target.path);
  }
}
