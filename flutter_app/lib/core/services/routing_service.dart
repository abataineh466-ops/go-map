import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'map_data_service.dart';

class NavigationStep {
  final String instruction;
  final double distanceMeters;
  final LatLng location;

  const NavigationStep({
    required this.instruction,
    required this.distanceMeters,
    required this.location,
  });
}

class RouteResult {
  final List<LatLng> points;
  final List<NavigationStep> steps;
  final double distanceKm;
  final double durationMinutes;
  final String summary;

  const RouteResult({
    required this.points,
    required this.steps,
    required this.distanceKm,
    required this.durationMinutes,
    required this.summary,
  });
}

class RoutingService {
  Future<RouteResult?> calculateRoute({
    required LatLng origin,
    required LatLng destination,
  }) async {
    final path =
        '/route/v1/driving/${origin.longitude},${origin.latitude};${destination.longitude},${destination.latitude}';
    final uri = Uri.https('router.project-osrm.org', path, {
      'overview': 'full',
      'geometries': 'geojson',
      'steps': 'true',
    });

    final response = await http
        .get(uri, headers: {'User-Agent': 'GoMapApp/1.0'})
        .timeout(const Duration(seconds: 12));

    if (response.statusCode != 200) return null;

    final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final routes = data['routes'] as List<dynamic>? ?? const [];
    if (routes.isEmpty) return null;

    final primary = routes.first as Map<String, dynamic>;
    final geometry = primary['geometry'] as Map<String, dynamic>;
    final coords = geometry['coordinates'] as List<dynamic>;

    final routePoints = coords.map((pair) {
      final p = pair as List<dynamic>;
      return LatLng((p[1] as num).toDouble(), (p[0] as num).toDouble());
    }).toList();

    final distMeters = (primary['distance'] as num?)?.toDouble() ?? 0.0;
    final durSeconds = (primary['duration'] as num?)?.toDouble() ?? 0.0;
    final legs = primary['legs'] as List<dynamic>? ?? const [];

    final parsedSteps = <NavigationStep>[];
    String summary = '';

    if (legs.isNotEmpty) {
      final firstLeg = legs.first as Map<String, dynamic>;
      summary = (firstLeg['summary'] ?? '').toString();
      final rawSteps = firstLeg['steps'] as List<dynamic>? ?? const [];
      for (final s in rawSteps) {
        final stepMap = s as Map<String, dynamic>;
        final maneuver = (stepMap['maneuver'] as Map<String, dynamic>?) ?? const {};
        final loc = maneuver['location'] as List<dynamic>?;
        if (loc == null || loc.length < 2) continue;

        final type = (maneuver['type'] ?? '').toString();
        final modifier = (maneuver['modifier'] ?? '').toString();
        final roadName = (stepMap['name'] ?? '').toString();
        final stepDist = (stepMap['distance'] as num?)?.toDouble() ?? 0.0;

        parsedSteps.add(NavigationStep(
          instruction: _translateManeuverToArabic(type, modifier, roadName),
          distanceMeters: stepDist,
          location: LatLng((loc[1] as num).toDouble(), (loc[0] as num).toDouble()),
        ));
      }
    }

    return RouteResult(
      points: routePoints,
      steps: parsedSteps,
      distanceKm: distMeters / 1000.0,
      durationMinutes: durSeconds / 60.0,
      summary: summary,
    );
  }

  String _translateManeuverToArabic(String type, String modifier, String roadName) {
    final road = roadName.isNotEmpty ? ' إلى $roadName' : '';
    if (type == 'arrive') return 'لقد وصلت إلى وجهتك';
    if (type == 'depart') return 'انطلق$road';
    if (type == 'roundabout' || type == 'rotary') return 'ادخل الدوار ثم اخرج$road';

    switch (modifier) {
      case 'left':
      case 'sharp left':
        return 'انعطف يساراً$road';
      case 'slight left':
        return 'اتجه قليلاً لليسار$road';
      case 'right':
      case 'sharp right':
        return 'انعطف يميناً$road';
      case 'slight right':
        return 'اتجه قليلاً لليمين$road';
      case 'uturn':
        return 'استدر للخلف (U-Turn)$road';
      default:
        return 'تابع السير للأمام$road';
    }
  }

  static double distanceMetersBetween(LatLng a, LatLng b) {
    const r = 6371000.0;
    final dLat = (b.latitude - a.latitude) * pi / 180.0;
    final dLon = (b.longitude - a.longitude) * pi / 180.0;
    final lat1 = a.latitude * pi / 180.0;
    final lat2 = b.latitude * pi / 180.0;
    final h = sin(dLat / 2) * sin(dLat / 2) +
        cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2);
    return 2 * r * atan2(sqrt(h), sqrt(1 - h));
  }

  List<MapPoi> findCamerasAlongRoute(List<LatLng> routePoints, List<MapPoi> pois) {
    final cameras = pois.where((p) => p.category == 'speed_camera').toList();
    if (cameras.isEmpty || routePoints.isEmpty) return const [];

    return cameras.where((cam) {
      for (int i = 0; i < routePoints.length; i += 2) {
        if (distanceMetersBetween(cam.location, routePoints[i]) <= 60.0) {
          return true;
        }
      }
      return false;
    }).toList();
  }
}
