import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:ridex/core/models/location_point.dart';

final class AdminMapPin {
  const AdminMapPin(this.id, this.point, this.onTap, {this.pickup = false, this.driver = false});
  final String id;
  final LocationPoint point;
  final VoidCallback onTap;
  final bool pickup, driver;
}

class GoogleAdminOperationsMap extends StatelessWidget {
  const GoogleAdminOperationsMap({required this.pins, super.key});
  final List<AdminMapPin> pins;

  static LatLng _latLng(LocationPoint point) => LatLng(point.latitude, point.longitude);

  @override
  Widget build(BuildContext context) => GoogleMap(
    initialCameraPosition: CameraPosition(target: _latLng(pins.first.point), zoom: 12),
    myLocationEnabled: false,
    myLocationButtonEnabled: false,
    zoomControlsEnabled: false,
    mapToolbarEnabled: false,
    markers: {
      for (final pin in pins)
        Marker(
          markerId: MarkerId(pin.id),
          position: _latLng(pin.point),
          consumeTapEvents: true,
          onTap: pin.onTap,
          icon: BitmapDescriptor.defaultMarkerWithHue(pin.driver
              ? BitmapDescriptor.hueCyan
              : pin.pickup ? BitmapDescriptor.hueRed : BitmapDescriptor.hueViolet),
        ),
    },
  );
}
