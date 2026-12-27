import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/widgets/heritage_map_markers.dart';

@immutable
class GoogleDriverJourneyStop {
  const GoogleDriverJourneyStop({
    required this.point,
    required this.label,
    this.sequence,
  });

  final LocationPoint point;
  final String label;

  /// Canonical 1-based stop sequence number from the backend trip contract.
  /// When omitted, falls back to the list index + 1 for backwards compatibility.
  final int? sequence;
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
    this.pickupLabel = 'Pickup',
    this.destinationLabel = 'Destination',
    this.mapPadding = EdgeInsets.zero,
    this.pickupPoint,
    this.destinationPoint,
    this.interactive = true,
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
  final String pickupLabel;
  final String destinationLabel;
  final EdgeInsets mapPadding;
  final LocationPoint? pickupPoint;
  final LocationPoint? destinationPoint;
  final bool interactive;

  @override
  State<GoogleDriverTripJourneyMap> createState() =>
      _GoogleDriverTripJourneyMapState();
}

class _GoogleDriverTripJourneyMapState
    extends State<GoogleDriverTripJourneyMap> {
  GoogleMapController? _controller;
  HeritageMapMarkerBundle? _markerBundle;
  double? _loadedDpr;
  bool? _loadedIsDark;
  bool _followCamera = true;
  bool _programmaticMove = false;
  Timer? _programmaticMoveTimer;
  bool _hasFittedForCurrentLeg = false;
  bool _hasFittedCurvedRoute = false;

  bool _sameStopSequences(
    List<GoogleDriverJourneyStop> a,
    List<GoogleDriverJourneyStop> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final seqA = a[i].sequence ?? (i + 1);
      final seqB = b[i].sequence ?? (i + 1);
      if (seqA != seqB) return false;
    }
    return true;
  }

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
  void didUpdateWidget(covariant GoogleDriverTripJourneyMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tripId != widget.tripId) {
      final previous = _controller;
      _controller = null;
      previous?.dispose();
      _followCamera = true;
      _programmaticMove = false;
      _programmaticMoveTimer?.cancel();
      _hasFittedForCurrentLeg = false;
      _hasFittedCurvedRoute = false;
    } else if (oldWidget.recenterTrigger != widget.recenterTrigger) {
      _followCamera = true;
      unawaited(_fitCameraToJourney(force: true));
    } else if (oldWidget.active != widget.active ||
        !_sameStopSequences(oldWidget.stops, widget.stops)) {
      _followCamera = true;
      _hasFittedForCurrentLeg = widget.routeGeometry.length >= 2;
      _hasFittedCurvedRoute = widget.routeGeometry.length > 2;
      unawaited(_fitCameraToJourney(force: true));
    } else if (!_hasFittedForCurrentLeg &&
        _followCamera &&
        widget.routeGeometry.length >= 2) {
      _hasFittedForCurrentLeg = true;
      _hasFittedCurvedRoute = widget.routeGeometry.length > 2;
      unawaited(_fitCameraToJourney());
    } else if (!_hasFittedCurvedRoute &&
        _followCamera &&
        widget.routeGeometry.length > 2) {
      _hasFittedForCurrentLeg = true;
      _hasFittedCurvedRoute = true;
      unawaited(_fitCameraToJourney());
    }
  }

  @override
  void dispose() {
    _programmaticMoveTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  void _beginProgrammaticMove() {
    _programmaticMove = true;
    _programmaticMoveTimer?.cancel();
    _programmaticMoveTimer = Timer(const Duration(milliseconds: 900), () {
      _programmaticMove = false;
    });
  }

  Future<void> _fitCameraToJourney({bool force = false}) async {
    final controller = _controller;
    if (controller == null) return;
    if (!force && !_followCamera) return;
    final points = <LocationPoint>[
      if (widget.driverPoint != null) widget.driverPoint!,
      if (widget.pickupPoint != null) widget.pickupPoint!,
      if (widget.destinationPoint != null) widget.destinationPoint!,
      if (widget.targetPoint != null) widget.targetPoint!,
      for (final stop in widget.stops) stop.point,
      ...widget.routeGeometry,
    ];
    if (points.isEmpty) return;
    _beginProgrammaticMove();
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
      if ((maxLat - minLat).abs() < 1e-6 && (maxLng - minLng).abs() < 1e-6) {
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
      _programmaticMoveTimer?.cancel();
      _programmaticMove = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final driverPoint = widget.driverPoint;
    final pickupPoint =
        widget.pickupPoint ?? (!widget.active ? widget.targetPoint : null);
    final destinationPoint =
        widget.destinationPoint ?? (widget.active ? widget.targetPoint : null);
    final bundle = _markerBundle;

    final markers = <Marker>{
      if (driverPoint != null)
        Marker(
          markerId: const MarkerId('driver'),
          position: LatLng(driverPoint.latitude, driverPoint.longitude),
          icon: bundle?.driverCar ?? BitmapDescriptor.defaultMarker,
          rotation: widget.headingDegrees ?? 0.0,
          flat: true,
          anchor: const Offset(0.5, 0.5),
          zIndexInt: 10,
          infoWindow: InfoWindow(title: widget.driverLabel),
        ),
      if (pickupPoint != null)
        Marker(
          markerId: const MarkerId('pickup'),
          position: LatLng(pickupPoint.latitude, pickupPoint.longitude),
          icon: bundle?.pickupPin ?? BitmapDescriptor.defaultMarker,
          anchor: const Offset(0.5, 1.0),
          zIndexInt: widget.active ? 5 : 8,
          infoWindow: InfoWindow(
            title: !widget.active ? widget.targetLabel : widget.pickupLabel,
          ),
        ),
      if (destinationPoint != null)
        Marker(
          markerId: const MarkerId('destination'),
          position:
              LatLng(destinationPoint.latitude, destinationPoint.longitude),
          icon: bundle?.destinationPin ?? BitmapDescriptor.defaultMarker,
          anchor: const Offset(0.5, 1.0),
          zIndexInt: widget.active ? 8 : 6,
          infoWindow: InfoWindow(
            title: widget.active ? widget.targetLabel : widget.destinationLabel,
          ),
        ),
      for (var index = 0; index < widget.stops.length; index++)
        Marker(
          markerId:
              MarkerId('stop-${widget.stops[index].sequence ?? (index + 1)}'),
          position: LatLng(
            widget.stops[index].point.latitude,
            widget.stops[index].point.longitude,
          ),
          icon: bundle?.stopPin(widget.stops[index].sequence ?? (index + 1)) ??
              BitmapDescriptor.defaultMarker,
          anchor: const Offset(0.5, 0.5),
          zIndexInt: 4,
          infoWindow: InfoWindow(title: widget.stops[index].label),
        ),
    };
    final polylines = buildHeritageRoutePolylines(
      geometry: widget.routeGeometry,
      routeColor: widget.routeColor,
      polylineIdPrefix: 'journey-route',
    );
    final initial = driverPoint ??
        (widget.active ? destinationPoint : pickupPoint) ??
        pickupPoint ??
        destinationPoint ??
        LocationPoint(latitude: 31.9539, longitude: 35.9106);

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: widget.interactive
          ? (_) {
              _followCamera = false;
              _programmaticMove = false;
              _programmaticMoveTimer?.cancel();
            }
          : null,
      child: GoogleMap(
        key: ValueKey('driver-journey-google-map-${widget.tripId}'),
        initialCameraPosition: CameraPosition(
          target: LatLng(initial.latitude, initial.longitude),
          zoom: driverPoint != null ||
                  pickupPoint != null ||
                  destinationPoint != null
              ? 14.5
              : 12,
        ),
        style: isDark ? kHeritageMidnightMapStyle : null,
        gestureRecognizers: widget.interactive
            ? <Factory<OneSequenceGestureRecognizer>>{
                Factory<OneSequenceGestureRecognizer>(
                  EagerGestureRecognizer.new,
                ),
              }
            : const {},
        scrollGesturesEnabled: widget.interactive,
        zoomGesturesEnabled: widget.interactive,
        tiltGesturesEnabled: widget.interactive,
        rotateGesturesEnabled: widget.interactive,
        markers: markers,
        polylines: polylines,
        padding: widget.mapPadding,
        myLocationEnabled: widget.myLocationEnabled,
        myLocationButtonEnabled: false,
        compassEnabled: false,
        mapToolbarEnabled: false,
        zoomControlsEnabled: false,
        onCameraMoveStarted: () {
          if (!_programmaticMove) {
            _followCamera = false;
          }
        },
        onCameraIdle: () {
          if (_programmaticMove) {
            _programmaticMoveTimer?.cancel();
            _programmaticMove = false;
          }
        },
        onMapCreated: (controller) {
          if (!mounted) {
            controller.dispose();
            return;
          }
          _controller?.dispose();
          _controller = controller;
          _followCamera = true;
          _hasFittedForCurrentLeg = widget.routeGeometry.length >= 2;
          _hasFittedCurvedRoute = widget.routeGeometry.length > 2;
          unawaited(_fitCameraToJourney(force: true));
        },
      ),
    );
  }
}
