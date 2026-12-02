import 'package:flutter/foundation.dart';

const _requestedHistoryPageSize = int.fromEnvironment(
  'RIDEX_TEST_HISTORY_PAGE_SIZE',
  defaultValue: 20,
);

/// Debug APKs can request a smaller page size to exercise real keyset
/// pagination with a small Staging fixture. Profile and release builds always
/// retain the production default of 20.
int get canonicalHistoryPageSize => resolveHistoryPageSize(
      debugMode: kDebugMode,
      requestedPageSize: _requestedHistoryPageSize,
    );

@visibleForTesting
int resolveHistoryPageSize({
  required bool debugMode,
  required int requestedPageSize,
}) =>
    debugMode && requestedPageSize >= 1 && requestedPageSize <= 20
        ? requestedPageSize
        : 20;
