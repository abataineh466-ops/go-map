import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:maplibre_gl/maplibre_gl.dart';

class SearchPlaceResult {
  final String displayName;
  final LatLng location;
  const SearchPlaceResult({required this.displayName, required this.location});
}

class LocationSearchService {
  Future<List<SearchPlaceResult>> searchPlaces(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': trimmed, 'format': 'json', 'limit': '6', 'accept-language': 'ar,en',
    });
    final res = await http.get(uri, headers: {'User-Agent': 'GoMapApp/1.0'}).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return const [];
    final list = jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>;
    return list.map((e) {
      final m = e as Map<String, dynamic>;
      return SearchPlaceResult(
        displayName: (m['display_name'] ?? '').toString(),
        location: LatLng(double.parse(m['lat'].toString()), double.parse(m['lon'].toString())),
      );
    }).toList();
  }
}
