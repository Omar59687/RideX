import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:ridex/core/models/location_point.dart';

@immutable
class GoogleDriverJourneyStop {
  const GoogleDriverJourneyStop({required this.point, required this.label});

  final LocationPoint point;
  final String label;
}

/// Google Maps adapter for the Driver's canonical Trip journey presentation.
/// Feature screens pass verified points and labels without importing the SDK.
class GoogleDriverTripJourneyMap extends StatefulWidget {
  const GoogleDriverTripJourneyMap({
    super.key,
    required this.tripId,
    required this.active,
    required this.driverPoint,
    required this.headingDegrees,
    required this.targetPoint,
    required this.targetLabel,
    required this.stops,
    required this.routeGeometry,
    required this.routeColor,
    required this.myLocationEnabled,
    required this.recenterTrigger,
    this.driverLabel = 'Your location',
  });

  final String tripId;
  final bool active;
  final LocationPoint? driverPoint;
  final double? headingDegrees;
  final LocationPoint? targetPoint;
  final String targetLabel;
  final List<GoogleDriverJourneyStop> stops;
  final List<LocationPoint> routeGeometry;
  final Color routeColor;
  final bool myLocationEnabled;
  final int recenterTrigger;
  final String driverLabel;

  @override
  State<GoogleDriverTripJourneyMap> createState() =>
      _GoogleDriverTripJourneyMapState();
}

class _GoogleDriverTripJourneyMapState
    extends State<GoogleDriverTripJourneyMap> {
  GoogleMapController? _controller;

  @override
  void didUpdateWidget(covariant GoogleDriverTripJourneyMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tripId != widget.tripId) {
      final previous = _controller;
      _controller = null;
      previous?.dispose();
    } else if (oldWidget.recenterTrigger != widget.recenterTrigger) {
      unawaited(_fitCameraToJourney());
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _fitCameraToJourney() async {
    final controller = _controller;
    if (controller == null) return;
    final points = <LocationPoint>[
      if (widget.driverPoint != null) widget.driverPoint!,
      if (widget.targetPoint != null) widget.targetPoint!,
      for (final stop in widget.stops) stop.point,
    ];
    if (points.isEmpty) return;
    try {
      if (points.length == 1) {
        final point = points.first;
        await controller.animateCamera(CameraUpdate.newLatLngZoom(
          LatLng(point.latitude, point.longitude),
          15,
        ));
        return;
      }
      var minLat = points.first.latitude;
      var maxLat = minLat;
      var minLng = points.first.longitude;
      var maxLng = minLng;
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
      // Ignore camera errors if the map is disposed or unavailable.
    }
  }

  @override
  Widget build(BuildContext context) {
    final driverPoint = widget.driverPoint;
    final targetPoint = widget.targetPoint;
    final markers = <Marker>{
      if (driverPoint != null)
        Marker(
          markerId: const MarkerId('driver'),
          position: LatLng(driverPoint.latitude, driverPoint.longitude),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            BitmapDescriptor.hueViolet,
          ),
          rotation: widget.headingDegrees ?? 0.0,
          flat: true,
          anchor: const Offset(0.5, 0.5),
          zIndexInt: 10,
          infoWindow: InfoWindow(title: widget.driverLabel),
        ),
      if (targetPoint != null)
        Marker(
          markerId: MarkerId(widget.active ? 'destination' : 'pickup'),
          position: LatLng(targetPoint.latitude, targetPoint.longitude),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            widget.active ? BitmapDescriptor.hueCyan : BitmapDescriptor.hueRose,
          ),
          infoWindow: InfoWindow(title: widget.targetLabel),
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
          infoWindow: InfoWindow(title: widget.stops[index].label),
        ),
    };
    final polylines = widget.routeGeometry.length >= 2
        ? <Polyline>{
            Polyline(
              polylineId: const PolylineId('journey-route'),
              points: [
                for (final point in widget.routeGeometry)
                  LatLng(point.latitude, point.longitude),
              ],
              color: widget.routeColor,
              width: 5,
            ),
          }
        : const <Polyline>{};
    final initial = driverPoint ??
        targetPoint ??
        LocationPoint(latitude: 31.9539, longitude: 35.9106);

    return GoogleMap(
      key: ValueKey('driver-journey-google-map-${widget.tripId}'),
      initialCameraPosition: CameraPosition(
        target: LatLng(initial.latitude, initial.longitude),
        zoom: driverPoint != null || targetPoint != null ? 14.5 : 12,
      ),
      gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
        Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
      },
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
        unawaited(_fitCameraToJourney());
      },
    );
  }
}
