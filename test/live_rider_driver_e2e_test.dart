import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/repositories/supabase_auth_repository.dart';
import 'package:ridex/core/services/supabase/auth_service.dart';
import 'package:ridex/core/services/supabase/profile_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _riderEmail = String.fromEnvironment('RIDEX_LIVE_RIDER_EMAIL');
const _riderPassword = String.fromEnvironment('RIDEX_LIVE_RIDER_PASSWORD');
const _driverEmail = String.fromEnvironment('RIDEX_LIVE_DRIVER_EMAIL');
const _driverPassword = String.fromEnvironment('RIDEX_LIVE_DRIVER_PASSWORD');

void main() {
  final hasEnv = EnvConfig.supabaseUrl.isNotEmpty &&
      EnvConfig.supabasePublishableKey.isNotEmpty &&
      _riderEmail.isNotEmpty &&
      _riderPassword.isNotEmpty &&
      _driverEmail.isNotEmpty &&
      _driverPassword.isNotEmpty;

  group('live hosted Rider & Driver verification', () {
    late SupabaseClient client;
    late SupabaseAuthRepository repository;

    setUpAll(() async {
      if (!hasEnv) {
        return;
      }

      SharedPreferences.setMockInitialValues({});
      await Supabase.initialize(
        url: EnvConfig.supabaseUrl,
        publishableKey: EnvConfig.supabasePublishableKey,
      );

      client = Supabase.instance.client;
      repository = SupabaseAuthRepository(
        authService: AuthService(client),
        profileService: ProfileService(client),
      );
    });

    test('real Rider signs in and reads profile, avatar column, places & help',
        skip: !hasEnv, () async {
      final rider = await repository.signIn(
        email: _riderEmail,
        password: _riderPassword,
      );
      expect(rider.role, RideRole.rider);
      expect(rider.isBlocked, isFalse);

      // Verify newly pushed columns exist and are readable by owning Rider
      final userRow = await client
          .from('users')
          .select('id, display_name, email, phone, rider_avatar_path')
          .eq('id', rider.id)
          .single();
      expect(userRow['id'], rider.id);

      // Verify saved places & help requests tables are readable under RLS
      final places = await client
          .from('rider_saved_places')
          .select('id')
          .eq('rider_id', rider.id)
          .limit(5);
      expect(places, isA<List<dynamic>>());

      final help = await client
          .from('help_requests')
          .select('id')
          .eq('requester_user_id', rider.id)
          .limit(5);
      expect(help, isA<List<dynamic>>());

      // Verify Rider Personal Information update works round-trip (preserving exact display_name)
      final originalName = userRow['display_name'] as String;
      final updated = await client
          .from('users')
          .update({'display_name': originalName})
          .eq('id', rider.id)
          .select('id, display_name')
          .single();
      expect(updated['display_name'], originalName);

      await repository.signOut();
    });

    test('real Driver signs in and reads profile, availability & vehicles',
        skip: !hasEnv, () async {
      final driver = await repository.signIn(
        email: _driverEmail,
        password: _driverPassword,
      );
      expect(driver.role, RideRole.driver);
      expect(driver.isBlocked, isFalse);

      final profile = await client
          .from('driver_profiles')
          .select('user_id, approval_status, is_online, is_available')
          .eq('user_id', driver.id)
          .single();
      expect(profile['user_id'], driver.id);

      final availability = await client
          .from('driver_availability')
          .select('driver_id, state')
          .eq('driver_id', driver.id)
          .maybeSingle();
      expect(availability, isNotNull);

      final vehicles = await client
          .from('vehicles')
          .select('id, make, model, registration_plate')
          .eq('driver_id', driver.id)
          .limit(5);
      expect(vehicles, isA<List<dynamic>>());

      await repository.signOut();
    });
  });
}
