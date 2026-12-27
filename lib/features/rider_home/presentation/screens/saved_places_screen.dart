import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/place_prediction.dart';
import 'package:ridex/core/models/place_selection_state.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/places/places_session_token.dart';
import 'package:ridex/core/widgets/ride_location_selection_map.dart';
import 'package:ridex/core/widgets/ride_x_bottom_navigation.dart';
import 'package:ridex/features/rider_home/data/saved_places_repository.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_amman_map.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_saved_place_icons.dart';

/// Approved RideX Heritage Saved Places — Option B: Destination Cards.
///
/// Backed by user-scoped device-local persistence ([savedPlacesControllerProvider])
/// until the proposed `public.rider_saved_places` migration is approved.
/// Never fabricates mock places as real user saved places.
class SavedPlacesScreen extends ConsumerStatefulWidget {
  const SavedPlacesScreen({
    super.key,
    this.pickForJourney = false,
  });

  /// When true, selecting a saved place returns its [RideLocation] via
  /// `Navigator.pop(context, location)` without altering navigation stack.
  final bool pickForJourney;

  @override
  ConsumerState<SavedPlacesScreen> createState() => _SavedPlacesScreenState();
}

class _SavedPlacesScreenState extends ConsumerState<SavedPlacesScreen> {
  void _rideHere(SavedPlace place) {
    if (widget.pickForJourney) {
      Navigator.of(context).pop(place.location);
      return;
    }
    // Preserve existing pickup and intermediate stops; only update destination.
    ref.read(bookingControllerProvider.notifier).setDestination(place.location);
    context.push('/rider/pickup');
  }

  Future<void> _openManageMenu(
    SavedPlace place,
    HeritageHomePalette palette,
    bool isArabic,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      backgroundColor: palette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: SingleChildScrollView(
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
                  place.label,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: palette.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  place.location.address,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, color: palette.secondary),
                ),
                const SizedBox(height: 16),
                _MenuRowButton(
                  key: ValueKey('saved-place-edit-${place.id}'),
                  label: isArabic ? 'تعديل المكان' : 'Edit place',
                  palette: palette,
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _openPlaceEditor(existing: place);
                  },
                ),
                const SizedBox(height: 8),
                _MenuRowButton(
                  key: ValueKey('saved-place-delete-${place.id}'),
                  label: isArabic ? 'حذف المكان' : 'Delete place',
                  palette: palette,
                  isDanger: true,
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _confirmDelete(place, palette, isArabic);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmDelete(
    SavedPlace place,
    HeritageHomePalette palette,
    bool isArabic,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: palette.surface,
        title: Text(
          isArabic ? 'حذف المكان المحفوظ؟' : 'Delete saved place?',
          style: TextStyle(color: palette.ink, fontWeight: FontWeight.w800),
        ),
        content: Text(
          isArabic
              ? 'سيتم حذف "${place.label}" من قائمة أماكنك المحفوظة على هذا الجهاز.'
              : 'Remove "${place.label}" from your saved places on this device?',
          style: TextStyle(color: palette.secondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(isArabic ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            key: const ValueKey('saved-place-confirm-delete'),
            style: FilledButton.styleFrom(
              backgroundColor: palette.coral,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(isArabic ? 'حذف' : 'Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await ref
          .read(savedPlacesControllerProvider.notifier)
          .deletePlace(place.id);
    }
  }

  Future<void> _openPlaceEditor({SavedPlace? existing}) async {
    final result = await showModalBottomSheet<_SavedPlaceDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      backgroundColor: HeritageHomePalette.of(context).surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _SavedPlaceEditorSheet(existing: existing),
    );
    if (result == null || !mounted) return;
    await ref.read(savedPlacesControllerProvider.notifier).addOrUpdatePlace(
          existingId: existing?.id,
          label: result.label,
          kind: result.kind,
          location: result.location,
        );
  }

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final savedState = ref.watch(savedPlacesControllerProvider);
    final places = savedState.places;

    return Scaffold(
      backgroundColor: palette.bg,
      bottomNavigationBar: widget.pickForJourney
          ? null
          : const RideXBottomNavigation(currentIndex: 2),
      body: SafeArea(
        bottom: widget.pickForJourney,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // .sp-header
              Row(
                children: [
                  if (widget.pickForJourney) ...[
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.arrow_back_ios_new_rounded,
                          size: 20, color: palette.ink),
                    ),
                    const SizedBox(width: 4),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isArabic ? 'الأماكن المحفوظة' : 'Saved places',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            letterSpacing: isArabic ? 0 : -0.84,
                            height: 1.15,
                            color: palette.ink,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          isArabic
                              ? 'وجهاتك المفضلة.'
                              : 'Your favourite destinations.',
                          style: TextStyle(
                            fontSize: 15,
                            color: palette.secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              if (savedState.error != null) ...[
                Container(
                  key: const ValueKey('saved-places-error-banner'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: palette.coral.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: palette.coral.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 18,
                        color: palette.coral,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isArabic
                              ? 'تعذر تحديث الأماكن المحفوظة. يرجى المحاولة مرة أخرى.'
                              : savedState.error!,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                            color: palette.coral,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // Main content
              Expanded(
                child: savedState.loading && !savedState.loaded
                    ? const Center(child: CircularProgressIndicator())
                    : places.isEmpty
                        ? Center(
                            child: SingleChildScrollView(
                              child: Container(
                                key: const ValueKey('saved-places-empty'),
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 24,
                                ),
                                decoration: BoxDecoration(
                                  color: palette.surface,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: palette.line),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 46,
                                      height: 46,
                                      decoration: BoxDecoration(
                                        color: palette.soft,
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      alignment: Alignment.center,
                                      child: HeritageBatch6Icon.bookmark(
                                        size: 22,
                                        color: palette.iris,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      isArabic
                                          ? 'لا توجد أماكن محفوظة بعد'
                                          : 'No saved places yet',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 16.5,
                                        fontWeight: FontWeight.w800,
                                        color: palette.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      isArabic
                                          ? 'احفظ المنزل أو العمل أو وجهاتك المفضلة لطلب رحلة بنقرة واحدة. تُحفظ الأماكن محلياً على هذا الجهاز.'
                                          : 'Save Home, Work, or your favourite spots for one-tap rides. Saved places are stored locally on this device.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        height: 1.4,
                                        color: palette.secondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.only(bottom: 14),
                            itemCount: places.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 13),
                            itemBuilder: (context, index) {
                              final place = places[index];
                              return _SavedPlaceCard(
                                key: ValueKey('saved-place-${place.id}'),
                                place: place,
                                palette: palette,
                                isArabic: isArabic,
                                onRideHere: () => _rideHere(place),
                                onManage: () =>
                                    _openManageMenu(place, palette, isArabic),
                              );
                            },
                          ),
              ),

              const SizedBox(height: 8),

              if (places.length >= SavedPlacesController.maxSavedPlaces) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    isArabic
                        ? 'تم الوصول إلى الحد الأقصى (${SavedPlacesController.maxSavedPlaces} مكاناً). احذف مكاناً لإضافة مكان جديد.'
                        : 'Maximum of ${SavedPlacesController.maxSavedPlaces} saved places reached. Remove one to add another.',
                    key: const ValueKey('saved-places-limit-hint'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: palette.secondary,
                    ),
                  ),
                ),
              ],

              // .sp-add-btn
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('saved-places-add-button'),
                  onPressed:
                      places.length >= SavedPlacesController.maxSavedPlaces
                          ? null
                          : () => _openPlaceEditor(),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(double.infinity, 52),
                    backgroundColor: const Color(0xFF625BF6),
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: palette.line,
                    disabledForegroundColor: palette.secondary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    elevation: 0,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      HeritageBatch6Icon.plus(
                        size: 18,
                        color: places.length >=
                                SavedPlacesController.maxSavedPlaces
                            ? palette.secondary
                            : Colors.white,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        isArabic ? 'إضافة مكان' : 'Add a place',
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SavedPlaceCard extends StatelessWidget {
  const _SavedPlaceCard({
    super.key,
    required this.place,
    required this.palette,
    required this.isArabic,
    required this.onRideHere,
    required this.onManage,
  });

  final SavedPlace place;
  final HeritageHomePalette palette;
  final bool isArabic;
  final VoidCallback onRideHere;
  final VoidCallback onManage;

  Widget _iconForKind() => switch (place.kind) {
        SavedPlaceKind.home =>
          HeritageBatch6Icon.home(size: 22, color: palette.iris),
        SavedPlaceKind.work =>
          HeritageBatch6Icon.briefcase(size: 22, color: palette.iris),
        SavedPlaceKind.shoppingBag =>
          HeritageBatch6Icon.shoppingBag(size: 22, color: palette.iris),
        SavedPlaceKind.gradCap =>
          HeritageBatch6Icon.gradCap(size: 22, color: palette.iris),
        SavedPlaceKind.bookmark =>
          HeritageBatch6Icon.bookmark(size: 22, color: palette.iris),
      };

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: palette.line),
        boxShadow: isDark
            ? const []
            : const [
                BoxShadow(
                  color: Color(0x0A242233),
                  offset: Offset(0, 3),
                  blurRadius: 12,
                ),
              ],
      ),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: palette.soft,
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: _iconForKind(),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      place.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        height: 1.25,
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      place.location.address,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: palette.secondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                button: true,
                label:
                    isArabic ? 'إدارة ${place.label}' : 'Manage ${place.label}',
                child: InkWell(
                  key: ValueKey('saved-place-more-${place.id}'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: onManage,
                  child: SizedBox(
                    width: 36,
                    height: 36,
                    child: Center(
                      child: HeritageBatch6Icon.dots(
                        size: 20,
                        color: palette.secondary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          InkWell(
            key: ValueKey('saved-place-ride-${place.id}'),
            borderRadius: BorderRadius.circular(10),
            onTap: onRideHere,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    isArabic ? 'انطلق إلى هنا' : 'Ride here',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: palette.iris,
                    ),
                  ),
                  HeritageBatch6Icon.arrowRight(
                    size: 18,
                    color: palette.iris,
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

class _MenuRowButton extends StatelessWidget {
  const _MenuRowButton({
    super.key,
    required this.label,
    required this.palette,
    required this.onTap,
    this.isDanger = false,
  });

  final String label;
  final HeritageHomePalette palette;
  final VoidCallback onTap;
  final bool isDanger;

  @override
  Widget build(BuildContext context) {
    final borderColor =
        isDanger ? palette.coral.withValues(alpha: 0.32) : palette.line;
    final fg = isDanger ? palette.coral : palette.ink;
    return Material(
      color: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: borderColor),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          constraints: const BoxConstraints(minHeight: 50),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
        ),
      ),
    );
  }
}

class _SavedPlaceDraft {
  const _SavedPlaceDraft({
    required this.label,
    required this.kind,
    required this.location,
  });

  final String label;
  final SavedPlaceKind kind;
  final RideLocation location;
}

class _SavedPlaceEditorSheet extends ConsumerStatefulWidget {
  const _SavedPlaceEditorSheet({this.existing});

  final SavedPlace? existing;

  @override
  ConsumerState<_SavedPlaceEditorSheet> createState() =>
      _SavedPlaceEditorSheetState();
}

class _SavedPlaceEditorSheetState
    extends ConsumerState<_SavedPlaceEditorSheet> {
  late final TextEditingController _labelController;
  late final TextEditingController _addressController;
  late SavedPlaceKind _kind;
  RideLocation? _selectedLocation;
  List<PlacePrediction> _suggestions = const [];
  bool _searching = false;
  String? _validationError;
  Timer? _debounce;
  String _sessionToken = newPlacesSessionToken();

  @override
  void initState() {
    super.initState();
    _labelController =
        TextEditingController(text: widget.existing?.label ?? '');
    _addressController =
        TextEditingController(text: widget.existing?.location.address ?? '');
    _kind = widget.existing?.kind ?? SavedPlaceKind.bookmark;
    _selectedLocation = widget.existing?.location;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _labelController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  void _onAddressChanged(String query) {
    _debounce?.cancel();
    setState(() {
      _selectedLocation = null;
      _validationError = null;
    });
    final trimmed = query.trim();
    if (trimmed.length < 2) {
      setState(() {
        _suggestions = const [];
        _searching = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 220), () async {
      if (!mounted) return;
      setState(() => _searching = true);
      try {
        final bias = ref.read(currentLocationControllerProvider).point;
        final results = await ref.read(placeRepositoryProvider).autocomplete(
              query: trimmed,
              sessionToken: _sessionToken,
              bias: bias,
            );
        if (!mounted) return;
        setState(() {
          _suggestions = results;
          _searching = false;
        });
      } on Object {
        if (!mounted) return;
        setState(() {
          _suggestions = const [];
          _searching = false;
        });
      }
    });
  }

  Future<void> _selectSuggestion(PlacePrediction suggestion) async {
    try {
      final token = _sessionToken;
      _sessionToken = newPlacesSessionToken();
      final resolved =
          await ref.read(placeRepositoryProvider).resolvePrediction(
                prediction: suggestion,
                sessionToken: token,
              );
      if (!mounted) return;
      setState(() {
        _selectedLocation = resolved;
        _addressController.text = resolved.address;
        if (_labelController.text.trim().isEmpty) {
          _labelController.text = resolved.label;
        }
        _suggestions = const [];
        _validationError = null;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _validationError = 'Unable to resolve selected address.';
      });
    }
  }

  Future<void> _pickOnMap() async {
    final picked = await Navigator.of(context).push<RideLocation>(
      MaterialPageRoute(
        builder: (_) => _SavedPlaceMapPickerScreen(
          initialLocation: _selectedLocation,
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedLocation = picked;
      _addressController.text = picked.address;
      _suggestions = const [];
      _validationError = null;
    });
  }

  void _submit(bool isArabic) {
    final label = _labelController.text.trim();
    if (label.isEmpty) {
      setState(() {
        _validationError =
            isArabic ? 'يرجى إدخال اسم للمكان.' : 'Please enter a place name.';
      });
      return;
    }
    if (_selectedLocation == null) {
      setState(() {
        _validationError = isArabic
            ? 'اختر عنواناً من نتائج البحث أو حدّده على الخريطة.'
            : 'Choose an address from search results or pick a spot on the map.';
      });
      return;
    }
    Navigator.of(context).pop(
      _SavedPlaceDraft(
        label: label,
        kind: _kind,
        location: _selectedLocation!,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 14, 20, bottomInset + 20),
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
              widget.existing == null
                  ? (isArabic ? 'إضافة مكان محفوظ' : 'Add a saved place')
                  : (isArabic ? 'تعديل المكان المحفوظ' : 'Edit saved place'),
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: palette.ink,
              ),
            ),
            const SizedBox(height: 12),

            // Icon kind picker chips (.sp-kind-row)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final kind in SavedPlaceKind.values)
                  _KindChip(
                    kind: kind,
                    selected: _kind == kind,
                    palette: palette,
                    isArabic: isArabic,
                    onTap: () {
                      setState(() {
                        _kind = kind;
                        if (_labelController.text.trim().isEmpty) {
                          if (kind == SavedPlaceKind.home) {
                            _labelController.text =
                                isArabic ? 'المنزل' : 'Home';
                          } else if (kind == SavedPlaceKind.work) {
                            _labelController.text = isArabic ? 'العمل' : 'Work';
                          }
                        }
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: 14),

            TextField(
              key: const ValueKey('saved-place-label-field'),
              controller: _labelController,
              maxLength: 80,
              decoration: InputDecoration(
                labelText:
                    isArabic ? 'الاسم (مثل: المنزل)' : 'Label (e.g. Home)',
                filled: true,
                fillColor: palette.bg,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: palette.line),
                ),
              ),
            ),
            const SizedBox(height: 12),

            TextField(
              key: const ValueKey('saved-place-address-field'),
              controller: _addressController,
              onChanged: _onAddressChanged,
              decoration: InputDecoration(
                labelText: isArabic ? 'ابحث عن عنوان' : 'Search address',
                filled: true,
                fillColor: palette.bg,
                suffixIcon: _searching
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : null,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: palette.line),
                ),
              ),
            ),

            if (_suggestions.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                constraints: const BoxConstraints(maxHeight: 160),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.line),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _suggestions.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: palette.line),
                  itemBuilder: (context, index) {
                    final sug = _suggestions[index];
                    return ListTile(
                      dense: true,
                      title: Text(
                        sug.primaryText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: palette.ink,
                        ),
                      ),
                      subtitle: Text(
                        sug.secondaryText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            TextStyle(fontSize: 12, color: palette.secondary),
                      ),
                      onTap: () => _selectSuggestion(sug),
                    );
                  },
                ),
              ),
            ],

            const SizedBox(height: 10),
            OutlinedButton(
              key: const ValueKey('saved-place-choose-on-map'),
              onPressed: _pickOnMap,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 44),
                foregroundColor: palette.iris,
                side: BorderSide(color: palette.line),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  HeritageBatch6Icon.pin(size: 17, color: palette.iris),
                  const SizedBox(width: 8),
                  Text(
                    isArabic ? 'اختر الموقع على الخريطة' : 'Choose on map',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),

            if (_validationError != null) ...[
              const SizedBox(height: 8),
              Text(
                _validationError!,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: palette.coral,
                ),
              ),
            ],

            const SizedBox(height: 16),
            FilledButton(
              key: const ValueKey('saved-place-save-button'),
              onPressed: () => _submit(isArabic),
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 52),
                backgroundColor: const Color(0xFF625BF6),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: Text(
                isArabic ? 'حفظ المكان' : 'Save place',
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
  }
}

class _KindChip extends StatelessWidget {
  const _KindChip({
    required this.kind,
    required this.selected,
    required this.palette,
    required this.isArabic,
    required this.onTap,
  });

  final SavedPlaceKind kind;
  final bool selected;
  final HeritageHomePalette palette;
  final bool isArabic;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? palette.iris : palette.ink;
    final label = switch (kind) {
      SavedPlaceKind.home => isArabic ? 'المنزل' : 'Home',
      SavedPlaceKind.work => isArabic ? 'العمل' : 'Work',
      SavedPlaceKind.shoppingBag => isArabic ? 'تسوق' : 'Mall',
      SavedPlaceKind.gradCap => isArabic ? 'جامعة' : 'University',
      SavedPlaceKind.bookmark => isArabic ? 'مفضلة' : 'Other',
    };
    final icon = switch (kind) {
      SavedPlaceKind.home => HeritageBatch6Icon.home(size: 15, color: color),
      SavedPlaceKind.work =>
        HeritageBatch6Icon.briefcase(size: 15, color: color),
      SavedPlaceKind.shoppingBag =>
        HeritageBatch6Icon.shoppingBag(size: 15, color: color),
      SavedPlaceKind.gradCap =>
        HeritageBatch6Icon.gradCap(size: 15, color: color),
      SavedPlaceKind.bookmark =>
        HeritageBatch6Icon.bookmark(size: 15, color: color),
    };
    return Material(
      color: selected ? palette.soft : palette.surface,
      shape: StadiumBorder(
        side: BorderSide(color: selected ? palette.iris : palette.line),
      ),
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Interactive map picker for Saved Places with real Google Maps (or Heritage
/// offline fallback), independent blue GPS marker, pinch-to-zoom & dragging
/// WITHOUT `+`/`−` zoom buttons, and reverse-geocoded address confirmation.
class _SavedPlaceMapPickerScreen extends ConsumerStatefulWidget {
  const _SavedPlaceMapPickerScreen({this.initialLocation});

  final RideLocation? initialLocation;

  @override
  ConsumerState<_SavedPlaceMapPickerScreen> createState() =>
      _SavedPlaceMapPickerScreenState();
}

class _SavedPlaceMapPickerScreenState
    extends ConsumerState<_SavedPlaceMapPickerScreen> {
  static final _ammanCenter =
      LocationPoint(latitude: 31.9539, longitude: 35.9106);

  late LocationPoint _target;
  String _address = '';
  bool _resolving = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _target = widget.initialLocation?.point ?? _ammanCenter;
    _address = widget.initialLocation?.address ?? '';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _address.isEmpty) {
        _reverseGeocode(_target);
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onCameraMoved(LocationPoint point) {
    _target = point;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), () {
      if (mounted) _reverseGeocode(point);
    });
  }

  Future<void> _reverseGeocode(LocationPoint point) async {
    setState(() => _resolving = true);
    try {
      final place = await ref.read(placeRepositoryProvider).reverseGeocode(
            point: point,
            source: LocationSelectionSource.map,
          );
      if (!mounted) return;
      setState(() {
        _address = place?.address ??
            '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}';
        _resolving = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _address =
            '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}';
        _resolving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final gpsState = ref.watch(currentLocationControllerProvider);

    return Scaffold(
      backgroundColor: palette.bg,
      body: Stack(
        children: [
          Positioned.fill(
            child: RideLocationSelectionMap(
              activeEndpoint: LocationEndpoint.destination,
              pickup: null,
              destination: RideLocation(
                point: _target,
                label: _address.isEmpty ? 'Pinned place' : _address,
                address: _address,
                source: LocationSelectionSource.map,
              ),
              currentLocation: gpsState.point,
              height: MediaQuery.sizeOf(context).height,
              borderRadius: 0,
              showUnavailableBanner: false,
              selectOnCameraIdle: true,
              fallbackBuilder: (_) => InteractiveViewer(
                minScale: 1.0,
                maxScale: 3.0,
                child: const HeritageAmmanMap(expanded: true),
              ),
              onPointSelected: _onCameraMoved,
            ),
          ),

          // Center coral pin (anti-aliased)
          IgnorePointer(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: Icon(
                  Icons.location_on_rounded,
                  size: 40,
                  color: palette.coral,
                ),
              ),
            ),
          ),

          // Top back button
          Positioned(
            top: MediaQuery.paddingOf(context).top + 12,
            left: 16,
            child: Material(
              color: palette.surface,
              shape: CircleBorder(side: BorderSide(color: palette.line)),
              child: IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(Icons.arrow_back_ios_new_rounded,
                    size: 18, color: palette.ink),
              ),
            ),
          ),

          // GPS recenter button (no +/- zoom buttons!)
          Positioned(
            right: 16,
            bottom: 180,
            child: Material(
              color: palette.iris,
              shape: const CircleBorder(),
              elevation: 4,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () {
                  final gpsPoint = gpsState.point;
                  if (gpsPoint != null) {
                    setState(() => _target = gpsPoint);
                    _onCameraMoved(gpsPoint);
                  }
                  ref
                      .read(currentLocationControllerProvider.notifier)
                      .refresh();
                },
                child: const SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(
                    Icons.my_location_rounded,
                    size: 20,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),

          // Bottom confirmation card
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.paddingOf(context).bottom + 18,
              ),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(top: BorderSide(color: palette.line)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isArabic ? 'الموقع المحدد' : 'Selected location',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: palette.secondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _resolving
                        ? (isArabic
                            ? 'جاري تحديد العنوان…'
                            : 'Resolving address…')
                        : (_address.isEmpty
                            ? '${_target.latitude.toStringAsFixed(5)}, ${_target.longitude.toStringAsFixed(5)}'
                            : _address),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    key: const ValueKey('saved-place-map-confirm'),
                    onPressed: _resolving
                        ? null
                        : () {
                            Navigator.of(context).pop(
                              RideLocation(
                                label: _address.isEmpty
                                    ? 'Pinned place'
                                    : _address,
                                address: _address.isEmpty
                                    ? '${_target.latitude.toStringAsFixed(5)}, ${_target.longitude.toStringAsFixed(5)}'
                                    : _address,
                                point: _target,
                                source: LocationSelectionSource.map,
                              ),
                            );
                          },
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(double.infinity, 52),
                      backgroundColor: const Color(0xFF625BF6),
                      foregroundColor: Colors.white,
                      shape: const StadiumBorder(),
                    ),
                    child: Text(
                      isArabic ? 'تأكيد الموقع' : 'Confirm location',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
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
