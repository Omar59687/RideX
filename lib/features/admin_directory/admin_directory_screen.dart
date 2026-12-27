import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:ridex/core/providers/admin_directory_provider.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/features/p9_backend/admin_contract.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:url_launcher/url_launcher.dart';

import 'admin_directory_contract.dart';
import 'admin_heritage_icon.dart';
import 'admin_heritage_shell.dart';

enum AdminDirectorySection { riders, drivers, applications }

class AdminDirectoryScreen extends ConsumerWidget {
  const AdminDirectoryScreen({super.key, required this.section});
  final AdminDirectorySection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gateway = ref.watch(adminDirectoryProvider);
    final session = ref.watch(sessionControllerProvider);
    if (gateway == null || !gateway.isCurrent) {
      return AdminHeritagePage(
        children: [
          AdminPageTitle(
            _title(context, section),
            adminText(
              context,
              'Admin access could not be verified.',
              'تعذر التحقق من صلاحية المشرف.',
            ),
          ),
        ],
      );
    }
    return _DirectoryBody(
      key: ValueKey((session, gateway, section)),
      gateway: gateway,
      section: section,
    );
  }
}

String _title(BuildContext c, AdminDirectorySection section) =>
    switch (section) {
      AdminDirectorySection.riders => adminText(c, 'Riders', 'الركاب'),
      AdminDirectorySection.drivers => adminText(c, 'Drivers', 'السائقون'),
      AdminDirectorySection.applications => adminText(
          c,
          'Driver applications',
          'طلبات السائقين',
        ),
    };

class _DirectoryBody extends ConsumerStatefulWidget {
  const _DirectoryBody({
    super.key,
    required this.gateway,
    required this.section,
  });
  final AdminDirectoryGateway gateway;
  final AdminDirectorySection section;
  @override
  ConsumerState<_DirectoryBody> createState() => _DirectoryBodyState();
}

class _DirectoryBodyState extends ConsumerState<_DirectoryBody> {
  final _search = TextEditingController();
  Timer? _debounce;
  int _generation = 0;
  bool _loading = true, _busy = false;
  String? _error, _notice;
  late String _filter;
  List<AdminDirectoryPerson> _people = const [];
  List<AdminDriverApplication> _applications = const [];
  Map<String, int> _counts = const {};
  AdminDirectoryCursor? _next;
  AdminCursor? _appNext;

  bool get _apps => widget.section == AdminDirectorySection.applications;
  bool get _riders => widget.section == AdminDirectorySection.riders;
  bool get _current => mounted && widget.gateway.isCurrent;
  bool get _hasMore => _apps ? _appNext != null : _next != null;

  @override
  void initState() {
    super.initState();
    _filter = _apps ? 'pending' : 'all';
    scheduleMicrotask(() {
      if (_current) _load();
    });
  }

  @override
  void dispose() {
    _generation++;
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  String t(String en, String ar) => adminText(context, en, ar);
  String _failure(Object error) {
    if (error is AdminDirectoryException) {
      return switch (error.failure) {
        AdminDirectoryFailure.denied || AdminDirectoryFailure.expired => t(
            'Admin access expired or was denied.',
            'انتهت صلاحية المشرف أو رُفض الوصول.',
          ),
        AdminDirectoryFailure.stale => t(
            'The record changed. Refresh before trying again.',
            'تغير السجل. حدّث البيانات قبل المحاولة.',
          ),
        AdminDirectoryFailure.invalid => t(
            'Check the request and try again.',
            'تحقق من الطلب وحاول مجددًا.',
          ),
        AdminDirectoryFailure.unavailable => t(
            'This service is unavailable. Refresh to try again.',
            'الخدمة غير متاحة. حدّث للمحاولة مجددًا.',
          ),
      };
    }
    return t('The request could not be confirmed.', 'تعذر تأكيد الطلب.');
  }

  Future<void> _load({bool more = false}) async {
    if (!_current || _busy) return;
    final generation = ++_generation;
    final filter = _filter;
    final query = _search.text.trim();
    final cursor = more ? _next : null;
    final appCursor = more ? _appNext : null;
    setState(() {
      _loading = true;
      _error = null;
      if (!more) {
        _people = const [];
        _applications = const [];
        _counts = const {};
        _next = null;
        _appNext = null;
      }
    });
    bool owns() => _current && generation == _generation;
    try {
      if (_apps) {
        final page = await widget.gateway.readApplications(
          filter,
          cursor: appCursor,
        );
        if (!owns()) return;
        if (page.items.any((a) => a.status != filter || a.version < 1)) {
          throw const AdminDirectoryException(
            AdminDirectoryFailure.unavailable,
          );
        }
        if (appCursor != null &&
            page.nextCursor != null &&
            !(page.nextCursor!.createdAt.isBefore(appCursor.createdAt) ||
                (page.nextCursor!.createdAt == appCursor.createdAt &&
                    page.nextCursor!.id.compareTo(appCursor.id) < 0))) {
          throw const AdminDirectoryException(
            AdminDirectoryFailure.unavailable,
          );
        }
        setState(() {
          final known = _applications.map((a) => a.driverUserId).toSet();
          _applications = [
            ...(more ? _applications : <AdminDriverApplication>[]),
            ...page.items.where(
              (a) => !more || !known.contains(a.driverUserId),
            ),
          ];
          _appNext = page.nextCursor;
        });
      } else {
        final page = await widget.gateway.readDirectory(
          _riders ? AdminDirectoryRole.rider : AdminDirectoryRole.driver,
          _filter,
          query,
          cursor: cursor,
        );
        if (!owns()) return;
        setState(() {
          final known = _people.map((p) => p.id).toSet();
          _people = [
            ...(more ? _people : <AdminDirectoryPerson>[]),
            ...page.people.where((p) => !more || !known.contains(p.id)),
          ];
          _counts = page.counts;
          _next = page.next;
        });
      }
    } on Object catch (error) {
      if (owns()) {
        setState(() {
          _error = _failure(error);
          if (error is AdminDirectoryException &&
              (error.failure == AdminDirectoryFailure.denied ||
                  error.failure == AdminDirectoryFailure.expired)) {
            _people = const [];
            _applications = const [];
            _counts = const {};
            _next = null;
            _appNext = null;
          }
        });
      }
    } finally {
      if (owns()) setState(() => _loading = false);
    }
  }

  void _changeFilter(String value) {
    if (_busy || value == _filter) return;
    _debounce?.cancel();
    setState(() {
      _filter = value;
      _notice = null;
    });
    _load();
  }

  void _searchChanged(String value) {
    _debounce?.cancel();
    _generation++;
    setState(() {
      _people = const [];
      _counts = const {};
      _next = null;
      _loading = true;
      _error = null;
      _notice = null;
    });
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (_current) _load();
    });
  }

  String _label(String? value) => switch (value) {
        'all' => t('All', 'الكل'),
        'active' => t('Active', 'نشط'),
        'suspended' => t('Suspended', 'موقوف'),
        'available' => t('Available', 'متاح'),
        'reserved' => t('Reserved', 'محجوز'),
        'onTrip' => t('On trip', 'في رحلة'),
        'offline' => t('Offline', 'غير متصل'),
        'pending' => t('Pending', 'قيد الانتظار'),
        'approved' => t('Approved', 'مقبول'),
        'rejected' => t('Rejected', 'مرفوض'),
        _ => t('Unavailable', 'غير متاح'),
      };

  @override
  Widget build(BuildContext context) {
    final p = HeritageHomePalette.of(context);
    final filters = _apps
        ? ['pending', 'approved', 'rejected']
        : _riders
            ? ['all', 'active', 'suspended']
            : [
                'all',
                'available',
                'onTrip',
                'offline',
              ];
    final subtitle = _apps
        ? t(
            'Review requests to become a driver.',
            'مراجعة طلبات الانضمام كسائق.',
          )
        : _riders
            ? t(
                'Manage registered rider accounts.',
                'إدارة حسابات الركاب المسجلين.',
              )
            : t(
                'Manage registered driver accounts.',
                'إدارة حسابات السائقين المسجلين.',
              );
    return AdminHeritagePage(
      children: [
        AdminPageTitle(_title(context, widget.section), subtitle),
        _hero(p),
        if (!_apps) ...[
          TextField(
            controller: _search,
            onChanged: _searchChanged,
            maxLength: 100,
            style: TextStyle(color: p.ink, fontSize: 14),
            decoration: InputDecoration(
              counterText: '',
              hintText: _riders
                  ? t(
                      'Search name, email or user ID',
                      'ابحث بالاسم أو البريد أو المعرّف',
                    )
                  : t(
                      'Search driver, vehicle or plate',
                      'ابحث بالسائق أو السيارة أو اللوحة',
                    ),
              hintStyle: TextStyle(color: p.secondary, fontSize: 14),
              prefixIcon: Padding(
                padding: const EdgeInsets.all(13),
                child: AdminHeritageIcon(
                  'search',
                  size: 18,
                  color: p.secondary,
                ),
              ),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: t('Clear search', 'مسح البحث'),
                      onPressed: () {
                        _search.clear();
                        _searchChanged('');
                      },
                      icon: Icon(Icons.close, size: 18, color: p.secondary),
                    ),
              filled: true,
              fillColor: p.surface,
              contentPadding: const EdgeInsets.symmetric(vertical: 13),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: p.line),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: p.iris),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final f in filters) _pill(f, p),
            if (!_apps && !_riders) _moreFilters(p),
          ],
        ),
        const SizedBox(height: 14),
        if (_notice != null)
          Semantics(
            liveRegion: true,
            child: Text(_notice!, style: TextStyle(color: p.secondary)),
          ),
        if (_loading || _busy) const LinearProgressIndicator(),
        if (_error != null) ...[
          Text(_error!, style: TextStyle(color: p.coral)),
          TextButton(
            onPressed: _busy ? null : () => _load(),
            child: Text(t('Refresh', 'تحديث')),
          ),
        ],
        if (!_loading &&
            _error == null &&
            (_apps ? _applications.isEmpty : _people.isEmpty))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              t('No matching records.', 'لا توجد سجلات مطابقة.'),
              style: TextStyle(color: p.secondary),
            ),
          ),
        if (_apps)
          for (final app in _applications)
            _card(
              p,
              id: app.driverUserId,
              name: app.displayName,
              lines: [app.email, _date(app.createdAt)],
              badge: app.status,
              onTap: () => _openApplication(app),
              review: true,
            )
        else
          for (final person in _people)
            _card(
              p,
              id: person.id,
              name: person.name,
              lines: _riders
                  ? [
                      '${person.id} · ${person.completedRides} ${t('rides', 'رحلة')}',
                    ]
                  : [
                      if (person.vehicle case final v?)
                        '${v.make} ${v.model}${v.year == null ? '' : ' · ${v.year}'}',
                      if (person.vehicle case final v?) v.plate,
                      if (person.vehicle == null)
                        t('Vehicle unavailable', 'المركبة غير متاحة'),
                    ],
              badge: person.blocked
                  ? 'suspended'
                  : _riders
                      ? 'active'
                      : person.approval == 'approved'
                          ? person.availability
                          : person.approval,
              secondaryBadge:
                  !_riders && !person.blocked && person.approval == 'approved'
                      ? 'approved'
                      : null,
              onTap: () => _openPerson(person),
            ),
        if (_hasMore && !_loading)
          TextButton(
            onPressed: _busy ? null : () => _load(more: true),
            child: Text(t('Load more', 'تحميل المزيد')),
          ),
        if (!_loading && !_busy)
          TextButton(
            onPressed: () => _load(),
            child: Text(t('Refresh', 'تحديث')),
          ),
      ],
    );
  }

  String _date(DateTime date) =>
      MaterialLocalizations.of(context).formatShortDate(date.toLocal());

  Widget _hero(HeritageHomePalette p) {
    final total = _apps ? _applications.length : _counts['total'];
    final label = _apps
        ? t('Loaded applications', 'الطلبات المحمّلة')
        : _riders
            ? t('Registered riders', 'الركاب المسجلون')
            : t('Registered drivers', 'السائقون المسجلون');
    final locale = Localizations.localeOf(context).languageCode;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF252142)
            : const Color(0xFF242233),
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(
            color: Color(0x29141224),
            blurRadius: 26,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 4),
                Text(
                  total == null
                      ? '—'
                      : NumberFormat.decimalPattern(locale).format(total),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 34,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                  ),
                ),
              ],
            ),
          ),
          if (!_apps)
            Flexible(
              child: _riders
                  ? Text(
                      _counts['pending'] == null
                          ? '—'
                          : '${_counts['pending']} ${t('pending driver applications', 'طلبات سائقين معلقة')}',
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final key in ['available', 'onTrip', 'offline'])
                          Text(
                            '${_counts[key] ?? '—'}  ${_label(key)}',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                            ),
                          ),
                      ],
                    ),
            ),
        ],
      ),
    );
  }

  Widget _pill(String value, HeritageHomePalette p) => Material(
        color: value == _filter ? p.iris : p.chipBg,
        borderRadius: BorderRadius.circular(99),
        child: InkWell(
          borderRadius: BorderRadius.circular(99),
          onTap: () => _changeFilter(value),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Text(
              _label(value),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: value == _filter ? Colors.white : p.secondary,
              ),
            ),
          ),
        ),
      );

  Widget _moreFilters(HeritageHomePalette p) {
    const extra = ['reserved', 'pending', 'rejected', 'suspended'];
    final selected = extra.contains(_filter);
    return PopupMenuButton<String>(
      tooltip: t('More status filters', 'مرشحات حالة إضافية'),
      onSelected: _changeFilter,
      itemBuilder: (context) => [
        for (final value in extra)
          PopupMenuItem<String>(value: value, child: Text(_label(value))),
      ],
      child: Material(
        color: selected ? p.iris : p.chipBg,
        borderRadius: BorderRadius.circular(99),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                selected ? _label(_filter) : t('More', 'المزيد'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : p.secondary,
                ),
              ),
              Icon(
                Icons.expand_more,
                size: 16,
                color: selected ? Colors.white : p.secondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card(
    HeritageHomePalette p, {
    required String id,
    required String name,
    required List<String> lines,
    required String? badge,
    required VoidCallback onTap,
    String? secondaryBadge,
    bool review = false,
  }) {
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => String.fromCharCode(s.runes.first))
        .join()
        .toUpperCase();
    final color = switch (badge) {
      'active' || 'approved' || 'available' => p.aqua,
      'suspended' || 'rejected' => p.coral,
      'pending' => const Color(0xFFB47812),
      _ => p.iris,
    };
    return Material(
      key: ValueKey('admin-card-$id'),
      color: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: p.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: _busy ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p.soft,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  initials,
                  style: TextStyle(
                    color: p.iris,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.ink,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    for (final line in lines)
                      Text(
                        line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.secondary, fontSize: 12.5),
                      ),
                  ],
                ),
              ),
              if (badge != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          _label(badge),
                          style: TextStyle(
                            color: color,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (review || secondaryBadge != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          review
                              ? t('Review', 'مراجعة')
                              : '✓ ${_label(secondaryBadge)}',
                          style: TextStyle(
                            color: review ? p.iris : p.aqua,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              if (!review)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 4),
                  child: AdminHeritageIcon(
                    'chevron',
                    size: 14,
                    color: p.secondary,
                    mirror: true,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openPerson(AdminDirectoryPerson person) async {
    final action = await _sheet(
      title: person.name,
      subtitle: '${person.id} · ${person.email}',
      rows: [
        (
          t('Status', 'الحالة'),
          _label(
            person.blocked
                ? 'suspended'
                : _riders
                    ? 'active'
                    : person.approval,
          ),
        ),
        (t('Completed rides', 'الرحلات المكتملة'), '${person.completedRides}'),
        if (person.vehicle case final v?) ...[
          (
            t('Vehicle', 'المركبة'),
            '${v.make} ${v.model}${v.year == null ? '' : ' (${v.year})'}',
          ),
          (t('Licence plate', 'لوحة المركبة'), v.plate),
        ],
      ],
      actions: [
        (
          person.blocked ? 'restore' : 'suspend',
          person.blocked
              ? t('Restore account', 'استعادة الحساب')
              : t('Suspend account', 'تعليق الحساب'),
        ),
      ],
    );
    if (!_current || action == null) return;
    final reason = await _reason(
      t('Reason for account change', 'سبب تغيير الحساب'),
    );
    if (!_current || reason == null) return;
    await _command(
      () => widget.gateway.setBlocked(person, !person.blocked, reason),
    );
  }

  Future<void> _openApplication(AdminDriverApplication app) async {
    final details = app.applicationDetails;
    final vehicle = details['vehicle'] is Map
        ? (details['vehicle'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final action = await _sheet(
      title: app.displayName,
      subtitle: '${app.driverUserId} · ${app.email}',
      rows: [
        (t('Status', 'الحالة'), _label(app.status)),
        (t('Submitted', 'تاريخ التقديم'), _date(app.createdAt)),
        (
          t('National ID', 'الرقم الوطني'),
          '${details['national_id_number'] ?? t('Unavailable', 'غير متاح')}'
        ),
        (
          t('License number', 'رقم الرخصة'),
          '${details['driver_license_number'] ?? t('Unavailable', 'غير متاح')}'
        ),
        (
          t('City', 'المدينة'),
          '${details['city'] ?? t('Unavailable', 'غير متاح')}'
        ),
        (
          t('Vehicle', 'المركبة'),
          '${vehicle['make'] ?? t('Unavailable', 'غير متاح')} ${vehicle['model'] ?? ''}'
        ),
        (
          t('Category', 'الفئة'),
          '${vehicle['type'] ?? t('Unavailable', 'غير متاح')}'
        ),
        (
          t('Year and color', 'السنة واللون'),
          '${vehicle['model_year'] ?? t('Unavailable', 'غير متاح')} · ${vehicle['color'] ?? t('Unavailable', 'غير متاح')}'
        ),
        (
          t('Plate and seats', 'اللوحة والمقاعد'),
          '${vehicle['registration_plate'] ?? t('Unavailable', 'غير متاح')} · ${vehicle['seat_capacity'] ?? t('Unavailable', 'غير متاح')}'
        ),
        if (app.rejectionReason case final reason?)
          (t('Rejection reason', 'سبب الرفض'), reason),
      ],
      note: t(
        'Document links are private and expire after one minute.',
        'روابط المستندات خاصة وتنتهي صلاحيتها بعد دقيقة واحدة.',
      ),
      actions: [
        if (details['license_object_key'] is String)
          ('view-license', t('View driver license', 'عرض رخصة القيادة')),
        if (details['registration_object_key'] is String)
          (
            'view-registration',
            t('View vehicle registration', 'عرض رخصة المركبة')
          ),
        if (app.status == 'pending') ...[
          ('reject', t('Reject application', 'رفض الطلب')),
          ('approve', t('Approve application', 'قبول الطلب')),
        ],
      ],
    );
    if (!_current || action == null) return;
    if (action == 'view-license' || action == 'view-registration') {
      await _openPrivateApplicationDocument(
        app,
        action == 'view-license'
            ? details['license_object_key']
            : details['registration_object_key'],
      );
      return;
    }
    String? reason;
    if (action == 'reject') {
      reason = await _reason(t('Rejection reason', 'سبب الرفض'));
      if (!_current || reason == null) return;
    }
    final confirmed = await _confirm(t('Confirm decision', 'تأكيد القرار'));
    if (!_current || !confirmed) return;
    await _command(() async {
      final result = await widget.gateway.review(app, action, reason);
      if (result.driverUserId != app.driverUserId ||
          result.version <= app.version ||
          result.status != (action == 'approve' ? 'approved' : 'rejected')) {
        throw const AdminDirectoryException(AdminDirectoryFailure.unavailable);
      }
    });
  }

  Future<void> _openPrivateApplicationDocument(
    AdminDriverApplication app,
    Object? rawKey,
  ) async {
    final session = ref.read(sessionControllerProvider);
    final client = ref.read(supabaseClientProvider);
    final key = rawKey is String ? rawKey : '';
    if (!_current) return;
    if (session.role != RideRole.admin ||
        session.user?.isBlocked != false ||
        client == null ||
        client.auth.currentUser?.id != session.user?.id ||
        !key.startsWith('${app.driverUserId}/') ||
        key.contains('..')) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              t(
                'Document preview is unavailable.',
                'معاينة المستند غير متاحة.',
              ),
            ),
          ),
        );
      }
      return;
    }
    try {
      final url = await client.storage
          .from('driver-applications')
          .createSignedUrl(key, 60);
      if (!_current) return;
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } on Object {
      if (!mounted || !_current) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(t('Document preview is unavailable.',
                'معاينة المستند غير متاحة.'))),
      );
    }
  }

  Future<void> _command(Future<void> Function() action) async {
    if (!_current || _busy) return;
    setState(() {
      _busy = true;
      _notice = null;
      _error = null;
    });
    try {
      await action();
      if (!mounted || !_current) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              t(
                'Change confirmed. Refreshing records.',
                'تم تأكيد التغيير. جارٍ تحديث السجلات.',
              ),
            ),
          ),
        );
    } on Object catch (error) {
      if (!mounted || !_current) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              error is AdminDirectoryException &&
                      error.failure != AdminDirectoryFailure.unavailable
                  ? _failure(error)
                  : t('Change could not be confirmed. Refresh before retrying.',
                      'تعذر تأكيد التغيير. حدّث البيانات قبل المحاولة مجددًا.'),
            ),
          ),
        );
    } finally {
      if (_current) {
        setState(() => _busy = false);
        await _load();
      }
    }
  }

  Future<String?> _sheet({
    required String title,
    required String subtitle,
    required List<(String, String)> rows,
    required List<(String, String)> actions,
    String? note,
  }) {
    final gateway = widget.gateway;
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Consumer(
        builder: (context, ref, _) {
          if (!identical(ref.watch(adminDirectoryProvider), gateway) ||
              !gateway.isCurrent) {
            return const SizedBox(height: 1);
          }
          final p = HeritageHomePalette.of(context);
          return SafeArea(
            top: false,
            child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .88,
              ),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              decoration: BoxDecoration(
                color: p.bg,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(26),
                ),
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: p.line,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: TextStyle(
                              color: p.ink,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: adminText(context, 'Close', 'إغلاق'),
                          onPressed: () => Navigator.pop(context),
                          icon: AdminHeritageIcon('close', color: p.ink),
                        ),
                      ],
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(color: p.secondary, fontSize: 13),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: p.surface,
                        border: Border.all(color: p.line),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        children: [
                          for (final (label, value) in rows)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(
                                      label,
                                      style: TextStyle(
                                        color: p.secondary,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                  Flexible(
                                    child: Text(
                                      value,
                                      textAlign: TextAlign.end,
                                      style: TextStyle(
                                        color: p.ink,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (note != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          note,
                          style: TextStyle(color: p.secondary, fontSize: 13),
                        ),
                      ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        Widget button((String, String) action) {
                          final (id, label) = action;
                          return FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: id == 'reject' || id == 'suspend'
                                  ? p.coral
                                  : p.iris,
                              foregroundColor: Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? p.bg
                                  : Colors.white,
                            ),
                            onPressed: () => Navigator.pop(context, id),
                            child: Text(label, textAlign: TextAlign.center),
                          );
                        }

                        if (actions.length == 2 &&
                            constraints.maxWidth >= 340) {
                          return Row(
                            children: [
                              Expanded(child: button(actions[0])),
                              const SizedBox(width: 10),
                              Expanded(child: button(actions[1])),
                            ],
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final action in actions)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: button(action),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<String?> _reason(String title) async {
    var reason = '';
    return showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: TextField(
              autofocus: true,
              maxLength: 500,
              maxLines: 3,
              onChanged: (value) => update(() => reason = value.trim()),
              decoration: InputDecoration(
                labelText: adminText(context, 'Required reason', 'سبب مطلوب'),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(adminText(context, 'Cancel', 'إلغاء')),
            ),
            TextButton(
              onPressed:
                  reason.isEmpty ? null : () => Navigator.pop(context, reason),
              child: Text(adminText(context, 'Confirm', 'تأكيد')),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _confirm(String title) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(adminText(context, 'Cancel', 'إلغاء')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(adminText(context, 'Confirm', 'تأكيد')),
            ),
          ],
        ),
      ) ??
      false;
}
