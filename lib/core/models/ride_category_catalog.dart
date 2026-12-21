import 'package:ridex/core/models/vehicle_type.dart';

/// Product labels for the backend's supported ride category codes.
/// Fares and arrival times are always supplied by canonical services.
abstract final class RideCategoryCatalog {
  static const supported = <VehicleType>[
    VehicleType(
      id: 'economy',
      name: 'Economy',
      capacity: 4,
      arrivalMinutes: 0,
      baseFare: 0,
      description: 'Everyday ride category.',
    ),
    VehicleType(
      id: 'comfort',
      name: 'Comfort',
      capacity: 4,
      arrivalMinutes: 0,
      baseFare: 0,
      description: 'Additional cabin comfort.',
    ),
    VehicleType(
      id: 'xl',
      name: 'XL',
      capacity: 6,
      arrivalMinutes: 0,
      baseFare: 0,
      description: 'Extra passenger capacity.',
    ),
  ];
}
