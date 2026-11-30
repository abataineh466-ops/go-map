import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../constants/supabase_config.dart';

class MapPoi {
  final String id;
  final String title;
  final String category; // 'speed_camera', 'heritage', 'service'
  final LatLng location;
  final List<LatLng> polygon; // حدود المبنى أو الموقع الأثري للرسم ثلاثي الأبعاد
  final double heightMeters;

  const MapPoi({
    required this.id,
    required this.title,
    required this.category,
    required this.location,
    this.polygon = const [],
    this.heightMeters = 18.0,
  });

  factory MapPoi.fromMap(Map<String, dynamic> map) {
    return MapPoi(
      id: map['id'].toString(),
      title: (map['title'] ?? 'نقطة').toString(),
      category: (map['category'] ?? 'service').toString(),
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
    double radiusMeters = 6000,
  }) async {
    final results = <MapPoi>[];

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
[out:json][timeout:14];
(
  node["highway"="speed_camera"](around:$radiusMeters,${center.latitude},${center.longitude});
  node["historic"](around:$radiusMeters,${center.latitude},${center.longitude});
  node["tourism"~"attraction|museum|monument|viewpoint"](around:$radiusMeters,${center.latitude},${center.longitude});
  way["historic"](around:$radiusMeters,${center.latitude},${center.longitude});
  way["heritage"](around:$radiusMeters,${center.latitude},${center.longitude});
  way["tourism"~"attraction|museum|monument"](around:$radiusMeters,${center.latitude},${center.longitude});
);
out geom 80;
''';

    try {
      final response = await http
          .post(
            Uri.parse('https://overpass-api.de/api/interpreter'),
            body: {'data': query},
          )
          .timeout(const Duration(seconds: 14));

      if (response.statusCode != 200) return const [];

      final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final elements = decoded['elements'] as List<dynamic>? ?? const [];
      final pois = <MapPoi>[];

      for (final el in elements) {
        final item = el as Map<String, dynamic>;
        final tags = (item['tags'] as Map<String, dynamic>?) ?? const {};
        final type = item['type']?.toString() ?? 'node';

        final isCamera = tags['highway'] == 'speed_camera';
        final isHeritage = !isCamera &&
            (tags.containsKey('historic') ||
                tags.containsKey('heritage') ||
                tags['tourism'] != null);

        final rawName = tags['name:ar'] ??
            tags['name'] ??
            (isCamera
                ? 'كاميرا مراقبة سرعة${tags['maxspeed'] != null ? ' (${tags['maxspeed']})' : ''}'
                : (isHeritage ? 'معلم أثري وتاريخي' : 'نقطة اهتمام'));

        if (type == 'node' && item['lat'] != null && item['lon'] != null) {
          final lat = (item['lat'] as num).toDouble();
          final lon = (item['lon'] as num).toDouble();
          pois.add(MapPoi(
            id: 'osm_n_${item['id']}',
            title: rawName.toString(),
            category: isCamera ? 'speed_camera' : (isHeritage ? 'heritage' : 'service'),
            location: LatLng(lat, lon),
            polygon: isHeritage ? _createOctagonFootprint(lat, lon, 0.00018) : const [],
            heightMeters: isHeritage ? 22.0 : 0.0,
          ));
        } else if (type == 'way' && item['geometry'] is List) {
          final geom = item['geometry'] as List<dynamic>;
          if (geom.length < 3) continue;

          final poly = <LatLng>[];
          double sumLat = 0, sumLon = 0;
          for (final pt in geom) {
            final p = pt as Map<String, dynamic>;
            final lat = (p['lat'] as num).toDouble();
            final lon = (p['lon'] as num).toDouble();
            poly.add(LatLng(lat, lon));
            sumLat += lat;
            sumLon += lon;
          }
          if (poly.first.latitude != poly.last.latitude ||
              poly.first.longitude != poly.last.longitude) {
            poly.add(poly.first);
          }

          final levels = double.tryParse((tags['building:levels'] ?? '').toString());
          final height = double.tryParse(
                (tags['height'] ?? '').toString().replaceAll(RegExp(r'[^0-9.]'), ''),
              ) ??
              (levels != null ? levels * 4.5 : 26.0);

          pois.add(MapPoi(
            id: 'osm_w_${item['id']}',
            title: rawName.toString(),
            category: 'heritage',
            location: LatLng(sumLat / geom.length, sumLon / geom.length),
            polygon: poly,
            heightMeters: height.clamp(14.0, 90.0),
          ));
        }
      }

      return pois;
    } catch (_) {
      return const [];
    }
  }

  List<LatLng> _createOctagonFootprint(double lat, double lon, double r) {
    return [
      LatLng(lat + r, lon),
      LatLng(lat + r * 0.7, lon + r * 0.7),
      LatLng(lat, lon + r),
      LatLng(lat - r * 0.7, lon + r * 0.7),
      LatLng(lat - r, lon),
      LatLng(lat - r * 0.7, lon - r * 0.7),
      LatLng(lat, lon - r),
      LatLng(lat + r * 0.7, lon - r * 0.7),
      LatLng(lat + r, lon),
    ];
  }

  Future<bool> submitLiveReport({
    required String title,
    required String category, // 'speed_camera', 'traffic_jam', 'hazard', 'road_closed'
    required LatLng location,
  }) async {
    if (!isSupabaseConfigured) return false;
    try {
      await Supabase.instance.client.rpc(
        'add_live_point',
        params: {
          'p_title': title,
          'p_category': category,
          'p_lat': location.latitude,
          'p_lng': location.longitude,
        },
      );
      return true;
    } catch (_) {
      return false;
    }
  }

}
