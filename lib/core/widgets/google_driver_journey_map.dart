import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:ridex/core/models/location_point.dart';

class GoogleDriverJourneyStop {
  const GoogleDriverJourneyStop({required this.point, required this.title});

  final LocationPoint point;
  final String title;
}

/// Google Maps rendering and camera control for the canonical Driver journey.
/// The owning journey screen decides which verified locations may be shown.
class GoogleDriverJourneyMap extends StatefulWidget {
  const GoogleDriverJourneyMap({
    super.key,
    required this.active,
    required this.myLocationEnabled,
    required this.recenterTrigger,
    required this.driverTitle,
    required this.targetTitle,
    this.driverPoint,
    this.driverHeadingDegrees,
    this.targetPoint,
    this.stops = const [],
    this.routeGeometry = const [],
  });

  final bool active;
  final bool myLocationEnabled;
  final int recenterTrigger;
  final String driverTitle;
  final String targetTitle;
  final LocationPoint? driverPoint;
  final double? driverHeadingDegrees;
  final LocationPoint? targetPoint;
  final List<GoogleDriverJourneyStop> stops;
  final List<LocationPoint> routeGeometry;

  @override
  State<GoogleDriverJourneyMap> createState() => _GoogleDriverJourneyMapState();
}

class _GoogleDriverJourneyMapState extends State<GoogleDriverJourneyMap> {
  GoogleMapController? _controller;

  @override
  void didUpdateWidget(covariant GoogleDriverJourneyMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.recenterTrigger != widget.recenterTrigger ||
        !_samePoint(oldWidget.driverPoint, widget.driverPoint) ||
        !_samePoint(oldWidget.targetPoint, widget.targetPoint) ||
        !_sameStops(oldWidget.stops, widget.stops) ||
        !_samePoints(oldWidget.routeGeometry, widget.routeGeometry)) {
      unawaited(_recenter());
    }
  }

  bool _samePoint(LocationPoint? first, LocationPoint? second) =>
      first?.latitude == second?.latitude &&
      first?.longitude == second?.longitude;

  bool _sameStops(
    List<GoogleDriverJourneyStop> first,
    List<GoogleDriverJourneyStop> second,
  ) {
    if (first.length != second.length) return false;
    for (var index = 0; index < first.length; index++) {
      if (first[index].title != second[index].title ||
          !_samePoint(first[index].point, second[index].point)) {
        return false;
      }
    }
    return true;
  }

  bool _samePoints(List<LocationPoint> first, List<LocationPoint> second) {
    if (first.length != second.length) return false;
    for (var index = 0; index < first.length; index++) {
      if (!_samePoint(first[index], second[index])) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _controller?.dispose();
    _controller = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final markers = <Marker>{
      if (widget.driverPoint case final point?)
        Marker(
          markerId: const MarkerId('driver'),
          position: LatLng(point.latitude, point.longitude),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            BitmapDescriptor.hueViolet,
          ),
          rotation: widget.driverHeadingDegrees ?? 0,
          flat: true,
          anchor: const Offset(0.5, 0.5),
          zIndexInt: 10,
          infoWindow: InfoWindow(title: widget.driverTitle),
        ),
      if (widget.targetPoint case final point?)
        Marker(
          markerId: MarkerId(widget.active ? 'destination' : 'pickup'),
          position: LatLng(point.latitude, point.longitude),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            widget.active ? BitmapDescriptor.hueCyan : BitmapDescriptor.hueRose,
          ),
          infoWindow: InfoWindow(title: widget.targetTitle),
        ),
      for (var index = 0; index < widget.stops.length; index++)
        Marker(
          markerId: MarkerId('stop-$index'),
          position: LatLng(
            widget.stops[index].point.latitude,
            widget.stops[index].point.longitude,
          ),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            BitmapDescriptor.hueOrange,
          ),
          infoWindow: InfoWindow(title: widget.stops[index].title),
        ),
    };
    final polylines = <Polyline>{
      if (widget.routeGeometry.length >= 2)
        Polyline(
          polylineId: const PolylineId('journey-route'),
          points: [
            for (final point in widget.routeGeometry)
              LatLng(point.latitude, point.longitude),
          ],
          color: Theme.of(context).colorScheme.primary,
          width: 5,
        ),
    };
    final initial = widget.driverPoint ??
        widget.targetPoint ??
        LocationPoint(latitude: 31.9539, longitude: 35.9106);

    return GoogleMap(
      key: const ValueKey('driver-journey-google-map'),
      initialCameraPosition: CameraPosition(
        target: LatLng(initial.latitude, initial.longitude),
        zoom: widget.driverPoint != null || widget.targetPoint != null
            ? 14.5
            : 12,
      ),
      markers: markers,
      polylines: polylines,
      myLocationEnabled: widget.myLocationEnabled,
      myLocationButtonEnabled: false,
      compassEnabled: false,
      mapToolbarEnabled: false,
      zoomControlsEnabled: false,
      onMapCreated: (controller) {
        if (!mounted) {
          controller.dispose();
          return;
        }
        _controller?.dispose();
        _controller = controller;
        unawaited(_recenter());
      },
    );
  }

  Future<void> _recenter() async {
    final controller = _controller;
    if (controller == null) return;
    final points = <LocationPoint>[
      if (widget.driverPoint case final point?) point,
      if (widget.targetPoint case final point?) point,
      for (final stop in widget.stops) stop.point,
    ];
    if (points.isEmpty) return;
    try {
      if (points.length == 1) {
        final point = points.single;
        await controller.animateCamera(CameraUpdate.newLatLngZoom(
          LatLng(point.latitude, point.longitude),
          15,
        ));
        return;
      }
      var minLat = points.first.latitude;
      var maxLat = points.first.latitude;
      var minLng = points.first.longitude;
      var maxLng = points.first.longitude;
      for (final point in points.skip(1)) {
        if (point.latitude < minLat) minLat = point.latitude;
        if (point.latitude > maxLat) maxLat = point.latitude;
        if (point.longitude < minLng) minLng = point.longitude;
        if (point.longitude > maxLng) maxLng = point.longitude;
      }
      if (minLat == maxLat && minLng == maxLng) {
        await controller.animateCamera(
          CameraUpdate.newLatLngZoom(LatLng(minLat, minLng), 15),
        );
        return;
      }
      await controller.animateCamera(CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat, minLng),
          northeast: LatLng(maxLat, maxLng),
        ),
        64,
      ));
    } on Object {
      // A disposed map or unavailable platform must not surface an async error.
    }
  }
}
