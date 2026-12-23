import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:ridex/app/theme/ridex_theme.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/place_selection_state.dart';
import 'package:ridex/core/services/diagnostics/app_error_reporter.dart';
import 'package:ridex/core/services/maps/ride_map_service.dart';

class GoogleLocationSelectionMap extends StatefulWidget {
  const GoogleLocationSelectionMap({
    super.key,
    required this.activeEndpoint,
    required this.pickup,
    required this.destination,
    required this.currentLocation,
    required this.routeGeometry,
    required this.onPointSelected,
    required this.errorReporter,
  });

  final LocationEndpoint activeEndpoint;
  final RideLocation? pickup;
  final RideLocation? destination;
  final LocationPoint? currentLocation;
  final List<LocationPoint> routeGeometry;
  final ValueChanged<LocationPoint> onPointSelected;
  final AppErrorReporter errorReporter;

  @override
  State<GoogleLocationSelectionMap> createState() =>
      _GoogleLocationSelectionMapState();
}

class _GoogleLocationSelectionMapState
    extends State<GoogleLocationSelectionMap> {
  GoogleMapController? _controller;

  LocationPoint? get _activePoint =>
      widget.activeEndpoint == LocationEndpoint.pickup
          ? widget.pickup?.point
          : widget.destination?.point;

  @override
  void didUpdateWidget(GoogleLocationSelectionMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldPoint = oldWidget.activeEndpoint == LocationEndpoint.pickup
        ? oldWidget.pickup?.point
        : oldWidget.destination?.point;
    if (!listEquals(oldWidget.routeGeometry, widget.routeGeometry) &&
        widget.routeGeometry.length >= 2) {
      _scheduleRouteFit();
    } else if (_activePoint != null && oldPoint != _activePoint) {
      _moveTo(_activePoint!);
    } else if (_activePoint == null &&
        widget.routeGeometry.isEmpty &&
        widget.currentLocation != null &&
        oldWidget.currentLocation != widget.currentLocation) {
      _moveTo(widget.currentLocation!);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final initialPoint = _activePoint ?? widget.currentLocation;
    final initialTarget = initialPoint == null
        ? const LatLng(31.9539, 35.9106)
        : _latLng(initialPoint);
    return GoogleMap(
      key: const ValueKey('ridex-location-selection-google-map'),
      initialCameraPosition: CameraPosition(
        target: initialTarget,
        zoom: initialPoint == null ? 8 : 16,
      ),
      markers: _markers,
      circles: _circles,
      polylines: buildRoutePolylines(
        geometry: widget.routeGeometry,
        routeColor: context.rideXTheme.routeLive,
        haloColor: context.rideXTheme.mapRouteHalo,
      ),
      onTap: (position) => widget.onPointSelected(
        LocationPoint(
          latitude: position.latitude,
          longitude: position.longitude,
        ),
      ),
      onMapCreated: (controller) {
        if (_controller != null) {
          controller.dispose();
          return;
        }
        _controller = controller;
        if (widget.routeGeometry.length >= 2) {
          _scheduleRouteFit();
        } else if (_activePoint != null) {
          _moveTo(_activePoint!);
        } else if (widget.currentLocation != null) {
          _moveTo(widget.currentLocation!);
        }
      },
      myLocationButtonEnabled: false,
      myLocationEnabled: false,
      compassEnabled: false,
      mapToolbarEnabled: false,
      zoomControlsEnabled: false,
    );
  }

  Set<Circle> get _circles {
    final current = widget.currentLocation;
    if (current == null) return const {};
    final center = _latLng(current);
    return {
      Circle(
        circleId: const CircleId('current-location-halo'),
        center: center,
        radius: 36,
        fillColor: const Color(0x292563EB),
        strokeWidth: 0,
        zIndex: 1,
      ),
      Circle(
        circleId: const CircleId('current-location-dot'),
        center: center,
        radius: 9,
        fillColor: const Color(0xFF2563EB),
        strokeColor: Colors.white,
        strokeWidth: 3,
        zIndex: 2,
      ),
    };
  }

  Set<Marker> get _markers {
    final markers = <Marker>{};
    final pickup = widget.pickup;
    final destination = widget.destination;
    if (pickup != null) {
      markers.add(_endpointMarker(
        id: 'pickup',
        location: pickup,
        active: widget.activeEndpoint == LocationEndpoint.pickup,
        hue: BitmapDescriptor.hueRose,
      ));
    }
    if (destination != null) {
      markers.add(_endpointMarker(
        id: 'destination',
        location: destination,
        active: widget.activeEndpoint == LocationEndpoint.destination,
        hue: BitmapDescriptor.hueViolet,
      ));
    }
    return markers;
  }

  Marker _endpointMarker({
    required String id,
    required RideLocation location,
    required bool active,
    required double hue,
  }) {
    return Marker(
      markerId: MarkerId(id),
      position: _latLng(location.point),
      draggable: active,
      icon: BitmapDescriptor.defaultMarkerWithHue(hue),
      infoWindow: InfoWindow(title: location.label),
      onDragEnd: active
          ? (position) => widget.onPointSelected(
                LocationPoint(
                  latitude: position.latitude,
                  longitude: position.longitude,
                ),
              )
          : null,
    );
  }

  Future<void> _moveTo(LocationPoint point) async {
    final controller = _controller;
    if (controller == null) return;
    await runMapCameraOperation(
      operation: 'moving the location-selection map camera',
      errorReporter: widget.errorReporter,
      action: () => controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(target: _latLng(point), zoom: 16),
        ),
      ),
    );
  }

  void _scheduleRouteFit() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fitRoute();
    });
  }

  Future<void> _fitRoute() async {
    final bounds = routeBounds(widget.routeGeometry);
    final controller = _controller;
    if (bounds == null || controller == null) return;
    await runMapCameraOperation(
      operation: 'fitting the route on the map',
      errorReporter: widget.errorReporter,
      action: () => controller.animateCamera(
        CameraUpdate.newLatLngBounds(bounds, 44),
      ),
    );
  }

  static LatLng _latLng(LocationPoint point) =>
      LatLng(point.latitude, point.longitude);
}

Set<Polyline> buildRoutePolylines({
  required List<LocationPoint> geometry,
  required Color routeColor,
  required Color haloColor,
}) {
  if (geometry.length < 2) return const {};
  final points = [
    for (final point in geometry) LatLng(point.latitude, point.longitude),
  ];
  return {
    Polyline(
      polylineId: const PolylineId('route-halo'),
      points: points,
      color: haloColor,
      width: 10,
      zIndex: 1,
    ),
    Polyline(
      polylineId: const PolylineId('route-live'),
      points: points,
      color: routeColor,
      width: 6,
      zIndex: 2,
    ),
  };
}

LatLngBounds? routeBounds(List<LocationPoint> geometry) {
  if (geometry.length < 2) return null;
  var minLatitude = geometry.first.latitude;
  var maxLatitude = geometry.first.latitude;
  var minLongitude = geometry.first.longitude;
  var maxLongitude = geometry.first.longitude;
  for (final point in geometry.skip(1)) {
    minLatitude = point.latitude < minLatitude ? point.latitude : minLatitude;
    maxLatitude = point.latitude > maxLatitude ? point.latitude : maxLatitude;
    minLongitude =
        point.longitude < minLongitude ? point.longitude : minLongitude;
    maxLongitude =
        point.longitude > maxLongitude ? point.longitude : maxLongitude;
  }
  return LatLngBounds(
    southwest: LatLng(minLatitude, minLongitude),
    northeast: LatLng(maxLatitude, maxLongitude),
  );
}
