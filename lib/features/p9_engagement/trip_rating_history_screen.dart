import 'package:flutter/material.dart';

import 'trip_rating_controller.dart';

class TripRatingHistoryScreen extends StatefulWidget {
  const TripRatingHistoryScreen({
    super.key,
    required this.controller,
  });

  final TripRatingController controller;

  @override
  State<TripRatingHistoryScreen> createState() =>
      _TripRatingHistoryScreenState();
}

class _TripRatingHistoryScreenState extends State<TripRatingHistoryScreen> {
  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          widget.controller.historyStatus == RatingHistoryStatus.initial) {
        widget.controller.loadHistory();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('My Trip Ratings'),
          ),
          body: _buildBody(widget.controller),
        );
      },
    );
  }

  Widget _buildBody(TripRatingController controller) {
    if (controller.accessDenied) {
      return const Center(
        child: Text(
          'Access denied. You are not authorized to view rating history.',
          key: Key('p9-rating-history-unauthorized'),
          textAlign: TextAlign.center,
        ),
      );
    }

    if (controller.sessionExpired) {
      return const Center(
        child: Text(
          'Your session has expired. Please sign in again.',
          key: Key('p9-rating-history-session-expired'),
          textAlign: TextAlign.center,
        ),
      );
    }

    switch (controller.historyStatus) {
      case RatingHistoryStatus.initial:
      case RatingHistoryStatus.loading:
        return const Center(
          child: CircularProgressIndicator(
            key: Key('p9-rating-history-loading'),
          ),
        );

      case RatingHistoryStatus.unauthorized:
        return const Center(
          child: Text(
            'Access denied. You are not authorized to view rating history.',
            key: Key('p9-rating-history-unauthorized'),
            textAlign: TextAlign.center,
          ),
        );

      case RatingHistoryStatus.sessionExpired:
        return const Center(
          child: Text(
            'Your session has expired. Please sign in again.',
            key: Key('p9-rating-history-session-expired'),
            textAlign: TextAlign.center,
          ),
        );

      case RatingHistoryStatus.error:
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Unable to load your rating history.',
                key: Key('p9-rating-history-error'),
              ),
              const SizedBox(height: 12),
              ElevatedButton(
                key: const Key('p9-rating-history-retry'),
                onPressed: controller.retryHistory,
                child: const Text('Retry'),
              ),
            ],
          ),
        );

      case RatingHistoryStatus.ready:
        if (controller.ratings.isEmpty && !controller.hasMoreHistory) {
          return const Center(
            child: Text(
              'You have not rated any trips yet.',
              key: Key('p9-rating-history-empty'),
            ),
          );
        }

        return Column(
          children: [
            Expanded(
              child: ListView.builder(
                key: const Key('p9-rating-history-list'),
                padding: const EdgeInsets.all(16),
                itemCount: controller.ratings.length,
                itemBuilder: (context, index) {
                  final rating = controller.ratings[index];

                  return Card(
                    key: Key('p9-rating-history-item-${rating.id}'),
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Trip: ${rating.tripId}',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              for (var star = 1; star <= 5; star++)
                                Icon(
                                  star <= rating.stars
                                      ? Icons.star
                                      : Icons.star_border,
                                  color: Colors.amber,
                                  size: 22,
                                ),
                            ],
                          ),
                          if (rating.comment != null &&
                              rating.comment!.trim().isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(rating.comment!),
                          ],
                          const SizedBox(height: 8),
                          Text(
                            'Submitted: ${rating.createdAt.toUtc().toIso8601String()}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            if (controller.hasMoreHistory || controller.historyLoadMoreFailed)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (controller.historyLoadMoreFailed)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Unable to load more ratings. Please retry.',
                          key: Key('p9-rating-history-load-more-error'),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    if (controller.isLoadingMoreHistory)
                      const CircularProgressIndicator(
                        key: Key('p9-rating-history-load-more-loading'),
                      )
                    else
                      ElevatedButton(
                        key: const Key('p9-rating-history-load-more'),
                        onPressed: controller.isLoadingHistory
                            ? null
                            : controller.loadMoreHistory,
                        child: Text(
                          controller.historyLoadMoreFailed
                              ? 'Retry loading more'
                              : 'Load More',
                        ),
                      ),
                  ],
                ),
              ),
          ],
        );
    }
  }
}
