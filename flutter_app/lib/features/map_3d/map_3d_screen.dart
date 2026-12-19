import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import '../../core/services/gemini_service.dart';
import '../../core/services/location_search_service.dart';
import '../../core/services/map_data_service.dart';
import '../../core/services/routing_service.dart';

class Map3DScreen extends StatefulWidget {
  const Map3DScreen({super.key});
  @override
  State<Map3DScreen> createState() => _Map3DScreenState();
}

class _Map3DScreenState extends State<Map3DScreen> {
  static const LatLng _defaultCenter = LatLng(31.9539, 35.9106);
  static const String _heritageSourceId = 'heritage_3d_source';
  static const String _heritageLayerId = 'heritage_3d_extrusion_layer';

  MapLibreMapController? _mapController;
  final FlutterTts _tts = FlutterTts();

  final _geminiService = GeminiService();
  final _mapDataService = MapDataService();
  final _searchService = LocationSearchService();
  final _routingService = RoutingService();

  final _promptController = TextEditingController();
  final _searchController = TextEditingController();

  final Map<String, MapPoi> _circleToPoi = {};
  final Set<String> _warnedCameraIds = {};
  List<MapPoi> _nearbyPois = [];
  List<SearchPlaceResult> _searchResults = [];
  List<MapPoi> _routeCameras = [];
  String _selectedCategory = 'all';

  StreamSubscription<Position>? _navSubscription;
  LatLng _currentCenter = _defaultCenter;
  LatLng? _userGpsLocation;
  RouteResult? _activeRoute;
  String? _destinationName;
  String? _currentInstruction;
  int _currentStepIndex = 0;
  Line? _routeLine;

  bool _is3DTilt = true;
  bool _isNavigating = false;
  bool _voiceMuted = false;
  bool _heritageLayerAdded = false;
  bool _isLoadingAi = false;
  bool _isLoadingPois = false;
  bool _isSearching = false;
  bool _isLocating = false;
  bool _isRouting = false;
  String? _aiReply;

  @override
  void initState() {
    super.initState();
    _initTts();
  }

  Future<void> _initTts() async {
    await _tts.setLanguage('ar');
    await _tts.setSpeechRate(0.5);
  }

  Future<void> _speak(String text) async {
    if (_voiceMuted || text.trim().isEmpty) return;
    await _tts.stop();
    await _tts.speak(text);
  }

  @override
  void dispose() {
    _navSubscription?.cancel();
    _tts.stop();
    _promptController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _initHeritage3DLayer() async {
    final c = _mapController;
    if (c == null || _heritageLayerAdded) return;
    try {
      await c.addGeoJsonSource(_heritageSourceId, {
        'type': 'FeatureCollection',
        'features': [],
      });
      await c.addFillExtrusionLayer(
        _heritageSourceId,
        _heritageLayerId,
        const FillExtrusionLayerProperties(
          fillExtrusionColor: '#FFB300',
          fillExtrusionHeight: ['get', 'height'],
          fillExtrusionBase: 0,
          fillExtrusionOpacity: 0.85,
        ),
      );
      _heritageLayerAdded = true;
    } catch (_) {}
  }

  Future<void> _updateHeritage3DSource(List<MapPoi> pois) async {
    final c = _mapController;
    if (c == null || !_heritageLayerAdded) return;

    final features = pois
        .where((p) => p.category == 'heritage' && p.polygon.length >= 4)
        .map((p) => {
              'type': 'Feature',
              'properties': {
                'id': p.id,
                'title': p.title,
                'height': p.heightMeters,
              },
              'geometry': {
                'type': 'Polygon',
                'coordinates': [
                  p.polygon.map((pt) => [pt.longitude, pt.latitude]).toList(),
                ],
              },
            })
        .toList();

    await c.setGeoJsonSource(_heritageSourceId, {
      'type': 'FeatureCollection',
      'features': features,
    });
  }

  void _openHeritageCard(MapPoi poi) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF161B24),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.account_balance, color: Color(0xFFFFB300), size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    poi.title,
                    textDirection: TextDirection.rtl,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFFFD54F),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FutureBuilder<String>(
              future: _geminiService.describeHeritageSite(
                name: poi.title,
                location: poi.location,
              ),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: CircularProgressIndicator(color: Color(0xFFFFB300)),
                    ),
                  );
                }

                return Text(
                  snapshot.data ?? 'معلم أثري وتاريخي مسجل على خريطة جو ماب.',
                  textDirection: TextDirection.rtl,
                  style: const TextStyle(height: 1.6, fontSize: 14),
                );
              },
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFFB300),
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              onPressed: () {
                Navigator.pop(ctx);
                _navigateTo(poi.location, poi.title);
              },
              icon: const Icon(Icons.directions),
              label: const Text('ارسم المسار إلى هذا الأثر', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  String _categoryFor(MapPoi poi) {
    if (poi.category == 'speed_camera') return 'speed_camera';
    if (poi.category == 'heritage' || poi.category == 'landmark') return 'heritage';
    if (['traffic_jam', 'hazard', 'road_closed'].contains(poi.category)) return 'reports';
    return 'service';
  }

  String _categoryLabel(String category) {
    switch (category) {
      case 'heritage':
        return 'معالم';
      case 'speed_camera':
        return 'كاميرات';
      case 'reports':
        return 'بلاغات';
      case 'service':
        return 'خدمات';
      default:
        return 'الكل';
    }
  }

  int _categoryCount(String category) => category == 'all'
      ? _nearbyPois.length
      : _nearbyPois.where((poi) => _categoryFor(poi) == category).length;

  IconData _categoryIcon(String category) {
    switch (category) {
      case 'heritage':
        return Icons.account_balance;
      case 'speed_camera':
        return Icons.speed;
      case 'reports':
        return Icons.warning_amber_rounded;
      case 'service':
        return Icons.place_outlined;
      default:
        return Icons.layers_outlined;
    }
  }

  Color _categoryColor(String category) {
    switch (category) {
      case 'heritage':
        return const Color(0xFFFFB300);
      case 'speed_camera':
        return const Color(0xFFFF5252);
      case 'reports':
        return const Color(0xFFFF8A50);
      default:
        return const Color(0xFF26C6DA);
    }
  }

  List<MapPoi> get _visiblePois => _selectedCategory == 'all'
      ? _nearbyPois
      : _nearbyPois.where((poi) => _categoryFor(poi) == _selectedCategory).toList();

  Future<void> _renderPoiMarkers() async {
    final controller = _mapController;
    if (controller == null) return;
    await controller.clearCircles();
    _circleToPoi.clear();
    for (final poi in _visiblePois) {
      final category = _categoryFor(poi);
      final color = _categoryColor(category).value.toRadixString(16).substring(2);
      final circle = await controller.addCircle(CircleOptions(
        geometry: poi.location,
        circleRadius: category == 'heritage' ? 10.5 : (category == 'speed_camera' ? 9.0 : 7.5),
        circleColor: '#$color',
        circleStrokeWidth: 2.2,
        circleStrokeColor: '#FFFFFF',
      ));
      _circleToPoi[circle.id] = poi;
    }
  }

  void _selectCategory(String category) {
    if (_selectedCategory == category) return;
    setState(() => _selectedCategory = category);
    _renderPoiMarkers();
  }

  void _openPoiDetails(MapPoi poi) {
    if (poi.category == 'heritage' || poi.category == 'landmark') {
      _openHeritageCard(poi);
      return;
    }
    final category = _categoryFor(poi);
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF161B24),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(_categoryIcon(category), color: _categoryColor(category), size: 28),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      poi.title,
                      textDirection: TextDirection.rtl,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _categoryLabel(category),
                textDirection: TextDirection.rtl,
                style: TextStyle(color: _categoryColor(category)),
              ),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _navigateTo(poi.location, poi.title);
                },
                icon: const Icon(Icons.directions),
                label: const Text('الاتجاه إلى الموقع'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openNearbySheet() {
    final sortedPois = [..._nearbyPois]
      ..sort((a, b) => RoutingService.distanceMetersBetween(_currentCenter, a.location)
          .compareTo(RoutingService.distanceMetersBetween(_currentCenter, b.location)));
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141820),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final pois = _selectedCategory == 'all'
              ? sortedPois
              : sortedPois.where((poi) => _categoryFor(poi) == _selectedCategory).toList();
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.78,
              child: Column(children: [
                const SizedBox(height: 10),
                Container(width: 38, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(4))),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
                  child: Row(children: [
                    Text('${_nearbyPois.length}', style: const TextStyle(color: Color(0xFF26C6DA), fontSize: 22, fontWeight: FontWeight.bold)),
                    const SizedBox(width: 8),
                    const Expanded(child: Text('مكان حولك', textDirection: TextDirection.rtl, style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold))),
                    IconButton(
                      tooltip: 'تحديث الأماكن',
                      onPressed: () { Navigator.pop(ctx); _loadNearbyPois(); },
                      icon: const Icon(Icons.refresh),
                    ),
                  ]),
                ),
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      for (final category in ['all', 'heritage', 'speed_camera', 'reports', 'service'])
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: ChoiceChip(
                            label: Text('${_categoryLabel(category)} ${_categoryCount(category)}'),
                            selected: _selectedCategory == category,
                            onSelected: (_) { _selectCategory(category); setModalState(() {}); },
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: pois.isEmpty
                      ? Center(
                          child: Text(
                            _nearbyPois.isEmpty ? 'لا توجد أماكن محمّلة حالياً. حدّث الخريطة للمحاولة مجدداً.' : 'لا توجد أماكن ضمن هذا التصنيف.',
                            textDirection: TextDirection.rtl,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white70),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                          itemCount: pois.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final poi = pois[index];
                            final category = _categoryFor(poi);
                            final distance = RoutingService.distanceMetersBetween(_currentCenter, poi.location);
                            final distanceLabel = distance < 1000 ? '${distance.round()} م' : '${(distance / 1000).toStringAsFixed(1)} كم';
                            return Material(
                              color: const Color(0xFF1E2430),
                              borderRadius: BorderRadius.circular(14),
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: _categoryColor(category).withValues(alpha: 0.15),
                                  child: Icon(_categoryIcon(category), color: _categoryColor(category), size: 20),
                                ),
                                title: Text(poi.title, textDirection: TextDirection.rtl, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                                subtitle: Text('${_categoryLabel(category)} • $distanceLabel', textDirection: TextDirection.rtl),
                                trailing: const Icon(Icons.chevron_left),
                                onTap: () { Navigator.pop(ctx); _openPoiDetails(poi); },
                              ),
                            );
                          },
                        ),
                ),
              ]),
            ),
          );
        },
      ),
    );
  }

  Future<bool> _ensureLocationPermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      _showMessage('يرجى تفعيل خدمة الموقع (GPS) على الجهاز.');
      return false;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      _showMessage('تم رفض صلاحية الوصول للموقع.');
      return false;
    }
    return true;
  }

  Future<void> _goToMyLocation() async {
    if (_isLocating) return;
    setState(() => _isLocating = true);
    try {
      if (!await _ensureLocationPermission()) return;
      final pos = await Geolocator.getCurrentPosition();
      final gps = LatLng(pos.latitude, pos.longitude);
      _userGpsLocation = gps;
      _currentCenter = gps;

      await _mapController?.animateCamera(CameraUpdate.newCameraPosition(
        CameraPosition(target: gps, zoom: 16.5, tilt: _is3DTilt ? 55.0 : 0.0),
      ));
      await _loadNearbyPois();
    } catch (_) {
      _showMessage('تعذر تحديد الموقع الحالي.');
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  Future<void> _navigateTo(LatLng destination, String title) async {
    final c = _mapController;
    if (c == null || _isRouting) return;

    await _stopLiveNavigation();
    setState(() {
      _isRouting = true;
      _destinationName = title;
    });

    try {
      final origin = _userGpsLocation ?? _currentCenter;
      final route = await _routingService.calculateRoute(
        origin: origin,
        destination: destination,
      );

      if (route == null || route.points.isEmpty) {
        _showMessage('تعذر إيجاد مسار بري إلى هذه النقطة.');
        return;
      }

      if (_routeLine != null) {
        await c.removeLine(_routeLine!);
        _routeLine = null;
      }

      _routeLine = await c.addLine(LineOptions(
        geometry: route.points,
        lineColor: '#00E5FF',
        lineWidth: 6.5,
        lineOpacity: 0.92,
      ));

      final camerasOnRoute = _routingService.findCamerasAlongRoute(
        route.points,
        _nearbyPois,
      );

      setState(() {
        _activeRoute = route;
        _routeCameras = camerasOnRoute;
        _currentStepIndex = 0;
        _currentInstruction = route.steps.isNotEmpty ? route.steps.first.instruction : 'اتبع المسار الموضح';
      });

      await c.animateCamera(CameraUpdate.newCameraPosition(
        CameraPosition(target: destination, zoom: 15.0, tilt: _is3DTilt ? 55.0 : 0.0),
      ));
      _currentCenter = destination;
      await _loadNearbyPois();
    } catch (_) {
      _showMessage('حدث خطأ أثناء حساب المسار.');
    } finally {
      if (mounted) setState(() => _isRouting = false);
    }
  }

  Future<void> _startLiveNavigation() async {
    final route = _activeRoute;
    if (route == null) return;
    if (!await _ensureLocationPermission()) return;

    _warnedCameraIds.clear();
    setState(() {
      _isNavigating = true;
      _currentStepIndex = 0;
      _currentInstruction = route.steps.isNotEmpty ? route.steps.first.instruction : 'انطلق في المسار';
    });

    await _speak(
      'بدأت الملاحة إلى ${_destinationName ?? 'وجهتك'}. '
      '${_routeCameras.isNotEmpty ? 'انتبه، يوجد ${_routeCameras.length} كاميرا سرعة على المسار. ' : ''}'
      '${_currentInstruction ?? ''}',
    );

    _navSubscription = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 8,
      ),
    ).listen((pos) async {
      final userLoc = LatLng(pos.latitude, pos.longitude);
      _userGpsLocation = userLoc;
      _currentCenter = userLoc;

      await _mapController?.animateCamera(CameraUpdate.newCameraPosition(
        CameraPosition(
          target: userLoc,
          zoom: 17.5,
          tilt: 60.0,
          bearing: pos.heading >= 0 ? pos.heading : 0.0,
        ),
      ));

      // فحص الاقتراب من خطوة الانعطاف التالية
      if (_currentStepIndex + 1 < route.steps.length) {
        final nextStep = route.steps[_currentStepIndex + 1];
        final distToStep = RoutingService.distanceMetersBetween(userLoc, nextStep.location);
        if (distToStep <= 45.0) {
          setState(() {
            _currentStepIndex++;
            _currentInstruction = nextStep.instruction;
          });
          await _speak(nextStep.instruction);
        }
      }

      // فحص الاقتراب من كاميرات السرعة على المسار
      for (final cam in _routeCameras) {
        if (_warnedCameraIds.contains(cam.id)) continue;
        final distToCam = RoutingService.distanceMetersBetween(userLoc, cam.location);
        if (distToCam <= 250.0) {
          _warnedCameraIds.add(cam.id);
          _showMessage('🚨 تنبيه: ${cam.title} على بُعد ${distToCam.round()} متر');
          await _speak('انتبه، تقترب من كاميرا مراقبة السرعة');
        }
      }
    });
  }

  Future<void> _stopLiveNavigation() async {
    await _navSubscription?.cancel();
    _navSubscription = null;
    await _tts.stop();
    if (mounted) setState(() => _isNavigating = false);
  }

  Future<void> _clearRoute() async {
    await _stopLiveNavigation();
    if (_routeLine != null) {
      await _mapController?.removeLine(_routeLine!);
      _routeLine = null;
    }
    setState(() {
      _activeRoute = null;
      _destinationName = null;
      _currentInstruction = null;
      _routeCameras = [];
    });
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
    final shortName = place.displayName.split(',').first;
    setState(() {
      _searchResults = [];
      _searchController.text = shortName;
    });
    await _navigateTo(place.location, shortName);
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
      final fetched = await _mapDataService.fetchNearbyPoints(center: _currentCenter, radiusMeters: 8000);
      _nearbyPois = [...fetched, ..._localSessionReports];
      await _updateHeritage3DSource(_nearbyPois);
      await _renderPoiMarkers();
    } finally {
      if (mounted) setState(() => _isLoadingPois = false);
    }
  }

  Future<void> _onStyleLoaded() async {
    await _initHeritage3DLayer();
    _mapController?.onCircleTapped.add((circle) {
      final poi = _circleToPoi[circle.id];
      if (poi == null) return;
      _openPoiDetails(poi);
    });
    await _loadNearbyPois();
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


  final List<MapPoi> _localSessionReports = [];

  Future<void> _sendDriverReport(String title, String category) async {
    final target = _userGpsLocation ?? _currentCenter;
    final newPoi = MapPoi(
      id: 'rep_${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      category: category,
      location: target,
    );

    setState(() => _localSessionReports.add(newPoi));
    final savedOnline = await _mapDataService.submitLiveReport(
      title: title,
      category: category,
      location: target,
    );

    await _loadNearbyPois();
    _showMessage(
      savedOnline
          ? 'تم نشر البلاغ لجميع السائقين: $title'
          : 'تم تسجيل البلاغ على خريطتك: $title',
    );
  }

  void _openReportSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141820),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'إرسال بلاغ مروري حي',
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.speed, color: Colors.redAccent),
                  label: const Text('كاميرا سرعة'),
                  onPressed: () { Navigator.pop(ctx); _sendDriverReport('كاميرا سرعة (بلاغ سائق)', 'speed_camera'); },
                ),
                ActionChip(
                  avatar: const Icon(Icons.traffic, color: Colors.orangeAccent),
                  label: const Text('أزمة مرورية'),
                  onPressed: () { Navigator.pop(ctx); _sendDriverReport('أزمة مرورية خانقة', 'traffic_jam'); },
                ),
                ActionChip(
                  avatar: const Icon(Icons.warning_amber, color: Colors.amber),
                  label: const Text('حادث / عائق'),
                  onPressed: () { Navigator.pop(ctx); _sendDriverReport('حادث أو عائق على الطريق', 'hazard'); },
                ),
                ActionChip(
                  avatar: const Icon(Icons.block, color: Colors.deepOrange),
                  label: const Text('طريق مغلق'),
                  onPressed: () { Navigator.pop(ctx); _sendDriverReport('إغلاق طريق / صيانة', 'road_closed'); },
                ),
              ],
            ),
          ],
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
            onMapLongClick: (_, latLng) => _navigateTo(latLng, 'وجهة محددة على الخريطة'),
            onCameraIdle: () {
              final pos = _mapController?.cameraPosition;
              if (pos != null && !_isNavigating) { _currentCenter = pos.target; _loadNearbyPois(); }
            },
          ),
          // شريط التوجيه العلوي أثناء الملاحة الحية أو شريط البحث
          Positioned(
            top: 44, left: 16, right: 16,
            child: _isNavigating
                ? Material(
                    elevation: 8,
                    borderRadius: BorderRadius.circular(16),
                    color: const Color(0xFF0D2538),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      child: Row(
                        children: [
                          IconButton(
                            icon: Icon(_voiceMuted ? Icons.volume_off : Icons.volume_up, color: Colors.cyanAccent),
                            onPressed: () => setState(() => _voiceMuted = !_voiceMuted),
                          ),
                          Expanded(
                            child: Text(
                              _currentInstruction ?? 'تابع المسار',
                              textDirection: TextDirection.rtl,
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                            ),
                          ),
                          const SizedBox(width: 10),
                          const Icon(Icons.turn_right, color: Colors.cyanAccent, size: 32),
                        ],
                      ),
                    ),
                  )
                : Column(
                    children: [
                      Material(
                        elevation: 6,
                        borderRadius: BorderRadius.circular(14),
                        color: const Color(0xFF141820).withValues(alpha: 0.94),
                        child: TextField(
                          controller: _searchController,
                          textDirection: TextDirection.rtl,
                          decoration: InputDecoration(
                            hintText: 'ابحث عن أثر، مدينة، أو وجهة في العالم...',
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                            prefixIcon: (_isSearching || _isRouting)
                                ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                                : IconButton(icon: const Icon(Icons.search), onPressed: () => _runGlobalSearch(_searchController.text)),
                            suffixIcon: _searchController.text.isNotEmpty
                                ? IconButton(icon: const Icon(Icons.clear), onPressed: () { _searchController.clear(); setState(() => _searchResults = []); })
                                : null,
                          ),
                          onSubmitted: _runGlobalSearch,
                        ),
                      ),
                      Container(
                        margin: const EdgeInsets.only(top: 8),
                        height: 42,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            for (final category in ['all', 'heritage', 'speed_camera', 'reports', 'service'])
                              Padding(
                                padding: const EdgeInsetsDirectional.only(end: 8),
                                child: ChoiceChip(
                                  avatar: Icon(
                                    _categoryIcon(category),
                                    size: 16,
                                    color: _selectedCategory == category
                                        ? Colors.black
                                        : _categoryColor(category),
                                  ),
                                  label: Text('${_categoryLabel(category)} ${_categoryCount(category)}'),
                                  selected: _selectedCategory == category,
                                  onSelected: (_) => _selectCategory(category),
                                ),
                              ),
                          ],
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
                              leading: const Icon(Icons.directions, color: Colors.cyanAccent),
                              title: Text(_searchResults[i].displayName, maxLines: 2, overflow: TextOverflow.ellipsis, textDirection: TextDirection.rtl, style: const TextStyle(fontSize: 13)),
                              onTap: () => _selectSearchResult(_searchResults[i]),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
          // بطاقة المسار وزر بدء الملاحة الحية
          if (_activeRoute != null)
            Positioned(
              left: 16, right: 16, bottom: 92,
              child: Material(
                elevation: 8,
                borderRadius: BorderRadius.circular(16),
                color: const Color(0xFF141820).withValues(alpha: 0.96),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.redAccent),
                        onPressed: _clearRoute,
                        tooltip: 'إنهاء المسار',
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _isNavigating ? Colors.orangeAccent : Colors.cyanAccent,
                          foregroundColor: Colors.black,
                        ),
                        onPressed: _isNavigating ? _stopLiveNavigation : _startLiveNavigation,
                        icon: Icon(_isNavigating ? Icons.pause : Icons.navigation),
                        label: Text(_isNavigating ? 'إيقاف' : 'ابدأ'),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _destinationName ?? 'الوجهة',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textDirection: TextDirection.rtl,
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${_activeRoute!.distanceKm.toStringAsFixed(1)} كم • ${_activeRoute!.durationMinutes.round()} د'
                              '${_routeCameras.isNotEmpty ? ' • 🚨 ${_routeCameras.length}' : ''}',
                              textDirection: TextDirection.rtl,
                              style: const TextStyle(color: Colors.cyanAccent, fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Positioned(
            right: 16,
            bottom: _activeRoute != null ? 176 : 96,
            child: Column(
              children: [
                FloatingActionButton.small(
                  heroTag: 'nearby_places_btn',
                  onPressed: _openNearbySheet,
                  tooltip: 'استكشف الأماكن القريبة',
                  child: Badge(
                    label: Text('${_nearbyPois.length}'),
                    isLabelVisible: _nearbyPois.isNotEmpty,
                    child: const Icon(Icons.explore_outlined),
                  ),
                ),
                const SizedBox(height: 10),
                FloatingActionButton.small(
                  heroTag: 'refresh_pois_btn', onPressed: _loadNearbyPois, tooltip: 'تحديث الآثار والكاميرات',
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
          Positioned(
            left: 16,
            bottom: 24,
            child: FloatingActionButton(
              heroTag: 'report_btn',
              backgroundColor: const Color(0xFFFF6D00),
              onPressed: _openReportSheet,
              tooltip: 'إرسال بلاغ مروري حي',
              child: const Icon(Icons.campaign, color: Colors.white),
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
