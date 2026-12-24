import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/rider_trip_location.dart';
import 'package:ridex/core/widgets/google_maps_attribution.dart';

/// Canonical route locations and optional server-returned route geometry.
/// Coordinates passed here must already be authorized by the owning screen.
final class CanonicalTripMapWaypoint {
  const CanonicalTripMapWaypoint({
    required this.id,
    required this.title,
    required this.point,
    this.reached = false,
    this.isNext = false,
  });

  final String id;
  final String title;
  final LocationPoint point;
  final bool reached;
  final bool isNext;
}

/// Displays a verified Driver sample and canonical pickup, stops, destination.
/// A polyline is drawn only from a route service result; this widget never
/// fabricates geometry between endpoints.
class GoogleCanonicalDriverMap extends StatefulWidget {
  const GoogleCanonicalDriverMap({
    super.key,
    this.location,
    this.waypoints = const [],
    this.routeGeometry = const [],
    this.configured = true,
    this.maximumAge = const Duration(seconds: 45),
    this.clock = DateTime.now,
  });

  final RiderTripLocation? location;
  final List<CanonicalTripMapWaypoint> waypoints;
  final List<LocationPoint> routeGeometry;
  final bool configured;
  final Duration maximumAge;
  final DateTime Function() clock;

  @override
  State<GoogleCanonicalDriverMap> createState() =>
      _GoogleCanonicalDriverMapState();
}

class _GoogleCanonicalDriverMapState extends State<GoogleCanonicalDriverMap> {
  GoogleMapController? _controller;
  Timer? _expiryTimer;
  int _cameraGeneration = 0;

  @override
  void initState() {
    super.initState();
    _scheduleExpiry();
  }

  @override
  void didUpdateWidget(covariant GoogleCanonicalDriverMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldLocation = oldWidget.location;
    final location = widget.location;
    if (oldLocation?.tripId != location?.tripId ||
        oldLocation?.driverId != location?.driverId) {
      _cameraGeneration++;
      final previous = _controller;
      _controller = null;
      previous?.dispose();
    } else if (location != null &&
        oldLocation?.sequence != location.sequence &&
        _fresh) {
      unawaited(_moveCamera(location));
    } else if (_waypointsChanged(oldWidget.waypoints, widget.waypoints) ||
        _routeChanged(oldWidget.routeGeometry, widget.routeGeometry)) {
      unawaited(_fitRoute());
    }
    _scheduleExpiry();
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    _cameraGeneration++;
    _controller?.dispose();
    super.dispose();
  }

  bool get _fresh {
    final location = widget.location;
    if (location == null) return false;
    final age = widget.clock().toUtc().difference(location.recordedAt);
    return !age.isNegative && age <= widget.maximumAge;
  }

  void _scheduleExpiry() {
    _expiryTimer?.cancel();
    final location = widget.location;
    if (location == null) return;
    final delay = location.recordedAt
        .add(widget.maximumAge)
        .add(const Duration(milliseconds: 1))
        .difference(widget.clock().toUtc());
    _expiryTimer = Timer(delay.isNegative ? Duration.zero : delay, () {
      if (!mounted) return;
      setState(() {});
    });
  }

  bool _waypointsChanged(
    List<CanonicalTripMapWaypoint> previous,
    List<CanonicalTripMapWaypoint> next,
  ) {
    if (previous.length != next.length) return true;
    for (var index = 0; index < previous.length; index++) {
      final before = previous[index], after = next[index];
      if (before.id != after.id ||
          before.title != after.title ||
          before.point.latitude != after.point.latitude ||
          before.point.longitude != after.point.longitude) {
        return true;
      }
    }
    return false;
  }

  bool _routeChanged(List<LocationPoint> previous, List<LocationPoint> next) {
    if (identical(previous, next)) return false;
    if (previous.length != next.length) return true;
    for (var index = 0; index < previous.length; index++) {
      if (previous[index].latitude != next[index].latitude ||
          previous[index].longitude != next[index].longitude) {
        return true;
      }
    }
    return false;
  }

  Future<void> _moveCamera(RiderTripLocation location) async {
    final controller = _controller;
    if (controller == null || !mounted) return;
    try {
      await controller.animateCamera(CameraUpdate.newLatLng(
        LatLng(location.point.latitude, location.point.longitude),
      ));
    } on Object {
      // A disposed map or unavailable platform must not surface an async error.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.configured) {
      return SizedBox(
        height: 240,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Google Maps is unavailable. Trip locations remain listed below.',
              ),
              if (!_fresh)
                const Text(
                  'Driver location unavailable.',
                  key: ValueKey('canonical-driver-location-unavailable'),
                ),
            ],
          ),
        ),
      );
    }
    final location = _fresh ? widget.location : null;
    final target = _initialTarget(location);
    if (target == null) {
      if (widget.location != null) {
        return const Text(
          'Waiting for a fresh verified Driver location.',
          key: ValueKey('canonical-driver-location-unavailable'),
        );
      }
      return const SizedBox(
        height: 240,
        child: Center(child: Text('Waiting for canonical Trip locations.')),
      );
    }
    return SizedBox(
      height: 240,
      child: Stack(
        children: [
          Positioned.fill(
            child: GoogleMap(
              key: const ValueKey('canonical-trip-map'),
              initialCameraPosition: CameraPosition(
                target: LatLng(target.latitude, target.longitude),
                zoom: widget.waypoints.isEmpty ? 14 : 11,
              ),
              markers: _markers(location),
              polylines: widget.routeGeometry.length < 2
                  ? const {}
                  : {
                      Polyline(
                        polylineId: const PolylineId('canonical-server-route'),
                        points: [
                          for (final point in widget.routeGeometry)
                            LatLng(point.latitude, point.longitude),
                        ],
                        width: 5,
                        color: Theme.of(context).colorScheme.primary,
                        geodesic: false,
                      ),
                    },
              onMapCreated: (controller) {
                if (!mounted || _controller != null) {
                  controller.dispose();
                  return;
                }
                _controller = controller;
                unawaited(_fitRoute());
              },
              myLocationEnabled: false,
              myLocationButtonEnabled: false,
              compassEnabled: false,
              mapToolbarEnabled: false,
              zoomControlsEnabled: false,
            ),
          ),
          const Positioned(
            right: 6,
            bottom: 6,
            child: Material(
              color: Colors.white,
              child: Padding(
                padding: EdgeInsets.all(4),
                child: GoogleMapsAttribution(),
              ),
            ),
          ),
          if (widget.location != null && location == null)
            const Positioned(
              left: 8,
              top: 8,
              child: Chip(
                  key: ValueKey('canonical-driver-location-unavailable'),
                  label: Text('Waiting for a fresh verified Driver location')),
            ),
          if (widget.location == null)
            const Positioned(
              left: 8,
              top: 8,
              child: Chip(
                key: ValueKey('canonical-driver-location-unavailable'),
                label: Text('Driver location unavailable.'),
              ),
            ),
        ],
      ),
    );
  }

  LocationPoint? _initialTarget(RiderTripLocation? location) {
    if (widget.waypoints.isNotEmpty) return widget.waypoints.first.point;
    if (widget.routeGeometry.isNotEmpty) return widget.routeGeometry.first;
    if (location != null) return location.point;
    return null;
  }

  Set<Marker> _markers(RiderTripLocation? location) => {
        for (final waypoint in widget.waypoints)
          Marker(
            markerId: MarkerId('route-${waypoint.id}'),
            position: LatLng(waypoint.point.latitude, waypoint.point.longitude),
            icon: BitmapDescriptor.defaultMarkerWithHue(
              waypoint.isNext
                  ? BitmapDescriptor.hueAzure
                  : waypoint.reached
                      ? BitmapDescriptor.hueGreen
                      : BitmapDescriptor.hueRed,
            ),
            infoWindow: InfoWindow(
              title: waypoint.title,
              snippet: waypoint.isNext ? 'Next destination' : null,
            ),
          ),
        if (location != null)
          Marker(
            markerId: const MarkerId('canonical-verified-driver'),
            position: LatLng(location.point.latitude, location.point.longitude),
            infoWindow: const InfoWindow(title: 'Verified Driver location'),
          ),
      };

  Future<void> _fitRoute() async {
    final controller = _controller;
    if (controller == null || !mounted) return;
    final points = <LocationPoint>[
      ...widget.routeGeometry,
      if (widget.routeGeometry.isEmpty)
        for (final waypoint in widget.waypoints) waypoint.point,
    ];
    if (points.isEmpty) return;
    final generation = ++_cameraGeneration;
    try {
      if (points.length == 1) {
        await controller.animateCamera(CameraUpdate.newLatLng(
          LatLng(points.single.latitude, points.single.longitude),
        ));
        return;
      }
      final latitudes = points.map((point) => point.latitude).toList()..sort();
      final longitudes = points.map((point) => point.longitude).toList()
        ..sort();
      final southWest = LatLng(latitudes.first, longitudes.first);
      final northEast = LatLng(latitudes.last, longitudes.last);
      if (southWest == northEast) return;
      await controller.animateCamera(CameraUpdate.newLatLngBounds(
        LatLngBounds(southwest: southWest, northeast: northEast),
        40,
      ));
    } on Object {
      // A disposed map or unavailable platform must not surface an async error.
      if (!mounted || generation != _cameraGeneration) return;
    }
  }
}
