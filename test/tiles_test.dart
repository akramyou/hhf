import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:namaa/competitors/tiles.dart';
import 'package:namaa/competitors/venue.dart';
import 'package:namaa/src/model.dart';

List<int> integer(int value) {
  final bytes = <int>[];
  while (value > 127) {
    bytes.add((value & 127) | 128);
    value >>= 7;
  }
  return [...bytes, value];
}

List<int> raw(int field, List<int> bytes) => [
  field * 8 + 2,
  ...integer(bytes.length),
  ...bytes,
];
List<int> text(int field, String string) => raw(field, utf8.encode(string));
List<int> scalar(int field, int value) => [field * 8, ...integer(value)];

void main() {
  test('real format point decoder accepts uint64 feature IDs and JSON contact fields', () {
    final (z, x, y) = OvertureTiles.tilesFor(
      const Box(24.70, 46.63, 24.701, 46.631),
      14,
    ).first;
    final feature = [
      8,
      ...List.filled(9, 255),
      1,
      ...raw(2, [0, 0, 1, 1, 2, 2, 3, 3]),
      ...scalar(3, 1),
      ...raw(4, [9, ...integer(600), ...integer(600)]),
    ];
    final layer = [
      ...text(1, 'place'),
      ...raw(2, feature),
      for (final key in ['id', '@name', 'taxonomy', 'phones']) ...text(3, key),
      for (final val in [
        'place-uid',
        'مخبز تجريبي',
        '{"primary":"bakery","hierarchy":["shopping"]}',
        '["0111234567"]',
      ])
        ...raw(4, text(1, val)),
      ...scalar(5, 4096),
    ];
    final result = OvertureTiles.decodePlaces(raw(3, layer), z, x, y).single;
    expect(result.name, 'مخبز تجريبي');
    expect(result.sector, Sector.bakery);
    expect(result.fields['phone'], ['0111234567']);
    expect(inSaudi(result.point), isTrue);
  });
}
