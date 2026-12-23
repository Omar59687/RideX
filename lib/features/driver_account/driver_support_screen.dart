import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/core/providers/driver_account_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/driver_finance/driver_finance_providers.dart';
import 'package:ridex/features/driver_finance/driver_finance_widgets.dart';
import 'package:ridex/features/p9_backend/help_request_contract.dart';
import 'package:ridex/features/history/presentation/providers/driver_trip_history_provider.dart';

import 'driver_account_widgets.dart';

final _recentSupportProvider =
    FutureProvider.autoDispose<List<BackendHelpRequest>?>((ref) async {
  final owner = ref.watch(sessionControllerProvider).user?.id;
  final repository = ref.watch(driverSupportRepositoryProvider);
  if (owner == null || repository == null) return null;
  final page = await repository.listRequests(owner, limit: 5);
  if (page.items.any((item) => item.requesterUserId != owner)) {
    throw StateError('Support request ownership changed');
  }
  return page.items;
});

final _latestSupportTripProvider = FutureProvider.autoDispose((ref) async {
  final owner = ref.watch(sessionControllerProvider).user?.id;
  final repository = ref.watch(driverTripHistoryRepositoryProvider);
  if (owner == null || repository == null) return null;
  final page = await repository.readPage(limit: 1);
  if (page.trips.isEmpty || page.trips.first.driverId != owner) return null;
  return page.trips.first;
});

class DriverSupportScreen extends ConsumerWidget {
  const DriverSupportScreen(
      {super.key, this.tripId, this.paymentTopic = false});
  final String? tripId;
  final bool paymentTopic;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionControllerProvider);
    final repository = ref.watch(driverSupportRepositoryProvider);
    return _DriverSupportContent(
        key: ValueKey((session, repository, tripId, paymentTopic)),
        tripId: tripId,
        paymentTopic: paymentTopic,
        repository: repository);
  }
}

class _DriverSupportContent extends ConsumerStatefulWidget {
  const _DriverSupportContent(
      {super.key,
      required this.tripId,
      required this.paymentTopic,
      required this.repository});
  final String? tripId;
  final bool paymentTopic;
  final HelpRequestRepository? repository;

  @override
  ConsumerState<_DriverSupportContent> createState() => _DriverSupportState();
}

class _DriverSupportState extends ConsumerState<_DriverSupportContent> {
  HelpRequestCategory? _topic;
  HelpRequestDraft? _pending;
  final _message = TextEditingController();
  String _search = '';
  bool _sending = false;
  bool _compose = false;
  String? _status;

  String t(String en, String ar) => driverText(context, en, ar);

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _send(
      HelpRequestCategory topic, String subject, String? tripId) async {
    final owner = ref.read(sessionControllerProvider);
    final id = owner.user?.id;
    final repository = widget.repository;
    if (_sending ||
        id == null ||
        repository == null ||
        (widget.tripId != null && tripId != widget.tripId)) {
      return;
    }
    final random = Random.secure();
    final draft = _pending ??
        HelpRequestDraft(
          category: topic,
          subject: subject,
          message: _message.text,
          priority: HelpRequestPriority.normal,
          tripId: tripId,
          idempotencyKey:
              'driver-help-${List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}',
        );
    if (draft.validationFailure != null) {
      setState(() => _status = t(
          'Enter a valid message without sensitive payment information.',
          'أدخل رسالة صالحة دون معلومات دفع حساسة.'));
      return;
    }
    bool current() =>
        mounted &&
        identical(ref.read(sessionControllerProvider), owner) &&
        identical(ref.read(driverSupportRepositoryProvider), repository);
    setState(() {
      _pending = draft;
      _sending = true;
      _status = null;
    });
    try {
      final response = await repository.submitRequest(id, draft);
      if (!current()) return;
      if (response.requesterUserId != id ||
          response.tripId != tripId ||
          response.category != draft.category ||
          response.paymentId != null) {
        throw StateError('Support response could not be verified');
      }
      setState(() {
        _pending = null;
        _message.clear();
        _status = t('Support request submitted.', 'تم إرسال طلب الدعم.');
      });
      ref.invalidate(_recentSupportProvider);
    } on Object catch (error) {
      if (!current()) return;
      setState(() {
        if (error is HelpRequestAdapterException &&
            error.failure == HelpRequestFailure.validation) {
          _pending = null;
        }
        _status = _pending == null
            ? t('Review the message and try again.',
                'راجع الرسالة وحاول مجدداً.')
            : t('Submission could not be confirmed. Retry the same request.',
                'تعذر تأكيد الإرسال. أعد محاولة الطلب نفسه.');
      });
    } finally {
      if (current()) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final requests = ref.watch(_recentSupportProvider);
    final requestedTrip = widget.tripId;
    final trip = requestedTrip == null
        ? null
        : ref.watch(driverFinanceTripProvider(requestedTrip));
    final latestRead =
        requestedTrip == null ? ref.watch(_latestSupportTripProvider) : null;
    final latest =
        latestRead?.isLoading == false ? latestRead?.valueOrNull : null;
    final ownedTrip = trip?.isLoading == false ? trip?.valueOrNull : null;
    final topics = [
      (
        HelpRequestCategory.trip,
        t('Trip & passenger issues', 'مشكلات الرحلة والراكب'),
        Icons.directions_car_outlined
      ),
      (
        HelpRequestCategory.payment,
        t('Cash & earnings', 'النقد والأرباح'),
        Icons.payments_outlined
      ),
      (
        HelpRequestCategory.other,
        t('Vehicle & documents', 'المركبة والوثائق'),
        Icons.description_outlined
      ),
      (
        HelpRequestCategory.account,
        t('Safety & account', 'السلامة والحساب'),
        Icons.shield_outlined
      ),
    ];
    final topic = _topic ??
        (widget.paymentTopic
            ? HelpRequestCategory.payment
            : HelpRequestCategory.trip);
    final subject = topics.firstWhere((item) => item.$1 == topic).$2;
    final canSubmit = widget.repository != null &&
        (requestedTrip == null || ownedTrip != null);
    return DriverAccountPage(
      title: t('Help & support', 'المساعدة والدعم'),
      backPath: '/driver/settings',
      children: [
        Text(t('How can we help?', 'كيف يمكننا مساعدتك؟'),
            style: Theme.of(context).textTheme.headlineSmall),
        Text(t('We’re here for your journey.', 'نحن هنا لمساعدتك خلال رحلتك.')),
        const SizedBox(height: 16),
        TextField(
          onChanged: (value) =>
              setState(() => _search = value.trim().toLowerCase()),
          decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: t('Search for help', 'ابحث عن مساعدة')),
        ),
        const SizedBox(height: 16),
        if (latest != null) ...[
          Text(t('Your latest ride', 'أحدث رحلتك')),
          DriverFinanceCard(
              child: DriverAccountRow(
            latest.destination.displayValue,
            Icons.directions_car_outlined,
            subtitle:
                t('Get help with this ride', 'احصل على مساعدة بشأن هذه الرحلة'),
            onTap: widget.tripId == latest.tripId
                ? null
                : () => context.push(Uri(
                    path: '/driver/support',
                    queryParameters: {'trip': latest.tripId}).toString()),
          )),
        ],
        Text(t('Help topics', 'مواضيع المساعدة')),
        const SizedBox(height: 8),
        DriverFinanceCard(
            child: Column(children: [
          for (final (category, label, icon) in topics)
            if (label.toLowerCase().contains(_search))
              DriverAccountRow(
                label,
                icon,
                subtitle: category == topic ? t('Selected', 'محدد') : null,
                onTap: _pending == null
                    ? () => setState(() => _topic = category)
                    : null,
              ),
          if (!topics.any((item) => item.$2.toLowerCase().contains(_search)))
            Text(t('No matching topics.', 'لا توجد مواضيع مطابقة.')),
        ])),
        if (ownedTrip != null)
          DriverFinanceCard(
              child: Text(
                  '${t('Trip', 'الرحلة')} · ${ownedTrip.destination.displayValue}'))
        else if (trip?.isLoading == true)
          const LinearProgressIndicator()
        else if (requestedTrip != null)
          Text(t('This trip could not be verified for support.',
              'تعذر التحقق من هذه الرحلة لإرسال طلب الدعم.')),
        DriverFinanceCard(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              if (!canSubmit)
                Text(t('Support submission is unavailable.',
                    'إرسال طلب الدعم غير متاح.'))
              else if (!_compose)
                FilledButton(
                    onPressed: () => setState(() => _compose = true),
                    child: Text(t('Contact support', 'تواصل مع الدعم')))
              else ...[
                TextField(
                    controller: _message,
                    maxLength: 4000,
                    minLines: 2,
                    maxLines: 5,
                    enabled: !_sending && _pending == null,
                    decoration: InputDecoration(
                        labelText: t('Describe the issue', 'صف المشكلة'))),
                FilledButton(
                  onPressed: _sending
                      ? null
                      : () => _send(topic, subject, ownedTrip?.tripId),
                  child: _sending
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 10),
                            Text(t('Sending…', 'جارٍ الإرسال…')),
                          ],
                        )
                      : Text(_pending == null
                          ? t('Send request', 'إرسال الطلب')
                          : t('Retry request', 'إعادة محاولة الإرسال')),
                ),
              ],
              if (_sending) const LinearProgressIndicator(),
              if (_status != null)
                Semantics(liveRegion: true, child: Text(_status!)),
              Text(t(
                  'This channel is for support requests. It does not dispatch emergency services.',
                  'هذه القناة لطلبات الدعم ولا ترسل خدمات الطوارئ.')),
            ])),
        TextButton(
            onPressed: () => context.push('/history'),
            child: Text(t('Open trip history', 'افتح سجل الرحلات'))),
        Text(t('Recent requests', 'الطلبات الأخيرة'),
            style: Theme.of(context).textTheme.titleMedium),
        if (requests.isLoading)
          const LinearProgressIndicator()
        else if (requests.hasError)
          TextButton(
              onPressed: () => ref.invalidate(_recentSupportProvider),
              child: Text(t('Retry loading requests', 'أعد تحميل الطلبات')))
        else if (requests.valueOrNull case final recent?)
          if (recent.isEmpty)
            Text(t('No support requests yet.', 'لا توجد طلبات دعم بعد.'))
          else
            for (final request in recent)
              DriverFinanceCard(
                  child: DriverAccountRow(
                request.subject,
                Icons.support_agent,
                subtitle: switch (request.status) {
                  HelpRequestStatus.open => t('Open', 'مفتوح'),
                  HelpRequestStatus.assigned => t('Assigned', 'تم التعيين'),
                  HelpRequestStatus.resolved => t('Resolved', 'تم الحل'),
                },
              )),
      ],
    );
  }
}
