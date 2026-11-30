import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import '../../core/services/gemini_service.dart';
import '../../core/services/map_data_service.dart';

class Map3DScreen extends StatefulWidget {
  const Map3DScreen({super.key});

  @override
  State<Map3DScreen> createState() => _Map3DScreenState();
}

class _Map3DScreenState extends State<Map3DScreen> {
  static const LatLng _ammanCenter = LatLng(31.9539, 35.9106);

  MapLibreMapController? _mapController;
  final GeminiService _geminiService = GeminiService();
  final MapDataService _mapDataService = MapDataService();
  final TextEditingController _promptController = TextEditingController();

  final Map<String, MapPoi> _circleToPoi = {};
  LatLng _currentCenter = _ammanCenter;
  bool _is3DTilt = true;
  bool _isLoadingAi = false;
  bool _isLoadingPois = false;
  String? _aiReply;

  @override
  void dispose() {
    _promptController.dispose();
    super.dispose();
  }

  Future<void> _loadNearbyPois() async {
    final controller = _mapController;
    if (controller == null || _isLoadingPois) return;

    setState(() => _isLoadingPois = true);
    try {
      final pois = await _mapDataService.fetchNearbyPoints(
        center: _currentCenter,
        radiusMeters: 8000,
      );

      await controller.clearCircles();
      _circleToPoi.clear();

      for (final poi in pois) {
        final isCamera = poi.category == 'speed_camera';
        final circle = await controller.addCircle(
          CircleOptions(
            geometry: poi.location,
            circleRadius: isCamera ? 9.0 : 8.0,
            circleColor: isCamera ? '#FF3B30' : '#00C7BE',
            circleStrokeWidth: 2.0,
            circleStrokeColor: '#FFFFFF',
          ),
        );
        _circleToPoi[circle.id] = poi;
      }
    } finally {
      if (mounted) setState(() => _isLoadingPois = false);
    }
  }

  void _onStyleLoaded() {
    _mapController?.onCircleTapped.add((circle) {
      final poi = _circleToPoi[circle.id];
      if (poi == null || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${poi.category == 'speed_camera' ? '🚨' : '📍'} ${poi.title}',
            textDirection: TextDirection.rtl,
          ),
          duration: const Duration(seconds: 3),
        ),
      );
    });
    _loadNearbyPois();
  }

  void _toggle3DTilt() {
    setState(() => _is3DTilt = !_is3DTilt);
    _mapController?.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: _currentCenter,
          zoom: _is3DTilt ? 16.0 : 14.5,
          tilt: _is3DTilt ? 55.0 : 0.0,
        ),
      ),
    );
  }

  Future<void> _askAssistant() async {
    final text = _promptController.text.trim();
    if (text.isEmpty || _isLoadingAi) return;

    setState(() {
      _isLoadingAi = true;
      _aiReply = null;
    });

    try {
      final reply = await _geminiService.askWithLocation(
        question: text,
        currentCenter: _currentCenter,
      );
      if (!mounted) return;
      setState(() => _aiReply = reply);
    } catch (e) {
      if (!mounted) return;
      setState(() => _aiReply = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _isLoadingAi = false);
    }
  }

  void _openAssistantSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141820),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 16,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'مساعد جو ماب الذكي',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _promptController,
                    textDirection: TextDirection.rtl,
                    decoration: InputDecoration(
                      hintText: 'اسأل عن أقرب معلم، مطعم، أو مسار...',
                      filled: true,
                      fillColor: const Color(0xFF1E2430),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onSubmitted: (_) async {
                      await _askAssistant();
                      setModalState(() {});
                    },
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    onPressed: _isLoadingAi
                        ? null
                        : () async {
                            await _askAssistant();
                            setModalState(() {});
                          },
                    icon: const Icon(Icons.auto_awesome),
                    label: Text(_isLoadingAi ? 'جاري التحليل...' : 'اسأل جو ماب'),
                  ),
                  if (_aiReply != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E2430),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _aiReply!,
                        textDirection: TextDirection.rtl,
                        style: const TextStyle(height: 1.5),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          MapLibreMap(
            styleString: 'https://tiles.openfreemap.org/styles/liberty',
            initialCameraPosition: const CameraPosition(
              target: _ammanCenter,
              zoom: 15.5,
              tilt: 50.0,
            ),
            myLocationEnabled: true,
            trackCameraPosition: true,
            onMapCreated: (controller) => _mapController = controller,
            onStyleLoadedCallback: _onStyleLoaded,
            onCameraIdle: () {
              final pos = _mapController?.cameraPosition;
              if (pos != null) {
                _currentCenter = pos.target;
                _loadNearbyPois();
              }
            },
          ),
          Positioned(
            top: 48,
            right: 16,
            child: FloatingActionButton.small(
              heroTag: 'refresh_pois_btn',
              onPressed: _loadNearbyPois,
              tooltip: 'تحديث النقاط والكاميرات',
              child: _isLoadingPois
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.radar),
            ),
          ),
          Positioned(
            right: 16,
            bottom: 96,
            child: FloatingActionButton.small(
              heroTag: 'tilt_btn',
              onPressed: _toggle3DTilt,
              tooltip: 'تبديل العرض 3D / 2D',
              child: Text(_is3DTilt ? '3D' : '2D'),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'ai_btn',
        onPressed: _openAssistantSheet,
        icon: const Icon(Icons.assistant_navigation),
        label: const Text('مساعد جو ماب'),
      ),
    );
  }
}
