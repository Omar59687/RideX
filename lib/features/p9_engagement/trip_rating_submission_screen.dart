import 'package:flutter/material.dart';

import 'trip_rating_contract.dart';
import 'trip_rating_controller.dart';

class TripRatingSubmissionScreen extends StatefulWidget {
  const TripRatingSubmissionScreen({
    super.key,
    required this.controller,
    required this.tripId,
  });

  final TripRatingController controller;
  final String tripId;

  @override
  State<TripRatingSubmissionScreen> createState() =>
      _TripRatingSubmissionScreenState();
}

class _TripRatingSubmissionScreenState
    extends State<TripRatingSubmissionScreen> {
  int _stars = 0;
  final TextEditingController _commentController = TextEditingController();

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  String _errorMessage(RatingFailure? failure) {
    switch (failure) {
      case RatingFailure.alreadyRated:
        return 'This trip has already been rated.';
      case RatingFailure.tripNotCompleted:
        return 'Only completed trips can be rated.';
      case RatingFailure.invalidRating:
        return 'Please select between 1 and 5 stars.';
      case RatingFailure.unauthorized:
        return 'Access denied. You are not authorized to rate this trip.';
      case RatingFailure.sessionExpired:
        return 'Your session has expired. Please sign in again.';
      case RatingFailure.unavailable:
      case null:
        return 'Unable to submit rating. Please retry.';
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        final submitted = controller.hasSubmitted(widget.tripId);
        final submitting = controller.isSubmitting;
        final expired = controller.sessionExpired;
        final denied = controller.accessDenied;

        final success = submitted &&
            controller.submissionStatus == RatingSubmissionStatus.success;

        return Scaffold(
          appBar: AppBar(title: const Text('Rate Your Trip')),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'How was your trip?',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var star = 1; star <= 5; star++)
                      IconButton(
                        key: Key('p9-rating-star-$star'),
                        onPressed: submitting || submitted || expired || denied
                            ? null
                            : () => setState(() => _stars = star),
                        icon: Icon(
                          star <= _stars ? Icons.star : Icons.star_border,
                          color: Colors.amber,
                        ),
                        tooltip: '$star stars',
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                TextField(
                  key: const Key('p9-rating-comment'),
                  controller: _commentController,
                  enabled: !submitting && !submitted && !expired && !denied,
                  maxLines: 3,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'Comment (optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 20),
                if (submitting)
                  const Center(
                    child: CircularProgressIndicator(
                      key: Key('p9-rating-submitting'),
                    ),
                  ),
                if (success)
                  const Text(
                    'Thank you! Your rating has been submitted.',
                    key: Key('p9-rating-success'),
                    textAlign: TextAlign.center,
                  ),
                if (denied)
                  const Text(
                    'Access denied. You are not authorized to rate this trip.',
                    key: Key('p9-rating-unauthorized'),
                    textAlign: TextAlign.center,
                  ),
                if (expired)
                  const Text(
                    'Your session has expired. Please sign in again.',
                    key: Key('p9-rating-session-expired'),
                    textAlign: TextAlign.center,
                  ),
                if (controller.submissionStatus ==
                        RatingSubmissionStatus.error &&
                    !expired)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      _errorMessage(controller.submissionFailure),
                      key: const Key('p9-rating-error'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                const SizedBox(height: 12),
                ElevatedButton(
                  key: const Key('p9-rating-submit'),
                  onPressed: submitting ||
                          submitted ||
                          expired ||
                          denied ||
                          _stars == 0
                      ? null
                      : () => controller.submit(
                            tripId: widget.tripId,
                            stars: _stars,
                            comment: _commentController.text.trim().isEmpty
                                ? null
                                : _commentController.text.trim(),
                          ),
                  child: const Text('Submit Rating'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
