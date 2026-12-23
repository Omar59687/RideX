import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/rider_trip_location.dart';

/// Displays only a canonical Trip/Driver-verified location supplied by D04.
/// Authorization is owned by the parent lifecycle and location adapters;
/// this map never reads a raw Realtime payload or retains a stale marker.
class GoogleCanonicalDriverMap extends StatefulWidget {
  const GoogleCanonicalDriverMap({
    super.key,
    required this.location,
    this.maximumAge = const Duration(seconds: 45),
    this.clock = DateTime.now,
    this.pickupPoint,
    this.destinationPoint,
    this.stopPoints = const [],
    this.routeGeometry = const [],
    this.recenterTrigger = 0,
  });

  final RiderTripLocation location;
  final Duration maximumAge;
  final DateTime Function() clock;
  final LocationPoint? pickupPoint;
  final LocationPoint? destinationPoint;
  final List<LocationPoint> stopPoints;
  final List<LocationPoint> routeGeometry;
  final int recenterTrigger;

  @override
  State<GoogleCanonicalDriverMap> createState() =>
      _GoogleCanonicalDriverMapState();
}

class _GoogleCanonicalDriverMapState extends State<GoogleCanonicalDriverMap> {
  GoogleMapController? _controller;
  Timer? _expiryTimer;
  int _cameraGeneration = 0;
  BitmapDescriptor? _carIcon;
  double? _loadedDpr;

  @override
  void initState() {
    super.initState();
    _scheduleExpiry();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dpr = MediaQuery.devicePixelRatioOf(context).clamp(2.0, 4.0);
    if (_loadedDpr != dpr) {
      _loadedDpr = dpr;
      unawaited(_loadCarIcon(dpr));
    }
  }

  Future<void> _loadCarIcon(double dpr) async {
    try {
      const logicalW = 28.0;
      const logicalH = 46.0;
      final physW = (logicalW * dpr).round();
      final physH = (logicalH * dpr).round();
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(
        recorder,
        Rect.fromLTWH(0, 0, physW.toDouble(), physH.toDouble()),
      );
      canvas.scale(dpr, dpr);
      canvas.translate(logicalW / 2, logicalH / 2);
      canvas.drawOval(
        Rect.fromCenter(center: const Offset(0, 1.5), width: 20, height: 35),
        Paint()
          ..isAntiAlias = true
          ..color = const Color(0xFF242233).withValues(alpha: 0.22),
      );
      final chassis = RRect.fromRectAndRadius(
        const Rect.fromLTWH(-9, -16, 18, 32),
        const Radius.circular(6),
      );
      canvas.drawRRect(
        chassis,
        Paint()
          ..isAntiAlias = true
          ..color = Colors.white,
      );
      canvas.drawRRect(
        chassis,
        Paint()
          ..isAntiAlias = true
          ..color = const Color(0xFF242233)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-5.6, -7, 11.2, 14),
          const Radius.circular(2.6),
        ),
        Paint()
          ..isAntiAlias = true
          ..color = const Color(0xFF242233).withValues(alpha: 0.28),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-5.2, -9.5, 10.4, 4.4),
          const Radius.circular(1.6),
        ),
        Paint()
          ..isAntiAlias = true
          ..color = const Color(0xFF242233).withValues(alpha: 0.78),
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(physW, physH);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      if (byteData == null || !mounted || _loadedDpr != dpr) return;
      final descriptor = BitmapDescriptor.bytes(
        byteData.buffer.asUint8List(),
        imagePixelRatio: dpr,
        width: logicalW,
        height: logicalH,
      );
      if (mounted) {
        setState(() => _carIcon = descriptor);
      }
    } on Object {
      // Fallback to default marker if bitmap rendering is unavailable in tests.
    }
  }

  @override
  void didUpdateWidget(covariant GoogleCanonicalDriverMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.location.tripId != widget.location.tripId ||
        oldWidget.location.driverId != widget.location.driverId) {
      // The new Trip/Driver must never reuse a camera from an old identity.
      _cameraGeneration++;
      final previous = _controller;
      _controller = null;
      previous?.dispose();
    } else if (oldWidget.recenterTrigger != widget.recenterTrigger) {
      unawaited(_fitCameraToBounds());
    } else if (oldWidget.location.sequence != widget.location.sequence) {
      unawaited(_moveCamera());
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
    final age = widget.clock().toUtc().difference(widget.location.recordedAt);
    return !age.isNegative && age <= widget.maximumAge;
  }

  void _scheduleExpiry() {
    _expiryTimer?.cancel();
    final delay = widget.location.recordedAt
        .add(widget.maximumAge)
        .add(const Duration(milliseconds: 1))
        .difference(widget.clock().toUtc());
    _expiryTimer = Timer(
      delay.isNegative ? Duration.zero : delay,
      () {
        if (!mounted) return;
        if (!_fresh) {
          _cameraGeneration++;
          final previous = _controller;
          _controller = null;
          previous?.dispose();
        }
        setState(() {});
      },
    );
  }

  Future<void> _moveCamera() async {
    final camera = _controller;
    if (camera == null || !_fresh) return;
    final generation = ++_cameraGeneration;
    final point = widget.location.point;
    try {
      if (!mounted || generation != _cameraGeneration || !_fresh) return;
      await camera.animateCamera(CameraUpdate.newLatLng(
        LatLng(point.latitude, point.longitude),
      ));
    } on Object {
      // A removed map or unavailable platform cannot leak location details.
    }
  }

  Future<void> _fitCameraToBounds() async {
    final camera = _controller;
    if (camera == null || !_fresh) return;
    final generation = ++_cameraGeneration;
    final points = <LocationPoint>[
      widget.location.point,
      if (widget.pickupPoint != null) widget.pickupPoint!,
      if (widget.destinationPoint != null) widget.destinationPoint!,
      ...widget.stopPoints,
    ];
    try {
      if (!mounted || generation != _cameraGeneration || !_fresh) return;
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
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_fresh) {
      return const Text(
        'Waiting for a fresh verified Driver location.',
        key: ValueKey('canonical-driver-location-unavailable'),
      );
    }

    final point = widget.location.point;
    final target = LatLng(point.latitude, point.longitude);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final routeColor =
        isDark ? const Color(0xFF7C76FF) : const Color(0xFF625BF6);

    final markers = <Marker>{
      Marker(
        markerId: const MarkerId('canonical-verified-driver'),
        position: target,
        icon: _carIcon ?? BitmapDescriptor.defaultMarker,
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
          icon: BitmapDescriptor.defaultMarkerWithHue(
            BitmapDescriptor.hueGreen,
          ),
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
          icon: BitmapDescriptor.defaultMarkerWithHue(
            BitmapDescriptor.hueViolet,
          ),
          zIndexInt: 6,
          infoWindow: const InfoWindow(title: 'Destination'),
        ),
      for (var i = 0; i < widget.stopPoints.length; i++)
        Marker(
          markerId: MarkerId('canonical-stop-$i'),
          position: LatLng(
            widget.stopPoints[i].latitude,
            widget.stopPoints[i].longitude,
          ),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            BitmapDescriptor.hueOrange,
          ),
          zIndexInt: 4,
          infoWindow: InfoWindow(title: 'Stop ${i + 1}'),
        ),
    };

    final polylines = widget.routeGeometry.length >= 2
        ? <Polyline>{
            Polyline(
              polylineId: const PolylineId('canonical-live-route'),
              points: [
                for (final pt in widget.routeGeometry)
                  LatLng(pt.latitude, pt.longitude),
              ],
              color: routeColor,
              width: 5,
              jointType: JointType.round,
              startCap: Cap.roundCap,
              endCap: Cap.roundCap,
            ),
          }
        : const <Polyline>{};

    return SizedBox(
      height: 240,
      child: GoogleMap(
        key: ValueKey(
            'canonical-driver-map-${widget.location.tripId}-${widget.location.driverId}'),
        initialCameraPosition: CameraPosition(target: target, zoom: 15),
        gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
          Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
        },
        markers: markers,
        polylines: polylines,
        onMapCreated: (controller) {
          if (!mounted || !_fresh || _controller != null) {
            controller.dispose();
            return;
          }
          _controller = controller;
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
