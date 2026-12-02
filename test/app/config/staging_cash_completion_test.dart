import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/driver_authority.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/driver_cash_completion_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/driver_flow/presentation/providers/controlled_driver_runtime.dart';
import 'package:ridex/main_acceptance.dart';

final _staging = Uri.parse('https://jhomdckzclgsxzubwpfq.supabase.co');
final _other = Uri.parse('https://ykasivejjchupswqyxpm.supabase.co');
const _driverId = '074ca26e-cd84-435f-9e27-55031621845c';
const _foreignId = '9ee8b208-3744-4ca6-ab4f-9400334d67ee';

CanonicalDriverTestTarget _target(Uri endpoint) => CanonicalDriverTestTarget(
      backend: DriverBackendIdentity(endpoint: endpoint, namespace: 'fixture'),
      driverId: _driverId,
      vehicleId: '332b9384-7a70-4f38-9959-8c794103eac8',
    );

AppUser _driver({
  String id = _driverId,
  bool blocked = false,
  DriverApprovalStatus approval = DriverApprovalStatus.approved,
}) =>
    AppUser(
      id: id,
      name: 'Driver',
      email: 'driver@example.test',
      role: RideRole.driver,
      isBlocked: blocked,
      driverApprovalStatus: approval,
    );

class _Session extends SessionController {
  @override
  SessionState build() => SessionState.fromUser(_driver());

  void setSession(SessionState value) => state = value;
}

ProviderContainer _container({
  required CanonicalDriverTestTarget? target,
  bool debug = true,
  bool requested = true,
  bool approved = true,
}) {
  final container = ProviderContainer(overrides: [
    sessionControllerProvider.overrideWith(_Session.new),
    ...stagingCashCompletionOverrides(
      target: target,
      debug: debug,
      requested: requested,
      approved: approved,
    ),
  ]);
  addTearDown(container.dispose);
  return container;
}

void _expectDenied(ProviderContainer container) {
  expect(container.read(driverCashRuntimeEnabledProvider), isFalse);
  final registry = container.read(approvedDriverCompletionBackendsProvider);
  expect(registry.resolve(_staging), isNull);
  expect(registry.resolve(_other), isNull);
}

void main() {
  test('completion fails closed without a debug build and scoped approvals',
      () {
    _expectDenied(_container(target: null));
    _expectDenied(_container(target: _target(_other)));
    _expectDenied(_container(target: _target(_staging), debug: false));
    _expectDenied(_container(target: _target(_staging), requested: false));
    _expectDenied(_container(target: _target(_staging), approved: false));
  });

  test('authorized Driver gets only the Staging endpoint and journal namespace',
      () {
    final container = _container(target: _target(_staging));
    expect(container.read(driverCashRuntimeEnabledProvider), isTrue);
    final registry = container.read(approvedDriverCompletionBackendsProvider);
    expect(registry.resolve(_staging)?.namespace,
        'ridex-p8-staging-jhomdckzclgsxzubwpfq-v1');
    expect(registry.resolve(_other), isNull);
  });

  test(
      'logout, a foreign Driver, pending approval, and blocking close the gate',
      () {
    final container = _container(target: _target(_staging));
    final session =
        container.read(sessionControllerProvider.notifier) as _Session;
    expect(container.read(driverCashRuntimeEnabledProvider), isTrue);

    for (final value in [
      const SessionState.unauthenticated(),
      SessionState.fromUser(_driver(id: _foreignId)),
      SessionState.fromUser(_driver(approval: DriverApprovalStatus.pending)),
      SessionState.fromUser(_driver(blocked: true)),
    ]) {
      session.setSession(value);
      _expectDenied(container);
    }
  });
}
