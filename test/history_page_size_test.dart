import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/history/history_page_size.dart';

void main() {
  test('compiled debug build applies the optional page-size define', () {
    const requestedPageSize = int.fromEnvironment(
      'RIDEX_TEST_HISTORY_PAGE_SIZE',
      defaultValue: 20,
    );
    expect(
      canonicalHistoryPageSize,
      resolveHistoryPageSize(
        debugMode: true,
        requestedPageSize: requestedPageSize,
      ),
    );
  });

  group('resolveHistoryPageSize', () {
    test('uses requested size only in debug builds', () {
      expect(
        resolveHistoryPageSize(debugMode: true, requestedPageSize: 1),
        1,
      );
      expect(
        resolveHistoryPageSize(debugMode: false, requestedPageSize: 1),
        20,
      );
    });

    test('keeps the default and rejects out-of-range overrides', () {
      expect(
        resolveHistoryPageSize(debugMode: true, requestedPageSize: 20),
        20,
      );
      expect(
        resolveHistoryPageSize(debugMode: true, requestedPageSize: 0),
        20,
      );
      expect(
        resolveHistoryPageSize(debugMode: true, requestedPageSize: 21),
        20,
      );
    });
  });
}
