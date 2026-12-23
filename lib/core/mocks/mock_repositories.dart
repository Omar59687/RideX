import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/errors/auth_exception.dart';
import 'package:ridex/core/repositories/auth_repository.dart';
import 'package:ridex/core/repositories/booking_repository.dart';
import 'package:ridex/core/repositories/profile_repository.dart';
import 'package:ridex/core/repositories/trips_repository.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/mock_trip.dart';
import 'package:ridex/core/models/vehicle_type.dart';

class MockAuthRepository implements AuthRepository, PasswordRecoveryRepository {
  static const _password = '123456';
  static const _usersByEmail = <String, AppUser>{
    'demo@ridex.app': MockData.demoRider,
    'driver@ridex.app': MockData.demoDriver,
    'admin@ridex.app': MockData.demoAdmin,
  };

  @override
  Stream<void> authStateChanges() => const Stream<void>.empty();

  @override
  Future<AppUser?> restoreSession() async => null;

  @override
  Future<AppUser> continueAsDemo() async => MockData.demoRider;

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async {
    final user = _usersByEmail[email.trim().toLowerCase()];
    if (user == null || password != _password) {
      throw const AuthException('Incorrect email or password.');
    }
    return user;
  }

  @override
  Future<AppUser> signUp({
    required String name,
    required String email,
    required String password,
    String? phone,
  }) async {
    return AppUser(
      id: 'demo-$name',
      name: name,
      email: email,
      role: MockData.demoRider.role,
    );
  }

  @override
  Future<void> signOut() async {}

  @override
  Future<void> resetPasswordForEmail({required String email}) async {
    if (!email.contains('@')) {
      throw const AuthException('Enter a valid email address.');
    }
  }
}

class MockBookingRepository implements BookingRepository {
  @override
  Future<double> estimateFare(BookingDraft draft) async {
    return draft.vehicleType?.baseFare ?? 0;
  }

  @override
  Future<List<RideLocation>> getSavedLocations() async => MockData.locations;

  @override
  Future<List<VehicleType>> getVehicleTypes() async => MockData.vehicleTypes;
}

class MockTripsRepository implements TripsRepository {
  @override
  Future<MockTrip> createTrip(BookingDraft draft) async {
    if (!draft.isRoutingReady ||
        draft.vehicleType == null ||
        draft.estimatedFare <= 0) {
      throw StateError('Booking is not ready.');
    }
    return MockTrip(
      id: 'trip-1',
      booking: draft,
      status: TripStatus.searching,
      driver: MockData.driver,
      finalFare: draft.estimatedFare,
    );
  }

  @override
  Future<List<MockTrip>> getTripHistory() async => MockData.history();

  @override
  Future<MockTrip?> getTripById(String id) async {
    for (final trip in MockData.history()) {
      if (trip.id == id) return trip;
    }
    return null;
  }

  @override
  Future<MockTrip> completeTrip(MockTrip trip) async {
    if (!canTransition(trip.status, TripStatus.completed)) {
      throw StateError('Trip cannot be completed from ${trip.status}.');
    }
    return trip.copyWith(status: TripStatus.completed);
  }
}

class MockProfileRepository implements ProfileRepository {
  @override
  Future<AppUser> getProfile(String userId) async {
    return userId == MockData.demoDriver.id
        ? MockData.demoDriver
        : MockData.demoRider;
  }

  @override
  Future<AppUser> getCurrentProfile() async => MockData.demoRider;
}
