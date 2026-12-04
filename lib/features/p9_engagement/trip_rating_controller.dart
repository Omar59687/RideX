import 'package:flutter/foundation.dart';

import 'trip_rating_contract.dart';
import 'trip_rating_pagination.dart';

enum RatingSubmissionStatus {
  idle,
  submitting,
  success,
  error,
  unauthorized,
  sessionExpired,
}

enum RatingHistoryStatus {
  initial,
  loading,
  ready,
  error,
  unauthorized,
  sessionExpired,
}

class TripRatingController extends ChangeNotifier {
  TripRatingController({
    required TripRatingRepository repository,
  }) : _repository = repository;

  final TripRatingRepository _repository;

  RatingSubmissionStatus submissionStatus = RatingSubmissionStatus.idle;

  RatingHistoryStatus historyStatus = RatingHistoryStatus.initial;

  RatingFailure? submissionFailure;
  RatingFailure? historyFailure;

  TripRating? lastSubmittedRating;
  List<TripRating> ratings = const [];

  String? historyNextCursor;
  bool historyLoadMoreFailed = false;
  bool isLoadingMoreHistory = false;

  bool get hasMoreHistory => historyNextCursor != null;

  final Set<String> _submittedTripIds = {};

  bool _disposed = false;
  bool _submitting = false;
  bool _loadingHistory = false;

  bool get isSubmitting => _submitting;
  bool get isLoadingHistory => _loadingHistory;

  bool hasSubmitted(String tripId) => _submittedTripIds.contains(tripId);

  bool get accessDenied =>
      submissionStatus == RatingSubmissionStatus.unauthorized ||
      historyStatus == RatingHistoryStatus.unauthorized;

  bool get sessionExpired =>
      submissionStatus == RatingSubmissionStatus.sessionExpired ||
      historyStatus == RatingHistoryStatus.sessionExpired;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _denyAccess() {
    submissionStatus = RatingSubmissionStatus.unauthorized;
    historyStatus = RatingHistoryStatus.unauthorized;
    lastSubmittedRating = null;
    ratings = const [];
    historyNextCursor = null;
    historyLoadMoreFailed = false;
    _submittedTripIds.clear();
  }

  void _expireSession() {
    submissionStatus = RatingSubmissionStatus.sessionExpired;
    historyStatus = RatingHistoryStatus.sessionExpired;
    lastSubmittedRating = null;
    ratings = const [];
    _submittedTripIds.clear();
  }

  Future<void> submit({
    required String tripId,
    required int stars,
    String? comment,
  }) async {
    if (_disposed || _submitting || sessionExpired || accessDenied) return;

    if (_submittedTripIds.contains(tripId)) {
      submissionFailure = RatingFailure.alreadyRated;
      submissionStatus = RatingSubmissionStatus.error;
      _notify();
      return;
    }

    _submitting = true;
    submissionStatus = RatingSubmissionStatus.submitting;
    submissionFailure = null;
    _notify();

    try {
      final rating = await _repository.submitRating(
        SubmitTripRatingRequest(
          tripId: tripId,
          stars: stars,
          comment: comment,
        ),
      );

      if (_disposed || sessionExpired || accessDenied) return;

      lastSubmittedRating = rating;
      _submittedTripIds.add(rating.tripId);
      submissionStatus = RatingSubmissionStatus.success;

      if (historyStatus == RatingHistoryStatus.ready) {
        ratings = List.unmodifiable([
          rating,
          ...ratings.where((item) => item.tripId != rating.tripId),
        ]);
      }
    } on RatingException catch (error) {
      if (_disposed) return;

      submissionFailure = error.failure;

      if (error.failure == RatingFailure.sessionExpired) {
        _expireSession();
      } else if (error.failure == RatingFailure.unauthorized) {
        _denyAccess();
      } else {
        if (error.failure == RatingFailure.alreadyRated) {
          _submittedTripIds.add(tripId);
        }

        submissionStatus = RatingSubmissionStatus.error;
      }
    } catch (_) {
      if (_disposed) return;

      submissionFailure = RatingFailure.unavailable;
      submissionStatus = RatingSubmissionStatus.error;
    } finally {
      _submitting = false;
      _notify();
    }
  }

  Future<void> loadHistory() async {
    if (_disposed || _loadingHistory || sessionExpired || accessDenied) return;

    _loadingHistory = true;
    historyStatus = RatingHistoryStatus.loading;
    historyFailure = null;
    historyLoadMoreFailed = false;
    historyNextCursor = null;
    ratings = const [];
    _notify();

    try {
      List<TripRating> result;

      if (_repository is PagedTripRatingRepository) {
        final page = await _repository.listRatingsPage(pageSize: 20);
        if (_disposed || sessionExpired || accessDenied) return;

        result = page.items;
        historyNextCursor = page.nextCursor;
      } else {
        result = await _repository.listMyRatings();
      }

      if (_disposed || sessionExpired || accessDenied) return;

      ratings = List.unmodifiable(result);
      _submittedTripIds.addAll(
        result.map((rating) => rating.tripId),
      );

      historyStatus = RatingHistoryStatus.ready;
    } on RatingException catch (error) {
      if (_disposed) return;

      historyFailure = error.failure;

      if (error.failure == RatingFailure.sessionExpired) {
        _expireSession();
      } else if (error.failure == RatingFailure.unauthorized) {
        _denyAccess();
      } else {
        historyStatus = RatingHistoryStatus.error;
      }
    } catch (_) {
      if (_disposed) return;

      historyFailure = RatingFailure.unavailable;
      historyStatus = RatingHistoryStatus.error;
    } finally {
      _loadingHistory = false;
      _notify();
    }
  }

  Future<void> loadMoreHistory() async {
    if (_disposed ||
        _loadingHistory ||
        sessionExpired ||
        accessDenied ||
        historyStatus != RatingHistoryStatus.ready ||
        historyNextCursor == null ||
        _repository is! PagedTripRatingRepository) {
      return;
    }

    final cursor = historyNextCursor;

    _loadingHistory = true;
    isLoadingMoreHistory = true;
    historyLoadMoreFailed = false;
    historyFailure = null;
    _notify();

    try {
      final page = await _repository.listRatingsPage(
        cursor: cursor,
        pageSize: 20,
      );

      if (_disposed || sessionExpired || accessDenied) return;

      if (page.nextCursor == cursor) {
        throw const RatingException(RatingFailure.unavailable);
      }

      final existingIds = ratings.map((rating) => rating.id).toSet();

      final newRatings = page.items
          .where(
            (rating) => existingIds.add(rating.id),
          )
          .toList();

      ratings = List.unmodifiable([
        ...ratings,
        ...newRatings,
      ]);

      _submittedTripIds.addAll(
        newRatings.map((rating) => rating.tripId),
      );

      historyNextCursor = page.nextCursor;
    } on RatingException catch (error) {
      if (_disposed) return;

      historyFailure = error.failure;

      if (error.failure == RatingFailure.sessionExpired) {
        _expireSession();
      } else if (error.failure == RatingFailure.unauthorized) {
        _denyAccess();
      } else {
        historyLoadMoreFailed = true;
      }
    } catch (_) {
      if (_disposed) return;

      historyFailure = RatingFailure.unavailable;
      historyLoadMoreFailed = true;
    } finally {
      _loadingHistory = false;
      isLoadingMoreHistory = false;
      _notify();
    }
  }

  Future<void> retryHistory() => loadHistory();

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
