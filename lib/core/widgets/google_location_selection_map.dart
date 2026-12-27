import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:ridex/app/theme/ridex_theme.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/place_selection_state.dart';
import 'package:ridex/core/services/diagnostics/app_error_reporter.dart';
import 'package:ridex/core/services/maps/ride_map_service.dart';
import 'package:ridex/core/widgets/heritage_map_markers.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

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
    this.stops = const [],
    this.selectOnCameraIdle = false,
    this.onCameraDragStart,
    this.onCameraDragEnd,
    this.routeColor,
    this.interactive = true,
    this.mapPadding = EdgeInsets.zero,
  });

  final LocationEndpoint activeEndpoint;
  final RideLocation? pickup;
  final RideLocation? destination;
  final LocationPoint? currentLocation;
  final List<RideLocation> stops;
  final List<LocationPoint> routeGeometry;
  final ValueChanged<LocationPoint> onPointSelected;
  final AppErrorReporter errorReporter;
  final bool selectOnCameraIdle;
  final VoidCallback? onCameraDragStart;
  final VoidCallback? onCameraDragEnd;
  final Color? routeColor;
  final bool interactive;
  final EdgeInsets mapPadding;

  @override
  State<GoogleLocationSelectionMap> createState() =>
      _GoogleLocationSelectionMapState();
}

class _GoogleLocationSelectionMapState
    extends State<GoogleLocationSelectionMap> {
  GoogleMapController? _controller;
  bool _isProgrammaticMove = false;
  bool _userDragging = false;
  LocationPoint? _lastCameraPoint;
  Timer? _programmaticMoveResetTimer;
  HeritageMapMarkerBundle? _markerBundle;
  double? _loadedDpr;
  bool? _loadedIsDark;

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

  LocationPoint? get _activePoint =>
      widget.activeEndpoint == LocationEndpoint.pickup
          ? widget.pickup?.point
          : widget.destination?.point;

  static bool _isNear(LocationPoint a, LocationPoint? b) {
    if (b == null) return false;
    return (a.latitude - b.latitude).abs() < 0.00001 &&
        (a.longitude - b.longitude).abs() < 0.00001;
  }

  List<LocationPoint> get _cameraFitPoints => [
        ...widget.routeGeometry,
        if (widget.pickup != null) widget.pickup!.point,
        for (final stop in widget.stops) stop.point,
        if (widget.destination != null) widget.destination!.point,
      ];

  @override
  void didUpdateWidget(GoogleLocationSelectionMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldPoint = oldWidget.activeEndpoint == LocationEndpoint.pickup
        ? oldWidget.pickup?.point
        : oldWidget.destination?.point;
    final stopsChanged = !listEquals(
      [for (final stop in oldWidget.stops) stop.point],
      [for (final stop in widget.stops) stop.point],
    );
    if (!widget.selectOnCameraIdle &&
        ((!listEquals(oldWidget.routeGeometry, widget.routeGeometry) &&
                widget.routeGeometry.length >= 2) ||
            (stopsChanged && _cameraFitPoints.length >= 2))) {
      _scheduleRouteFit();
    } else if (_activePoint != null && oldPoint != _activePoint) {
      if (widget.selectOnCameraIdle &&
          _isNear(_activePoint!, _lastCameraPoint)) {
        return;
      }
      _moveTo(_activePoint!);
    } else if (_activePoint == null &&
        (widget.selectOnCameraIdle || widget.routeGeometry.isEmpty) &&
        widget.currentLocation != null &&
        oldWidget.currentLocation != widget.currentLocation) {
      _moveTo(widget.currentLocation!);
    }
  }

  @override
  void dispose() {
    _programmaticMoveResetTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = HeritageHomePalette.of(context);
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
      style: isDark ? kHeritageMidnightMapStyle : null,
      padding: widget.mapPadding,
      markers: _markers,
      circles: _circles,
      polylines: buildRoutePolylines(
        geometry: widget.routeGeometry,
        routeColor: widget.routeColor ?? palette.iris,
        haloColor: context.rideXTheme.mapRouteHalo,
      ),
      onTap: widget.interactive
          ? (position) {
              final point = LocationPoint(
                latitude: position.latitude,
                longitude: position.longitude,
              );
              if (widget.selectOnCameraIdle) {
                _moveTo(point);
              }
              widget.onPointSelected(point);
            }
          : null,
      onCameraMoveStarted: widget.selectOnCameraIdle
          ? () {
              if (!_isProgrammaticMove) {
                _userDragging = true;
                widget.onCameraDragStart?.call();
              }
            }
          : null,
      onCameraMove: widget.selectOnCameraIdle
          ? (position) {
              _lastCameraPoint = LocationPoint(
                latitude: position.target.latitude,
                longitude: position.target.longitude,
              );
            }
          : null,
      onCameraIdle: widget.selectOnCameraIdle
          ? () {
              if (_isProgrammaticMove) {
                _programmaticMoveResetTimer?.cancel();
                _isProgrammaticMove = false;
                return;
              }
              if (_userDragging && _lastCameraPoint != null) {
                final point = _lastCameraPoint!;
                _userDragging = false;
                widget.onCameraDragEnd?.call();
                widget.onPointSelected(point);
              }
            }
          : null,
      gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
        Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
      },
      onMapCreated: (controller) {
        if (_controller != null) {
          controller.dispose();
          return;
        }
        _controller = controller;
        if (widget.selectOnCameraIdle) {
          // initialCameraPosition is already centered on initialPoint;
          // avoid a zero-distance animateCamera that may not fire onCameraIdle.
          _lastCameraPoint = initialPoint;
        } else if (widget.routeGeometry.length >= 2 ||
            (widget.stops.isNotEmpty && _cameraFitPoints.length >= 2)) {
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
    final bundle = _markerBundle;
    if (pickup != null &&
        !(widget.selectOnCameraIdle &&
            widget.activeEndpoint == LocationEndpoint.pickup)) {
      markers.add(_endpointMarker(
        id: 'pickup',
        location: pickup,
        active: widget.activeEndpoint == LocationEndpoint.pickup,
        icon: bundle?.pickupPin ?? BitmapDescriptor.defaultMarker,
      ));
    }
    for (var i = 0; i < widget.stops.length; i++) {
      final stop = widget.stops[i];
      markers.add(
        Marker(
          markerId: MarkerId('stop_${i + 1}'),
          position: LatLng(stop.point.latitude, stop.point.longitude),
          icon: bundle?.stopPin(i + 1) ??
              BitmapDescriptor.defaultMarkerWithHue(
                BitmapDescriptor.hueViolet,
              ),
          anchor:
              bundle != null ? const Offset(0.5, 0.5) : const Offset(0.5, 1.0),
          infoWindow: InfoWindow(title: '${i + 1}. ${stop.label}'),
        ),
      );
    }
    if (destination != null &&
        !(widget.selectOnCameraIdle &&
            widget.activeEndpoint == LocationEndpoint.destination)) {
      markers.add(_endpointMarker(
        id: 'destination',
        location: destination,
        active: widget.activeEndpoint == LocationEndpoint.destination,
        icon: bundle?.destinationPin ?? BitmapDescriptor.defaultMarker,
      ));
    }
    return markers;
  }

  Marker _endpointMarker({
    required String id,
    required RideLocation location,
    required bool active,
    required BitmapDescriptor icon,
  }) {
    final draggable = widget.interactive && active;
    return Marker(
      markerId: MarkerId(id),
      position: _latLng(location.point),
      draggable: draggable,
      icon: icon,
      anchor: const Offset(0.5, 1.0),
      infoWindow: InfoWindow(title: location.label),
      onDragEnd: draggable
          ? (position) => widget.onPointSelected(
                LocationPoint(
                  latitude: position.latitude,
                  longitude: position.longitude,
                ),
              )
          : null,
    );
  }

  void _markProgrammaticMove() {
    _isProgrammaticMove = true;
    _programmaticMoveResetTimer?.cancel();
    _programmaticMoveResetTimer = Timer(const Duration(milliseconds: 900), () {
      _isProgrammaticMove = false;
    });
  }

  Future<void> _moveTo(LocationPoint point) async {
    final controller = _controller;
    if (controller == null) return;
    if (widget.selectOnCameraIdle && _isNear(point, _lastCameraPoint)) return;
    await runMapCameraOperation(
      operation: 'moving the location-selection map camera',
      errorReporter: widget.errorReporter,
      action: () async {
        _markProgrammaticMove();
        try {
          await controller.animateCamera(
            CameraUpdate.newCameraPosition(
              CameraPosition(target: _latLng(point), zoom: 16),
            ),
          );
          _lastCameraPoint = point;
        } catch (_) {
          _programmaticMoveResetTimer?.cancel();
          _isProgrammaticMove = false;
          rethrow;
        }
      },
    );
  }

  void _scheduleRouteFit() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fitRoute();
    });
  }

  Future<void> _fitRoute() async {
    final bounds = routeBounds(_cameraFitPoints);
    final controller = _controller;
    if (bounds == null || controller == null) return;
    await runMapCameraOperation(
      operation: 'fitting the route on the map',
      errorReporter: widget.errorReporter,
      action: () async {
        _isProgrammaticMove = true;
        try {
          await controller.animateCamera(
            CameraUpdate.newLatLngBounds(bounds, 44),
          );
        } catch (_) {
          _isProgrammaticMove = false;
          rethrow;
        }
      },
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
