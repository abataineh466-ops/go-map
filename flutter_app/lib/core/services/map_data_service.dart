import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../constants/supabase_config.dart';

class MapPoi {
  final String id;
  final String title;
  final String category; // 'speed_camera', 'landmark', 'transit', 'custom'
  final LatLng location;

  const MapPoi({
    required this.id,
    required this.title,
    required this.category,
    required this.location,
  });

  factory MapPoi.fromMap(Map<String, dynamic> map) {
    return MapPoi(
      id: map['id'].toString(),
      title: (map['title'] ?? 'نقطة').toString(),
      category: (map['category'] ?? 'landmark').toString(),
      location: LatLng(
        (map['lat'] as num).toDouble(),
        (map['lng'] as num).toDouble(),
      ),
    );
  }
}

class MapDataService {
  bool get isSupabaseConfigured =>
      SupabaseConfig.anonKey != 'YOUR_SUPABASE_ANON_KEY' &&
      SupabaseConfig.anonKey.isNotEmpty;

  Future<List<MapPoi>> fetchNearbyPoints({
    required LatLng center,
    double radiusMeters = 5000,
  }) async {
    final results = <MapPoi>[];

    // 1. جلب البيانات من Supabase (إذا كانت مهيأة)
    if (isSupabaseConfigured) {
      try {
        final response = await Supabase.instance.client.rpc(
          'get_nearby_points',
          params: {
            'user_lat': center.latitude,
            'user_lng': center.longitude,
            'radius_m': radiusMeters,
          },
        );
        if (response is List) {
          results.addAll(
            response.map((r) => MapPoi.fromMap(Map<String, dynamic>.from(r))),
          );
        }
      } catch (_) {}
    }

    // 2. جلب البيانات العالمية المفتوحة من OpenStreetMap (Overpass API) لأي مكان في العالم
    final osmPois = await _fetchFromOpenStreetMap(
      center: center,
      radiusMeters: radiusMeters.clamp(500, 10000).toInt(),
    );
    results.addAll(osmPois);

    return results;
  }

  Future<List<MapPoi>> _fetchFromOpenStreetMap({
    required LatLng center,
    required int radiusMeters,
  }) async {
    final query = '''
[out:json][timeout:12];
(
  node["highway"="speed_camera"](around:$radiusMeters,${center.latitude},${center.longitude});
  node["tourism"~"attraction|museum|viewpoint|monument"](around:$radiusMeters,${center.latitude},${center.longitude});
  node["amenity"~"bus_station|fuel|hospital"](around:$radiusMeters,${center.latitude},${center.longitude});
);
out body 60;
''';

    try {
      final response = await http
          .post(
            Uri.parse('https://overpass-api.de/api/interpreter'),
            body: {'data': query},
          )
          .timeout(const Duration(seconds: 12));

      if (response.statusCode != 200) return const [];

      final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final elements = decoded['elements'] as List<dynamic>? ?? const [];

      return elements.map((el) {
        final item = el as Map<String, dynamic>;
        final tags = (item['tags'] as Map<String, dynamic>?) ?? const {};
        final isCamera = tags['highway'] == 'speed_camera';
        final name = tags['name:ar'] ??
            tags['name'] ??
            (isCamera
                ? 'كاميرا مراقبة سرعة${tags['maxspeed'] != null ? ' (${tags['maxspeed']})' : ''}'
                : (tags['tourism'] ?? tags['amenity'] ?? 'معلم').toString());

        return MapPoi(
          id: 'osm_${item['id']}',
          title: name.toString(),
          category: isCamera ? 'speed_camera' : 'landmark',
          location: LatLng(
            (item['lat'] as num).toDouble(),
            (item['lon'] as num).toDouble(),
          ),
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }
}
