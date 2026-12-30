import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:ridex/app/theme/app_text_styles.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/core/widgets/ride_x_brand.dart';
import 'package:ridex/features/history/data/driver_trip_history_contract.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/features/trips/application/driver_cash_completion_controller.dart';

import 'driver_finance_providers.dart';
import 'driver_finance_widgets.dart';

/// A route ID locates reads. The existing gated Cash controller exclusively
/// owns preparation, journal staging and dispatch.
class DriverHeritageCashScreen extends ConsumerStatefulWidget {
  const DriverHeritageCashScreen(
      {required this.tripId, this.controller, super.key});
  final String tripId;
  final DriverCashCompletionController? controller;

  @override
  ConsumerState<DriverHeritageCashScreen> createState() =>
      _DriverHeritageCashScreenState();
}

class _DriverHeritageCashScreenState
    extends ConsumerState<DriverHeritageCashScreen> {
  final Set<String> _awaitingCashSignaledTripIds = <String>{};
  bool _detailsExpanded = false;

  Future<void> _callRider(String phone, {required bool isArabic}) async {
    final normalized = phone.replaceAll(RegExp(r'\s+'), '');
    final uri = Uri(scheme: 'tel', path: normalized);
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                isArabic
                    ? 'تعذّر فتح تطبيق الهاتف'
                    : 'Unable to open phone dialer',
              ),
            ),
          );
      }
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              isArabic
                  ? 'تعذّر فتح تطبيق الهاتف'
                  : 'Unable to open phone dialer',
            ),
          ),
        );
    }
  }

  Future<void> _copyRiderPhone(String phone, {required bool isArabic}) async {
    await Clipboard.setData(ClipboardData(text: phone));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(isArabic ? 'تم نسخ رقم الهاتف' : 'Phone copied'),
        ),
      );
  }

  void _signalAwaitingCashIfNeeded() {
    final tripId = widget.tripId;
    if (_awaitingCashSignaledTripIds.contains(tripId)) return;
    final supabaseClient = ref.read(supabaseClientProvider);
    if (supabaseClient == null) return;
    _awaitingCashSignaledTripIds.add(tripId);
    unawaited(() async {
      try {
        await supabaseClient.rpc(
          'driver_mark_awaiting_cash',
          params: {'target_trip_id': tripId},
        );
      } on Object {
        // Allow retry on the next rebuild after a transient failure; never
        // disrupt cash collection UI or offline flows.
        _awaitingCashSignaledTripIds.remove(tripId);
      }
    }());
  }

  @override
  Widget build(BuildContext context) {
    final tripId = widget.tripId;
    final controller = widget.controller;
    final tripRead = ref.watch(driverFinanceTripProvider(tripId));
    final trip = tripRead.isLoading ? null : tripRead.valueOrNull;
    final completed = trip?.status == DriverTripLifecycleStatus.completed;
    final riderContactRead = !completed
        ? ref.watch(driverActiveTripRiderContactProvider(tripId))
        : null;
    final riderContact = riderContactRead?.valueOrNull;
    final receipt =
        completed ? ref.watch(driverCashReceiptProvider(tripId)) : null;
    final evidence = receipt?.isLoading == false ? receipt?.valueOrNull : null;
    final due = trip?.status == DriverTripLifecycleStatus.inProgress
        ? trip?.cashFareFils
        : null;
    if (!completed && trip?.status == DriverTripLifecycleStatus.inProgress) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _signalAwaitingCashIfNeeded();
      });
    }
    final state = controller?.state;
    final palette = HeritageHomePalette.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final fontFamily =
        isArabic ? AppTextStyles.arabicFontFamily : AppTextStyles.fontFamily;
    final aquaText = isDark ? palette.aqua : const Color(0xFF146B70);
    final isBusy = tripRead.isLoading ||
        receipt?.isLoading == true ||
        state == DriverCashCompletionState.processing;

    void recheck() {
      ref.invalidate(driverFinanceTripProvider(tripId));
      ref.invalidate(driverCashReceiptProvider(tripId));
    }

    final headline = completed
        ? driverText(context, 'Trip completed', 'اكتملت الرحلة')
        : driverText(context, 'Complete cash trip', 'إتمام رحلة الدفع النقدي');
    final message = switch (state) {
      _ when completed => evidence != null
          ? driverText(
              context,
              "Cash collected · Return home to go online",
              'تم تحصيل النقد · عد للرئيسية للاتصال مجدداً',
            )
          : driverText(context, 'Cash receipt unavailable or unverified',
              'الإيصال النقدي غير متاح أو غير مؤكد'),
      DriverCashCompletionState.processing => driverText(
          context, 'Checking trip status…', 'جارٍ التحقق من حالة الرحلة…'),
      DriverCashCompletionState.unresolved ||
      DriverCashCompletionState.networkFailure ||
      DriverCashCompletionState.storageFailure =>
        driverText(
            context,
            'Outcome not confirmed. Recheck before taking any further action.',
            'لم تتأكد النتيجة. أعد التحقق قبل اتخاذ أي إجراء آخر.'),
      DriverCashCompletionState.completedReceiptVerified ||
      DriverCashCompletionState.completedReceiptUnverified =>
        driverText(context, 'Refresh the trip and receipt from the server.',
            'أعد قراءة الرحلة والإيصال من الخادم.'),
      _ when controller?.canComplete == true => driverText(
          context,
          'Collect the fare from your passenger before confirming.',
          'حصّل الأجرة النقدية من الراكب قبل التأكيد.'),
      _ when controller == null => driverText(
          context,
          'Trip completion details are unavailable or unverified.',
          'تفاصيل إنهاء الرحلة غير متاحة أو غير مؤكدة.'),
      _ => driverText(context, 'Check completion availability.',
          'تحقق من إمكانية إنهاء الرحلة.'),
    };

    final emblemAccent = completed ? palette.aqua : palette.iris;
    final cardShadow = isDark
        ? const [
            BoxShadow(
              color: Color(0x40080614),
              offset: Offset(0, 6),
              blurRadius: 18,
            ),
          ]
        : const [
            BoxShadow(
              color: Color(0x0D242233),
              offset: Offset(0, 4),
              blurRadius: 16,
            ),
          ];

    final needsRecovery = controller != null &&
        (state == DriverCashCompletionState.unresolved ||
            state == DriverCashCompletionState.completedReceiptUnverified ||
            state == DriverCashCompletionState.storageFailure ||
            state == DriverCashCompletionState.networkFailure);

    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight:
                      (constraints.maxHeight - 40).clamp(0.0, double.infinity),
                ),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(child: RideXHeritageWordmark(fontSize: 25)),
                      const SizedBox(height: 18),
                      Center(
                        child: Container(
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: emblemAccent.withValues(alpha: 0.14),
                          ),
                          child: Icon(
                            completed
                                ? Icons.check_rounded
                                : Icons.payments_outlined,
                            size: 32,
                            color: emblemAccent,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        headline,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: fontFamily,
                          fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          letterSpacing: isArabic ? 0 : -0.5,
                          height: 1.15,
                          color: palette.ink,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          message,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: fontFamily,
                            fontFamilyFallback:
                                AppTextStyles.fontFamilyFallback,
                            fontSize: 14,
                            height: 1.4,
                            color: palette.secondary,
                          ),
                        ),
                      ),
                      if (isBusy) ...[
                        const SizedBox(height: 14),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            minHeight: 3,
                            backgroundColor: palette.soft,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(palette.iris),
                          ),
                        ),
                      ],
                      if (completed || due != null) ...[
                        const SizedBox(height: 18),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 22,
                          ),
                          decoration: BoxDecoration(
                            color: palette.surface,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: palette.line),
                            boxShadow: cardShadow,
                          ),
                          child: Column(
                            children: [
                              Text(
                                completed
                                    ? evidence != null
                                        ? driverText(
                                            context,
                                            'Verified Cash amount',
                                            'المبلغ النقدي المؤكد',
                                          )
                                        : driverText(
                                            context,
                                            'Cash amount unavailable',
                                            'المبلغ النقدي غير متاح',
                                          )
                                    : driverText(
                                        context,
                                        'Cash fare to collect',
                                        'الأجرة النقدية للتحصيل',
                                      ),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: fontFamily,
                                  fontFamilyFallback:
                                      AppTextStyles.fontFamilyFallback,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: palette.secondary,
                                ),
                              ),
                              const SizedBox(height: 8),
                              _CashFareDisplay(
                                fils: completed ? evidence?.amountFils : due,
                                palette: palette,
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                alignment: WrapAlignment.center,
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  _StatusPill(
                                    label: driverText(
                                      context,
                                      'Cash payment',
                                      'دفع نقدي',
                                    ),
                                    background:
                                        palette.aqua.withValues(alpha: 0.13),
                                    foreground: aquaText,
                                  ),
                                  if (evidence != null)
                                    _StatusPill(
                                      icon: Icons.verified_outlined,
                                      label:
                                          '${driverText(context, 'Receipt', 'الإيصال')} ${evidence.number}',
                                      background: palette.soft,
                                      foreground: palette.iris,
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (trip != null) ...[
                        const SizedBox(height: 20),
                        Text(
                          driverText(context, 'Trip summary', 'ملخص الرحلة'),
                          style: TextStyle(
                            fontFamily: fontFamily,
                            fontFamilyFallback:
                                AppTextStyles.fontFamilyFallback,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: palette.ink,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: palette.surface,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: palette.line),
                            boxShadow: cardShadow,
                          ),
                          child: _TripRouteRail(trip: trip, palette: palette),
                        ),
                        if (!completed) ...[
                          const SizedBox(height: 12),
                          _CashPassengerDetailsSheet(
                            expanded: _detailsExpanded,
                            onToggle: () => setState(
                              () => _detailsExpanded = !_detailsExpanded,
                            ),
                            onExpand: () {
                              if (!_detailsExpanded) {
                                setState(() => _detailsExpanded = true);
                              }
                            },
                            onCollapse: () {
                              if (_detailsExpanded) {
                                setState(() => _detailsExpanded = false);
                              }
                            },
                            contact: riderContact,
                            isLoading: riderContactRead?.isLoading == true,
                            palette: palette,
                            isDark: isDark,
                            aquaText: aquaText,
                            cardShadow: cardShadow,
                            onCall: (phone) => unawaited(
                              _callRider(phone, isArabic: isArabic),
                            ),
                            onCopy: (phone) => unawaited(
                              _copyRiderPhone(phone, isArabic: isArabic),
                            ),
                          ),
                        ],
                      ],
                      if (!completed && controller?.canComplete == true) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: palette.soft,
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: Text(
                            driverText(
                              context,
                              'Confirm only after receiving the cash',
                              'أكّد فقط بعد استلام النقد',
                            ),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: fontFamily,
                              fontFamilyFallback:
                                  AppTextStyles.fontFamilyFallback,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: palette.iris,
                            ),
                          ),
                        ),
                      ],
                      const Spacer(),
                      const SizedBox(height: 18),
                      if (completed) ...[
                        if (needsRecovery) ...[
                          ListenableBuilder(
                            listenable: controller.recovery,
                            builder: (context, _) => _AsyncCashButton(
                              label: driverText(
                                context,
                                'Reconcile pending completion',
                                'راجع الإنهاء المعلق',
                              ),
                              filled: false,
                              palette: palette,
                              disabled:
                                  state == DriverCashCompletionState.processing,
                              onPressed: () async {
                                await controller.recovery.reconcile();
                                if (context.mounted) recheck();
                              },
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        _PrimaryPillButton(
                          label: driverText(
                            context,
                            'Driver Home',
                            'صفحة السائق',
                          ),
                          palette: palette,
                          onPressed: () => context.go('/driver/home'),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _SecondaryPillButton(
                              icon: Icons.account_balance_wallet_outlined,
                              label: driverText(context, 'Earnings', 'الأرباح'),
                              palette: palette,
                              onPressed: () => context.go('/driver/earnings'),
                            ),
                            _SecondaryPillButton(
                              icon: Icons.history_rounded,
                              label: driverText(context, 'Activity', 'النشاط'),
                              palette: palette,
                              onPressed: () => context.go('/history'),
                            ),
                            _SecondaryPillButton(
                              icon: Icons.star_outline_rounded,
                              label:
                                  driverText(context, 'Ratings', 'التقييمات'),
                              palette: palette,
                              onPressed: () => context.go('/driver/ratings'),
                            ),
                          ],
                        ),
                      ] else ...[
                        if (controller?.canComplete == true)
                          _AsyncCashButton(
                            label: driverText(
                              context,
                              'Confirm cash received',
                              'تأكيد استلام النقد',
                            ),
                            filled: true,
                            palette: palette,
                            disabled:
                                state == DriverCashCompletionState.processing,
                            onPressed: () async {
                              await controller!.complete();
                              if (context.mounted) recheck();
                            },
                          )
                        else if (controller != null &&
                            state == DriverCashCompletionState.unavailable)
                          _PrimaryPillButton(
                            label: driverText(
                              context,
                              'Check completion availability',
                              'تحقق من إمكانية الإنهاء',
                            ),
                            palette: palette,
                            onPressed: controller.prepare,
                          ),
                        if (needsRecovery) ...[
                          const SizedBox(height: 10),
                          ListenableBuilder(
                            listenable: controller.recovery,
                            builder: (context, _) => _AsyncCashButton(
                              label: driverText(
                                context,
                                'Reconcile pending completion',
                                'راجع الإنهاء المعلق',
                              ),
                              filled: false,
                              palette: palette,
                              disabled:
                                  state == DriverCashCompletionState.processing,
                              onPressed: () async {
                                await controller.recovery.reconcile();
                                if (context.mounted) recheck();
                              },
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _SecondaryPillButton(
                              icon: Icons.home_outlined,
                              label: driverText(
                                context,
                                'Driver Home',
                                'صفحة السائق',
                              ),
                              palette: palette,
                              onPressed: () => context.go('/driver/home'),
                            ),
                            _SecondaryPillButton(
                              icon: Icons.account_balance_wallet_outlined,
                              label: driverText(context, 'Earnings', 'الأرباح'),
                              palette: palette,
                              onPressed: () => context.go('/driver/earnings'),
                            ),
                            _SecondaryPillButton(
                              icon: Icons.history_rounded,
                              label: driverText(context, 'Activity', 'النشاط'),
                              palette: palette,
                              onPressed: () => context.go('/history'),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 8),
                      Center(
                        child: TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: palette.secondary,
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            textStyle: TextStyle(
                              fontFamily: fontFamily,
                              fontFamilyFallback:
                                  AppTextStyles.fontFamilyFallback,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onPressed:
                              state == DriverCashCompletionState.processing ||
                                      tripRead.isLoading
                                  ? null
                                  : recheck,
                          child: Text(
                            driverText(
                              context,
                              'Recheck trip and receipt',
                              'أعد التحقق من الرحلة والإيصال',
                            ),
                          ),
                        ),
                      ),
                      Center(
                        child: TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: palette.secondary,
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            textStyle: TextStyle(
                              fontFamily: fontFamily,
                              fontFamilyFallback:
                                  AppTextStyles.fontFamilyFallback,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          onPressed: trip == null
                              ? null
                              : () => context.push(
                                    Uri(
                                      path: '/driver/support',
                                      queryParameters: {
                                        'trip': trip.tripId,
                                        'topic': 'payment',
                                      },
                                    ).toString(),
                                  ),
                          child: Text(
                            driverText(
                              context,
                              'Report a payment issue',
                              'الإبلاغ عن مشكلة في الدفع',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _CashPassengerDetailsSheet extends StatelessWidget {
  const _CashPassengerDetailsSheet({
    required this.expanded,
    required this.onToggle,
    required this.onExpand,
    required this.onCollapse,
    required this.contact,
    required this.isLoading,
    required this.palette,
    required this.isDark,
    required this.aquaText,
    required this.cardShadow,
    required this.onCall,
    required this.onCopy,
  });

  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onExpand;
  final VoidCallback onCollapse;
  final DriverActiveRiderContact? contact;
  final bool isLoading;
  final HeritageHomePalette palette;
  final bool isDark;
  final Color aquaText;
  final List<BoxShadow> cardShadow;
  final ValueChanged<String> onCall;
  final ValueChanged<String> onCopy;

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final fontFamily =
        isArabic ? AppTextStyles.arabicFontFamily : AppTextStyles.fontFamily;
    final phone = contact?.phone;
    final name = contact?.displayName;

    return Container(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.line),
        boxShadow: cardShadow,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            key: const ValueKey('driver-cash-details-toggle'),
            behavior: HitTestBehavior.opaque,
            onTap: onToggle,
            onVerticalDragEnd: (details) {
              final velocity = details.primaryVelocity ?? 0;
              if (velocity < -150) {
                onExpand();
              } else if (velocity > 150) {
                onCollapse();
              }
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: palette.line,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(
                        Icons.person_outline_rounded,
                        size: 18,
                        color: palette.iris,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          driverText(
                            context,
                            'Trip & passenger details',
                            'تفاصيل الرحلة والراكب',
                          ),
                          style: TextStyle(
                            fontFamily: fontFamily,
                            fontFamilyFallback:
                                AppTextStyles.fontFamilyFallback,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: palette.ink,
                          ),
                        ),
                      ),
                      Icon(
                        expanded
                            ? Icons.keyboard_arrow_down_rounded
                            : Icons.keyboard_arrow_up_rounded,
                        size: 20,
                        color: palette.secondary,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            Container(
              key: const ValueKey('driver-cash-details-content'),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: palette.line)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name ?? driverText(context, 'Passenger', 'الراكب'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: fontFamily,
                      fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (phone != null)
                    Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            button: true,
                            label: driverText(
                              context,
                              'Call passenger',
                              'الاتصال بالراكب',
                            ),
                            child: Material(
                              color: palette.aqua.withValues(
                                alpha: isDark ? 0.16 : 0.11,
                              ),
                              borderRadius: BorderRadius.circular(12),
                              child: InkWell(
                                key: const ValueKey('driver-cash-call-rider'),
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => onCall(phone),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 11,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: palette.aqua.withValues(
                                        alpha: isDark ? 0.34 : 0.26,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.call_rounded,
                                        size: 18,
                                        color: aquaText,
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          phone,
                                          textDirection: TextDirection.ltr,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: fontFamily,
                                            fontFamilyFallback: AppTextStyles
                                                .fontFamilyFallback,
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w700,
                                            color: aquaText,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          key: const ValueKey('driver-cash-copy-rider-phone'),
                          style: IconButton.styleFrom(
                            backgroundColor: palette.soft,
                            foregroundColor: palette.iris,
                            minimumSize: const Size(44, 44),
                            fixedSize: const Size(44, 44),
                            shape: const CircleBorder(),
                            padding: EdgeInsets.zero,
                          ),
                          tooltip: driverText(
                            context,
                            'Copy phone',
                            'نسخ رقم الهاتف',
                          ),
                          onPressed: () => onCopy(phone),
                          icon: const Icon(Icons.copy_rounded, size: 19),
                        ),
                      ],
                    )
                  else
                    Text(
                      isLoading
                          ? driverText(
                              context,
                              'Loading passenger contact…',
                              'جارٍ تحميل بيانات الراكب…',
                            )
                          : driverText(
                              context,
                              'Phone number unavailable',
                              'رقم الهاتف غير متاح',
                            ),
                      style: TextStyle(
                        fontFamily: fontFamily,
                        fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                        fontSize: 13,
                        color: palette.secondary,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _CashFareDisplay extends StatelessWidget {
  const _CashFareDisplay({required this.fils, required this.palette});
  final int? fils;
  final HeritageHomePalette palette;

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final fontFamily =
        isArabic ? AppTextStyles.arabicFontFamily : AppTextStyles.fontFamily;
    final value = fils;
    if (value == null) {
      return Text(
        '—',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: fontFamily,
          fontFamilyFallback: AppTextStyles.fontFamilyFallback,
          fontSize: 36,
          fontWeight: FontWeight.w800,
          letterSpacing: isArabic ? 0 : -1.0,
          height: 1.1,
          color: palette.ink,
        ),
      );
    }
    final formatted = driverCashLabel(context, value);
    final spaceIndex = formatted.indexOf(' ');
    if (spaceIndex == -1) {
      return Text(
        formatted,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: fontFamily,
          fontFamilyFallback: AppTextStyles.fontFamilyFallback,
          fontSize: 36,
          fontWeight: FontWeight.w800,
          letterSpacing: isArabic ? 0 : -1.0,
          height: 1.1,
          color: palette.ink,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
    }
    return Text.rich(
      TextSpan(
        style: TextStyle(
          fontFamily: fontFamily,
          fontFamilyFallback: AppTextStyles.fontFamilyFallback,
          color: palette.ink,
          fontWeight: FontWeight.w800,
          height: 1.1,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        children: [
          TextSpan(
            text: formatted.substring(0, spaceIndex),
            style: TextStyle(
              fontSize: 36,
              letterSpacing: isArabic ? 0 : -1.0,
            ),
          ),
          TextSpan(
            text: formatted.substring(spaceIndex),
            style: TextStyle(
              fontSize: 20,
              letterSpacing: isArabic ? 0 : -0.3,
            ),
          ),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.label,
    required this.background,
    required this.foreground,
    this.icon,
  });

  final String label;
  final Color background;
  final Color foreground;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: foreground),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontFamily: Localizations.localeOf(context).languageCode == 'ar'
                    ? AppTextStyles.arabicFontFamily
                    : AppTextStyles.fontFamily,
                fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TripRouteRail extends StatelessWidget {
  const _TripRouteRail({required this.trip, required this.palette});
  final DriverTripHistoryTrip trip;
  final HeritageHomePalette palette;

  @override
  Widget build(BuildContext context) {
    final entries = <({String label, String? caption, int? stopIndex})>[
      (
        label: trip.pickup.displayValue,
        caption: driverText(context, 'Pickup', 'نقطة الانطلاق'),
        stopIndex: null,
      ),
      for (final stop in trip.stops)
        (
          label: stop.location.displayValue,
          caption: driverText(
            context,
            'Stop ${stop.sequence}',
            'محطة ${stop.sequence}',
          ),
          stopIndex: stop.sequence,
        ),
      (
        label: trip.destination.displayValue,
        caption: driverText(context, 'Destination', 'الوجهة'),
        stopIndex: null,
      ),
    ];

    return Column(
      children: [
        for (var i = 0; i < entries.length; i++)
          _RouteRailRow(
            label: entries[i].label,
            caption: entries[i].caption,
            isFirst: i == 0,
            isLast: i == entries.length - 1,
            stopIndex: entries[i].stopIndex,
            palette: palette,
          ),
      ],
    );
  }
}

class _RouteRailRow extends StatelessWidget {
  const _RouteRailRow({
    required this.label,
    required this.caption,
    required this.isFirst,
    required this.isLast,
    required this.stopIndex,
    required this.palette,
  });

  final String label;
  final String? caption;
  final bool isFirst;
  final bool isLast;
  final int? stopIndex;
  final HeritageHomePalette palette;

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final fontFamily =
        isArabic ? AppTextStyles.arabicFontFamily : AppTextStyles.fontFamily;
    final Widget dot;
    if (stopIndex != null) {
      dot = Container(
        width: 16,
        height: 16,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: palette.surface,
          border: Border.all(color: palette.iris, width: 2),
        ),
        child: Text(
          '$stopIndex',
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            color: palette.iris,
            height: 1,
          ),
        ),
      );
    } else {
      dot = Container(
        width: 11,
        height: 11,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isFirst ? palette.coral : palette.aqua,
        ),
      );
    }

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 20,
            child: Column(
              children: [
                const SizedBox(height: 5),
                dot,
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      color: palette.line,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (caption != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        caption!,
                        style: TextStyle(
                          fontFamily: fontFamily,
                          fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: palette.secondary,
                        ),
                      ),
                    ),
                  Text(
                    label,
                    style: TextStyle(
                      fontFamily: fontFamily,
                      fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: palette.ink,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PrimaryPillButton extends StatelessWidget {
  const _PrimaryPillButton({
    required this.label,
    required this.palette,
    required this.onPressed,
  });

  final String label;
  final HeritageHomePalette palette;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final fontFamily =
        isArabic ? AppTextStyles.arabicFontFamily : AppTextStyles.fontFamily;
    return SizedBox(
      height: 54,
      width: double.infinity,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: palette.iris,
          foregroundColor: Colors.white,
          disabledBackgroundColor: palette.iris.withValues(alpha: 0.45),
          disabledForegroundColor: Colors.white.withValues(alpha: 0.9),
          elevation: 0,
          shape: const StadiumBorder(),
          textStyle: TextStyle(
            fontFamily: fontFamily,
            fontFamilyFallback: AppTextStyles.fontFamilyFallback,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        onPressed: onPressed,
        child: Text(label, textAlign: TextAlign.center),
      ),
    );
  }
}

class _SecondaryPillButton extends StatelessWidget {
  const _SecondaryPillButton({
    required this.icon,
    required this.label,
    required this.palette,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final HeritageHomePalette palette;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final fontFamily =
        isArabic ? AppTextStyles.arabicFontFamily : AppTextStyles.fontFamily;
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        backgroundColor: palette.surface,
        foregroundColor: palette.ink,
        side: BorderSide(color: palette.line),
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        shape: const StadiumBorder(),
        textStyle: TextStyle(
          fontFamily: fontFamily,
          fontFamilyFallback: AppTextStyles.fontFamilyFallback,
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      onPressed: onPressed,
      icon: Icon(icon, size: 17, color: palette.iris),
      label: Text(label),
    );
  }
}

class _AsyncCashButton extends StatefulWidget {
  const _AsyncCashButton({
    required this.label,
    required this.onPressed,
    required this.filled,
    required this.palette,
    this.disabled = false,
  });

  final String label;
  final Future<void> Function() onPressed;
  final bool filled;
  final HeritageHomePalette palette;
  final bool disabled;

  @override
  State<_AsyncCashButton> createState() => _AsyncCashButtonState();
}

class _AsyncCashButtonState extends State<_AsyncCashButton> {
  bool _running = false;

  Future<void> _handle() async {
    if (_running || widget.disabled) return;
    setState(() => _running = true);
    try {
      await widget.onPressed();
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final fontFamily =
        isArabic ? AppTextStyles.arabicFontFamily : AppTextStyles.fontFamily;
    final p = widget.palette;
    final fg = widget.filled ? Colors.white : p.iris;
    final child = _running
        ? Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  valueColor: AlwaysStoppedAnimation<Color>(fg),
                ),
              ),
              const SizedBox(width: 10),
              Flexible(child: Text(widget.label)),
            ],
          )
        : Text(widget.label, textAlign: TextAlign.center);
    final callback = _running || widget.disabled ? null : _handle;
    if (widget.filled) {
      return SizedBox(
        height: 54,
        width: double.infinity,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: p.iris,
            foregroundColor: Colors.white,
            disabledBackgroundColor: p.iris.withValues(alpha: 0.55),
            disabledForegroundColor: Colors.white,
            elevation: 0,
            shape: const StadiumBorder(),
            textStyle: TextStyle(
              fontFamily: fontFamily,
              fontFamilyFallback: AppTextStyles.fontFamilyFallback,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          onPressed: callback,
          child: child,
        ),
      );
    }
    return SizedBox(
      height: 50,
      width: double.infinity,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          backgroundColor: p.surface,
          foregroundColor: p.iris,
          side: BorderSide(color: p.iris.withValues(alpha: 0.45)),
          shape: const StadiumBorder(),
          textStyle: TextStyle(
            fontFamily: fontFamily,
            fontFamilyFallback: AppTextStyles.fontFamilyFallback,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        onPressed: callback,
        child: child,
      ),
    );
  }
}
