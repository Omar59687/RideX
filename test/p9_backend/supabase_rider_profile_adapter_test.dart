import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/features/p9_backend/supabase_rider_profile_adapter.dart';
import 'package:ridex/features/p9_rider/rider_profile_help_contract.dart';

const _riderId = '90000000-0000-0000-0000-000000000001';
const _otherId = '90000000-0000-0000-0000-000000000002';

Map<String, dynamic> _row({
  String id = _riderId,
  String role = 'rider',
  String name = 'Lina Haddad',
  String email = 'lina@example.test',
  bool blocked = false,
  Object? photoUrl = 'https://cdn.example.test/avatar.png',
}) =>
    {
      'id': id,
      'role': role,
      'display_name': name,
      'email': email,
      'photo_url': photoUrl,
      'is_blocked': blocked,
    };

final class FakeTransport implements RiderProfileTransport {
  @override
  String? currentUserId = _riderId;
  @override
  bool hasValidSession = true;
  Map<String, dynamic>? row = _row();
  Future<void> Function()? beforeRead;
  RiderProfileTransportException? failure;
  final calls = <String>[];
  String? updatedName;

  @override
  Future<Map<String, dynamic>?> readOwnProfile(String riderId) async {
    calls.add('read:$riderId');
    await beforeRead?.call();
    if (failure != null) throw failure!;
    return row;
  }

  @override
  Future<Map<String, dynamic>?> updateOwnDisplayName(
    String riderId,
    String displayName,
  ) async {
    calls.add('update:$riderId');
    updatedName = displayName;
    if (failure != null) throw failure!;
    if (row?['is_blocked'] == true || row?['id'] != riderId) return null;
    row = _row(name: displayName);
    return row;
  }
}

RiderFeatureFailure _reason<T>(RiderResult<T> result) {
  expect(result, isA<RiderFailure<T>>());
  return (result as RiderFailure<T>).reason;
}

void main() {
  group('P9 Rider profile read contract', () {
    late FakeTransport transport;
    late SupabaseRiderProfileAdapter adapter;

    setUp(() {
      transport = FakeTransport();
      adapter = SupabaseRiderProfileAdapter.withTransport(transport);
    });

    test('reads the authenticated owner and preserves existing AppUser data',
        () async {
      final result = await adapter.readProfile(_riderId);

      expect(result, isA<RiderSuccess<AppUser>>());
      final user = (result as RiderSuccess<AppUser>).value;
      expect(user.id, _riderId);
      expect(user.name, 'Lina Haddad');
      expect(user.email, 'lina@example.test');
      expect(user.role, RideRole.rider);
      expect(user.avatarUrl, 'https://cdn.example.test/avatar.png');
      expect(user.isBlocked, isFalse);
      expect(transport.calls, ['read:$_riderId']);
    });

    for (final scenario in <String, void Function(FakeTransport)>{
      'signed out': (value) => value.currentUserId = null,
      'expired': (value) => value.hasValidSession = false,
      'different owner': (value) => value.currentUserId = _otherId,
      'malformed id': (value) => value.row = _row(id: 'foreign'),
      'blocked account': (value) => value.row = _row(blocked: true),
      'non-Rider account': (value) => value.row = _row(role: 'driver'),
      'missing row': (value) => value.row = null,
      'malformed photo URL': (value) =>
          value.row = _row(photoUrl: 'http://bad'),
      'invalid email': (value) => value.row = _row(email: 'not-an-email'),
      'blank display name': (value) => value.row = _row(name: ' '),
      'unknown role': (value) => value.row = _row(role: 'superuser'),
      'missing block flag': (value) {
        value.row = _row()..remove('is_blocked');
      },
    }.entries) {
      test('${scenario.key} fails closed', () async {
        scenario.value(transport);

        final result = await adapter.readProfile(_riderId);

        final expected = switch (scenario.key) {
          'signed out' ||
          'expired' ||
          'different owner' =>
            RiderFeatureFailure.expired,
          'malformed photo URL' ||
          'invalid email' ||
          'blank display name' ||
          'unknown role' ||
          'missing block flag' =>
            RiderFeatureFailure.unavailable,
          _ => RiderFeatureFailure.unauthorized,
        };
        expect(_reason(result), expected);
      });
    }

    test('rejects non-UUID owner before any profile request', () async {
      expect(_reason(await adapter.readProfile('local-rider')),
          RiderFeatureFailure.unauthorized);
      expect(transport.calls, isEmpty);
    });

    test('discards a read completing after the session changes', () async {
      final entered = Completer<void>();
      final release = Completer<void>();
      transport.beforeRead = () async {
        entered.complete();
        await release.future;
      };

      final pending = adapter.readProfile(_riderId);
      await entered.future;
      transport.currentUserId = _otherId;
      release.complete();

      expect(_reason(await pending), RiderFeatureFailure.expired);
    });

    test('maps transport failures without exposing raw details', () async {
      transport.failure = const RiderProfileTransportException(
        RiderProfileTransportFailure.unavailable,
      );

      expect(_reason(await adapter.readProfile(_riderId)),
          RiderFeatureFailure.unavailable);
    });
  });

  group('P9 Rider profile update contract', () {
    late FakeTransport transport;
    late SupabaseRiderProfileAdapter adapter;

    setUp(() {
      transport = FakeTransport();
      adapter = SupabaseRiderProfileAdapter.withTransport(transport);
    });

    test('valid owner name update writes only the permitted field', () async {
      final result = await adapter.editProfile(
        _riderId,
        const RiderProfileEdit(name: '  Dana Saleh  '),
      );

      expect(result, isA<RiderSuccess<AppUser>>());
      expect((result as RiderSuccess<AppUser>).value.name, 'Dana Saleh');
      expect(transport.updatedName, 'Dana Saleh');
      expect(transport.calls, ['update:$_riderId']);
    });

    for (final name in ['', ' ', 'A', 'x' * 81, 'A\nB']) {
      test('rejects invalid name ${name.length} chars without network access',
          () async {
        expect(
          _reason(await adapter.editProfile(
              _riderId, RiderProfileEdit(name: name))),
          RiderFeatureFailure.unavailable,
        );
        expect(transport.calls, isEmpty);
      });
    }

    test('cannot edit while blocked or owned by a different live session',
        () async {
      transport.row = _row(blocked: true);
      expect(
        _reason(await adapter.editProfile(
            _riderId, const RiderProfileEdit(name: 'Updated Name'))),
        RiderFeatureFailure.unauthorized,
      );

      transport.currentUserId = _otherId;
      expect(
        _reason(await adapter.editProfile(
            _riderId, const RiderProfileEdit(name: 'Updated Name'))),
        RiderFeatureFailure.expired,
      );
    });

    test('preserves transport authorization errors as typed failures',
        () async {
      transport.failure = const RiderProfileTransportException(
        RiderProfileTransportFailure.unauthorized,
      );

      expect(
        _reason(await adapter.editProfile(
            _riderId, const RiderProfileEdit(name: 'Updated Name'))),
        RiderFeatureFailure.unauthorized,
      );
    });
  });
}
