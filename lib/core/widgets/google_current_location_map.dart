import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/services/diagnostics/app_error_reporter.dart';
import 'package:ridex/core/services/maps/ride_map_service.dart';
import 'package:ridex/core/widgets/heritage_map_markers.dart';

const Color _kGoogleLocationBlue = Color(0xFF1A73E8);
const LatLng _kAmmanCenter = LatLng(31.9539, 35.9106);
const double _kAmmanZoom = 12.5;

class GoogleCurrentLocationMap extends StatefulWidget {
  const GoogleCurrentLocationMap({
    super.key,
    required this.point,
    required this.errorReporter,
    this.recenterTrigger = 0,
  });

  final LocationPoint? point;
  final AppErrorReporter errorReporter;
  final int recenterTrigger;

  @override
  State<GoogleCurrentLocationMap> createState() =>
      _GoogleCurrentLocationMapState();
}

class _GoogleCurrentLocationMapState extends State<GoogleCurrentLocationMap> {
  GoogleMapController? _controller;

  @override
  void didUpdateWidget(GoogleCurrentLocationMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.recenterTrigger != oldWidget.recenterTrigger &&
        _controller != null) {
      _recenterCamera(widget.point);
    } else if (oldWidget.point != widget.point && widget.point != null) {
      _moveTo(widget.point!);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final point = widget.point;
    final target =
        point == null ? _kAmmanCenter : LatLng(point.latitude, point.longitude);

    return GoogleMap(
      key: const ValueKey('ridex-google-map'),
      initialCameraPosition: CameraPosition(
        target: target,
        zoom: point == null ? _kAmmanZoom : 16,
      ),
      style: isDark ? kHeritageMidnightMapStyle : null,
      mapType: MapType.normal,
      markers: const {},
      circles: point == null
          ? const {}
          : {
              Circle(
                circleId: const CircleId('current-location-halo'),
                center: target,
                radius: 28,
                fillColor: _kGoogleLocationBlue.withValues(alpha: 0.12),
                strokeColor: _kGoogleLocationBlue.withValues(alpha: 0.30),
                strokeWidth: 1,
              ),
            },
      myLocationButtonEnabled: false,
      myLocationEnabled: point != null,
      compassEnabled: false,
      mapToolbarEnabled: false,
      zoomControlsEnabled: false,
      gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
        Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
      },
      onMapCreated: (controller) {
        if (_controller != null) {
          controller.dispose();
          return;
        }
        _controller = controller;
        if (point != null) _moveTo(point);
      },
    );
  }

  Future<void> _recenterCamera(LocationPoint? point) async {
    final controller = _controller;
    if (controller == null) return;
    final target =
        point == null ? _kAmmanCenter : LatLng(point.latitude, point.longitude);
    final zoom = point == null ? _kAmmanZoom : 16.0;
    await runMapCameraOperation(
      operation: 'recentering the current-location map camera',
      errorReporter: widget.errorReporter,
      action: () => controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: target,
            zoom: zoom,
          ),
        ),
      ),
    );
  }

  Future<void> _moveTo(LocationPoint point) async {
    final controller = _controller;
    if (controller == null) return;
    await runMapCameraOperation(
      operation: 'moving the current-location map camera',
      errorReporter: widget.errorReporter,
      action: () => controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(point.latitude, point.longitude),
            zoom: 16,
          ),
        ),
      ),
    );
  }
}
