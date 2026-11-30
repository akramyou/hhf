import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../src/model.dart';
import 'venue.dart';

const overtureRelease = '2026-11-18.0';
const overtureTiles =
    'https://tiles.overturemaps.org/$overtureRelease/places.pmtiles';

class OvertureTiles {
  OvertureTiles(this.client);
  final http.Client client;
  Future<_Archive>? _archive;
  final _leaves = <int, List<_Entry>>{};

  Future<Uint8List> _slice(int start, int length) async {
    if (start < 0 || length <= 0 || length > 4000000) {
      throw const FormatException('Invalid PMTiles range');
    }
    final end = start + length - 1;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final req = http.Request('GET', Uri.parse(overtureTiles))
          ..headers.addAll({
            'Range': 'bytes=$start-$end',
            'User-Agent': 'Namaa-Android/2.0 (aalhitari-ops/akram)',
          });
        final response = await client
            .send(req)
            .timeout(const Duration(seconds: 10));
        if (response.statusCode != 206 ||
            !((response.headers['content-range'] ?? '').startsWith(
              'bytes $start-$end/',
            ))) {
          await response.stream.listen((_) {}).cancel();
          throw HttpException('Range request: HTTP ${response.statusCode}');
        }
        final bytes = await response.stream.toBytes().timeout(
          const Duration(seconds: 12),
        );
        if (bytes.length != length) {
          throw const FormatException('Short PMTiles range');
        }
        return bytes;
      } catch (_) {
        if (attempt == 1) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
    }
    throw StateError('Unreachable');
  }

  Future<_Archive> _header() async {
    final h = await _slice(0, 127);
    if (utf8.decode(h.sublist(0, 7)) != 'PMTiles' || h[7] != 3 || h[99] != 1) {
      throw const FormatException('Unsupported PMTiles header');
    }
    final view = ByteData.sublistView(h);
    int at(int byte) => view.getUint64(byte, Endian.little);
    final root = _directory(await _slice(at(8), at(16)), h[97]);
    return _Archive(root, at(40), at(56), h[97], h[98], h[101]);
  }

  Future<int> zoom() async {
    try {
      return (await (_archive ??= _header())).zoom;
    } catch (_) {
      _archive = null;
      rethrow;
    }
  }

  Future<List<Listing>> read(int z, int x, int y) async {
    final archive = await (_archive ??= _header());
    final tileId = _tileId(z, x, y);
    var index = archive.root;
    for (var depth = 0; depth < 4; depth++) {
      final e = _lookup(index, tileId);
      if (e == null) return [];
      if (e.run > 0) {
        final tile = await _slice(archive.tileOffset + e.offset, e.length);
        return decodePlaces(_inflate(tile, archive.tileCompression), z, x, y);
      }
      final from = archive.leafOffset + e.offset;
      if (_leaves.length > 32 && !_leaves.containsKey(from)) {
        _leaves.remove(_leaves.keys.first);
      }
      index = _leaves[from] ??= _directory(
        await _slice(from, e.length),
        archive.internalCompression,
      );
    }
    throw const FormatException('Too many PMTiles index levels');
  }

  static List<(int, int, int)> tilesFor(Box b, int z) {
    final n = 1 << z;
    int x(double lon) => (((lon + 180) / 360) * n).floor().clamp(0, n - 1);
    int y(double lat) {
      final r = lat * math.pi / 180;
      final merc = math.log(math.tan(math.pi / 4 + r / 2));
      return ((1 - merc / math.pi) / 2 * n).floor().clamp(0, n - 1);
    }

    final west = x(b.w), east = x(b.e), north = y(b.n), south = y(b.s);
    final count = (east - west + 1) * (south - north + 1);
    if (count > 96) return [];
    return [
      for (var a = west; a <= east; a++)
        for (var c = north; c <= south; c++) (z, a, c),
    ];
  }

  static int _tileId(int z, int x, int y) {
    var sum = ((1 << (2 * z)) - 1) ~/ 3;
    for (var scale = (1 << z) >> 1; scale > 0; scale >>= 1) {
      final rx = (x & scale) == 0 ? 0 : 1, ry = (y & scale) == 0 ? 0 : 1;
      sum += scale * scale * ((3 * rx) ^ ry);
      if (ry == 0) {
        if (rx == 1) {
          x = scale - 1 - x;
          y = scale - 1 - y;
        }
        (x, y) = (y, x);
      }
    }
    return sum;
  }

  static List<int> _inflate(Uint8List bytes, int method) => switch (method) {
    1 => bytes,
    2 => gzip.decode(bytes),
    _ => throw const FormatException('Unsupported PMTiles compression'),
  };

  static List<_Entry> _directory(Uint8List packed, int compression) {
    final r = _Bytes(Uint8List.fromList(_inflate(packed, compression)));
    final count = r.varint();
    if (count > 100000) {
      throw const FormatException('PMTiles directory too large');
    }
    var id = 0;
    final ids = [for (var i = 0; i < count; i++) id += r.varint()];
    final runs = [for (var i = 0; i < count; i++) r.varint()];
    final lengths = [for (var i = 0; i < count; i++) r.varint()];
    final entries = <_Entry>[];
    for (var i = 0; i < count; i++) {
      final raw = r.varint();
      final offset = i > 0 && raw == 0
          ? entries.last.offset + entries.last.length
          : raw - 1;
      entries.add(_Entry(ids[i], runs[i], lengths[i], offset));
    }
    return entries;
  }

  static _Entry? _lookup(List<_Entry> dir, int id) {
    var low = 0, high = dir.length - 1;
    while (low <= high) {
      final mid = (low + high) ~/ 2;
      if (dir[mid].id <= id) {
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    if (high < 0) return null;
    final e = dir[high];
    return e.run == 0 || id - e.id < e.run ? e : null;
  }

  static List<Listing> decodePlaces(List<int> tile, int z, int x, int y) {
    final tileReader = _Bytes(Uint8List.fromList(tile));
    final result = <Listing>[];
    while (!tileReader.done) {
      final (tag, wire) = tileReader.tag();
      if (tag != 3 || wire != 2) {
        tileReader.skip(wire);
        continue;
      }
      final layer = _Bytes(tileReader.part());
      final keys = <String>[], values = <Object?>[], features = <Uint8List>[];
      var extent = 4096;
      while (!layer.done) {
        final (field, w) = layer.tag();
        switch ((field, w)) {
          case (2, 2):
            features.add(layer.part());
          case (3, 2):
            keys.add(utf8.decode(layer.part()));
          case (4, 2):
            values.add(_mvtValue(layer.part()));
          case (5, 0):
            extent = layer.varint();
          default:
            layer.skip(w);
        }
      }
      for (final feature in features) {
        final f = _Bytes(feature);
        var tags = <int>[], geom = <int>[];
        var type = 0;
        while (!f.done) {
          final (field, w) = f.tag();
          switch ((field, w)) {
            case (2, 2):
              tags = _Bytes(f.part()).numbers();
            case (3, 0):
              type = f.varint();
            case (4, 2):
              geom = _Bytes(f.part()).numbers();
            default:
              f.skip(w);
          }
        }
        if (type != 1 || geom.length < 3 || geom.first & 7 != 1) continue;
        final fields = <String, Object?>{};
        for (var i = 0; i + 1 < tags.length; i += 2) {
          if (tags[i] < keys.length && tags[i + 1] < values.length) {
            fields[keys[tags[i]]] = values[tags[i + 1]];
          }
        }
        // MVT point geometry uses ZigZag-encoded integer deltas.
        int zigZag(int k) => (k >> 1) ^ -(k & 1);
        final dimension = (1 << z).toDouble();
        final lon = (x + zigZag(geom[1]) / extent) / dimension * 360 - 180;
        final merc =
            math.pi * (1 - 2 * (y + zigZag(geom[2]) / extent) / dimension);
        final lat =
            math.atan((math.exp(merc) - math.exp(-merc)) / 2) * 180 / math.pi;
        final listing = listingFromProperties(fields, LatLng(lat, lon));
        if (listing != null) result.add(listing);
      }
    }
    return result;
  }

  static Object? _mvtValue(Uint8List data) {
    final v = _Bytes(data);
    if (v.done) return null;
    final (tag, wire) = v.tag();
    return switch ((tag, wire)) {
      (1, 2) => utf8.decode(v.part()),
      (2, 5) => ByteData.sublistView(v.fixed(4)).getFloat32(0, Endian.little),
      (3, 1) => ByteData.sublistView(v.fixed(8)).getFloat64(0, Endian.little),
      (4, 0) || (5, 0) => v.varint(),
      (7, 0) => v.varint() == 1,
      _ => null,
    };
  }

  static Listing? listingFromProperties(Map<String, Object?> f, LatLng p) {
    Object? parsed(String key) {
      final raw = f[key];
      if (raw is! String) return raw;
      if (!raw.startsWith('[') && !raw.startsWith('{')) return raw;
      try {
        return jsonDecode(raw);
      } catch (_) {
        return raw;
      }
    }

    Iterable<String> strings(Object? raw) {
      if (raw is List) {
        return raw.whereType<String>().where((v) => v.trim().isNotEmpty);
      }
      return raw is String && raw.isNotEmpty ? [raw] : [];
    }

    final n = parsed('names');
    final naming = n is Map ? n : const {};
    final name = value(naming['primary'] ?? f['@name']);
    final oid = value(f['id']);
    if (oid.isEmpty || name.isEmpty || !inSaudi(p)) return null;
    final t = parsed('taxonomy'), taxonomy = t is Map ? t : const {};
    final basic = value(f['basic_category']);
    final category = label(taxonomy['primary']) ?? basic;
    final hierarchy =
        (taxonomy['hierarchy'] as List?)?.whereType<String>().toSet() ??
        <String>{};
    final retail = hierarchy.contains('shopping') || basic.endsWith('_store');
    final relevant =
        retail ||
        Sector.classify(category) != Sector.other ||
        hierarchy.intersection({
          'food_and_drink',
          'service',
          'services',
          'business_and_professional_services',
        }).isNotEmpty ||
        RegExp(
          r'office|shop|service|business|clinic|hospital|dentist|hotel|gas_station|bank|finance|gym|commercial|eatery|barber|tailor|pharmacy|restaurant|caf(e|é)|beauty|lounge|salon|fuel',
        ).hasMatch('$basic $category');
    if (!relevant) return null;
    final brand = parsed('brand'), bn = brand is Map ? brand['names'] : null;
    final brandName = bn is Map ? value(bn['primary']) : '';
    final addresses = parsed('addresses'), sources = parsed('sources');
    final fieldMap =
        {
          'brand': [if (brandName.isNotEmpty) brandName],
          'address': [
            if (addresses is List)
              for (final item in addresses.whereType<Map>())
                [
                  item['freeform'],
                  item['locality'],
                  item['postcode'],
                ].map(value).where((x) => x.isNotEmpty).join('، '),
          ],
          'website': strings(parsed('websites')).toList(),
          'email': strings(parsed('emails')).toList(),
          'basic_category': [if (basic.isNotEmpty) basic],
          'social': strings(parsed('socials')).toList(),
          'confidence': [
            if (f['confidence'] is num)
              (f['confidence'] as num).toStringAsFixed(3),
          ],
        }..removeWhere(
          (_, values) => values.isEmpty || values.every((s) => s.isEmpty),
        );
    final aliases = [
      if (naming['common'] is Map)
        ...(naming['common'] as Map).values.whereType<String>(),
      if (brandName.isNotEmpty) brandName,
    ];
    return Listing(
      id: oid,
      provider: Provider.overture,
      point: p,
      name: name,
      category: retail ? 'retail:$category' : category,
      aliases: aliases,
      fields: fieldMap,
      source: f['contributors'] is List
          ? ((f['contributors'] as List).whereType<String>().join(', '))
          : sources is List
          ? sources
                .whereType<Map>()
                .where((s) => value(s['property']).isEmpty)
                .map((s) => value(s['dataset']))
                .where((s) => s.isNotEmpty)
                .toSet()
                .join(', ')
          : 'Overture Maps Foundation',
      ref: 'https://explore.overturemaps.org/#15/${p.latitude}/${p.longitude}',
      status: value(f['operating_status']),
    );
  }
}

class _Archive {
  const _Archive(
    this.root,
    this.leafOffset,
    this.tileOffset,
    this.internalCompression,
    this.tileCompression,
    this.zoom,
  );
  final List<_Entry> root;
  final int leafOffset, tileOffset, internalCompression, tileCompression, zoom;
}

class _Entry {
  const _Entry(this.id, this.run, this.length, this.offset);
  final int id, run, length, offset;
}

class _Bytes {
  _Bytes(this.bytes);
  final Uint8List bytes;
  int offset = 0;
  bool get done => offset >= bytes.length;
  int varint() {
    var total = 0;
    for (var shift = 0; shift <= 63; shift += 7) {
      if (done) throw const FormatException('Truncated integer');
      final b = bytes[offset++];
      total |= (b & 127) << shift;
      if (b < 128) return total;
    }
    throw const FormatException('Invalid integer');
  }

  (int, int) tag() {
    final t = varint();
    return (t >> 3, t & 7);
  }

  List<int> numbers() {
    final out = <int>[];
    while (!done) {
      out.add(varint());
    }
    return out;
  }

  Uint8List part() => fixed(varint());
  Uint8List fixed(int length) {
    final from = offset;
    offset += length;
    if (offset > bytes.length) throw const FormatException('Truncated bytes');
    return Uint8List.sublistView(bytes, from, offset);
  }

  void skip(int wire) {
    switch (wire) {
      case 0:
        varint();
      case 1:
        fixed(8);
      case 2:
        part();
      case 5:
        fixed(4);
      default:
        throw const FormatException('Unsupported Protobuf wire type');
    }
  }
}
