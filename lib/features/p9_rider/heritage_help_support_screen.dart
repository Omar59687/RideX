import 'dart:async';

import 'package:intl/intl.dart' show NumberFormat;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/features/history/data/rider_history_summary_repository.dart';
import 'package:ridex/features/history/presentation/providers/rider_history_summary_provider.dart';
import 'package:ridex/features/history/presentation/widgets/heritage_history_icons.dart';
import 'package:ridex/features/p9_rider/rider_profile_help_contract.dart';
import 'package:ridex/features/p9_rider/rider_workspace_controller.dart';
import 'package:ridex/features/profile/presentation/widgets/heritage_account_icons.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_saved_place_icons.dart';

const List<String> _helpArabicMonths = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

const List<String> _helpEnglishMonths = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

class _HelpFaqItem {
  const _HelpFaqItem({
    required this.qEn,
    required this.aEn,
    required this.qAr,
    required this.aAr,
  });

  final String qEn;
  final String aEn;
  final String qAr;
  final String aAr;
}

class _HelpTopicSpec {
  const _HelpTopicSpec({
    required this.id,
    required this.category,
    required this.titleEn,
    required this.titleAr,
    required this.faqs,
  });

  final String id;
  final RiderHelpCategory category;
  final String titleEn;
  final String titleAr;
  final List<_HelpFaqItem> faqs;
}

const List<_HelpTopicSpec> _helpTopics = [
  _HelpTopicSpec(
    id: 'trip',
    category: RiderHelpCategory.trip,
    titleEn: 'Trip & ride issues',
    titleAr: 'مشاكل الرحلة والمسار',
    faqs: [
      _HelpFaqItem(
        qEn: 'My driver took a longer route or did not arrive',
        aEn:
            'Open a trip support request with your trip reference so our team can review route and arrival logs.',
        qAr: 'سلك السائق مساراً أطول أو لم يصل',
        aAr:
            'افتح طلب دعم مرتبط برقم الرحلة ليتمكن فريقنا من مراجعة سجل المسار والوصول.',
      ),
      _HelpFaqItem(
        qEn: 'I had a safety concern during my ride',
        aEn:
            'Submit an urgent trip support request right away with the trip details so our safety team prioritizes it.',
        qAr: 'واجهت مشكلة تتعلق بالسلامة أثناء الرحلة',
        aAr:
            'أرسل طلب دعم عاجل فوراً مع تفاصيل الرحلة ليمنحه فريق السلامة الأولوية القصوى.',
      ),
    ],
  ),
  _HelpTopicSpec(
    id: 'payments',
    category: RiderHelpCategory.payment,
    titleEn: 'Payments & fares',
    titleAr: 'الدفع والأجرة',
    faqs: [
      _HelpFaqItem(
        qEn: 'How are RideX fares calculated in Jordan?',
        aEn:
            'Fares are locked before booking confirmation based on estimated distance, duration, and selected ride tier in JOD.',
        qAr: 'كيف تُحسب أجرة رحلات RideX في الأردن؟',
        aAr:
            'يتم تثبيت الأجرة قبل تأكيد الحجز بناءً على المسافة المقدّرة والمدة وفئة الرحلة بالدينار الأردني.',
      ),
      _HelpFaqItem(
        qEn: 'Where can I download my trip receipt?',
        aEn:
            'Open Activity, tap any completed ride, and choose Download receipt to save or share a PDF copy.',
        qAr: 'أين أجد إيصال رحلتي؟',
        aAr:
            'افتح النشاط، اختر أي رحلة مكتملة، ثم اضغط على تحميل الإيصال لحفظ أو مشاركة نسخة PDF.',
      ),
    ],
  ),
  _HelpTopicSpec(
    id: 'account',
    category: RiderHelpCategory.account,
    titleEn: 'Account & security',
    titleAr: 'الحساب والأمان',
    faqs: [
      _HelpFaqItem(
        qEn: 'How do I update my display name?',
        aEn:
            'Go to Account → Personal information to update your display name. Your email stays bound to your login identity.',
        qAr: 'كيف أعدّل اسمي الظاهر؟',
        aAr:
            'انتقل إلى الحساب ثم المعلومات الشخصية لتعديل اسمك. يبقى البريد الإلكتروني مرتبطاً بهوية الدخول.',
      ),
      _HelpFaqItem(
        qEn: 'How do I protect my account if I lose my device?',
        aEn:
            'Reset your password from the Sign in screen and submit an account security request so we can assist.',
        qAr: 'كيف أحمي حسابي عند فقدان جهازي؟',
        aAr:
            'أعد تعيين كلمة المرور من شاشة تسجيل الدخول وأرسل طلب دعم لأمان الحساب لمساعدتك.',
      ),
    ],
  ),
  _HelpTopicSpec(
    id: 'lost',
    category: RiderHelpCategory.trip,
    titleEn: 'Lost belongings',
    titleAr: 'المفقودات',
    faqs: [
      _HelpFaqItem(
        qEn: 'I left an item in the vehicle',
        aEn:
            'Submit a trip support request describing the item and the ride so support can coordinate with your driver.',
        qAr: 'نسيت غرضاً داخل السيارة',
        aAr:
            'أرسل طلب دعم مرتبط بالرحلة مع وصف الغرض ليتمكن فريق الدعم من التنسيق مع السائق.',
      ),
    ],
  ),
];

/// Approved RideX Heritage Help & Support — Option A.
///
/// Backed by canonical Phase 9 [riderWorkspaceProvider] (`RiderWorkspaceController`
/// & `p9RiderProfileRepositoryProvider`) and [riderTripHistoryControllerProvider]
/// for the latest verified trip summary. Never simulates submissions or fabricates
/// support phone numbers/emails.
class HeritageHelpSupportScreen extends ConsumerStatefulWidget {
  const HeritageHelpSupportScreen({
    super.key,
    this.initialTripId,
  });

  final String? initialTripId;

  @override
  ConsumerState<HeritageHelpSupportScreen> createState() =>
      _HeritageHelpSupportScreenState();
}

class _HeritageHelpSupportScreenState
    extends ConsumerState<HeritageHelpSupportScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String? _expandedTopicId;
  bool _openedInitialTripSheet = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final tripId = widget.initialTripId?.trim();
      if (tripId != null && tripId.isNotEmpty && !_openedInitialTripSheet) {
        _openedInitialTripSheet = true;
        _openCreateRequestSheet(
          initialCategory: RiderHelpCategory.trip,
          initialTripId: tripId,
        );
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openCreateRequestSheet({
    RiderHelpCategory initialCategory = RiderHelpCategory.other,
    String? initialTripId,
  }) async {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final controller = ref.read(riderWorkspaceProvider);

    final subjectCtrl = TextEditingController();
    final messageCtrl = TextEditingController();
    final tripIdCtrl = TextEditingController(text: initialTripId ?? '');
    var category = initialCategory;
    var priority = RiderHelpPriority.normal;
    String? localError;
    var submitting = false;
    ModalRoute<dynamic>? sheetRoute;

    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: false,
        backgroundColor: palette.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (sheetContext) {
          sheetRoute = ModalRoute.of(sheetContext);
          return StatefulBuilder(
            builder: (sheetContext, setSheetState) {
              Future<void> submit() async {
                if (submitting) return;
                final subject = subjectCtrl.text.trim();
                final message = messageCtrl.text.trim();
                if (subject.isEmpty) {
                  setSheetState(() {
                    localError = isArabic
                        ? 'يرجى إدخال عنوان للطلب.'
                        : 'Please enter a subject for your request.';
                  });
                  return;
                }
                if (message.isEmpty) {
                  setSheetState(() {
                    localError = isArabic
                        ? 'يرجى وصف المشكلة بالتفصيل.'
                        : 'Please describe your issue.';
                  });
                  return;
                }

                setSheetState(() {
                  submitting = true;
                  localError = null;
                });

                final ok = await controller.createHelp(
                  RiderHelpDraft(
                    category: category,
                    priority: priority,
                    subject: subject,
                    message: message,
                    tripId: tripIdCtrl.text.trim().isEmpty
                        ? null
                        : tripIdCtrl.text.trim(),
                  ),
                );

                if (!sheetContext.mounted) return;

                if (ok) {
                  Navigator.of(sheetContext).pop();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          isArabic
                              ? 'تم إرسال طلب الدعم وحفظه بنجاح.'
                              : 'Support request submitted.',
                        ),
                      ),
                    );
                  }
                } else {
                  setSheetState(() {
                    submitting = false;
                    localError = controller.actionError ??
                        (isArabic
                            ? 'تعذر إرسال طلب الدعم. يرجى المحاولة مرة أخرى.'
                            : 'Unable to submit support request. Please retry.');
                  });
                }
              }

              return Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  14,
                  20,
                  MediaQuery.viewInsetsOf(sheetContext).bottom + 24,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: palette.line,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        isArabic ? 'تواصل مع الدعم' : 'Contact support',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: palette.ink,
                        ),
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<RiderHelpCategory>(
                        key: const Key('help-category-field'),
                        isExpanded: true,
                        initialValue: category,
                        decoration: InputDecoration(
                          labelText: isArabic ? 'التصنيف' : 'Category',
                          filled: true,
                          fillColor: palette.bg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        items: RiderHelpCategory.values
                            .map(
                              (c) => DropdownMenuItem(
                                value: c,
                                child:
                                    Text(_categoryLabel(c, isArabic: isArabic)),
                              ),
                            )
                            .toList(),
                        onChanged: submitting
                            ? null
                            : (v) {
                                if (v != null) {
                                  setSheetState(() => category = v);
                                }
                              },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<RiderHelpPriority>(
                        key: const Key('help-priority-field'),
                        isExpanded: true,
                        initialValue: priority,
                        decoration: InputDecoration(
                          labelText: isArabic ? 'الأولوية' : 'Priority',
                          filled: true,
                          fillColor: palette.bg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        items: RiderHelpPriority.values
                            .map(
                              (p) => DropdownMenuItem(
                                value: p,
                                child:
                                    Text(_priorityLabel(p, isArabic: isArabic)),
                              ),
                            )
                            .toList(),
                        onChanged: submitting
                            ? null
                            : (v) {
                                if (v != null) {
                                  setSheetState(() => priority = v);
                                }
                              },
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('help-subject-field'),
                        controller: subjectCtrl,
                        enabled: !submitting,
                        decoration: InputDecoration(
                          labelText: isArabic ? 'الموضوع' : 'Subject',
                          filled: true,
                          fillColor: palette.bg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('help-message-field'),
                        controller: messageCtrl,
                        enabled: !submitting,
                        maxLines: 3,
                        decoration: InputDecoration(
                          labelText:
                              isArabic ? 'كيف يمكننا مساعدتك؟' : 'Message',
                          filled: true,
                          fillColor: palette.bg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('help-trip-id-field'),
                        controller: tripIdCtrl,
                        readOnly: initialTripId != null,
                        enabled: !submitting,
                        decoration: InputDecoration(
                          labelText: isArabic
                              ? 'رقم الرحلة (اختياري)'
                              : 'Trip ID (optional)',
                          filled: true,
                          fillColor: palette.bg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                      if (localError != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          localError!,
                          key: const Key('help-form-error'),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: palette.coral,
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      FilledButton(
                        key: const Key('help-submit-button'),
                        onPressed: submitting ? null : submit,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(double.infinity, 52),
                          backgroundColor: const Color(0xFF625BF6),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: submitting
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                isArabic ? 'إرسال الطلب' : 'Submit request',
                                style: const TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      );
    } finally {
      final route = sheetRoute;
      if (route != null) {
        unawaited(
          route.completed.whenComplete(() {
            subjectCtrl.dispose();
            messageCtrl.dispose();
            tripIdCtrl.dispose();
          }),
        );
      } else {
        subjectCtrl.dispose();
        messageCtrl.dispose();
        tripIdCtrl.dispose();
      }
    }
  }

  Future<void> _openSupportRequestsSheet() async {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final controller = ref.read(riderWorkspaceProvider);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      backgroundColor: palette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => ListenableBuilder(
        listenable: controller,
        builder: (sheetContext, _) {
          final state = controller;
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.78,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: palette.line,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      isArabic
                          ? 'طلبات الدعم الخاصة بي'
                          : 'My support requests',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (state.requests.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Text(
                          isArabic
                              ? 'لا توجد طلبات دعم بعد.'
                              : 'No support requests yet.',
                          key: const Key('help-requests-empty'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14.5,
                            color: palette.secondary,
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: state.requests.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final req = state.requests[index];
                            final persisted =
                                req.delivery == RiderHelpDelivery.persisted;
                            return Container(
                              key: Key('help-request-${req.id}'),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: palette.bg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: palette.line),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          req.subject,
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                            color: palette.ink,
                                          ),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: palette.soft,
                                          borderRadius:
                                              BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          _statusLabel(
                                            req.status,
                                            isArabic: isArabic,
                                          ),
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: palette.iris,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    req.message,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      color: palette.secondary,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    persisted
                                        ? (isArabic
                                            ? 'محفوظ لدى فريق الدعم'
                                            : 'Saved with support')
                                        : (isArabic
                                            ? 'معاينة محلية فقط'
                                            : 'Local preview only'),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: palette.secondary,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    if (state.canLoadMore || state.isLoadingMore) ...[
                      const SizedBox(height: 12),
                      OutlinedButton(
                        key: const Key('help-requests-load-more'),
                        onPressed:
                            state.canLoadMore ? controller.loadMoreHelp : null,
                        child: Text(
                          state.isLoadingMore
                              ? (isArabic ? 'جارٍ التحميل...' : 'Loading…')
                              : (isArabic ? 'تحميل المزيد' : 'Load more'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final state = ref.watch(riderWorkspaceProvider);
    final controller = ref.read(riderWorkspaceProvider);

    final query = _searchQuery.trim().toLowerCase();
    final filteredTopics = query.isEmpty
        ? _helpTopics
        : _helpTopics.where((topic) {
            final t = '${topic.titleEn} ${topic.titleAr}'.toLowerCase();
            if (t.contains(query)) return true;
            return topic.faqs.any((f) => '${f.qEn} ${f.aEn} ${f.qAr} ${f.aAr}'
                .toLowerCase()
                .contains(query));
          }).toList(growable: false);

    final latest = ref.watch(latestRiderHistorySummaryProvider);
    final latestTrip =
        latest.isLoading || latest.hasError ? null : latest.valueOrNull;
    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header row (.ntf-header)
              Row(
                children: [
                  Transform.translate(
                    offset: Offset(isRtl ? 8 : -8, 0),
                    child: Semantics(
                      button: true,
                      label: isArabic ? 'رجوع' : 'Back',
                      child: InkWell(
                        key: const ValueKey('help-back-button'),
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          if (Navigator.of(context).canPop()) {
                            Navigator.of(context).pop();
                          } else {
                            context.go('/rider/profile');
                          }
                        },
                        child: SizedBox(
                          width: 38,
                          height: 38,
                          child: Center(
                            child: HeritageHistoryIcon.backArrow(
                              size: 22,
                              color: palette.ink,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    child: Text(
                      isArabic ? 'المساعدة والدعم' : 'Help & support',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: isArabic ? 0 : -0.6,
                        color: palette.ink,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              Expanded(
                child: switch (state.phase) {
                  RiderWorkspacePhase.loading => const Center(
                      child: CircularProgressIndicator(
                        key: Key('help-loading'),
                      ),
                    ),
                  RiderWorkspacePhase.signedOut => Center(
                      child: Text(
                        isArabic
                            ? 'سجّل الدخول لعرض المساعدة وطلبات الدعم.'
                            : 'Sign in to view Help & Support.',
                        style: TextStyle(color: palette.secondary),
                      ),
                    ),
                  RiderWorkspacePhase.expired => Center(
                      child: Text(
                        isArabic
                            ? 'انتهت جلستك. يرجى تسجيل الدخول مرة أخرى.'
                            : 'Your session expired. Sign in again.',
                        style: TextStyle(color: palette.secondary),
                      ),
                    ),
                  RiderWorkspacePhase.error => Center(
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(22),
                        decoration: BoxDecoration(
                          color: palette.surface,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: palette.line),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              isArabic
                                  ? 'تعذر تحميل المساعدة والدعم.'
                                  : 'Help & support is unavailable.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: palette.ink,
                              ),
                            ),
                            const SizedBox(height: 12),
                            FilledButton(
                              key: const Key('help-retry-button'),
                              onPressed: controller.load,
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF625BF6),
                                foregroundColor: Colors.white,
                                shape: const StadiumBorder(),
                              ),
                              child:
                                  Text(isArabic ? 'إعادة المحاولة' : 'Retry'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  RiderWorkspacePhase.ready => ListView(
                      key: const Key('help-content'),
                      padding: const EdgeInsets.only(bottom: 12),
                      children: [
                        Text(
                          isArabic ? 'كيف يمكننا مساعدتك؟' : 'How can we help?',
                          style: TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                            letterSpacing: isArabic ? 0 : -0.6,
                            color: palette.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          isArabic
                              ? 'نحن هنا لمساعدتك في كل رحلة.'
                              : "We're here for your journey.",
                          style: TextStyle(
                            fontSize: 14,
                            color: palette.secondary,
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Search bar
                        TextField(
                          key: const ValueKey('help-search-field'),
                          controller: _searchController,
                          onChanged: (v) => setState(() => _searchQuery = v),
                          decoration: InputDecoration(
                            hintText:
                                isArabic ? 'ابحث عن مساعدة' : 'Search for help',
                            hintStyle: TextStyle(
                              fontSize: 14.5,
                              color: palette.secondary,
                            ),
                            prefixIcon: Padding(
                              padding: const EdgeInsets.all(14),
                              child: HeritageAccountIcon.search(
                                size: 18,
                                color: palette.secondary,
                              ),
                            ),
                            filled: true,
                            fillColor: palette.surface,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 13,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide(color: palette.line),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide(color: palette.line),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide(color: palette.iris),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),

                        // Latest verified ride card (only when rider has a real trip)
                        if (query.isEmpty && latest.isLoading)
                          const LinearProgressIndicator(),
                        if (query.isEmpty && latest.hasError)
                          TextButton(
                            onPressed: () => ref
                                .invalidate(latestRiderHistorySummaryProvider),
                            child: Text(isArabic
                                ? 'إعادة تحميل أحدث رحلة'
                                : 'Retry loading latest ride'),
                          ),
                        if (latestTrip != null && query.isEmpty) ...[
                          Text(
                            isArabic ? 'أحدث رحلة لك' : 'Your latest ride',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: palette.ink,
                            ),
                          ),
                          const SizedBox(height: 10),
                          _LatestRideSupportCard(
                            trip: latestTrip,
                            palette: palette,
                            isArabic: isArabic,
                            onGetHelp: () => _openCreateRequestSheet(
                              initialCategory: RiderHelpCategory.trip,
                              initialTripId: latestTrip.tripId,
                            ),
                          ),
                          const SizedBox(height: 20),
                        ],

                        // Help topics (expandable FAQ accordion)
                        Text(
                          isArabic ? 'مواضيع المساعدة' : 'Help topics',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: palette.ink,
                          ),
                        ),
                        const SizedBox(height: 6),

                        if (filteredTopics.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 20),
                            child: Text(
                              isArabic
                                  ? 'لم يتم العثور على مواضيع مطابقة. يمكنك التواصل مع الدعم أدناه.'
                                  : 'No matching help topics found. You can contact support below.',
                              style: TextStyle(
                                fontSize: 14,
                                color: palette.secondary,
                              ),
                            ),
                          )
                        else
                          for (var i = 0; i < filteredTopics.length; i++)
                            _ExpandableTopicRow(
                              key: ValueKey(
                                  'help-topic-${filteredTopics[i].id}'),
                              topic: filteredTopics[i],
                              expanded:
                                  _expandedTopicId == filteredTopics[i].id ||
                                      query.isNotEmpty,
                              palette: palette,
                              isArabic: isArabic,
                              showDivider: i < filteredTopics.length - 1,
                              onToggle: () => setState(() {
                                _expandedTopicId =
                                    _expandedTopicId == filteredTopics[i].id
                                        ? null
                                        : filteredTopics[i].id;
                              }),
                              onContactCategory: () => _openCreateRequestSheet(
                                initialCategory: filteredTopics[i].category,
                              ),
                            ),
                      ],
                    ),
                },
              ),

              if (state.phase == RiderWorkspacePhase.ready) ...[
                const SizedBox(height: 10),
                FilledButton(
                  key: const Key('help-contact-support-button'),
                  onPressed: () => _openCreateRequestSheet(),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(double.infinity, 52),
                    backgroundColor: const Color(0xFF625BF6),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    elevation: 0,
                  ),
                  child: Text(
                    isArabic ? 'تواصل مع الدعم' : 'Contact support',
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Center(
                  child: TextButton(
                    key: const Key('help-view-requests-button'),
                    onPressed: _openSupportRequestsSheet,
                    child: Text(
                      isArabic
                          ? 'عرض طلبات الدعم الخاصة بي'
                          : 'View my support requests',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: palette.iris,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LatestRideSupportCard extends StatelessWidget {
  const _LatestRideSupportCard({
    required this.trip,
    required this.palette,
    required this.isArabic,
    required this.onGetHelp,
  });

  final RiderHistorySummary trip;
  final HeritageHomePalette palette;
  final bool isArabic;
  final VoidCallback onGetHelp;

  @override
  Widget build(BuildContext context) {
    final date = (trip.completedAt ?? trip.createdAt).toLocal();
    final month = isArabic
        ? _helpArabicMonths[date.month - 1]
        : _helpEnglishMonths[date.month - 1];
    final tierLabel = switch (trip.vehicleTypeCode?.toLowerCase()) {
      'economy' => isArabic ? 'اقتصادي' : 'Economy',
      'comfort' => isArabic ? 'مريح' : 'Comfort',
      'xl' => isArabic ? 'كبير' : 'XL',
      _ => null,
    };
    final day =
        NumberFormat.decimalPattern(isArabic ? 'ar' : 'en').format(date.day);
    final detail =
        ['$day $month', if (tierLabel != null) tierLabel].join(' · ');
    final fareFils = trip.fareFils;
    final fareLabel = fareFils != null && trip.currency == 'JOD'
        ? '${(fareFils / 1000).toStringAsFixed(2)} ${isArabic ? 'د.أ' : 'JOD'}'
        : null;

    return Container(
      key: const ValueKey('help-latest-ride-card'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.line),
        boxShadow: const [
          BoxShadow(
              color: Color(0x0A242233), blurRadius: 12, offset: Offset(0, 3)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: palette.soft,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: HeritageBatch6Icon.car(size: 20, color: palette.iris),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trip.destinationLabel ??
                          (isArabic ? 'رحلة RideX' : 'RideX Trip'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: palette.secondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (fareLabel != null) ...[
                const SizedBox(width: 8),
                Text(
                  fareLabel,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: palette.ink,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: palette.line),
          const SizedBox(height: 10),
          InkWell(
            key: const ValueKey('help-latest-ride-action'),
            onTap: onGetHelp,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      isArabic
                          ? 'المساعدة بخصوص هذه الرحلة'
                          : 'Get help with this ride',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: palette.iris,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  HeritageAccountIcon.chevron(size: 16, color: palette.iris),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExpandableTopicRow extends StatelessWidget {
  const _ExpandableTopicRow({
    super.key,
    required this.topic,
    required this.expanded,
    required this.palette,
    required this.isArabic,
    required this.showDivider,
    required this.onToggle,
    required this.onContactCategory,
  });

  final _HelpTopicSpec topic;
  final bool expanded;
  final HeritageHomePalette palette;
  final bool isArabic;
  final bool showDivider;
  final VoidCallback onToggle;
  final VoidCallback onContactCategory;

  Widget _icon() => switch (topic.id) {
        'trip' => HeritageBatch6Icon.car(size: 19, color: palette.iris),
        'payments' => HeritageAccountIcon.card(size: 19, color: palette.iris),
        'account' => HeritageAccountIcon.user(size: 19, color: palette.iris),
        _ => HeritageBatch6Icon.shoppingBag(size: 19, color: palette.iris),
      };

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: onToggle,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 13),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: palette.soft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: _icon(),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    isArabic ? topic.titleAr : topic.titleEn,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                    ),
                  ),
                ),
                Transform.rotate(
                  angle: expanded ? 1.5708 : 0,
                  child: HeritageAccountIcon.chevron(
                    size: 16,
                    color: palette.secondary.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (expanded)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: palette.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < topic.faqs.length; i++) ...[
                    if (i > 0) ...[
                      const SizedBox(height: 10),
                      Divider(height: 1, color: palette.line),
                      const SizedBox(height: 10),
                    ],
                    Text(
                      isArabic ? topic.faqs[i].qAr : topic.faqs[i].qEn,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isArabic ? topic.faqs[i].aAr : topic.faqs[i].aEn,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.4,
                        color: palette.secondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: onContactCategory,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor: palette.iris,
                    ),
                    child: Text(
                      isArabic
                          ? 'فتح طلب دعم في هذا الموضوع'
                          : 'Open a support request for this topic',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (showDivider) Divider(height: 1, color: palette.line),
      ],
    );
  }
}

String _categoryLabel(RiderHelpCategory c, {required bool isArabic}) =>
    switch (c) {
      RiderHelpCategory.trip => isArabic ? 'رحلة' : 'Trip',
      RiderHelpCategory.payment => isArabic ? 'دفع وأجرة' : 'Payment',
      RiderHelpCategory.account => isArabic ? 'حساب وأمان' : 'Account',
      RiderHelpCategory.safety => isArabic ? 'سلامة' : 'Safety',
      RiderHelpCategory.other => isArabic ? 'أخرى' : 'Other',
    };

String _priorityLabel(RiderHelpPriority p, {required bool isArabic}) =>
    switch (p) {
      RiderHelpPriority.low => isArabic ? 'منخفضة' : 'Low',
      RiderHelpPriority.normal => isArabic ? 'عادية' : 'Normal',
      RiderHelpPriority.high => isArabic ? 'عالية' : 'High',
      RiderHelpPriority.urgent => isArabic ? 'عاجلة' : 'Urgent',
    };

String _statusLabel(RiderHelpStatus s, {required bool isArabic}) => switch (s) {
      RiderHelpStatus.open => isArabic ? 'مفتوح' : 'Open',
      RiderHelpStatus.inProgress => isArabic ? 'قيد المراجعة' : 'In review',
      RiderHelpStatus.resolved => isArabic ? 'تم الحل' : 'Resolved',
    };
