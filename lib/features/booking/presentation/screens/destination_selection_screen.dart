import 'package:ridex/app/config/env_config.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_text_styles.dart';
import 'package:ridex/core/errors/place_exception.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/place_prediction.dart';
import 'package:ridex/core/models/place_selection_state.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/place_providers.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/route_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/places/places_session_token.dart';
import 'package:ridex/core/widgets/google_maps_attribution.dart';
import 'package:ridex/core/widgets/ride_location_selection_map.dart';
import 'package:ridex/core/widgets/route_status_panel.dart';
import 'package:ridex/features/rider_home/data/saved_places_repository.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_amman_map.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

enum _ActiveFieldKind { destination, stop }

class DestinationSelectionScreen extends ConsumerStatefulWidget {
  const DestinationSelectionScreen({super.key});

  @override
  ConsumerState<DestinationSelectionScreen> createState() =>
      _DestinationSelectionScreenState();
}

class _DestinationSelectionScreenState
    extends ConsumerState<DestinationSelectionScreen> {
  final TextEditingController _destController = TextEditingController();
  final FocusNode _destFocus = FocusNode();

  final TextEditingController _stopSearchController = TextEditingController();
  final FocusNode _stopFocus = FocusNode();

  _ActiveFieldKind _activeField = _ActiveFieldKind.destination;
  int? _editingStopIndex;
  bool _addingNewStop = false;
  bool _showMapPicker = false;

  Timer? _stopDebounce;
  int _stopGeneration = 0;
  String _stopSessionToken = newPlacesSessionToken();
  List<PlacePrediction> _stopPredictions = const [];
  bool _stopSearching = false;
  String? _stopFeedback;
  bool _stopFeedbackIsError = false;
  String? _lastSyncedDestKey;

  @override
  void initState() {
    super.initState();
    _destFocus.addListener(() {
      if (_destFocus.hasFocus && mounted) {
        setState(() {
          _activeField = _ActiveFieldKind.destination;
          _editingStopIndex = null;
          _stopPredictions = const [];
        });
      }
    });
  }

  @override
  void dispose() {
    _stopDebounce?.cancel();
    _destController.dispose();
    _destFocus.dispose();
    _stopSearchController.dispose();
    _stopFocus.dispose();
    super.dispose();
  }

  void _syncDestinationText(RideLocation? destination, Locale locale) {
    final nextKey = destination == null
        ? null
        : '${destination.point.latitude},${destination.point.longitude},${destination.label},${locale.languageCode}';
    if (nextKey == _lastSyncedDestKey) return;
    _lastSyncedDestKey = nextKey;
    if (destination != null && !_destFocus.hasFocus) {
      _destController.text = localizedLocationLabel(destination, locale);
    } else if (destination == null && !_destFocus.hasFocus) {
      _destController.clear();
    }
  }

  void _selectLocationForActiveField(RideLocation location, Locale locale) {
    if (_activeField == _ActiveFieldKind.stop) {
      _applyStopLocation(location);
      return;
    }
    _destController.text = localizedLocationLabel(location, locale);
    _lastSyncedDestKey =
        '${location.point.latitude},${location.point.longitude},${location.label},${locale.languageCode}';
    ref
        .read(placeSelectionControllerProvider(LocationEndpoint.destination)
            .notifier)
        .clear();
    ref.read(bookingControllerProvider.notifier).setDestination(location);
    _destFocus.unfocus();
    setState(() {
      _stopFeedback = null;
      _stopFeedbackIsError = false;
    });
  }

  void _startAddStop() {
    final stops = ref.read(bookingControllerProvider).stops;
    if (stops.length >= BookingController.maxStops) return;
    setState(() {
      _activeField = _ActiveFieldKind.stop;
      _addingNewStop = true;
      _editingStopIndex = null;
      _stopSearchController.clear();
      _stopPredictions = const [];
      _stopFeedback = null;
      _stopFeedbackIsError = false;
    });
    Future<void>.microtask(() {
      if (mounted) _stopFocus.requestFocus();
    });
  }

  void _startEditStop(int index, RideLocation stop, Locale locale) {
    setState(() {
      _activeField = _ActiveFieldKind.stop;
      _addingNewStop = false;
      _editingStopIndex = index;
      _stopSearchController.text = localizedLocationLabel(stop, locale);
      _stopPredictions = const [];
      _stopFeedback = null;
      _stopFeedbackIsError = false;
    });
    Future<void>.microtask(() {
      if (mounted) _stopFocus.requestFocus();
    });
  }

  void _cancelPendingStop() {
    _stopDebounce?.cancel();
    setState(() {
      _addingNewStop = false;
      _editingStopIndex = null;
      _activeField = _ActiveFieldKind.destination;
      _stopSearchController.clear();
      _stopPredictions = const [];
      _stopSearching = false;
      _stopFeedback = null;
      _stopFeedbackIsError = false;
    });
  }

  void _applyStopLocation(RideLocation location) {
    final controller = ref.read(bookingControllerProvider.notifier);
    final editIndex = _editingStopIndex;
    bool ok;
    if (editIndex != null) {
      final previousStops = ref.read(bookingControllerProvider).stops;
      if (editIndex >= 0 && editIndex < previousStops.length) {
        final previousStop = previousStops[editIndex];
        controller.removeStopAt(editIndex);
        ok = controller.addStop(location);
        if (ok) {
          final updated = ref.read(bookingControllerProvider).stops;
          controller.moveStop(updated.length - 1, editIndex);
        } else {
          // Restore previous stop if duplicate/invalid.
          controller.addStop(previousStop);
          final restored = ref.read(bookingControllerProvider).stops;
          controller.moveStop(restored.length - 1, editIndex);
        }
      } else {
        ok = controller.addStop(location);
      }
    } else {
      ok = controller.addStop(location);
    }

    if (!mounted) return;
    if (!ok) {
      setState(() {
        _stopFeedback =
            'This stop is already in your route. Choose a different location.';
        _stopFeedbackIsError = true;
      });
      return;
    }

    _stopSearchController.clear();
    _stopFocus.unfocus();
    setState(() {
      _addingNewStop = false;
      _editingStopIndex = null;
      _activeField = _ActiveFieldKind.destination;
      _stopPredictions = const [];
      _stopSearching = false;
      _stopFeedback = null;
      _stopFeedbackIsError = false;
    });
  }

  void _onStopQueryChanged(String value) {
    final query = value.trim();
    _stopDebounce?.cancel();
    final generation = ++_stopGeneration;
    setState(() {
      _stopFeedback = null;
      _stopFeedbackIsError = false;
      _stopPredictions = const [];
      _stopSearching = false;
    });
    if (query.length < 3) {
      if (query.isEmpty) _stopSessionToken = newPlacesSessionToken();
      return;
    }
    _stopDebounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      setState(() => _stopSearching = true);
      unawaited(_loadStopPredictions(query, generation));
    });
  }

  Future<void> _loadStopPredictions(String query, int generation) async {
    try {
      final predictions = await ref.read(placeRepositoryProvider).autocomplete(
            query: query,
            sessionToken: _stopSessionToken,
            bias: ref.read(currentLocationControllerProvider).point,
          );
      if (!mounted || generation != _stopGeneration) return;
      setState(() {
        _stopSearching = false;
        _stopPredictions = predictions;
        if (predictions.isEmpty) {
          _stopFeedback = 'No matching places found.';
          _stopFeedbackIsError = false;
        }
      });
    } on PlaceException catch (error) {
      if (!mounted || generation != _stopGeneration) return;
      setState(() {
        _stopSearching = false;
        _stopPredictions = const [];
        _stopFeedback = _placeFailureMessage(error.failure);
        _stopFeedbackIsError = true;
      });
    } on Object catch (_) {
      if (!mounted || generation != _stopGeneration) return;
      setState(() {
        _stopSearching = false;
        _stopPredictions = const [];
        _stopFeedback =
            'Place search is unavailable right now. Please try again.';
        _stopFeedbackIsError = true;
      });
    }
  }

  Future<void> _selectStopPrediction(PlacePrediction prediction) async {
    _stopDebounce?.cancel();
    final generation = ++_stopGeneration;
    final token = _stopSessionToken;
    _stopSessionToken = newPlacesSessionToken();
    setState(() {
      _stopSearching = true;
      _stopPredictions = const [];
    });
    try {
      final location =
          await ref.read(placeRepositoryProvider).resolvePrediction(
                prediction: prediction,
                sessionToken: token,
              );
      if (!mounted || generation != _stopGeneration) return;
      setState(() => _stopSearching = false);
      _applyStopLocation(location);
    } on PlaceException catch (error) {
      if (!mounted || generation != _stopGeneration) return;
      setState(() {
        _stopSearching = false;
        _stopFeedback = _placeFailureMessage(error.failure);
        _stopFeedbackIsError = true;
      });
    } on Object catch (_) {
      if (!mounted || generation != _stopGeneration) return;
      setState(() {
        _stopSearching = false;
        _stopFeedback =
            'Place search is unavailable right now. Please try again.';
        _stopFeedbackIsError = true;
      });
    }
  }

  Future<void> _submitStopAddress() async {
    final query = _stopSearchController.text.trim();
    if (query.length < 3) return;
    _stopDebounce?.cancel();
    _stopSessionToken = newPlacesSessionToken();
    final generation = ++_stopGeneration;
    setState(() {
      _stopSearching = true;
      _stopPredictions = const [];
    });
    try {
      final results = await ref.read(placeRepositoryProvider).forwardGeocode(
            address: query,
            bias: ref.read(currentLocationControllerProvider).point,
          );
      if (!mounted || generation != _stopGeneration) return;
      setState(() => _stopSearching = false);
      if (results.isEmpty) {
        setState(() {
          _stopFeedback = 'No matching location was found.';
          _stopFeedbackIsError = false;
        });
        return;
      }
      _applyStopLocation(results.first);
    } on PlaceException catch (error) {
      if (!mounted || generation != _stopGeneration) return;
      setState(() {
        _stopSearching = false;
        _stopFeedback = _placeFailureMessage(error.failure);
        _stopFeedbackIsError = true;
      });
    } on Object catch (_) {
      if (!mounted || generation != _stopGeneration) return;
      setState(() {
        _stopSearching = false;
        _stopFeedback =
            'Place search is unavailable right now. Please try again.';
        _stopFeedbackIsError = true;
      });
    }
  }

  Future<void> _handleMapLocationPicked(
    RideLocation location,
    Locale locale,
  ) async {
    setState(() => _showMapPicker = false);
    if (_activeField == _ActiveFieldKind.stop) {
      _applyStopLocation(location);
      return;
    }
    _selectLocationForActiveField(location, locale);
  }

  Future<void> _handleMapPointPicked(LocationPoint point, Locale locale) async {
    if (_activeField == _ActiveFieldKind.stop) {
      setState(() {
        _showMapPicker = false;
        _stopSearching = true;
      });
      final fallback = RideLocation(
        point: point,
        label: 'Dropped pin',
        address: 'Selected stop on map',
        source: LocationSelectionSource.map,
      );
      try {
        final resolved = await ref.read(placeRepositoryProvider).reverseGeocode(
              point: point,
              source: LocationSelectionSource.map,
            );
        if (!mounted) return;
        setState(() => _stopSearching = false);
        _applyStopLocation(resolved ?? fallback);
      } on Object catch (_) {
        if (!mounted) return;
        setState(() => _stopSearching = false);
        _applyStopLocation(fallback);
      }
      return;
    }

    setState(() => _showMapPicker = false);
    await ref
        .read(placeSelectionControllerProvider(LocationEndpoint.destination)
            .notifier)
        .selectPoint(point, source: LocationSelectionSource.map);
  }

  static String _placeFailureMessage(PlaceFailure failure) => switch (failure) {
        PlaceFailure.notFound => 'No matching location was found.',
        PlaceFailure.unauthorized =>
          'Place search is unavailable for this account.',
        PlaceFailure.timedOut => 'Place search timed out. Please try again.',
        PlaceFailure.unavailable ||
        PlaceFailure.invalidResponse =>
          'Place search is unavailable right now. Please try again.',
      };

  @override
  Widget build(BuildContext context) {
    const endpoint = LocationEndpoint.destination;
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final palette = HeritageHomePalette.of(context);
    final locale = Localizations.localeOf(context);
    final isArabic = locale.languageCode == 'ar';

    final selection = ref.watch(placeSelectionControllerProvider(endpoint));
    final selectionController =
        ref.read(placeSelectionControllerProvider(endpoint).notifier);
    final draft = ref.watch(bookingControllerProvider);
    final route = ref.watch(routeControllerProvider);
    final currentPoint = ref.watch(currentLocationControllerProvider).point;

    _syncDestinationText(draft.destination, locale);

    final savedPlacesState = ref.watch(savedPlacesControllerProvider);
    final userHome = savedPlacesState.places
        .where((p) => p.kind == SavedPlaceKind.home)
        .firstOrNull;
    final userWork = savedPlacesState.places
        .where((p) => p.kind == SavedPlaceKind.work)
        .firstOrNull;
    final useDemoPlaces = !EnvConfig.hasBackendConfig;
    final savedPlaces = <RideLocation?>[
      userHome?.location ?? (useDemoPlaces ? MockData.locations[0] : null),
      userWork?.location ?? (useDemoPlaces ? MockData.locations[1] : null),
    ];
    final recentPlaces = useDemoPlaces
        ? MockData.locations.skip(1).take(2).toList()
        : ref.watch(riderRecentDestinationsProvider);
    final stops = draft.stops;
    final canAddMoreStops =
        stops.length < BookingController.maxStops && !_addingNewStop;

    final canContinue = draft.destination != null &&
        !selection.isResolving &&
        !selection.hasUncommittedQuery &&
        !_stopSearching;

    final mapPickLabel =
        _activeField == _ActiveFieldKind.stop || stops.isNotEmpty
            ? (isArabic ? 'اختر المحطة على الخريطة' : 'Choose stop on map')
            : l10n.chooseOnMap;

    final totalJourneyRows =
        stops.length + (_addingNewStop ? 1 : 0) + 1; // stops + destination

    final screen = Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: Row(
                    children: [
                      _HeritageSquareBackButton(
                        tooltip: l10n.back,
                        palette: palette,
                        onPressed: () {
                          if (context.canPop()) {
                            context.pop();
                          } else {
                            context.go('/rider/home');
                          }
                        },
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          l10n.planYourRide,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                            letterSpacing: isArabic ? 0 : -0.4,
                            color: palette.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                    children: [
                      Text(
                        l10n.whereTo,
                        style: theme.textTheme.headlineLarge?.copyWith(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                          letterSpacing: isArabic ? 0 : -0.84,
                          color: palette.ink,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        l10n.planYourRideSubtitle,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 14,
                          height: 1.45,
                          color: palette.secondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        decoration: BoxDecoration(
                          color: palette.surface,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: palette.line),
                          boxShadow: theme.brightness == Brightness.dark
                              ? null
                              : const [
                                  BoxShadow(
                                    color: Color(0x0D242233),
                                    offset: Offset(0, 6),
                                    blurRadius: 22,
                                  ),
                                ],
                        ),
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < stops.length; i++)
                              _JourneyRow(
                                key: ValueKey('journey-stop-row-$i'),
                                palette: palette,
                                isFirst: i == 0,
                                isLast: false,
                                isActive:
                                    _activeField == _ActiveFieldKind.stop &&
                                        _editingStopIndex == i,
                                showTopDivider: i > 0,
                                marker: _StopNumberMarker(
                                  number: i + 1,
                                  palette: palette,
                                ),
                                label: isArabic
                                    ? 'محطة ${i + 1}'
                                    : 'Stop ${i + 1}',
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (stops.length > 1 && i > 0) ...[
                                      _JourneyMiniButton(
                                        key: ValueKey('journey-stop-up-$i'),
                                        icon: Icons.keyboard_arrow_up_rounded,
                                        color: palette.ink,
                                        palette: palette,
                                        tooltip: 'Move stop up',
                                        onTap: () => ref
                                            .read(bookingControllerProvider
                                                .notifier)
                                            .moveStop(i, i - 1),
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                    if (stops.length > 1 &&
                                        i < stops.length - 1) ...[
                                      _JourneyMiniButton(
                                        key: ValueKey('journey-stop-down-$i'),
                                        icon: Icons.keyboard_arrow_down_rounded,
                                        color: palette.ink,
                                        palette: palette,
                                        tooltip: 'Move stop down',
                                        onTap: () => ref
                                            .read(bookingControllerProvider
                                                .notifier)
                                            .moveStop(i, i + 1),
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                    _JourneyMiniButton(
                                      key: ValueKey('journey-stop-remove-$i'),
                                      icon: Icons.close_rounded,
                                      color: palette.coral,
                                      palette: palette,
                                      tooltip: 'Remove stop',
                                      onTap: () {
                                        if (_editingStopIndex == i) {
                                          _cancelPendingStop();
                                        }
                                        ref
                                            .read(bookingControllerProvider
                                                .notifier)
                                            .removeStopAt(i);
                                      },
                                    ),
                                  ],
                                ),
                                child: _editingStopIndex == i
                                    ? TextField(
                                        key: ValueKey('stop-edit-field-$i'),
                                        controller: _stopSearchController,
                                        focusNode: _stopFocus,
                                        onChanged: _onStopQueryChanged,
                                        onSubmitted: (_) =>
                                            _submitStopAddress(),
                                        textInputAction: TextInputAction.search,
                                        style:
                                            _inputStyle(theme, palette, locale),
                                        decoration: _inputDecoration(
                                          isArabic
                                              ? 'ابحث عن محطة'
                                              : 'Search for a stop',
                                          palette,
                                        ),
                                      )
                                    : GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () =>
                                            _startEditStop(i, stops[i], locale),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 3),
                                          child: Text(
                                            localizedLocationLabel(
                                                stops[i], locale),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: _inputStyle(
                                                theme, palette, locale),
                                          ),
                                        ),
                                      ),
                              ),
                            if (_addingNewStop)
                              _JourneyRow(
                                key: const ValueKey('journey-new-stop-row'),
                                palette: palette,
                                isFirst: stops.isEmpty,
                                isLast: false,
                                isActive: true,
                                showTopDivider: stops.isNotEmpty,
                                marker: _StopNumberMarker(
                                  number: stops.length + 1,
                                  palette: palette,
                                ),
                                label: isArabic
                                    ? 'محطة ${stops.length + 1}'
                                    : 'Stop ${stops.length + 1}',
                                trailing: _JourneyMiniButton(
                                  key: const ValueKey('journey-new-stop-close'),
                                  icon: Icons.close_rounded,
                                  color: palette.coral,
                                  palette: palette,
                                  tooltip: 'Cancel stop',
                                  onTap: _cancelPendingStop,
                                ),
                                child: TextField(
                                  key: const ValueKey('journey-stop-field'),
                                  controller: _stopSearchController,
                                  focusNode: _stopFocus,
                                  onChanged: _onStopQueryChanged,
                                  onSubmitted: (_) => _submitStopAddress(),
                                  textInputAction: TextInputAction.search,
                                  style: _inputStyle(theme, palette, locale),
                                  decoration: _inputDecoration(
                                    isArabic
                                        ? 'أضف محطة توقف'
                                        : 'Search for a stop',
                                    palette,
                                  ),
                                ),
                              ),
                            _JourneyRow(
                              key: const ValueKey('journey-destination-row'),
                              palette: palette,
                              isFirst: totalJourneyRows == 1,
                              isLast: true,
                              isActive:
                                  _activeField == _ActiveFieldKind.destination,
                              showTopDivider: totalJourneyRows > 1,
                              marker: Container(
                                width: 13,
                                height: 13,
                                decoration: BoxDecoration(
                                  color: palette.surface,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: palette.iris,
                                    width: 2.2,
                                  ),
                                ),
                              ),
                              label: isArabic ? 'الوجهة' : 'Destination',
                              trailing: selection.status ==
                                          PlaceSearchStatus.loading ||
                                      selection.status ==
                                          PlaceSearchStatus.resolving
                                  ? const SizedBox.square(
                                      dimension: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : (_destController.text.isNotEmpty ||
                                          draft.destination != null)
                                      ? _JourneyMiniButton(
                                          key: const ValueKey(
                                            'journey-destination-clear',
                                          ),
                                          icon: Icons.close_rounded,
                                          color: palette.secondary,
                                          palette: palette,
                                          quiet: true,
                                          tooltip: 'Clear destination',
                                          onTap: () {
                                            _destController.clear();
                                            _lastSyncedDestKey = null;
                                            selectionController.clear();
                                            setState(() {});
                                          },
                                        )
                                      : null,
                              child: TextField(
                                key: const ValueKey('destination-search-field'),
                                controller: _destController,
                                focusNode: _destFocus,
                                onChanged: (value) {
                                  setState(() {
                                    _activeField = _ActiveFieldKind.destination;
                                  });
                                  selectionController.search(value);
                                },
                                onSubmitted: (_) {
                                  selectionController
                                      .search(_destController.text);
                                  selectionController.submitAddress();
                                },
                                textInputAction: TextInputAction.search,
                                style: _inputStyle(theme, palette, locale),
                                decoration: _inputDecoration(
                                  l10n.whereTo,
                                  palette,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Material(
                              color: canAddMoreStops
                                  ? palette.soft
                                  : palette.chipBg,
                              borderRadius: BorderRadius.circular(13),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                key: const ValueKey('journey-add-stop-button'),
                                onTap: canAddMoreStops ? _startAddStop : null,
                                child: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(minHeight: 46),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.add_rounded,
                                        size: 18,
                                        color: canAddMoreStops
                                            ? palette.iris
                                            : palette.secondary,
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          stops.length >=
                                                  BookingController.maxStops
                                              ? (isArabic
                                                  ? 'الحد الأقصى ٣ محطات'
                                                  : 'Max 3 stops added')
                                              : l10n.addStop,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.labelLarge
                                              ?.copyWith(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0,
                                            color: canAddMoreStops
                                                ? palette.iris
                                                : palette.secondary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Autocomplete predictions for active field (Destination or Stop).
                      if (_activeField == _ActiveFieldKind.destination &&
                          selection.predictions.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _PredictionsCard(
                          palette: palette,
                          keyPrefix: 'destination',
                          predictions: selection.predictions,
                          onSelect: (index) async {
                            final pred = selection.predictions[index];
                            await selectionController.selectPrediction(pred);
                            final resolved =
                                ref.read(bookingControllerProvider).destination;
                            if (mounted && resolved != null) {
                              _destController.text =
                                  localizedLocationLabel(resolved, locale);
                              _destFocus.unfocus();
                            }
                          },
                        ),
                      ],
                      if (_activeField == _ActiveFieldKind.stop &&
                          _stopPredictions.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _PredictionsCard(
                          palette: palette,
                          keyPrefix: 'stop',
                          predictions: _stopPredictions,
                          onSelect: (index) =>
                              _selectStopPrediction(_stopPredictions[index]),
                        ),
                      ],
                      if (selection.message != null) ...[
                        const SizedBox(height: 10),
                        _InlineFeedbackBanner(
                          key: const ValueKey('destination-search-message'),
                          message: selection.message!,
                          isError:
                              selection.status == PlaceSearchStatus.failure,
                          palette: palette,
                          actionLabel:
                              selection.status == PlaceSearchStatus.failure
                                  ? 'Retry'
                                  : (selection.status ==
                                              PlaceSearchStatus.selected &&
                                          selection.selected?.address ==
                                              'Address unavailable'
                                      ? 'Retry address'
                                      : null),
                          onAction:
                              selection.status == PlaceSearchStatus.failure
                                  ? selectionController.retrySearch
                                  : selectionController.retryAddress,
                        ),
                      ],
                      if (_stopFeedback != null) ...[
                        const SizedBox(height: 10),
                        _InlineFeedbackBanner(
                          key: const ValueKey('journey-stop-feedback'),
                          message: _stopFeedback!,
                          isError: _stopFeedbackIsError,
                          palette: palette,
                        ),
                      ],
                      if (draft.destination?.providerName == 'google') ...[
                        const SizedBox(height: 6),
                        const Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: GoogleMapsAttribution(),
                        ),
                      ],
                      if (savedPlaces.any((place) => place != null)) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 16, bottom: 9),
                          child: Text(
                            l10n.yourPlaces,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: isArabic ? 0 : -0.5,
                              color: palette.ink,
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            for (var i = 0; i < savedPlaces.length; i++)
                              if (savedPlaces[i] case final location?) ...[
                                if (i > 0 && savedPlaces.first != null)
                                  const SizedBox(width: 11),
                                Expanded(
                                  child: _JourneySavedPlaceTile(
                                    key: ValueKey(
                                      i == 0
                                          ? 'journey-place-home'
                                          : 'journey-place-work',
                                    ),
                                    icon: i == 0
                                        ? Icons.home_outlined
                                        : Icons.work_outline_rounded,
                                    title: i == 0
                                        ? l10n.placeHome
                                        : l10n.placeWork,
                                    subtitle: localizedLocationAddress(
                                        location, locale),
                                    palette: palette,
                                    onTap: () => _selectLocationForActiveField(
                                        location, locale),
                                  ),
                                ),
                              ],
                          ],
                        ),
                      ],
                      if (recentPlaces.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 18, bottom: 9),
                          child: Text(
                            l10n.recentDestinations,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: isArabic ? 0 : -0.5,
                              color: palette.ink,
                            ),
                          ),
                        ),
                      for (final location in recentPlaces)
                        _JourneyRecentRow(
                          title: localizedLocationLabel(location, locale),
                          subtitle: localizedLocationAddress(location, locale),
                          palette: palette,
                          onTap: () =>
                              _selectLocationForActiveField(location, locale),
                        ),
                      const SizedBox(height: 18),
                      Material(
                        color: palette.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(color: palette.line),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          key: const ValueKey('destination-choose-on-map'),
                          onTap: () => setState(() => _showMapPicker = true),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 54),
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 16),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.map_outlined,
                                    size: 20,
                                    color: palette.iris,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      mapPickLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          theme.textTheme.titleSmall?.copyWith(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0,
                                        color: palette.iris,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (!route.isReadyFor(draft) &&
                          draft.pickup != null &&
                          draft.destination != null) ...[
                        const SizedBox(height: 12),
                        RouteStatusPanel(
                          state: route,
                          onRetry: () => ref
                              .read(routeControllerProvider.notifier)
                              .retry(),
                        ),
                      ],
                    ],
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                    child: Opacity(
                      opacity: canContinue ? 1.0 : 0.42,
                      child: Material(
                        color: palette.iris,
                        borderRadius: BorderRadius.circular(15),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          key: const ValueKey('plan-ride-continue'),
                          onTap: canContinue
                              ? () => context.push('/rider/pickup')
                              : null,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 54),
                            child: Center(
                              child: Text(
                                selection.isResolving
                                    ? l10n.resolvingDestination
                                    : l10n.continueAction,
                                style: TextStyle(
                                  fontFamily:
                                      AppTextStyles.fontFamilyFor(locale),
                                  fontFamilyFallback:
                                      AppTextStyles.fontFamilyFallback,
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (!_showMapPicker) return screen;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _showMapPicker = false);
      },
      child: Stack(
        children: [
          screen,
          Positioned.fill(
            child: _MapPickerOverlay(
              palette: palette,
              title: mapPickLabel,
              isStop: _activeField == _ActiveFieldKind.stop,
              pickup: draft.pickup,
              destination: draft.destination,
              stops: draft.stops,
              currentLocation: currentPoint,
              routeGeometry: route.resultFor(draft)?.geometry ?? const [],
              onClose: () => setState(() => _showMapPicker = false),
              onConfirmPoint: (point) => _handleMapPointPicked(point, locale),
              onConfirmLocation: (location) =>
                  _handleMapLocationPicked(location, locale),
            ),
          ),
        ],
      ),
    );
  }

  TextStyle _inputStyle(
    ThemeData theme,
    HeritageHomePalette palette,
    Locale locale,
  ) {
    final isArabic = locale.languageCode == 'ar';
    return TextStyle(
      fontFamily: AppTextStyles.fontFamilyFor(locale),
      fontFamilyFallback: AppTextStyles.fontFamilyFallback,
      fontSize: 15.5,
      fontWeight: FontWeight.w700,
      letterSpacing: isArabic ? 0 : -0.15,
      color: palette.ink,
      height: 1.25,
    );
  }

  InputDecoration _inputDecoration(String hint, HeritageHomePalette palette) {
    return InputDecoration(
      isDense: true,
      filled: false,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      contentPadding: const EdgeInsets.symmetric(vertical: 2),
      hintText: hint,
      hintStyle: TextStyle(
        fontSize: 15.5,
        fontWeight: FontWeight.w500,
        color: palette.secondary.withValues(alpha: 0.85),
      ),
    );
  }
}

class _HeritageSquareBackButton extends StatelessWidget {
  const _HeritageSquareBackButton({
    required this.tooltip,
    required this.palette,
    required this.onPressed,
  });

  final String tooltip;
  final HeritageHomePalette palette;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: palette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
          side: BorderSide(color: palette.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 42,
            height: 42,
            child: Icon(
              Icons.chevron_left_rounded,
              size: 24,
              color: palette.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class _JourneyRow extends StatelessWidget {
  const _JourneyRow({
    super.key,
    required this.palette,
    required this.isFirst,
    required this.isLast,
    required this.isActive,
    required this.showTopDivider,
    required this.marker,
    required this.label,
    required this.child,
    this.trailing,
  });

  final HeritageHomePalette palette;
  final bool isFirst;
  final bool isLast;
  final bool isActive;
  final bool showTopDivider;
  final Widget marker;
  final String label;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 24,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (!isFirst || !isLast)
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _DashedRailPainter(
                        color: palette.line,
                        drawTop: !isFirst,
                        drawBottom: !isLast,
                      ),
                    ),
                  ),
                marker,
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 58),
              decoration: showTopDivider
                  ? BoxDecoration(
                      border: Border(top: BorderSide(color: palette.line)),
                    )
                  : null,
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                            color: isActive ? palette.iris : palette.secondary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        child,
                      ],
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: 8),
                    trailing!,
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DashedRailPainter extends CustomPainter {
  const _DashedRailPainter({
    required this.color,
    required this.drawTop,
    required this.drawBottom,
  });

  final Color color;
  final bool drawTop;
  final bool drawBottom;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final x = size.width / 2;
    final midY = size.height / 2;
    if (drawTop) {
      _drawDashedLine(canvas, x, 0, midY - 9, paint);
    }
    if (drawBottom) {
      _drawDashedLine(canvas, x, midY + 9, size.height, paint);
    }
  }

  void _drawDashedLine(
    Canvas canvas,
    double x,
    double startY,
    double endY,
    Paint paint,
  ) {
    const dash = 4.0;
    const gap = 4.0;
    var y = startY;
    while (y < endY) {
      final nextY = (y + dash).clamp(startY, endY);
      canvas.drawLine(Offset(x, y), Offset(x, nextY), paint);
      y += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRailPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.drawTop != drawTop ||
        oldDelegate.drawBottom != drawBottom;
  }
}

class _StopNumberMarker extends StatelessWidget {
  const _StopNumberMarker({
    required this.number,
    required this.palette,
  });

  final int number;
  final HeritageHomePalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 18,
      height: 18,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: palette.surface,
        shape: BoxShape.circle,
        border: Border.all(color: palette.aqua, width: 2),
      ),
      child: Text(
        '$number',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          height: 1,
          color: palette.aqua,
        ),
      ),
    );
  }
}

class _JourneyMiniButton extends StatelessWidget {
  const _JourneyMiniButton({
    super.key,
    required this.icon,
    required this.color,
    required this.palette,
    required this.tooltip,
    required this.onTap,
    this.quiet = false,
  });

  final IconData icon;
  final Color color;
  final HeritageHomePalette palette;
  final String tooltip;
  final VoidCallback onTap;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: quiet ? palette.chipBg : palette.bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(9),
          side: BorderSide(
            color: quiet ? Colors.transparent : palette.line,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(icon, size: 16, color: color),
          ),
        ),
      ),
    );
  }
}

class _PredictionsCard extends StatelessWidget {
  const _PredictionsCard({
    required this.palette,
    required this.keyPrefix,
    required this.predictions,
    required this.onSelect,
  });

  final HeritageHomePalette palette;
  final String keyPrefix;
  final List<PlacePrediction> predictions;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < predictions.length; i++) ...[
            if (i > 0) Divider(height: 1, color: palette.line),
            ListTile(
              key: ValueKey('$keyPrefix-prediction-$i'),
              dense: true,
              leading: Icon(
                Icons.location_on_outlined,
                color: palette.iris,
                size: 20,
              ),
              title: Text(
                predictions[i].primaryText,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: palette.ink,
                ),
              ),
              subtitle: predictions[i].secondaryText.isEmpty
                  ? null
                  : Text(
                      predictions[i].secondaryText,
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.secondary,
                      ),
                    ),
              onTap: () => onSelect(i),
            ),
          ],
          const Padding(
            padding: EdgeInsets.fromLTRB(14, 4, 14, 8),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: GoogleMapsAttribution(),
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineFeedbackBanner extends StatelessWidget {
  const _InlineFeedbackBanner({
    super.key,
    required this.message,
    required this.isError,
    required this.palette,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final bool isError;
  final HeritageHomePalette palette;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      decoration: BoxDecoration(
        color:
            isError ? palette.coral.withValues(alpha: 0.11) : palette.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isError ? palette.coral.withValues(alpha: 0.25) : palette.line,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: isError ? palette.coral : palette.secondary,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}

class _JourneySavedPlaceTile extends StatelessWidget {
  const _JourneySavedPlaceTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.palette,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final HeritageHomePalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: palette.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 76),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 18, color: palette.iris),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                          color: palette.ink,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 12,
                    color: palette.secondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _JourneyRecentRow extends StatelessWidget {
  const _JourneyRecentRow({
    required this.title,
    required this.subtitle,
    required this.palette,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final HeritageHomePalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.line)),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: palette.chipBg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.access_time_rounded,
                      size: 19,
                      color: palette.chipInk,
                    ),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                            letterSpacing: 0,
                            color: palette.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12.5,
                            color: palette.secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 17,
                    color: palette.secondary.withValues(alpha: 0.72),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MapPickerOverlay extends ConsumerStatefulWidget {
  const _MapPickerOverlay({
    required this.palette,
    required this.title,
    required this.isStop,
    required this.pickup,
    required this.destination,
    this.stops = const [],
    required this.currentLocation,
    required this.routeGeometry,
    required this.onClose,
    required this.onConfirmPoint,
    this.onConfirmLocation,
  });

  final HeritageHomePalette palette;
  final String title;
  final bool isStop;
  final RideLocation? pickup;
  final RideLocation? destination;
  final List<RideLocation> stops;
  final LocationPoint? currentLocation;
  final List<LocationPoint> routeGeometry;
  final VoidCallback onClose;
  final ValueChanged<LocationPoint> onConfirmPoint;
  final ValueChanged<RideLocation>? onConfirmLocation;

  @override
  ConsumerState<_MapPickerOverlay> createState() => _MapPickerOverlayState();
}

class _MapPickerOverlayState extends ConsumerState<_MapPickerOverlay> {
  LocationPoint? _pickedPoint;
  RideLocation? _resolvedLocation;
  bool _draggingMap = false;
  bool _resolvingAddress = false;
  Timer? _reverseDebounce;
  int _reverseGeneration = 0;

  @override
  void dispose() {
    _reverseDebounce?.cancel();
    super.dispose();
  }

  void _onPointSelected(LocationPoint point) {
    setState(() {
      _pickedPoint = point;
      _resolvedLocation = null;
      _resolvingAddress = true;
    });
    _reverseDebounce?.cancel();
    final generation = ++_reverseGeneration;
    _reverseDebounce = Timer(const Duration(milliseconds: 220), () {
      if (mounted) {
        unawaited(_resolveAddress(point, generation));
      }
    });
  }

  Future<void> _resolveAddress(LocationPoint point, int generation) async {
    try {
      final resolved = await ref.read(placeRepositoryProvider).reverseGeocode(
            point: point,
            source: LocationSelectionSource.map,
          );
      if (!mounted || generation != _reverseGeneration) return;
      setState(() {
        _resolvedLocation = resolved;
        _resolvingAddress = false;
      });
    } on Object {
      if (!mounted || generation != _reverseGeneration) return;
      setState(() {
        _resolvedLocation = null;
        _resolvingAddress = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final safePadding = MediaQuery.paddingOf(context);
    final locale = Localizations.localeOf(context);
    final isArabic = locale.languageCode == 'ar';
    final effectivePoint =
        _pickedPoint ?? widget.currentLocation ?? MockData.locations[1].point;
    final resolved = _resolvedLocation;
    final previewTitle = _resolvingAddress
        ? (isArabic ? 'جارٍ تحديد العنوان...' : 'Finding address...')
        : resolved != null
            ? localizedLocationLabel(resolved, locale)
            : _pickedPoint != null
                ? '${_pickedPoint!.latitude.toStringAsFixed(5)}, '
                    '${_pickedPoint!.longitude.toStringAsFixed(5)}'
                : (isArabic
                    ? 'اسحب الخريطة لتحديد الموقع'
                    : 'Drag map to position pin');
    final previewSubtitle = _resolvingAddress
        ? null
        : resolved != null && resolved.address.isNotEmpty
            ? localizedLocationAddress(resolved, locale)
            : null;

    return Material(
      key: const ValueKey('destination-map-picker-overlay'),
      color: palette.mapBg,
      child: Stack(
        children: [
          Positioned.fill(
            child: RideLocationSelectionMap(
              activeEndpoint: LocationEndpoint.destination,
              pickup: widget.pickup,
              destination: widget.destination,
              stops: widget.stops,
              currentLocation: widget.currentLocation,
              routeGeometry: widget.routeGeometry,
              height: MediaQuery.sizeOf(context).height,
              borderRadius: 0,
              showUnavailableBanner: false,
              selectOnCameraIdle: true,
              onCameraDragStart: () {
                if (mounted) setState(() => _draggingMap = true);
              },
              onCameraDragEnd: () {
                if (mounted) setState(() => _draggingMap = false);
              },
              fallbackBuilder: (_) => InteractiveViewer(
                minScale: 0.9,
                maxScale: 2.5,
                boundaryMargin: const EdgeInsets.all(120),
                child: const HeritageAmmanMap(expanded: true),
              ),
              onPointSelected: _onPointSelected,
            ),
          ),
          Center(
            child: IgnorePointer(
              child: AnimatedSlide(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                offset: _draggingMap ? const Offset(0, -0.18) : Offset.zero,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: widget.isStop ? palette.aqua : palette.iris,
                        shape: BoxShape.circle,
                        border: Border.all(color: palette.surface, width: 3),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x40242233),
                            offset: Offset(0, 6),
                            blurRadius: 16,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.location_on_rounded,
                        size: 18,
                        color: Colors.white,
                      ),
                    ),
                    Container(
                      width: 3,
                      height: 12,
                      decoration: BoxDecoration(
                        color: palette.ink,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: safePadding.top + 14,
            left: 16,
            right: 16,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: palette.line),
                      boxShadow: palette.controlShadow,
                    ),
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                _HeritageSquareBackButton(
                  tooltip: 'Close map',
                  palette: palette,
                  onPressed: widget.onClose,
                ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(
                18,
                14,
                18,
                safePadding.bottom + 16,
              ),
              decoration: BoxDecoration(
                color: palette.surface,
                border: Border(top: BorderSide(color: palette.line)),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(22),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: (widget.isStop ? palette.aqua : palette.iris)
                              .withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: _resolvingAddress
                              ? SizedBox.square(
                                  dimension: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: widget.isStop
                                        ? palette.aqua
                                        : palette.iris,
                                  ),
                                )
                              : Icon(
                                  Icons.location_on_rounded,
                                  size: 18,
                                  color: widget.isStop
                                      ? palette.aqua
                                      : palette.iris,
                                ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              previewTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: palette.ink,
                              ),
                            ),
                            if (previewSubtitle != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                previewSubtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: palette.secondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Material(
                    color: palette.iris,
                    borderRadius: BorderRadius.circular(15),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: const ValueKey('destination-map-confirm'),
                      onTap: () {
                        if (resolved != null &&
                            resolved.point == _pickedPoint &&
                            widget.onConfirmLocation != null) {
                          widget.onConfirmLocation!(resolved);
                        } else {
                          widget.onConfirmPoint(effectivePoint);
                        }
                      },
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 52),
                        child: Center(
                          child: Text(
                            isArabic ? 'تأكيد الموقع' : 'Confirm location',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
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
