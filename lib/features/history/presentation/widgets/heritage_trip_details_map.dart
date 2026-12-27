import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/route_models.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/widgets/google_driver_trip_journey_map.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

/// Compact Heritage route map card for Trip Details (Option B).
///
/// When Google Maps is enabled (`EnvConfig.hasMapsConfig`) and real pickup and
/// destination coordinates are available, this renders a live
/// [GoogleDriverTripJourneyMap] with Heritage markers, Iris route polyline, and
/// Heritage Midnight dark style. It fetches road geometry best-effort via
/// [routeRepositoryProvider], falling back to the straight waypoint sequence
/// until road geometry arrives.
///
/// When Maps is disabled (for example in widget tests) or coordinates are
/// unavailable, it falls back cleanly to the native Flutter schematic painter.
class HeritageTripDetailsMap extends ConsumerStatefulWidget {
  const HeritageTripDetailsMap({
    super.key,
    this.tripId,
    this.pickupPoint,
    this.destinationPoint,
    this.stopPoints = const [],
    this.routeGeometry = const [],
    this.pickupLabel = 'Pickup',
    this.destinationLabel = 'Destination',
    this.stopLabels = const [],
    this.stopsCount = 0,
    this.height = 162,
    this.semanticLabel = 'Trip route overview map',
  });

  final String? tripId;
  final LocationPoint? pickupPoint;
  final LocationPoint? destinationPoint;
  final List<LocationPoint> stopPoints;
  final List<LocationPoint> routeGeometry;
  final String pickupLabel;
  final String destinationLabel;
  final List<String> stopLabels;
  final int stopsCount;
  final double height;
  final String semanticLabel;

  @override
  ConsumerState<HeritageTripDetailsMap> createState() =>
      _HeritageTripDetailsMapState();
}

class _HeritageTripDetailsMapState
    extends ConsumerState<HeritageTripDetailsMap> {
  List<LocationPoint> _fetchedGeometry = const [];
  String? _fetchedRouteKey;
  int _fetchGeneration = 0;
  bool _loadingRoute = false;
  bool _routeFailed = false;

  bool get _canRenderRealMap =>
      EnvConfig.hasMapsConfig &&
      widget.pickupPoint != null &&
      widget.destinationPoint != null;

  String? _routeKey() {
    final pickup = widget.pickupPoint;
    final destination = widget.destinationPoint;
    if (pickup == null || destination == null) return null;
    final stopsKey =
        widget.stopPoints.map((p) => '${p.latitude},${p.longitude}').join(';');
    return '${pickup.latitude},${pickup.longitude}|$stopsKey|'
        '${destination.latitude},${destination.longitude}';
  }

  @override
  void initState() {
    super.initState();
    if (_canRenderRealMap && widget.routeGeometry.length < 2) {
      _loadingRoute = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_fetchRouteGeometry());
      });
    }
  }

  @override
  void didUpdateWidget(covariant HeritageTripDetailsMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_canRenderRealMap) return;
    if (widget.routeGeometry.length >= 2) {
      _fetchedGeometry = const [];
      _fetchedRouteKey = null;
      _loadingRoute = false;
      _routeFailed = false;
      return;
    }
    if (_routeKey() != _fetchedRouteKey) {
      _fetchedGeometry = const [];
      _loadingRoute = true;
      _routeFailed = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_fetchRouteGeometry());
      });
    }
  }

  @override
  void dispose() {
    _fetchGeneration++;
    super.dispose();
  }

  Future<void> _fetchRouteGeometry() async {
    final pickup = widget.pickupPoint;
    final destination = widget.destinationPoint;
    if (pickup == null || destination == null) return;
    final key = _routeKey();
    if (key == null || key == _fetchedRouteKey) return;
    final request = RouteRequest(
      origin: pickup,
      destination: destination,
      intermediatePoints: widget.stopPoints,
    );
    if (!request.hasDistinctEndpoints) {
      if (mounted && (_loadingRoute || !_routeFailed)) {
        setState(() {
          _loadingRoute = false;
          _routeFailed = true;
        });
      }
      return;
    }
    final generation = ++_fetchGeneration;
    _fetchedRouteKey = key;
    if (mounted && (!_loadingRoute || _routeFailed)) {
      setState(() {
        _loadingRoute = true;
        _routeFailed = false;
      });
    }
    try {
      final result = await ref.read(routeRepositoryProvider).calculateRoute(
            request,
          );
      if (!mounted || generation != _fetchGeneration || _routeKey() != key) {
        return;
      }
      if (result.geometry.length >= 2) {
        setState(() {
          _fetchedGeometry = result.geometry;
          _loadingRoute = false;
          _routeFailed = false;
        });
      } else {
        _fetchedRouteKey = null;
        setState(() {
          _loadingRoute = false;
          _routeFailed = true;
        });
      }
    } on Object {
      // Keep direct waypoint fallback cleanly if route lookup is unavailable
      // and allow transient failures to retry on the next rebuild/update.
      if (generation == _fetchGeneration && _routeKey() == key) {
        _fetchedRouteKey = null;
        if (mounted) {
          setState(() {
            _loadingRoute = false;
            _routeFailed = true;
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final pickup = widget.pickupPoint;
    final destination = widget.destinationPoint;

    final Widget mapChild;
    if (_canRenderRealMap && pickup != null && destination != null) {
      final effectiveGeometry = widget.routeGeometry.length >= 2
          ? widget.routeGeometry
          : (_fetchedGeometry.length >= 2
              ? _fetchedGeometry
              : (_loadingRoute || !_routeFailed
                  ? const <LocationPoint>[]
                  : <LocationPoint>[
                      pickup,
                      ...widget.stopPoints,
                      destination,
                    ]));
      final journeyStops = <GoogleDriverJourneyStop>[
        for (var i = 0; i < widget.stopPoints.length; i++)
          GoogleDriverJourneyStop(
            point: widget.stopPoints[i],
            label: i < widget.stopLabels.length
                ? widget.stopLabels[i]
                : 'Stop ${i + 1}',
            sequence: i + 1,
          ),
      ];
      mapChild = GoogleDriverTripJourneyMap(
        tripId: widget.tripId ??
            'trip-detail-${pickup.latitude}-${pickup.longitude}-'
                '${destination.latitude}-${destination.longitude}',
        active: true,
        driverPoint: null,
        headingDegrees: null,
        targetPoint: destination,
        targetLabel: widget.destinationLabel,
        pickupPoint: pickup,
        destinationPoint: destination,
        pickupLabel: widget.pickupLabel,
        destinationLabel: widget.destinationLabel,
        stops: journeyStops,
        routeGeometry: effectiveGeometry,
        routeColor: const Color(0xFF625BF6),
        myLocationEnabled: false,
        recenterTrigger: 0,
        mapPadding: const EdgeInsets.all(18),
        interactive: false,
      );
    } else {
      mapChild = CustomPaint(
        painter: _HeritageTripDetailsMapPainter(
          palette: palette,
          stopsCount: widget.stopsCount.clamp(0, 3),
        ),
        size: Size.infinite,
      );
    }

    return Semantics(
      label: widget.semanticLabel,
      image: true,
      child: Container(
        width: double.infinity,
        height: widget.height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: palette.line),
          color: palette.mapBg,
        ),
        clipBehavior: Clip.antiAlias,
        child: mapChild,
      ),
    );
  }
}

class _HeritageTripDetailsMapPainter extends CustomPainter {
  const _HeritageTripDetailsMapPainter({
    required this.palette,
    required this.stopsCount,
  });

  final HeritageHomePalette palette;
  final int stopsCount;

  static const double _vbW = 350;
  static const double _vbH = 162;

  @override
  void paint(Canvas canvas, Size size) {
    final mapBg = palette.mapBg;
    final parkBg = palette.park;
    final roadColor = palette.road;
    final mapText = palette.mapText;

    // Fill background before slice transform.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = mapBg
        ..isAntiAlias = true,
    );

    // Uniform `xMidYMid slice` transform preserving aspect ratio.
    final scale = math.max(size.width / _vbW, size.height / _vbH);
    final dx = (size.width - _vbW * scale) / 2;
    final dy = (size.height - _vbH * scale) / 2;

    canvas.save();
    canvas.translate(dx, dy);
    canvas.scale(scale, scale);

    // Parks (exact prototype SVG rects)
    final parkPaint = Paint()
      ..color = parkBg
      ..isAntiAlias = true;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(14, 14, 52, 36),
        const Radius.circular(6),
      ),
      parkPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(140, 16, 44, 30),
        const Radius.circular(6),
      ),
      parkPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(245, 96, 84, 50),
        const Radius.circular(6),
      ),
      parkPaint,
    );

    // Roads (exact prototype SVG curves & strokes)
    final roadPaint = Paint()
      ..color = roadColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    canvas.drawPath(
      Path()
        ..moveTo(-10, 34)
        ..quadraticBezierTo(115, 62, 360, 36),
      roadPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-10, 120)
        ..quadraticBezierTo(110, 74, 360, 22),
      roadPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-10, 88)
        ..quadraticBezierTo(165, 82, 360, 98),
      roadPaint,
    );
    canvas.drawLine(const Offset(42, -10), const Offset(110, 170), roadPaint);
    canvas.drawLine(const Offset(160, -10), const Offset(205, 170), roadPaint);
    canvas.drawLine(const Offset(282, -10), const Offset(256, 170), roadPaint);

    // Neighborhood labels (LTR always, matching prototype SVG)
    _drawLabel(canvas, 'Shmeisani', const Offset(16, 56), mapText);
    _drawLabel(canvas, 'Al Abdali', const Offset(224, 62), mapText);
    _drawLabel(canvas, 'Zahran St.', const Offset(135, 130), mapText);

    // Iris route polyline
    final routePath = Path()
      ..moveTo(62, 114)
      ..lineTo(102, 98)
      ..lineTo(148, 86)
      ..lineTo(184, 48)
      ..lineTo(244, 46)
      ..lineTo(292, 34);
    final routePaint = Paint()
      ..color = const Color(0xFF625BF6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas.drawPath(routePath, routePaint);

    // Optional intermediate numbered stops (1..3)
    final stopCoords = <({double x, double y, int n})>[
      if (stopsCount >= 1) (x: 162, y: 84, n: 1),
      if (stopsCount >= 2) (x: 205, y: 56, n: 2),
      if (stopsCount >= 3) (x: 256, y: 51, n: 3),
    ];
    for (final stop in stopCoords) {
      final center = Offset(stop.x, stop.y);
      canvas.drawCircle(
        center,
        8,
        Paint()
          ..color = Colors.white
          ..isAntiAlias = true,
      );
      canvas.drawCircle(
        center,
        8,
        Paint()
          ..color = const Color(0xFF625BF6)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..isAntiAlias = true,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: '${stop.n}',
          style: const TextStyle(
            color: Color(0xFF625BF6),
            fontSize: 9,
            fontWeight: FontWeight.w800,
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
    }

    // Coral pickup dot
    _drawEndpointDot(
      canvas,
      center: const Offset(62, 114),
      fill: const Color(0xFFD3574D),
    );

    // Aqua destination dot
    _drawEndpointDot(
      canvas,
      center: const Offset(292, 34),
      fill: const Color(0xFF21999F),
    );

    canvas.restore();
  }

  void _drawEndpointDot(
    Canvas canvas, {
    required Offset center,
    required Color fill,
  }) {
    canvas.drawCircle(
      center,
      7.5,
      Paint()
        ..color = fill
        ..isAntiAlias = true,
    );
    canvas.drawCircle(
      center,
      7.5,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..isAntiAlias = true,
    );
  }

  void _drawLabel(Canvas canvas, String text, Offset offset, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          height: 1.1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _HeritageTripDetailsMapPainter oldDelegate) =>
      oldDelegate.palette != palette || oldDelegate.stopsCount != stopsCount;
}
