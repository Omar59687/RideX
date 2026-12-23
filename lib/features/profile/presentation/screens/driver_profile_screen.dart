import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/core/models/driver_account.dart';
import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/providers/driver_account_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/vehicle_silhouette.dart';
import 'package:ridex/features/driver_account/driver_account_widgets.dart';
import 'package:ridex/features/driver_finance/driver_finance_widgets.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

class DriverProfileScreen extends ConsumerWidget {
  const DriverProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionControllerProvider);
    final repository = ref.watch(driverAccountRepositoryProvider);
    final result = ref.watch(driverAccountProvider);
    return _DriverProfileContent(
      key: ValueKey((session, repository)),
      session: session,
      result: result,
      repository: repository,
    );
  }
}

class _DriverProfileContent extends ConsumerStatefulWidget {
  const _DriverProfileContent(
      {super.key,
      required this.session,
      required this.result,
      required this.repository});
  final SessionState session;
  final AsyncValue<DriverAccount?> result;
  final DriverAccountRepository? repository;

  @override
  ConsumerState<_DriverProfileContent> createState() => _DriverProfileState();
}

class _DriverProfileState extends ConsumerState<_DriverProfileContent> {
  DriverAccount? _saved;
  bool _busy = false;
  String? _notice;
  String t(String en, String ar) => driverText(context, en, ar);

  String _category(String code) => switch (code) {
        'economy' => t('Economy', 'اقتصادي'),
        'comfort' => t('Comfort', 'مريح'),
        'xl' => t('XL', 'كبيرة'),
        _ => t('Category unavailable', 'الفئة غير متاحة'),
      };

  Future<void> _write(Future<DriverAccount> Function() action) async {
    if (_busy) return;
    final owner = widget.session;
    final repo = widget.repository;
    bool isCurrent() =>
        mounted &&
        identical(ref.read(sessionControllerProvider), owner) &&
        identical(ref.read(driverAccountRepositoryProvider), repo);
    if (!isCurrent()) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final value = await action();
      if (!isCurrent()) return;
      if (value.user.id != owner.user?.id ||
          value.user.isBlocked ||
          !value.user.isDriverApproved ||
          value.vehicles.any((vehicle) => vehicle.ownerId != value.user.id)) {
        throw StateError('Driver ownership changed');
      }
      setState(() {
        _saved = value;
        _notice =
            t('Changes verified and saved.', 'تم التحقق من التغييرات وحفظها.');
      });
    } on Object {
      if (!isCurrent()) return;
      setState(() => _notice = t(
            'The change could not be verified. Refresh before trying again.',
            'تعذر التحقق من التغيير. حدّث البيانات قبل إعادة المحاولة.',
          ));
    } finally {
      if (isCurrent()) setState(() => _busy = false);
    }
  }

  Future<void> _edit(DriverAccount account) async {
    final owner = widget.session;
    final repository = widget.repository;
    if (repository == null || _busy) return;
    final value = await showDialog<String>(
      context: context,
      builder: (dialog) => _EditDisplayNameDialog(
        initialName: account.user.name,
        owner: owner,
        repository: repository,
      ),
    );
    if (!mounted ||
        !identical(ref.read(sessionControllerProvider), owner) ||
        !identical(ref.read(driverAccountRepositoryProvider), repository) ||
        value == null ||
        value == account.user.name) {
      return;
    }
    if (value.isEmpty) {
      setState(
          () => _notice = t('Enter a display name.', 'أدخل الاسم المعروض.'));
      return;
    }
    await _write(() => repository.saveName(account.user.name, value));
  }

  void _vehicleDetails(DriverAccount account) {
    final owner = widget.session;
    final repository = widget.repository;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => Consumer(builder: (context, modalRef, child) {
        if (!identical(modalRef.watch(sessionControllerProvider), owner) ||
            !identical(
                modalRef.watch(driverAccountRepositoryProvider), repository)) {
          return const SizedBox.shrink();
        }
        return SafeArea(
            child: Padding(
          padding: const EdgeInsets.all(20),
          child: ListView(shrinkWrap: true, children: [
            Text(t('My vehicles', 'مركباتي'),
                style: Theme.of(sheet).textTheme.titleLarge),
            for (final vehicle in account.vehicles)
              DriverAccountRow(
                '${vehicle.make} ${vehicle.model}',
                Icons.directions_car_outlined,
                subtitle:
                    '${vehicle.plate} · ${vehicle.color} · ${vehicle.year ?? "—"} · ${t('Seats', 'المقاعد')} ${vehicle.seats}',
                onTap: widget.repository != null &&
                        !vehicle.active &&
                        !_busy &&
                        account.availability == DriverAvailabilityState.offline
                    ? () {
                        Navigator.pop(sheet);
                        _confirmVehicle(vehicle);
                      }
                    : null,
              ),
            Text(t(
                'Go offline to select another owned vehicle. Vehicle registration and document changes are unavailable here.',
                'انتقل إلى وضع عدم الاتصال لاختيار مركبة أخرى تملكها. لا يمكن تعديل تسجيل المركبة أو الوثائق هنا.')),
          ]),
        ));
      }),
    );
  }

  Future<void> _confirmVehicle(DriverAccountVehicle vehicle) async {
    final owner = widget.session;
    final repository = widget.repository;
    if (repository == null) return;
    final selected = await showDialog<bool>(
      context: context,
      builder: (dialog) => Consumer(builder: (context, modalRef, child) {
        if (!identical(modalRef.watch(sessionControllerProvider), owner) ||
            !identical(
                modalRef.watch(driverAccountRepositoryProvider), repository)) {
          return const SizedBox.shrink();
        }
        return AlertDialog(
          title: Text(t('Select this vehicle?', 'اختيار هذه المركبة؟')),
          content: Text('${vehicle.make} ${vehicle.model} · ${vehicle.plate}'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: Text(t('Cancel', 'إلغاء'))),
            FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: Text(t('Select', 'اختيار'))),
          ],
        );
      }),
    );
    if (!mounted ||
        selected != true ||
        !identical(ref.read(sessionControllerProvider), owner) ||
        !identical(ref.read(driverAccountRepositoryProvider), repository)) {
      return;
    }
    await _write(() => repository.activateVehicle(vehicle));
  }

  @override
  Widget build(BuildContext context) {
    final result = widget.result;
    final candidate = result.hasError || result.isLoading
        ? null
        : (_saved ?? result.valueOrNull);
    final owner = widget.session.user;
    final account = candidate != null &&
            owner != null &&
            owner.isDriverApproved &&
            !owner.isBlocked &&
            candidate.user.id == owner.id &&
            candidate.user.isDriverApproved &&
            !candidate.user.isBlocked &&
            candidate.vehicles.every(
              (vehicle) => vehicle.ownerId == owner.id,
            )
        ? candidate
        : null;
    final vehicle = account?.currentVehicle;
    final palette = HeritageHomePalette.of(context);
    return DriverAccountPage(
      title: t('Account', 'الحساب'),
      accountTab: true,
      children: [
        Text(t('Manage your driver profile.', 'إدارة حسابك كسائق.')),
        if (account == null && owner != null) ...[
          const SizedBox(height: 12),
          Text(owner.name),
          if (owner.isDriverApproved && !owner.isBlocked) ...[
            const Text('Approved'),
            TextButton(
              onPressed: () => context.go('/driver/admin'),
              child: const Text('Vehicle and application'),
            ),
          ],
        ],
        const SizedBox(height: 16),
        if (_busy || result.isLoading) const LinearProgressIndicator(),
        if (_notice != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Semantics(
              liveRegion: true,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.surface,
                  border: Border.all(color: palette.line),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Text(_notice!),
                ),
              ),
            ),
          ),
        if (account == null && !result.isLoading)
          DriverFinanceCard(
              child: Column(children: [
            Text(t('Driver profile could not be verified.',
                'تعذر التحقق من حساب السائق.')),
            TextButton(
                onPressed: () => ref.invalidate(driverAccountProvider),
                child: Text(t('Retry', 'إعادة المحاولة'))),
          ])),
        if (account != null) ...[
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
                color: const Color(0xFF242233),
                borderRadius: BorderRadius.circular(20)),
            child: Row(children: [
              const CircleAvatar(child: Icon(Icons.person_outline)),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(account.user.name,
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 18)),
                    Text(account.user.email,
                        style: const TextStyle(color: Colors.white70)),
                    Text(t('Approved driver', 'سائق معتمد'),
                        style: const TextStyle(color: Color(0xFF66D0D5))),
                    Text(
                        switch (account.availability) {
                          DriverAvailabilityState.offline =>
                            t('Offline', 'غير متصل'),
                          DriverAvailabilityState.available =>
                            t('Available', 'متاح'),
                          DriverAvailabilityState.reserved =>
                            t('Reserved', 'محجوز'),
                          DriverAvailabilityState.onTrip =>
                            t('On a trip', 'في رحلة'),
                          null => t('Availability unavailable',
                              'حالة التوفر غير متاحة'),
                        },
                        style: const TextStyle(color: Colors.white70)),
                  ])),
              IconButton(
                tooltip:
                    t('Edit personal information', 'تعديل المعلومات الشخصية'),
                color: Colors.white,
                onPressed: _busy ? null : () => _edit(account),
                icon: const Icon(Icons.edit_outlined),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
                child: Text(t('My vehicle', 'مركبتي'),
                    style: Theme.of(context).textTheme.titleMedium)),
            if (account.vehicles.isNotEmpty)
              TextButton(
                  onPressed: _busy ? null : () => _vehicleDetails(account),
                  child: Text(t('View details', 'عرض التفاصيل'))),
          ]),
          DriverFinanceCard(
              child: vehicle == null
                  ? Text(account.vehicles.isEmpty
                      ? t('No owned vehicle found.',
                          'لا توجد مركبة مسجلة باسمك.')
                      : t('No active vehicle verified.',
                          'لم يتم التحقق من مركبة نشطة.'))
                  : Column(children: [
                      ExcludeSemantics(
                          child: VehicleSilhouette(
                              width: 190,
                              height: 80,
                              color: palette.secondary)),
                      Row(children: [
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              Text(
                                  '${vehicle.make} ${vehicle.model}${vehicle.year == null ? '' : ' ${vehicle.year}'}',
                                  style:
                                      Theme.of(context).textTheme.titleMedium),
                              Text(
                                  '${vehicle.color} · ${_category(vehicle.category)}'),
                              Text(t('Active vehicle', 'المركبة النشطة')),
                            ])),
                        Text(vehicle.plate, textDirection: TextDirection.ltr),
                      ]),
                    ])),
        ],
        DriverFinanceCard(
            child: Column(children: [
          if (account != null)
            DriverAccountRow(t('Personal information', 'المعلومات الشخصية'),
                Icons.person_outline,
                onTap: _busy ? null : () => _edit(account)),
          DriverAccountRow(
              t('Driver documents', 'وثائق السائق'), Icons.description_outlined,
              subtitle: t('Individual document status unavailable',
                  'حالة كل وثيقة غير متاحة')),
          DriverAccountRow(t('Settings', 'الإعدادات'), Icons.settings_outlined,
              onTap: () => context.push('/driver/settings')),
          DriverAccountRow(t('Help & support', 'المساعدة والدعم'),
              Icons.headset_mic_outlined,
              onTap: () => context.push('/driver/support')),
          DriverAccountRow(t('Sign out', 'تسجيل الخروج'), Icons.logout,
              onTap: () => confirmDriverSignOut(context, ref)),
        ])),
      ],
    );
  }
}

class _EditDisplayNameDialog extends ConsumerStatefulWidget {
  const _EditDisplayNameDialog({
    required this.initialName,
    required this.owner,
    required this.repository,
  });

  final String initialName;
  final SessionState owner;
  final DriverAccountRepository repository;

  @override
  ConsumerState<_EditDisplayNameDialog> createState() =>
      _EditDisplayNameDialogState();
}

class _EditDisplayNameDialogState
    extends ConsumerState<_EditDisplayNameDialog> {
  late final TextEditingController _controller;
  String? _error;
  bool _popped = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (_popped) return;
    final trimmed = _controller.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _error =
          driverText(context, 'Enter a display name.', 'أدخل الاسم المعروض.'));
      return;
    }
    _popped = true;
    Navigator.pop(context, trimmed);
  }

  @override
  Widget build(BuildContext context) {
    if (!identical(ref.watch(sessionControllerProvider), widget.owner) ||
        !identical(
            ref.watch(driverAccountRepositoryProvider), widget.repository)) {
      return const SizedBox.shrink();
    }
    return AlertDialog(
      title: Text(
          driverText(context, 'Personal information', 'المعلومات الشخصية')),
      content: TextField(
        key: const ValueKey('driver-display-name'),
        controller: _controller,
        autofocus: true,
        maxLength: 100,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        decoration: InputDecoration(
          labelText: driverText(context, 'Display name', 'الاسم المعروض'),
          errorText: _error,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            if (_popped) return;
            _popped = true;
            Navigator.pop(context);
          },
          child: Text(driverText(context, 'Cancel', 'إلغاء')),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(driverText(context, 'Save', 'حفظ')),
        ),
      ],
    );
  }
}
