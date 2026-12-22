import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

@immutable
class DriverApplicationSubmission {
  const DriverApplicationSubmission({
    required this.nationalId,
    required this.licenseNumber,
    required this.city,
    required this.vehicleMake,
    required this.vehicleModel,
    required this.vehicleYear,
    required this.vehicleColor,
    required this.plateNumber,
  });

  final String nationalId;
  final String licenseNumber;
  final String city;
  final String vehicleMake;
  final String vehicleModel;
  final int vehicleYear;
  final String vehicleColor;
  final String plateNumber;
}

@immutable
class DriverApplicationResult {
  const DriverApplicationResult({
    required this.applicationId,
    required this.approvalStatus,
    required this.plateNumber,
  });

  final String applicationId;
  final String approvalStatus;
  final String plateNumber;
}

enum BecomeDriverFailureReason {
  rpcNotDeployed,
  unauthorized,
  duplicatePlate,
  validation,
  unavailable,
}

class BecomeDriverException implements Exception {
  const BecomeDriverException(this.reason, [this.serverMessage]);

  final BecomeDriverFailureReason reason;
  final String? serverMessage;

  @override
  String toString() =>
      'BecomeDriverException($reason${serverMessage != null ? ': $serverMessage' : ''})';
}

abstract interface class BecomeDriverRepository {
  Future<DriverApplicationResult> submit(
    DriverApplicationSubmission submission,
  );
}

final class SupabaseBecomeDriverRepository implements BecomeDriverRepository {
  const SupabaseBecomeDriverRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<DriverApplicationResult> submit(
    DriverApplicationSubmission submission,
  ) async {
    try {
      final response = await _client.rpc(
        'rider_submit_driver_application',
        params: {
          'requested_national_id': submission.nationalId.trim(),
          'requested_license_number': submission.licenseNumber.trim(),
          'requested_city': submission.city.trim(),
          'requested_vehicle_make': submission.vehicleMake.trim(),
          'requested_vehicle_model': submission.vehicleModel.trim(),
          'requested_vehicle_year': submission.vehicleYear,
          'requested_vehicle_color': submission.vehicleColor.trim(),
          'requested_plate_number': submission.plateNumber.trim().toUpperCase(),
        },
      ).timeout(const Duration(seconds: 15));

      if (response is Map) {
        final appId = response['application_id']?.toString() ?? '';
        final status = response['approval_status']?.toString() ?? 'pending';
        final plate = response['plate_number']?.toString() ??
            submission.plateNumber.trim().toUpperCase();
        return DriverApplicationResult(
          applicationId: appId,
          approvalStatus: status,
          plateNumber: plate,
        );
      }

      return DriverApplicationResult(
        applicationId: '',
        approvalStatus: 'pending',
        plateNumber: submission.plateNumber.trim().toUpperCase(),
      );
    } on PostgrestException catch (error) {
      throw BecomeDriverException(
        switch (error.code) {
          'PGRST202' || '42883' => BecomeDriverFailureReason.rpcNotDeployed,
          '42501' ||
          '28000' ||
          'PGRST301' ||
          'PGRST302' =>
            BecomeDriverFailureReason.unauthorized,
          '23505' => BecomeDriverFailureReason.duplicatePlate,
          '22023' => BecomeDriverFailureReason.validation,
          _ => BecomeDriverFailureReason.unavailable,
        },
        error.message,
      );
    } catch (_) {
      throw const BecomeDriverException(BecomeDriverFailureReason.unavailable);
    }
  }
}
