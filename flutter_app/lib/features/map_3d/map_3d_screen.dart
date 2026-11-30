import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

class Map3DScreen extends StatelessWidget {
  const Map3DScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: MapLibreMap(
        styleString: 'https://tiles.openfreemap.org/styles/liberty',
        initialCameraPosition: CameraPosition(
          target: LatLng(31.9539, 35.9106),
          zoom: 15.5,
          tilt: 50.0,
        ),
        myLocationEnabled: true,
      ),
    );
  }
}
