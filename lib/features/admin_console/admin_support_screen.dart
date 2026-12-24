import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/core/providers/admin_console_provider.dart';
import 'package:ridex/features/admin_console/admin_console_contract.dart';
import 'package:ridex/features/admin_console/admin_console_widgets.dart';
import 'package:ridex/features/admin_directory/admin_heritage_shell.dart';
import 'package:ridex/features/p9_backend/help_request_contract.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

String _status(BuildContext c, HelpRequestStatus s) => switch (s) {
      HelpRequestStatus.open => acText(c, 'Open', 'مفتوح'),
      HelpRequestStatus.assigned => acText(c, 'In review', 'قيد المراجعة'),
      HelpRequestStatus.resolved => acText(c, 'Resolved', 'تم الحل'),
    };
String _category(BuildContext c, HelpRequestCategory s) => switch (s) {
      HelpRequestCategory.trip => acText(c, 'Trip', 'رحلة'),
      HelpRequestCategory.payment => acText(c, 'Payment', 'الدفع'),
      HelpRequestCategory.safety => acText(c, 'Safety', 'السلامة'),
      HelpRequestCategory.account => acText(c, 'Account', 'الحساب'),
      HelpRequestCategory.other => acText(c, 'Other', 'أخرى'),
    };
String _priority(BuildContext c, HelpRequestPriority s) => switch (s) {
      HelpRequestPriority.low => acText(c, 'Low', 'منخفضة'),
      HelpRequestPriority.normal => acText(c, 'Normal', 'عادية'),
      HelpRequestPriority.high => acText(c, 'High', 'عالية'),
      HelpRequestPriority.urgent => acText(c, 'Urgent', 'عاجلة'),
    };
String _filterLabel(BuildContext c, AdminSupportFilter s) => switch (s) {
      AdminSupportFilter.all => acText(c, 'All', 'الكل'),
      AdminSupportFilter.open => _status(c, HelpRequestStatus.open),
      AdminSupportFilter.assigned => _status(c, HelpRequestStatus.assigned),
      AdminSupportFilter.resolved => _status(c, HelpRequestStatus.resolved),
    };

class AdminSupportScreen extends ConsumerWidget {
  const AdminSupportScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gateway = ref.watch(adminConsoleGatewayProvider);
    if (gateway == null || !gateway.isCurrent) {
      return const AdminConsoleUnavailable();
    }
    return _SupportList(key: ValueKey(gateway), gateway: gateway);
  }
}

class _SupportList extends StatefulWidget {
  const _SupportList({super.key, required this.gateway});
  final AdminConsoleGateway gateway;
  @override
  State<_SupportList> createState() => _SupportListState();
}

class _SupportListState extends State<_SupportList> {
  final _search = TextEditingController();
  var _filter = AdminSupportFilter.all;
  var _query = '';
  var _generation = 0;
  var _busy = false;
  Object? _error;
  List<AdminSupportItem> _items = [];
  HelpRequestCursor? _next;
  late Future<AdminSupportCounts?> _counts;

  @override
  void initState() {
    super.initState();
    _counts = widget.gateway.supportCounts();
    _load();
  }

  @override
  void dispose() {
    _generation++;
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    if (more && (_busy || _next == null)) return;
    final generation = ++_generation;
    final cursor = more ? _next : null;
    setState(() {
      _busy = true;
      _error = null;
      if (!more) {
        _items = [];
        _next = null;
      }
    });
    try {
      final page = await widget.gateway.supportPage(
        _filter,
        _query,
        cursor: cursor,
      );
      if (!mounted || generation != _generation || !widget.gateway.isCurrent) {
        return;
      }
      setState(() {
        _items = [..._items, ...page.items];
        _next = page.next;
      });
    } on Object catch (e) {
      if (!mounted || generation != _generation || !widget.gateway.isCurrent) {
        return;
      }
      setState(() => _error = e);
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  void _refresh() {
    setState(() {
      _counts = widget.gateway.supportCounts();
    });
    _load();
  }

  void _submit() {
    final q = _search.text.trim();
    if (q == _query) return;
    _query = q;
    _load();
  }

  Future<void> _open(String id) async {
    await context.push('/admin/support/$id');
    if (mounted && widget.gateway.isCurrent) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final p = HeritageHomePalette.of(context);
    String t(String en, String ar) => acText(context, en, ar);
    return AdminHeritagePage(
      children: [
        AdminPageTitle(
          t('Support requests', 'طلبات الدعم'),
          t(
            'Help riders and drivers resolve issues.',
            'ساعد الركاب والسائقين في حل المشكلات.',
          ),
        ),
        FutureBuilder<AdminSupportCounts?>(
          future: _counts,
          builder: (context, snapshot) {
            final counts = snapshot.hasError ? null : snapshot.data;
            String n(int? value) =>
                value == null ? '—' : acNumber(context, value);
            return AdminConsoleHero(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LayoutBuilder(
                    builder: (context, box) {
                      final left = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t('Awaiting response', 'بانتظار الرد')),
                          Text(
                            n(counts?.open),
                            style: const TextStyle(
                              fontSize: 34,
                              height: 1.1,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      );
                      final right = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${t('In review', 'قيد المراجعة')} · ${n(counts?.assigned)}',
                          ),
                          Text(
                            '${t('Resolved today', 'تم حلها اليوم')} · ${n(counts?.resolvedToday)}',
                          ),
                          Text(
                            '${t('Priority requests', 'الطلبات ذات الأولوية')} · ${n(counts?.priority)}',
                            style: const TextStyle(color: Color(0xffff9489)),
                          ),
                        ],
                      );
                      if (box.maxWidth < 280) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [left, const SizedBox(height: 10), right],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: left),
                          const SizedBox(width: 12),
                          Expanded(child: right),
                        ],
                      );
                    },
                  ),
                  if (snapshot.hasError ||
                      (snapshot.connectionState == ConnectionState.done &&
                          counts == null))
                    TextButton(
                      onPressed: _refresh,
                      child: Text(
                        t(
                          'Summary unavailable · Retry',
                          'الملخص غير متاح · إعادة المحاولة',
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
        TextField(
          controller: _search,
          maxLength: 100,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            counterText: '',
            hintText: t(
              'Search subject or full request ID',
              'ابحث بالعنوان أو معرّف الطلب الكامل',
            ),
            prefixIcon: const Icon(Icons.search),
            suffixIcon: IconButton(
              tooltip: t('Search', 'بحث'),
              onPressed: _submit,
              icon: const Icon(Icons.arrow_forward),
            ),
            filled: true,
            fillColor: p.surface,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: p.line),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 7,
          runSpacing: 6,
          children: [
            for (final f in AdminSupportFilter.values)
              ChoiceChip(
                label: Text(_filterLabel(context, f)),
                selected: f == _filter,
                onSelected: (_) {
                  if (f == _filter) return;
                  _filter = f;
                  _load();
                },
              ),
          ],
        ),
        AdminConsoleHeading(t('Latest requests', 'أحدث الطلبات')),
        for (final item in _items)
          AdminConsoleCard(
            onTap: () => _open(item.request.id),
            child: _SupportCardContent(item: item),
          ),
        if (_busy) const Center(child: CircularProgressIndicator()),
        if (_error != null)
          AdminConsoleStateMessage(
            message: acFailure(context, _error!),
            retry: _refresh,
          ),
        if (!_busy && _error == null && _items.isEmpty)
          AdminConsoleStateMessage(
            message: t('No matching requests.', 'لا توجد طلبات مطابقة.'),
          ),
        if (_next != null && !_busy)
          OutlinedButton(
            onPressed: () => _load(more: true),
            child: Text(t('Load more', 'تحميل المزيد')),
          ),
        if (!_busy && _error == null)
          TextButton(
            onPressed: _refresh,
            child: Text(t('Refresh', 'تحديث')),
          ),
      ],
    );
  }
}

class _SupportCardContent extends StatelessWidget {
  const _SupportCardContent({required this.item});
  final AdminSupportItem item;
  @override
  Widget build(BuildContext context) {
    final p = HeritageHomePalette.of(context);
    final r = item.request;
    final statusColor =
        r.status == HelpRequestStatus.resolved ? p.aqua : p.iris;
    final priorityColor = r.priority == HelpRequestPriority.high ||
            r.priority == HelpRequestPriority.urgent
        ? p.coral
        : p.secondary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${acShortId(r.id)} · ${acDate(context, r.createdAt)}',
                style: TextStyle(color: p.secondary, fontSize: 12),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                _status(context, r.status),
                style: TextStyle(
                  color: statusColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          r.subject,
          style: TextStyle(
            color: p.ink,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${acText(context, 'Priority', 'الأولوية')} · ${_priority(context, r.priority)}',
          style: TextStyle(color: priorityColor, fontSize: 13),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Flexible(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: p.chipBg,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _category(context, r.category),
                  style: TextStyle(color: p.secondary, fontSize: 12),
                ),
              ),
            ),
            const Spacer(),
            Text(
              acText(context, 'View request ›', 'عرض الطلب ‹'),
              style: TextStyle(
                color: p.iris,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class AdminSupportDetailScreen extends ConsumerWidget {
  const AdminSupportDetailScreen({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gateway = ref.watch(adminConsoleGatewayProvider);
    if (gateway == null || !gateway.isCurrent) {
      return const AdminConsoleUnavailable();
    }
    return _SupportDetail(
      key: ValueKey((gateway, id)),
      gateway: gateway,
      id: id,
    );
  }
}

class _SupportDetail extends StatefulWidget {
  const _SupportDetail({super.key, required this.gateway, required this.id});
  final AdminConsoleGateway gateway;
  final String id;
  @override
  State<_SupportDetail> createState() => _SupportDetailState();
}

class _SupportDetailState extends State<_SupportDetail> {
  late Future<AdminSupportItem> _item = widget.gateway.supportDetail(widget.id);
  bool _saving = false;

  void _reload() => setState(() {
        _item = widget.gateway.supportDetail(widget.id);
      });

  Future<void> _act(AdminSupportItem item, bool resolve) async {
    if (_saving || !widget.gateway.isCurrent) return;
    String? summary;
    if (resolve) {
      var value = '';
      summary = await showDialog<String>(
        context: context,
        builder: (dialog) => StatefulBuilder(
          builder: (dialog, setDialogState) {
            final canResolve = value.trim().isNotEmpty;
            return AlertDialog(
              title: Text(acText(dialog, 'Resolve request', 'حل الطلب')),
              content: SingleChildScrollView(
                child: TextField(
                  autofocus: true,
                  onChanged: (s) => setDialogState(() => value = s),
                  maxLength: 1000,
                  maxLines: 4,
                  decoration: InputDecoration(
                    hintText: acText(dialog, 'Resolution summary', 'ملخص الحل'),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: Text(acText(dialog, 'Cancel', 'إلغاء')),
                ),
                TextButton(
                  onPressed: canResolve
                      ? () => Navigator.pop(dialog, value.trim())
                      : null,
                  child: Text(acText(dialog, 'Resolve', 'حل')),
                ),
              ],
            );
          },
        ),
      );
      if (summary == null || summary.isEmpty) return;
    } else {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(acText(dialog, 'Assign to me?', 'إسناد إليّ؟')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(acText(dialog, 'Cancel', 'إلغاء')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(acText(dialog, 'Assign', 'إسناد')),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    if (!mounted || !widget.gateway.isCurrent) return;
    setState(() => _saving = true);
    try {
      final result = resolve
          ? await widget.gateway.resolve(
              item.request.id,
              item.request.version,
              summary!,
            )
          : await widget.gateway.assign(item.request.id, item.request.version);
      if (!mounted || !widget.gateway.isCurrent) return;
      setState(() {
        _item = Future.value(result);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            resolve
                ? acText(context, 'Request resolved.', 'تم حل الطلب.')
                : acText(
                    context,
                    'Request assigned to you.',
                    'تم إسناد الطلب إليك.',
                  ),
          ),
        ),
      );
    } on Object catch (e) {
      if (!mounted || !widget.gateway.isCurrent) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(acFailure(context, e))));
      _reload();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AdminHeritagePage(
        backPath: '/admin/support',
        children: [
          AdminPageTitle(
            acText(context, 'Request details', 'تفاصيل الطلب'),
            widget.id,
          ),
          FutureBuilder<AdminSupportItem>(
            future: _item,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError ||
                  !snapshot.hasData ||
                  !widget.gateway.isCurrent) {
                return AdminConsoleStateMessage(
                  message: acFailure(
                    context,
                    snapshot.error ?? StateError('Unavailable'),
                  ),
                  retry: _reload,
                );
              }
              final item = snapshot.data!;
              final r = item.request;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AdminConsoleCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.subject,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${_status(context, r.status)} · ${_category(context, r.category)}',
                        ),
                        const SizedBox(height: 12),
                        Text(r.message),
                        const SizedBox(height: 12),
                        Text(
                          '${acText(context, 'Requester', 'مقدم الطلب')}: ${r.requesterUserId}',
                        ),
                        Text(
                          '${acText(context, 'Created', 'تاريخ الإنشاء')}: ${acDate(context, r.createdAt)}',
                        ),
                        if (r.tripId != null)
                          Text(
                              '${acText(context, 'Trip', 'الرحلة')}: ${r.tripId}'),
                        if (r.paymentId != null)
                          Text(
                            '${acText(context, 'Payment', 'الدفع')}: ${r.paymentId}',
                          ),
                        if (item.assignedAdminId != null)
                          Text(
                            '${acText(context, 'Assigned Admin', 'المشرف المكلف')}: ${item.assignedAdminId}',
                          ),
                        if (item.resolution != null)
                          Text(
                            '${acText(context, 'Resolution', 'الحل')}: ${item.resolution}',
                          ),
                      ],
                    ),
                  ),
                  if (_saving)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 10),
                      child: LinearProgressIndicator(),
                    ),
                  if (r.status == HelpRequestStatus.open)
                    FilledButton(
                      onPressed: _saving ? null : () => _act(item, false),
                      child:
                          Text(acText(context, 'Assign to me', 'إسناد إليّ')),
                    ),
                  if (r.status == HelpRequestStatus.assigned)
                    FilledButton(
                      onPressed: _saving ? null : () => _act(item, true),
                      child:
                          Text(acText(context, 'Resolve request', 'حل الطلب')),
                    ),
                  TextButton(
                    onPressed: _saving ? null : _reload,
                    child: Text(acText(context, 'Refresh', 'تحديث')),
                  ),
                ],
              );
            },
          ),
        ],
      );
}
