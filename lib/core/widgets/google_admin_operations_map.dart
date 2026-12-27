import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/widgets/heritage_map_markers.dart';

final class AdminMapPin {
  const AdminMapPin(
    this.id,
    this.point,
    this.onTap, {
    this.pickup = false,
    this.driver = false,
    this.title,
    this.snippet,
  });

  final String id;
  final LocationPoint point;
  final VoidCallback onTap;
  final bool pickup, driver;
  final String? title;
  final String? snippet;
}

class GoogleAdminOperationsMap extends StatefulWidget {
  const GoogleAdminOperationsMap({required this.pins, super.key});

  final List<AdminMapPin> pins;

  @override
  State<GoogleAdminOperationsMap> createState() =>
      _GoogleAdminOperationsMapState();
}

class _GoogleAdminOperationsMapState extends State<GoogleAdminOperationsMap> {
  HeritageMapMarkerBundle? _markerBundle;
  double? _loadedDpr;
  bool? _loadedIsDark;

  static LatLng _latLng(LocationPoint point) =>
      LatLng(point.latitude, point.longitude);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dpr = MediaQuery.devicePixelRatioOf(context).clamp(2.0, 4.0);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_loadedDpr != dpr || _loadedIsDark != isDark) {
      _loadedDpr = dpr;
      _loadedIsDark = isDark;
      _markerBundle = HeritageMapMarkers.cached(dpr, isDark: isDark);
      unawaited(_loadMarkers(dpr, isDark: isDark));
    }
  }

  Future<void> _loadMarkers(double dpr, {required bool isDark}) async {
    final bundle = await HeritageMapMarkers.load(dpr, isDark: isDark);
    if (!mounted || _loadedDpr != dpr || _loadedIsDark != isDark) return;
    setState(() => _markerBundle = bundle);
  }

  @override
  Widget build(BuildContext context) {
    final bundle = _markerBundle;
    final initialPoint = widget.pins.isNotEmpty
        ? _latLng(widget.pins.first.point)
        : const LatLng(31.9539, 35.9106);

    final isDark = Theme.of(context).brightness == Brightness.dark;

    return GoogleMap(
      initialCameraPosition: CameraPosition(target: initialPoint, zoom: 12),
      style: isDark ? kHeritageMidnightMapStyle : null,
      myLocationEnabled: false,
      myLocationButtonEnabled: false,
      zoomControlsEnabled: false,
      mapToolbarEnabled: false,
      markers: {
        for (final pin in widget.pins)
          Marker(
            markerId: MarkerId(pin.id),
            position: _latLng(pin.point),
            consumeTapEvents: pin.title == null && pin.snippet == null,
            onTap: pin.onTap,
            infoWindow: pin.title == null && pin.snippet == null
                ? InfoWindow.noText
                : InfoWindow(title: pin.title, snippet: pin.snippet),
            anchor:
                pin.driver ? const Offset(0.5, 0.5) : const Offset(0.5, 1.0),
            flat: pin.driver,
            zIndexInt: pin.driver ? 10 : (pin.pickup ? 5 : 6),
            icon: pin.driver
                ? (bundle?.driverCar ?? BitmapDescriptor.defaultMarker)
                : (pin.pickup
                    ? (bundle?.pickupPin ?? BitmapDescriptor.defaultMarker)
                    : (bundle?.destinationPin ??
                        BitmapDescriptor.defaultMarker)),
          ),
      },
    );
  }
}
