import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/rider_trip_location.dart';
import 'package:ridex/core/widgets/heritage_map_markers.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

/// Displays only a canonical Trip/Driver-verified location supplied by D04.
/// Authorization is owned by the parent lifecycle and location adapters;
/// this map never reads a raw Realtime payload or retains a stale marker.
class GoogleCanonicalDriverMap extends StatefulWidget {
  const GoogleCanonicalDriverMap({
    super.key,
    required this.location,
    this.maximumAge = const Duration(seconds: 60),
    this.clock = DateTime.now,
    this.pickupPoint,
    this.destinationPoint,
    this.stopPoints = const [],
    this.stopNumbers,
    this.routeGeometry = const [],
    this.recenterTrigger = 0,
    this.mapPadding = EdgeInsets.zero,
  });

  final RiderTripLocation location;
  final Duration maximumAge;
  final DateTime Function() clock;
  final LocationPoint? pickupPoint;
  final LocationPoint? destinationPoint;
  final List<LocationPoint> stopPoints;
  final List<int>? stopNumbers;
  final List<LocationPoint> routeGeometry;
  final int recenterTrigger;
  final EdgeInsets mapPadding;

  @override
  State<GoogleCanonicalDriverMap> createState() =>
      _GoogleCanonicalDriverMapState();
}

class _GoogleCanonicalDriverMapState extends State<GoogleCanonicalDriverMap> {
  GoogleMapController? _controller;
  Timer? _expiryTimer;
  Timer? _programmaticMoveResetTimer;
  int _cameraGeneration = 0;
  bool _followCamera = true;
  bool _programmaticCameraMove = false;
  HeritageMapMarkerBundle? _markerBundle;
  double? _loadedDpr;
  bool? _loadedIsDark;

  @override
  void initState() {
    super.initState();
    _scheduleExpiry();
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
  void didUpdateWidget(covariant GoogleCanonicalDriverMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.location.tripId != widget.location.tripId ||
        oldWidget.location.driverId != widget.location.driverId) {
      // The new Trip/Driver must never reuse a camera from an old identity.
      _cameraGeneration++;
      _followCamera = true;
      _programmaticCameraMove = false;
      _programmaticMoveResetTimer?.cancel();
      final previous = _controller;
      _controller = null;
      previous?.dispose();
    } else if (oldWidget.recenterTrigger != widget.recenterTrigger) {
      _followCamera = true;
      unawaited(_fitCameraToBounds());
    } else if (oldWidget.location.sequence != widget.location.sequence) {
      if (_followCamera) {
        unawaited(_moveCamera());
      }
    }
    _scheduleExpiry();
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    _programmaticMoveResetTimer?.cancel();
    _cameraGeneration++;
    _controller?.dispose();
    super.dispose();
  }

  static const Duration _maxFutureClockSkew = Duration(seconds: 10);

  bool get _fresh {
    final age =
        widget.clock().toUtc().difference(widget.location.recordedAt.toUtc());
    return age >= -_maxFutureClockSkew && age <= widget.maximumAge;
  }

  void _scheduleExpiry() {
    _expiryTimer?.cancel();
    final recordedUtc = widget.location.recordedAt.toUtc();
    final delay = recordedUtc
        .add(widget.maximumAge)
        .add(const Duration(milliseconds: 1))
        .difference(widget.clock().toUtc());
    _expiryTimer = Timer(
      delay.isNegative ? Duration.zero : delay,
      () {
        if (!mounted) return;
        setState(() {});
      },
    );
  }

  void _beginProgrammaticCameraMove() {
    _programmaticCameraMove = true;
    _programmaticMoveResetTimer?.cancel();
    _programmaticMoveResetTimer = Timer(const Duration(milliseconds: 900), () {
      _programmaticCameraMove = false;
    });
  }

  Future<void> _moveCamera() async {
    final camera = _controller;
    if (camera == null || !_fresh || !_followCamera) return;
    final generation = ++_cameraGeneration;
    final point = widget.location.point;
    try {
      if (!mounted || generation != _cameraGeneration || !_fresh) return;
      _beginProgrammaticCameraMove();
      await camera.animateCamera(CameraUpdate.newLatLng(
        LatLng(point.latitude, point.longitude),
      ));
    } on Object {
      // A removed map or unavailable platform cannot leak location details.
      _programmaticCameraMove = false;
    }
  }

  Future<void> _fitCameraToBounds() async {
    final camera = _controller;
    if (camera == null) return;
    final generation = ++_cameraGeneration;
    final points = <LocationPoint>[
      if (_fresh) widget.location.point,
      if (widget.pickupPoint != null) widget.pickupPoint!,
      if (widget.destinationPoint != null) widget.destinationPoint!,
      ...widget.stopPoints,
      ...widget.routeGeometry,
    ];
    if (points.isEmpty) return;
    try {
      if (!mounted || generation != _cameraGeneration) return;
      _beginProgrammaticCameraMove();
      if (points.length == 1) {
        final point = points.first;
        await camera.animateCamera(CameraUpdate.newLatLngZoom(
          LatLng(point.latitude, point.longitude),
          15,
        ));
        return;
      }

      var minLat = points.first.latitude;
      var maxLat = points.first.latitude;
      var minLng = points.first.longitude;
      var maxLng = points.first.longitude;
      for (final pt in points.skip(1)) {
        minLat = math.min(minLat, pt.latitude);
        maxLat = math.max(maxLat, pt.latitude);
        minLng = math.min(minLng, pt.longitude);
        maxLng = math.max(maxLng, pt.longitude);
      }

      if ((maxLat - minLat).abs() < 1e-6 && (maxLng - minLng).abs() < 1e-6) {
        await camera.animateCamera(CameraUpdate.newLatLngZoom(
          LatLng(minLat, minLng),
          15,
        ));
        return;
      }

      final bounds = LatLngBounds(
        southwest: LatLng(minLat, minLng),
        northeast: LatLng(maxLat, maxLng),
      );
      await camera.animateCamera(CameraUpdate.newLatLngBounds(bounds, 64));
    } on Object {
      // A removed map or unavailable platform cannot leak location details.
      _programmaticCameraMove = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isFresh = _fresh;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = HeritageHomePalette.of(context);
    if (!isFresh) {
      return ColoredBox(
        color: palette.bg,
        child: Center(
          child: Container(
            key: const ValueKey('canonical-driver-location-unavailable'),
            margin: const EdgeInsets.symmetric(horizontal: 20),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: palette.line),
            ),
            child: Text(
              'Waiting for a fresh verified Driver location.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.secondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      );
    }

    final point = widget.location.point;
    final target = LatLng(point.latitude, point.longitude);
    final bundle = _markerBundle;

    final markers = <Marker>{
      Marker(
        markerId: const MarkerId('canonical-verified-driver'),
        position: LatLng(point.latitude, point.longitude),
        icon: bundle?.driverCar ?? BitmapDescriptor.defaultMarker,
        rotation: widget.location.headingDegrees ?? 0.0,
        flat: true,
        anchor: const Offset(0.5, 0.5),
        zIndexInt: 10,
        infoWindow: const InfoWindow(title: 'Verified Driver location'),
      ),
      if (widget.pickupPoint != null)
        Marker(
          markerId: const MarkerId('canonical-pickup'),
          position: LatLng(
            widget.pickupPoint!.latitude,
            widget.pickupPoint!.longitude,
          ),
          icon: bundle?.pickupPin ?? BitmapDescriptor.defaultMarker,
          anchor: const Offset(0.5, 1.0),
          zIndexInt: 5,
          infoWindow: const InfoWindow(title: 'Pickup'),
        ),
      if (widget.destinationPoint != null)
        Marker(
          markerId: const MarkerId('canonical-destination'),
          position: LatLng(
            widget.destinationPoint!.latitude,
            widget.destinationPoint!.longitude,
          ),
          icon: bundle?.destinationPin ?? BitmapDescriptor.defaultMarker,
          anchor: const Offset(0.5, 1.0),
          zIndexInt: 6,
          infoWindow: const InfoWindow(title: 'Destination'),
        ),
      for (var i = 0; i < widget.stopPoints.length; i++)
        () {
          final stopNumber =
              (widget.stopNumbers != null && i < widget.stopNumbers!.length)
                  ? widget.stopNumbers![i]
                  : (i + 1);
          return Marker(
            markerId: MarkerId('canonical-stop-$stopNumber'),
            position: LatLng(
              widget.stopPoints[i].latitude,
              widget.stopPoints[i].longitude,
            ),
            icon: bundle?.stopPin(stopNumber) ?? BitmapDescriptor.defaultMarker,
            anchor: const Offset(0.5, 0.5),
            zIndexInt: 4,
            infoWindow: InfoWindow(title: 'Stop $stopNumber'),
          );
        }(),
    };

    final polylines = buildHeritageRoutePolylines(
      geometry: widget.routeGeometry,
      routeColor: palette.iris,
      polylineIdPrefix: 'canonical-live-route',
    );

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        _followCamera = false;
        _programmaticCameraMove = false;
        _programmaticMoveResetTimer?.cancel();
      },
      child: GoogleMap(
        key: ValueKey(
          'canonical-driver-map-${widget.location.tripId}-${widget.location.driverId}',
        ),
        initialCameraPosition: CameraPosition(target: target, zoom: 15),
        style: isDark ? kHeritageMidnightMapStyle : null,
        padding: widget.mapPadding,
        gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
          Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
        },
        markers: markers,
        polylines: polylines,
        onCameraMoveStarted: () {
          if (!_programmaticCameraMove && _followCamera) {
            _followCamera = false;
          }
        },
        onCameraIdle: () {
          if (_programmaticCameraMove) {
            _programmaticMoveResetTimer?.cancel();
            _programmaticCameraMove = false;
          }
        },
        onMapCreated: (controller) {
          if (!mounted || _controller != null) {
            controller.dispose();
            return;
          }
          _controller = controller;
          unawaited(_fitCameraToBounds());
        },
        myLocationEnabled: false,
        myLocationButtonEnabled: false,
        compassEnabled: false,
        mapToolbarEnabled: false,
        zoomControlsEnabled: false,
      ),
    );
  }
}
