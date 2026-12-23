import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/core/providers/admin_trip_finance_provider.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/admin_directory/admin_heritage_icon.dart';
import 'package:ridex/features/admin_directory/admin_heritage_shell.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

import 'admin_trip_finance_contract.dart';

enum AdminTripFinanceSection { trips, finances }

String _t(BuildContext c, String en, String ar) => adminText(c, en, ar);
String _number(BuildContext c, int n) => NumberFormat.decimalPattern(
      Localizations.localeOf(c).languageCode,
    ).format(n);
String _money(BuildContext c, int fils) =>
    'JOD ${NumberFormat('#,##0.000', Localizations.localeOf(c).languageCode).format(fils / 1000)}';
DateTime _jordan(DateTime d) => d.toUtc().add(const Duration(hours: 3));
String _date(BuildContext c, DateTime d) => DateFormat(
      'd MMM, HH:mm',
      Localizations.localeOf(c).languageCode,
    ).format(_jordan(d));

String _status(BuildContext c, String s) => switch (s) {
      'accepted' => _t(c, 'Accepted', 'مقبولة'),
      'driverArriving' => _t(c, 'Driver arriving', 'السائق في الطريق'),
      'driverArrived' => _t(c, 'Driver arrived', 'وصل السائق'),
      'inProgress' => _t(c, 'In progress', 'جارية'),
      'completed' => _t(c, 'Completed', 'مكتملة'),
      'cancelledByRider' => _t(c, 'Cancelled by rider', 'ألغاها الراكب'),
      'cancelledByDriver' => _t(c, 'Cancelled by driver', 'ألغاها السائق'),
      'cancelledByAdmin' => _t(c, 'Cancelled by admin', 'ألغاها المشرف'),
      'failed' => _t(c, 'Failed', 'فشلت'),
      _ => _t(c, 'Unavailable', 'غير متاح'),
    };

String _filterLabel(BuildContext c, AdminTripFilter f) => switch (f) {
      AdminTripFilter.all => _t(c, 'All', 'الكل'),
      AdminTripFilter.active => _t(c, 'Active', 'جارية'),
      AdminTripFilter.completed => _t(c, 'Completed', 'مكتملة'),
      AdminTripFilter.cancelled => _t(c, 'Cancelled', 'ملغاة'),
    };
String _period(BuildContext c, AdminFinancePeriod p) => switch (p) {
      AdminFinancePeriod.today => _t(c, 'Today', 'اليوم'),
      AdminFinancePeriod.week => _t(c, 'Week', 'الأسبوع'),
      AdminFinancePeriod.month => _t(c, 'Month', 'الشهر'),
    };
String _cashStatus(BuildContext c, String s) => switch (s) {
      'paid' => _t(c, 'Confirmed', 'مؤكد'),
      'cashSelected' => _t(c, 'Unconfirmed', 'غير مؤكد'),
      _ => _t(c, 'Unverified', 'غير متحقق منه'),
    };

class AdminTripFinanceScreen extends ConsumerWidget {
  const AdminTripFinanceScreen({super.key, required this.section});
  final AdminTripFinanceSection section;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gateway = ref.watch(adminTripFinanceGatewayProvider);
    final session = ref.watch(sessionControllerProvider);
    if (gateway == null || !gateway.isCurrent) {
      return AdminHeritagePage(
        children: [
          AdminPageTitle(
            section == AdminTripFinanceSection.trips
                ? _t(context, 'Trips', 'الرحلات')
                : _t(context, 'Finances', 'المالية'),
            _t(
              context,
              'Admin access could not be verified.',
              'تعذر التحقق من صلاحية المشرف.',
            ),
          ),
        ],
      );
    }
    return section == AdminTripFinanceSection.trips
        ? _Trips(key: ValueKey((session, gateway)), gateway: gateway)
        : _Finance(key: ValueKey((session, gateway)), gateway: gateway);
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final p = HeritageHomePalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: p.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(16), child: child),
        ),
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.label, required this.value, required this.child});
  final String label, value;
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          color: Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFF252142)
              : const Color(0xFF242233),
          boxShadow: const [
            BoxShadow(
              color: Color(0x29141224),
              blurRadius: 26,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(color: Color(0xFFDAD4F5), fontSize: 13),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 34,
                fontWeight: FontWeight.w800,
                height: 1.15,
              ),
            ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      );
}

class _TripHero extends StatelessWidget {
  const _TripHero({required this.counts});
  final Map<String, int>? counts;
  @override
  Widget build(BuildContext context) {
    String count(String key) =>
        counts == null ? '—' : _number(context, counts![key]!);
    final labels = [
      ('completed', _t(context, 'Completed', 'مكتملة')),
      ('active', _t(context, 'Active', 'جارية')),
      ('cancelled', _t(context, 'Cancelled', 'ملغاة')),
    ];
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
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 270 ||
              MediaQuery.textScalerOf(context).scale(13) > 17;
          final left = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _t(context, 'Total rides today', 'إجمالي رحلات اليوم'),
                style: const TextStyle(color: Color(0xFFDAD4F5), fontSize: 13),
              ),
              Text(
                count('total'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          );
          final right = Column(
            children: [
              for (final (key, label) in labels)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          style: const TextStyle(
                            color: Color(0xFFDAD4F5),
                            fontSize: 13,
                          ),
                        ),
                      ),
                      Text(
                        count(key),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
          if (narrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [left, const SizedBox(height: 10), right],
            );
          }
          return Row(
            children: [
              Expanded(child: left),
              Container(
                width: 1,
                height: 60,
                color: const Color(0x33FFFFFF),
                margin: const EdgeInsetsDirectional.symmetric(horizontal: 12),
              ),
              Expanded(child: right),
            ],
          );
        },
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.retry});
  final String text;
  final VoidCallback? retry;
  @override
  Widget build(BuildContext context) => _Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text),
            if (retry != null)
              TextButton(
                onPressed: retry,
                child: Text(_t(context, 'Retry', 'إعادة المحاولة')),
              ),
          ],
        ),
      );
}

class _Trips extends StatefulWidget {
  const _Trips({super.key, required this.gateway});
  final AdminTripFinanceGateway gateway;
  @override
  State<_Trips> createState() => _TripsState();
}

class _TripsState extends State<_Trips> {
  final _search = TextEditingController();
  Timer? _timer;
  AdminTripFilter _filter = AdminTripFilter.all;
  String _query = '';
  int _generation = 0;
  bool _loading = true, _more = false, _error = false;
  List<AdminTripView> _items = const [];
  Map<String, int>? _counts;
  AdminTripCursor? _next;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    final generation = ++_generation;
    final cursor = more ? _next : null;
    if (more && cursor == null) {
      return;
    }
    setState(() {
      _loading = !more;
      _more = more;
      _error = false;
      if (!more) {
        _items = const [];
        _counts = null;
        _next = null;
      }
    });
    try {
      final page = await widget.gateway.readTrips(
        _filter,
        _query,
        cursor: cursor,
      );
      if (!mounted || generation != _generation) {
        return;
      }
      if (!widget.gateway.isCurrent) {
        throw const AdminTripFinanceException(AdminTripFinanceFailure.expired);
      }
      setState(() {
        final seen = <String>{
          if (more)
            for (final t in _items) t.id,
        };
        _items = [
          if (more) ..._items,
          ...page.items.where((t) => seen.add(t.id)),
        ];
        _counts = page.todayCounts;
        _next = page.next;
        _loading = false;
        _more = false;
      });
    } on Object catch (error) {
      if (!mounted || generation != _generation) {
        return;
      }
      setState(() {
        _loading = false;
        _more = false;
        _error = true;
        if (!widget.gateway.isCurrent ||
            (error is AdminTripFinanceException &&
                error.failure != AdminTripFinanceFailure.unavailable)) {
          _items = const [];
          _counts = null;
          _next = null;
        }
      });
    }
  }

  void _changeQuery(String value) {
    _timer?.cancel();
    ++_generation;
    _query = value.trim();
    setState(() {
      _items = const [];
      _counts = null;
      _next = null;
      _loading = true;
      _more = false;
      _error = false;
    });
    _timer = Timer(const Duration(milliseconds: 300), () => _load());
  }

  @override
  Widget build(BuildContext context) {
    final p = HeritageHomePalette.of(context);
    return AdminHeritagePage(
      children: [
        AdminPageTitle(
          _t(context, 'Trips', 'الرحلات'),
          _t(
            context,
            'Manage and review platform rides.',
            'إدارة ومراجعة رحلات المنصة.',
          ),
        ),
        _TripHero(counts: _counts),
        TextField(
          controller: _search,
          maxLength: 100,
          onChanged: _changeQuery,
          decoration: InputDecoration(
            counterText: '',
            hintText: _t(
              context,
              'Search trip ID, rider or driver',
              'ابحث بالرحلة أو الراكب أو السائق',
            ),
            prefixIcon: Padding(
              padding: const EdgeInsets.all(12),
              child: AdminHeritageIcon('search', color: p.secondary),
            ),
            filled: true,
            fillColor: p.surface,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(15),
              borderSide: BorderSide(color: p.line),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final f in AdminTripFilter.values)
              ChoiceChip(
                label: Text(_filterLabel(context, f)),
                selected: f == _filter,
                showCheckmark: false,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                backgroundColor: p.chipBg,
                selectedColor: const Color(0xFF5546D9),
                labelStyle: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: f == _filter ? Colors.white : p.secondary,
                ),
                onSelected: (_) {
                  if (f == _filter) {
                    return;
                  }
                  _timer?.cancel();
                  _filter = f;
                  _load();
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (_loading) const Center(child: CircularProgressIndicator()),
        if (_error)
          _Message(
            text: _t(
              context,
              'Trips could not be loaded.',
              'تعذر تحميل الرحلات.',
            ),
            retry: () => _load(more: _next != null),
          ),
        if (!_loading && !_error && _items.isEmpty && _next == null)
          _Message(
            text: _t(context, 'No matching trips.', 'لا توجد رحلات مطابقة.'),
          ),
        if (!_loading && _counts == null && !_error)
          _Message(
            text: _t(
              context,
              'Detailed search and daily totals are unavailable until the reviewed service is enabled.',
              'البحث التفصيلي وإجمالي اليوم غير متاحين حتى تفعيل الخدمة بعد مراجعتها.',
            ),
          ),
        if (_items.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _t(context, 'Trip activity', 'نشاط الرحلات'),
              style: TextStyle(
                color: p.ink,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        for (final trip in _items)
          _TripCard(
            trip: trip,
            onTap: () => _openTrip(context, widget.gateway, trip.id),
          ),
        if (_next != null && !_loading)
          Center(
            child: TextButton(
              onPressed: _more ? null : () => _load(more: true),
              child: _more
                  ? const CircularProgressIndicator()
                  : Text(_t(context, 'Load more', 'تحميل المزيد')),
            ),
          ),
        if (!_loading && !_more && !_error)
          Center(
            child: TextButton(
              onPressed: _load,
              child: Text(_t(context, 'Refresh', 'تحديث')),
            ),
          ),
      ],
    );
  }
}

class _TripCard extends StatelessWidget {
  const _TripCard({required this.trip, required this.onTap});
  final AdminTripView trip;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = HeritageHomePalette.of(context);
    return _Panel(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  trip.id.length > 12 ? trip.id.substring(0, 8) : trip.id,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                DateFormat(
                  'HH:mm',
                  Localizations.localeOf(context).languageCode,
                ).format(_jordan(trip.createdAt)),
                style: TextStyle(color: p.secondary, fontSize: 12),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  _status(context, trip.status),
                  style: TextStyle(
                    color: trip.status == 'completed'
                        ? p.aqua
                        : trip.status.startsWith('cancelled')
                            ? p.coral
                            : p.iris,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (trip.pickup != null || trip.destination != null) ...[
            _PlaceLine(
              trip.pickup ??
                  _t(context, 'Pickup unavailable', 'نقطة الانطلاق غير متاحة'),
              p.aqua,
            ),
            const SizedBox(height: 5),
            _PlaceLine(
              trip.destination ??
                  _t(context, 'Destination unavailable', 'الوجهة غير متاحة'),
              p.coral,
            ),
          ] else
            Text(
              trip.id,
              style: TextStyle(color: p.ink, fontWeight: FontWeight.w600),
            ),
          const SizedBox(height: 10),
          Divider(height: 1, color: p.line),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  [
                    trip.driverName ??
                        _t(context, 'Driver unavailable', 'السائق غير متاح'),
                    if (trip.paymentMethod == 'cash')
                      _t(context, 'Cash', 'نقدي'),
                    if (trip.paymentMethod == 'card')
                      _t(context, 'Card', 'بطاقة'),
                  ].join(' · '),
                  style: TextStyle(color: p.secondary, fontSize: 13),
                ),
              ),
              if (trip.fareFils != null && !trip.status.startsWith('cancelled'))
                Text(
                  _money(context, trip.fareFils!),
                  style: TextStyle(color: p.ink, fontWeight: FontWeight.w700),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PlaceLine extends StatelessWidget {
  const _PlaceLine(this.text, this.color);
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child:
                Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      );
}

void _openTrip(
  BuildContext context,
  AdminTripFinanceGateway gateway,
  String id,
) {
  if (!gateway.isCurrent) {
    return;
  }
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _TripSheet(gateway: gateway, id: id),
  );
}

class _TripSheet extends ConsumerStatefulWidget {
  const _TripSheet({required this.gateway, required this.id});
  final AdminTripFinanceGateway gateway;
  final String id;
  @override
  ConsumerState<_TripSheet> createState() => _TripSheetState();
}

class _TripSheetState extends ConsumerState<_TripSheet> {
  late Future<AdminTripView> _trip = widget.gateway.readTrip(widget.id);
  @override
  Widget build(BuildContext context) {
    final current = ref.watch(adminTripFinanceGatewayProvider);
    if (!identical(current, widget.gateway) || !widget.gateway.isCurrent) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(_t(context, 'Access expired.', 'انتهت صلاحية الوصول.')),
      );
    }
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: FutureBuilder<AdminTripView>(
          future: _trip,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const SizedBox(
                height: 160,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError ||
                !widget.gateway.isCurrent ||
                !snapshot.hasData) {
              return _Message(
                text: _t(
                  context,
                  'Trip details unavailable.',
                  'تفاصيل الرحلة غير متاحة.',
                ),
                retry: () =>
                    setState(() => _trip = widget.gateway.readTrip(widget.id)),
              );
            }
            final trip = snapshot.data!;
            return SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AdminPageTitle(
                    _t(context, 'Trip details', 'تفاصيل الرحلة'),
                    trip.id,
                  ),
                  for (final (label, value) in [
                    (
                      _t(context, 'Status', 'الحالة'),
                      _status(context, trip.status),
                    ),
                    (_t(context, 'Rider', 'الراكب'), trip.riderName),
                    (_t(context, 'Driver', 'السائق'), trip.driverName),
                    (_t(context, 'Pickup', 'الانطلاق'), trip.pickup),
                    (_t(context, 'Destination', 'الوجهة'), trip.destination),
                    (
                      _t(context, 'Created', 'تاريخ الإنشاء'),
                      _date(context, trip.createdAt),
                    ),
                    (
                      _t(context, 'Fare', 'الأجرة'),
                      trip.fareFils == null
                          ? null
                          : _money(context, trip.fareFils!),
                    ),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        '$label · ${value ?? _t(context, 'Unavailable', 'غير متاح')}',
                      ),
                    ),
                  if (trip.paymentMethod != null)
                    Text(
                      '${_t(context, 'Payment', 'الدفع')} · ${trip.paymentMethod == 'cash' ? _t(context, 'Cash', 'نقدي') : _t(context, 'Card', 'بطاقة')}',
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Finance extends StatefulWidget {
  const _Finance({super.key, required this.gateway});
  final AdminTripFinanceGateway gateway;
  @override
  State<_Finance> createState() => _FinanceState();
}

class _FinanceState extends State<_Finance> {
  AdminFinancePeriod _period = AdminFinancePeriod.today;
  AdminFinanceSnapshot? _snapshot;
  int _generation = 0;
  bool _loading = true, _error = false, _copying = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = false;
      _snapshot = null;
    });
    try {
      final snapshot = await widget.gateway.readFinance(_period);
      if (!mounted || generation != _generation) {
        return;
      }
      if (!widget.gateway.isCurrent || snapshot.period != _period) {
        throw const AdminTripFinanceException(AdminTripFinanceFailure.expired);
      }
      setState(() {
        _snapshot = snapshot;
        _loading = false;
      });
    } on Object {
      if (!mounted || generation != _generation) {
        return;
      }
      setState(() {
        _loading = false;
        _error = true;
        _snapshot = null;
      });
    }
  }

  Future<void> _copy() async {
    final s = _snapshot;
    if (_copying ||
        s == null ||
        !widget.gateway.isCurrent ||
        s.period != _period) {
      return;
    }
    setState(() => _copying = true);
    final csv =
        'period,currency,completed_cash_fare_fils,confirmed_fils,unconfirmed_fils,unverified_count\n'
        '${s.period.name},JOD,${s.totalFils},${s.confirmedFils},${s.unconfirmedFils},${s.unverifiedCount}\n';
    try {
      await Clipboard.setData(ClipboardData(text: csv));
      if (mounted && widget.gateway.isCurrent) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_t(context, 'Summary CSV copied', 'تم نسخ ملخص CSV')),
          ),
        );
      }
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _t(context, 'Could not copy summary', 'تعذر نسخ الملخص'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _copying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = HeritageHomePalette.of(context);
    final s = widget.gateway.isCurrent ? _snapshot : null;
    return AdminHeritagePage(
      children: [
        AdminPageTitle(
          _t(context, 'Finances', 'المالية'),
          _t(
            context,
            'Monitor fares and cash payments.',
            'متابعة الأجور والمدفوعات النقدية.',
          ),
        ),
        _PeriodSelector(
          period: _period,
          onChanged: (period) {
            if (period != _period) {
              _period = period;
              _load();
            }
          },
        ),
        const SizedBox(height: 14),
        if (_loading) const Center(child: CircularProgressIndicator()),
        if (_error)
          _Message(
            text: _t(
              context,
              'Cash summary unavailable. The reviewed service may not be enabled.',
              'ملخص النقد غير متاح. قد لا تكون الخدمة التي تحتاج مراجعة مفعّلة.',
            ),
            retry: _load,
          ),
        if (_error && widget.gateway.isCurrent)
          TextButton(
            onPressed: () => context.push('/admin/payments'),
            child: Text(
              _t(
                context,
                'Open existing Cash payments',
                'فتح المدفوعات النقدية الحالية',
              ),
            ),
          ),
        if (s != null) ...[
          _Hero(
            label: _t(
              context,
              'Total completed trip fares',
              'إجمالي أجور الرحلات المكتملة',
            ),
            value: _money(context, s.totalFils),
            child: _FinanceChart(snapshot: s),
          ),
          Row(
            children: [
              Expanded(
                child: _Panel(
                  child: _HeroMetricLight(
                    _t(context, 'Confirmed cash', 'النقد المؤكد'),
                    _money(context, s.confirmedFils),
                    p.aqua,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _Panel(
                  child: _HeroMetricLight(
                    _t(context, 'Unconfirmed cash', 'النقد غير المؤكد'),
                    _money(context, s.unconfirmedFils),
                    Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFFFFCA69)
                        : const Color(0xFFB47812),
                  ),
                ),
              ),
            ],
          ),
          if (s.unverifiedCount > 0)
            _Message(
              text: s.unverifiedCount == 1
                  ? _t(
                      context,
                      '${_number(context, s.unverifiedCount)} completed Cash trip has incomplete payment evidence.',
                      'رحلة نقدية مكتملة واحدة أدلتها المالية غير مكتملة.',
                    )
                  : '${_number(context, s.unverifiedCount)} ${_t(context, 'completed Cash trips have incomplete payment evidence.', 'رحلات نقدية مكتملة أدلتها المالية غير مكتملة.')}',
            ),
          Text(
            _t(
              context,
              'Cash fares are not platform revenue.',
              'الأجور النقدية لا تمثل إيراد المنصة.',
            ),
            style: TextStyle(color: p.secondary, fontSize: 13),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  _t(context, 'Recent transactions', 'أحدث المعاملات'),
                  style: TextStyle(
                    color: p.ink,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                onPressed: _copying ? null : _copy,
                tooltip: _t(
                  context,
                  'Copy summary CSV',
                  'نسخ الملخص بصيغة CSV',
                ),
                icon: AdminHeritageIcon('fileText', color: p.iris),
              ),
            ],
          ),
          if (s.recent.isEmpty)
            _Message(
              text: _t(
                context,
                'No completed Cash trips in this period.',
                'لا توجد رحلات نقدية مكتملة في هذه الفترة.',
              ),
            ),
          for (final entry in s.recent)
            _Panel(
              onTap: () => _openTrip(context, widget.gateway, entry.tripId),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          entry.driverName ??
                              _t(
                                context,
                                'Driver unavailable',
                                'السائق غير متاح',
                              ),
                          style: TextStyle(
                            color: p.ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        _money(context, entry.fils),
                        style: TextStyle(
                          color: p.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${_cashStatus(context, entry.status)} · ${_date(context, entry.completedAt)}',
                    style: TextStyle(color: p.secondary, fontSize: 13),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class _PeriodSelector extends StatelessWidget {
  const _PeriodSelector({required this.period, required this.onChanged});
  final AdminFinancePeriod period;
  final ValueChanged<AdminFinancePeriod> onChanged;
  @override
  Widget build(BuildContext context) {
    final p = HeritageHomePalette.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: p.chipBg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          for (final item in AdminFinancePeriod.values)
            Expanded(
              child: Semantics(
                selected: item == period,
                button: true,
                child: Material(
                  color: item == period ? p.surface : Colors.transparent,
                  borderRadius: BorderRadius.circular(11),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(11),
                    onTap: () => onChanged(item),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      child: Text(
                        _period(context, item),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: item == period ? p.iris : p.secondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _HeroMetricLight extends StatelessWidget {
  const _HeroMetricLight(this.label, this.value, this.color);
  final String label, value;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final p = HeritageHomePalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: p.secondary, fontSize: 13)),
        const SizedBox(height: 5),
        Text(
          value,
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          _t(context, 'JOD', 'دينار أردني'),
          style: TextStyle(color: p.secondary, fontSize: 12),
        ),
      ],
    );
  }
}

class _FinanceChart extends StatelessWidget {
  const _FinanceChart({required this.snapshot});
  final AdminFinanceSnapshot snapshot;
  @override
  Widget build(BuildContext context) {
    final buckets = snapshot.buckets;
    final max = buckets.fold<int>(0, (a, b) => a > b.fils ? a : b.fils);
    final locale = Localizations.localeOf(context).languageCode;
    return Semantics(
      label: _t(context, 'Cash fares by period', 'الأجور النقدية حسب الفترة'),
      child: SizedBox(
        height: 100,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final bucket in buckets)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Flexible(
                        child: FractionallySizedBox(
                          heightFactor: max == 0 || bucket.fils == 0
                              ? 0
                              : (bucket.fils / max).clamp(0.04, 1.0).toDouble(),
                          child: Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFF9C91FF),
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      FittedBox(
                        child: Text(
                          DateFormat(
                            snapshot.period == AdminFinancePeriod.today
                                ? 'HH'
                                : snapshot.period == AdminFinancePeriod.week
                                    ? 'EEE'
                                    : 'd MMM',
                            locale,
                          ).format(_jordan(bucket.start)),
                          style: const TextStyle(
                            color: Color(0xFFDAD4F5),
                            fontSize: 10,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
