import 'package:flutter/foundation.dart';

import 'trip_rating_contract.dart';

enum RatingSubmissionStatus {
  idle,
  submitting,
  success,
  error,
  sessionExpired,
}

enum RatingHistoryStatus {
  initial,
  loading,
  ready,
  error,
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

  final Set<String> _submittedTripIds = {};

  bool _disposed = false;
  bool _submitting = false;
  bool _loadingHistory = false;

  bool get isSubmitting => _submitting;
  bool get isLoadingHistory => _loadingHistory;

  bool hasSubmitted(String tripId) => _submittedTripIds.contains(tripId);

  bool get sessionExpired =>
      submissionStatus == RatingSubmissionStatus.sessionExpired ||
      historyStatus == RatingHistoryStatus.sessionExpired;

  void _notify() {
    if (!_disposed) notifyListeners();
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
    if (_disposed || _submitting || sessionExpired) return;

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

      if (_disposed || sessionExpired) return;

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

      if (error.failure == RatingFailure.sessionExpired ||
          error.failure == RatingFailure.unauthorized) {
        _expireSession();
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
    if (_disposed || _loadingHistory || sessionExpired) return;

    _loadingHistory = true;
    historyStatus = RatingHistoryStatus.loading;
    historyFailure = null;
    _notify();

    try {
      final result = await _repository.listMyRatings();

      if (_disposed || sessionExpired) return;

      ratings = List.unmodifiable(result);
      _submittedTripIds.addAll(
        result.map((rating) => rating.tripId),
      );

      historyStatus = RatingHistoryStatus.ready;
    } on RatingException catch (error) {
      if (_disposed) return;

      historyFailure = error.failure;

      if (error.failure == RatingFailure.sessionExpired ||
          error.failure == RatingFailure.unauthorized) {
        _expireSession();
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

  Future<void> retryHistory() => loadHistory();

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
