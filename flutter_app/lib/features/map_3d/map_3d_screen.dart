import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import '../../core/services/gemini_service.dart';
import '../../core/services/location_search_service.dart';
import '../../core/services/map_data_service.dart';

class Map3DScreen extends StatefulWidget {
  const Map3DScreen({super.key});
  @override
  State<Map3DScreen> createState() => _Map3DScreenState();
}

class _Map3DScreenState extends State<Map3DScreen> {
  static const LatLng _defaultCenter = LatLng(31.9539, 35.9106);
  MapLibreMapController? _mapController;
  final _geminiService = GeminiService();
  final _mapDataService = MapDataService();
  final _searchService = LocationSearchService();
  final _promptController = TextEditingController();
  final _searchController = TextEditingController();

  final Map<String, MapPoi> _circleToPoi = {};
  List<SearchPlaceResult> _searchResults = [];
  LatLng _currentCenter = _defaultCenter;
  bool _is3DTilt = true, _isLoadingAi = false, _isLoadingPois = false, _isSearching = false, _isLocating = false;
  String? _aiReply;

  @override
  void dispose() {
    _promptController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _goToMyLocation() async {
    if (_isLocating) return;
    setState(() => _isLocating = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _showMessage('يرجى تفعيل خدمة الموقع (GPS) على الجهاز.');
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        _showMessage('تم رفض صلاحية الوصول للموقع.');
        return;
      }
      final pos = await Geolocator.getCurrentPosition();
      _currentCenter = LatLng(pos.latitude, pos.longitude);
      await _mapController?.animateCamera(CameraUpdate.newCameraPosition(
        CameraPosition(target: _currentCenter, zoom: 16.5, tilt: _is3DTilt ? 55.0 : 0.0),
      ));
      await _loadNearbyPois();
    } catch (_) {
      _showMessage('تعذر تحديد الموقع الحالي.');
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  Future<void> _runGlobalSearch(String query) async {
    if (query.trim().isEmpty) {
      setState(() => _searchResults = []);
      return;
    }
    setState(() => _isSearching = true);
    try {
      final results = await _searchService.searchPlaces(query);
      if (mounted) setState(() => _searchResults = results);
    } finally {
      if (mounted) setState(() => _isSearching = false);
    }
  }

  Future<void> _selectSearchResult(SearchPlaceResult place) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _searchResults = [];
      _searchController.text = place.displayName.split(',').first;
      _currentCenter = place.location;
    });
    await _mapController?.animateCamera(CameraUpdate.newCameraPosition(
      CameraPosition(target: place.location, zoom: 15.5, tilt: _is3DTilt ? 55.0 : 0.0),
    ));
    await _loadNearbyPois();
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text, textDirection: TextDirection.rtl), duration: const Duration(seconds: 3)),
    );
  }

  Future<void> _loadNearbyPois() async {
    final c = _mapController;
    if (c == null || _isLoadingPois) return;
    setState(() => _isLoadingPois = true);
    try {
      final pois = await _mapDataService.fetchNearbyPoints(center: _currentCenter, radiusMeters: 8000);
      await c.clearCircles();
      _circleToPoi.clear();
      for (final poi in pois) {
        final isCam = poi.category == 'speed_camera';
        final circle = await c.addCircle(CircleOptions(
          geometry: poi.location,
          circleRadius: isCam ? 9.0 : 8.0,
          circleColor: isCam ? '#FF3B30' : '#00C7BE',
          circleStrokeWidth: 2.0,
          circleStrokeColor: '#FFFFFF',
        ));
        _circleToPoi[circle.id] = poi;
      }
    } finally {
      if (mounted) setState(() => _isLoadingPois = false);
    }
  }

  void _onStyleLoaded() {
    _mapController?.onCircleTapped.add((circle) {
      final poi = _circleToPoi[circle.id];
      if (poi != null) _showMessage('${poi.category == 'speed_camera' ? '🚨' : '📍'} ${poi.title}');
    });
    _loadNearbyPois();
  }

  void _toggle3DTilt() {
    setState(() => _is3DTilt = !_is3DTilt);
    _mapController?.animateCamera(CameraUpdate.newCameraPosition(
      CameraPosition(target: _currentCenter, zoom: _is3DTilt ? 16.0 : 14.5, tilt: _is3DTilt ? 55.0 : 0.0),
    ));
  }

  Future<void> _askAssistant() async {
    final text = _promptController.text.trim();
    if (text.isEmpty || _isLoadingAi) return;
    setState(() { _isLoadingAi = true; _aiReply = null; });
    try {
      final reply = await _geminiService.askWithLocation(question: text, currentCenter: _currentCenter);
      if (mounted) setState(() => _aiReply = reply);
    } catch (e) {
      if (mounted) setState(() => _aiReply = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _isLoadingAi = false);
    }
  }

  void _openAssistantSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141820),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(left: 16, right: 16, top: 16, bottom: MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('مساعد جو ماب الذكي', textAlign: TextAlign.right, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              TextField(
                controller: _promptController,
                textDirection: TextDirection.rtl,
                decoration: InputDecoration(
                  hintText: 'اسأل عن أقرب معلم، مطعم، أو مسار...',
                  filled: true,
                  fillColor: const Color(0xFF1E2430),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                ),
                onSubmitted: (_) async { await _askAssistant(); setModalState(() {}); },
              ),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                onPressed: _isLoadingAi ? null : () async { await _askAssistant(); setModalState(() {}); },
                icon: const Icon(Icons.auto_awesome),
                label: Text(_isLoadingAi ? 'جاري التحليل...' : 'اسأل جو ماب'),
              ),
              if (_aiReply != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFF1E2430), borderRadius: BorderRadius.circular(12)),
                  child: Text(_aiReply!, textDirection: TextDirection.rtl, style: const TextStyle(height: 1.5)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          MapLibreMap(
            styleString: 'https://tiles.openfreemap.org/styles/liberty',
            initialCameraPosition: const CameraPosition(target: _defaultCenter, zoom: 15.5, tilt: 50.0),
            myLocationEnabled: true,
            trackCameraPosition: true,
            onMapCreated: (c) => _mapController = c,
            onStyleLoadedCallback: _onStyleLoaded,
            onCameraIdle: () {
              final pos = _mapController?.cameraPosition;
              if (pos != null) { _currentCenter = pos.target; _loadNearbyPois(); }
            },
          ),
          Positioned(
            top: 44, left: 16, right: 16,
            child: Column(
              children: [
                Material(
                  elevation: 6,
                  borderRadius: BorderRadius.circular(14),
                  color: const Color(0xFF141820).withValues(alpha: 0.94),
                  child: TextField(
                    controller: _searchController,
                    textDirection: TextDirection.rtl,
                    decoration: InputDecoration(
                      hintText: 'ابحث عن أي مدينة، شارع، أو مكان في العالم...',
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      prefixIcon: _isSearching
                          ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                          : IconButton(icon: const Icon(Icons.search), onPressed: () => _runGlobalSearch(_searchController.text)),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(icon: const Icon(Icons.clear), onPressed: () { _searchController.clear(); setState(() => _searchResults = []); })
                          : null,
                    ),
                    onSubmitted: _runGlobalSearch,
                  ),
                ),
                if (_searchResults.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    decoration: BoxDecoration(color: const Color(0xFF141820).withValues(alpha: 0.96), borderRadius: BorderRadius.circular(12)),
                    constraints: const BoxConstraints(maxHeight: 240),
                    child: ListView.separated(
                      shrinkWrap: true, padding: EdgeInsets.zero, itemCount: _searchResults.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (ctx, i) => ListTile(
                        leading: const Icon(Icons.place, color: Colors.tealAccent),
                        title: Text(_searchResults[i].displayName, maxLines: 2, overflow: TextOverflow.ellipsis, textDirection: TextDirection.rtl, style: const TextStyle(fontSize: 13)),
                        onTap: () => _selectSearchResult(_searchResults[i]),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Positioned(
            right: 16, bottom: 96,
            child: Column(
              children: [
                FloatingActionButton.small(
                  heroTag: 'refresh_pois_btn', onPressed: _loadNearbyPois, tooltip: 'تحديث النقاط والكاميرات',
                  child: _isLoadingPois ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.radar),
                ),
                const SizedBox(height: 10),
                FloatingActionButton.small(
                  heroTag: 'my_location_btn', onPressed: _goToMyLocation, tooltip: 'موقعي الحالي (GPS)',
                  child: _isLocating ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.my_location),
                ),
                const SizedBox(height: 10),
                FloatingActionButton.small(
                  heroTag: 'tilt_btn', onPressed: _toggle3DTilt, tooltip: 'تبديل العرض 3D / 2D',
                  child: Text(_is3DTilt ? '3D' : '2D'),
                ),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'ai_btn', onPressed: _openAssistantSheet,
        icon: const Icon(Icons.assistant_navigation), label: const Text('مساعد جو ماب'),
      ),
    );
  }
}
