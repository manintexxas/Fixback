import 'dart:convert';

import 'package:http/http.dart' as http;

class IndonesiaRegion {
  const IndonesiaRegion({required this.id, required this.name});

  final String id;
  final String name;

  @override
  String toString() => name;
}

/// Reads the official administrative hierarchy snapshot exposed by the
/// Emsifa Indonesia regions API. Only province and regency/city are used here.
class IndonesiaRegionRepository {
  IndonesiaRegionRepository({http.Client? client})
      : _client = client ?? http.Client();

  static const String _baseUrl =
      'https://www.emsifa.com/api-wilayah-indonesia/v2';

  final http.Client _client;
  List<IndonesiaRegion>? _provinces;
  final Map<String, List<IndonesiaRegion>> _regencies = {};

  Future<List<IndonesiaRegion>> loadProvinces() async {
    final cached = _provinces;
    if (cached != null) return cached;

    final loaded = await _load('/provinces.json');
    _provinces = loaded;
    return loaded;
  }

  Future<List<IndonesiaRegion>> loadRegencies(String provinceId) async {
    final cached = _regencies[provinceId];
    if (cached != null) return cached;

    final loaded = await _load('/regencies/$provinceId.json');
    _regencies[provinceId] = loaded;
    return loaded;
  }

  Future<List<IndonesiaRegion>> _load(String path) async {
    final response = await _client
        .get(Uri.parse('$_baseUrl$path'))
        .timeout(const Duration(seconds: 12));

    if (response.statusCode != 200) {
      throw StateError('Indonesia region catalogue is unavailable.');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const FormatException('Invalid region catalogue response.');
    }

    final rawData = decoded['data'];
    if (rawData is! List) {
      throw const FormatException('Invalid region catalogue data.');
    }

    final regions = <IndonesiaRegion>[];
    for (final item in rawData) {
      if (item is! Map) continue;
      final id = item['id'];
      final name = item['name'];
      if (id is! String || name is! String || id.isEmpty || name.isEmpty) {
        continue;
      }
      regions.add(IndonesiaRegion(id: id, name: name));
    }

    if (regions.isEmpty) {
      throw const FormatException('The region catalogue is empty.');
    }

    return List<IndonesiaRegion>.unmodifiable(regions);
  }

  void dispose() {
    _client.close();
  }
}
