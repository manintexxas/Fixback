import 'dart:convert';

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';

import '../models/json_reader.dart';

class HomeFixtureDataSource {
  const HomeFixtureDataSource();

  static const String _homeFeedPath = 'assets/fixture/home_feed.json';
  static const String _locationContextPath =
      'assets/fixture/location_context.json';

  Future<Map<String, dynamic>> loadHomeFeed() {
    return _loadJson(_homeFeedPath);
  }

  Future<Map<String, dynamic>> loadLocationContext() {
    return _loadJson(_locationContextPath);
  }

  Future<Map<String, dynamic>> _loadJson(String path) async {
    final String source;

    try {
      source = await rootBundle.loadString(path);
    } on FlutterError catch (error) {
      throw StateError('Fixture asset not found: $path. $error');
    }

    final Object? decoded;

    try {
      decoded = jsonDecode(source);
    } on FormatException catch (error) {
      throw FormatException('Invalid JSON fixture at $path: ${error.message}');
    }

    return JsonReader.object(decoded, path);
  }
}
