enum RatingHistoryScope { submitted, received }

enum RatingFailure {
  validation,
  duplicate,
  unauthorized,
  expired,
  unavailable,
}

final class RatingAdapterException implements Exception {
  const RatingAdapterException(this.failure);

  final RatingFailure failure;
}

final class RatingDraft {
  RatingDraft({
    required this.tripId,
    required this.score,
    this.comment,
    List<String> feedbackTags = const [],
  }) : feedbackTags = List.unmodifiable(feedbackTags);

  final String tripId;
  final int score;
  final String? comment;
  final List<String> feedbackTags;

  RatingFailure? get validationFailure {
    if (tripId.trim().isEmpty || score < 1 || score > 5) {
      return RatingFailure.validation;
    }
    final normalizedComment = comment?.trim();
    if (normalizedComment != null &&
        normalizedComment.isNotEmpty &&
        normalizedComment.length > 1000) {
      return RatingFailure.validation;
    }
    if (feedbackTags.length > 10 ||
        feedbackTags.any(
          (tag) =>
              tag.trim().isEmpty ||
              tag.trim().length > 32 ||
              !RegExp(r'^[a-z0-9][a-z0-9_-]*$').hasMatch(tag.trim()),
        )) {
      return RatingFailure.validation;
    }
    return null;
  }

  String? get normalizedComment {
    final value = comment?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  List<String> get normalizedFeedbackTags =>
      feedbackTags.map((tag) => tag.trim()).toList(growable: false);
}

final class RatingCursor {
  const RatingCursor({required this.createdAt, required this.id});

  final DateTime createdAt;
  final String id;
}

final class BackendRating {
  BackendRating({
    required this.id,
    required this.tripId,
    required this.raterUserId,
    required this.rateeUserId,
    required this.score,
    required this.comment,
    required List<String> feedbackTags,
    required this.createdAt,
  }) : feedbackTags = List.unmodifiable(feedbackTags);

  final String id;
  final String tripId;
  final String raterUserId;
  final String rateeUserId;
  final int score;
  final String? comment;
  final List<String> feedbackTags;
  final DateTime createdAt;
}

final class RatingPage {
  RatingPage({required List<BackendRating> items, required this.limit})
      : items = List.unmodifiable(items);

  final List<BackendRating> items;
  final int limit;

  RatingCursor? get nextCursor => items.length == limit && items.isNotEmpty
      ? RatingCursor(createdAt: items.last.createdAt, id: items.last.id)
      : null;
}

abstract interface class RatingRepository {
  Future<BackendRating> submitRating(String riderId, RatingDraft draft);

  Future<RatingPage> listHistory(
    String userId,
    RatingHistoryScope scope, {
    int limit = 20,
    RatingCursor? cursor,
  });

  Future<BackendRating> getRating(String userId, String ratingId);
}
