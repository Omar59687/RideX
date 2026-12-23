import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/providers/admin_console_provider.dart';
import 'package:ridex/features/admin_console/admin_console_contract.dart';
import 'package:ridex/features/admin_console/admin_console_widgets.dart';
import 'package:ridex/features/admin_directory/admin_heritage_shell.dart';

class AdminAuditScreen extends ConsumerWidget {
  const AdminAuditScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gateway = ref.watch(adminConsoleGatewayProvider);
    if (gateway == null || !gateway.isCurrent) {
      return const AdminConsoleUnavailable(
        backPath: '/admin/account',
        navIndex: 3,
      );
    }
    return _Audit(key: ValueKey(gateway), gateway: gateway);
  }
}

class _Audit extends StatefulWidget {
  const _Audit({super.key, required this.gateway});
  final AdminConsoleGateway gateway;
  @override
  State<_Audit> createState() => _AuditState();
}

class _AuditState extends State<_Audit> {
  List<AdminAuditItem> _items = [];
  DateTime? _nextAt;
  String? _nextId;
  Object? _error;
  bool _busy = false;
  bool _unavailable = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool more = false}) async {
    if (_busy || (more && _nextId == null)) return;
    setState(() {
      _busy = true;
      _error = null;
      _unavailable = false;
      if (!more) {
        _items = [];
        _nextAt = null;
        _nextId = null;
      }
    });
    try {
      final page = await widget.gateway.audit(
        cursorAt: more ? _nextAt : null,
        cursorId: more ? _nextId : null,
      );
      if (!mounted || !widget.gateway.isCurrent) return;
      setState(() {
        _unavailable = page == null;
        if (page != null) {
          _items = [..._items, ...page.items];
          _nextAt = page.nextAt;
          _nextId = page.nextId;
        }
      });
    } on Object catch (e) {
      if (mounted && widget.gateway.isCurrent) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AdminHeritagePage(
        backPath: '/admin/account',
        navIndex: 3,
        children: [
          AdminPageTitle(
            acText(context, 'Audit log', 'سجل التدقيق'),
            acText(
              context,
              'Administrative actions and history',
              'الإجراءات الإدارية وسجلها',
            ),
          ),
          if (_busy) const Center(child: CircularProgressIndicator()),
          if (_unavailable)
            AdminConsoleStateMessage(
              message: acText(
                context,
                'Audit service is unavailable.',
                'خدمة التدقيق غير متاحة.',
              ),
              retry: _load,
            ),
          if (_error != null)
            AdminConsoleStateMessage(
              message: acFailure(context, _error!),
              retry: _load,
            ),
          if (!_busy && !_unavailable && _error == null && _items.isEmpty)
            AdminConsoleStateMessage(
              message: acText(
                context,
                'No administrative actions found.',
                'لا توجد إجراءات إدارية.',
              ),
            ),
          for (final item in _items)
            AdminConsoleCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.action,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  Text(acDate(context, item.at)),
                  if (item.actorId != null)
                    Text(
                        '${acText(context, 'Actor', 'المنفذ')}: ${item.actorId}'),
                  if (item.targetId != null)
                    Text(
                        '${acText(context, 'Target', 'الهدف')}: ${item.targetId}'),
                ],
              ),
            ),
          if (_nextId != null && !_busy)
            OutlinedButton(
              onPressed: () => _load(more: true),
              child: Text(acText(context, 'Load more', 'تحميل المزيد')),
            ),
          if (!_busy && _error == null && !_unavailable)
            TextButton(
              onPressed: _load,
              child: Text(acText(context, 'Refresh', 'تحديث')),
            ),
        ],
      );
}
