import 'package:flutter/material.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/core/models/place_selection_state.dart';
import 'package:ridex/core/widgets/google_maps_attribution.dart';

class LocationSearchPanel extends StatefulWidget {
  const LocationSearchPanel({
    super.key,
    required this.endpoint,
    required this.state,
    required this.controller,
    required this.onChanged,
    required this.onSubmitted,
    required this.onPredictionSelected,
    required this.onRetry,
    required this.onRetryAddress,
  });

  final LocationEndpoint endpoint;
  final PlaceSelectionState state;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;
  final ValueChanged<int> onPredictionSelected;
  final VoidCallback onRetry;
  final VoidCallback onRetryAddress;

  @override
  State<LocationSearchPanel> createState() => _LocationSearchPanelState();
}

class _LocationSearchPanelState extends State<LocationSearchPanel> {
  final _resultsKey = GlobalKey();

  @override
  void didUpdateWidget(covariant LocationSearchPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.predictions.isEmpty &&
        widget.state.predictions.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _resultsKey.currentContext == null) return;
        Scrollable.ensureVisible(
          _resultsKey.currentContext!,
          alignment: 0.2,
          duration: const Duration(milliseconds: 180),
        );
      });
    }
  }

  void _submitVisibleAddress() {
    // Selection clears the provider query, but the text field may still show
    // the previous address. Always submit what the Rider can actually see.
    widget.onChanged(widget.controller.text);
    widget.onSubmitted();
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.endpoint == LocationEndpoint.pickup
        ? 'Search pickup'
        : 'Search destination';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          key: ValueKey('${widget.endpoint.name}-search-field'),
          controller: widget.controller,
          onChanged: widget.onChanged,
          onSubmitted: (_) => _submitVisibleAddress(),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: label,
            hintText: 'Place or street address',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: widget.state.status == PlaceSearchStatus.loading ||
                    widget.state.status == PlaceSearchStatus.resolving
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : IconButton(
                    tooltip: 'Search address',
                    onPressed: _submitVisibleAddress,
                    icon: const Icon(Icons.arrow_forward_rounded),
                  ),
          ),
        ),
        if (widget.state.predictions.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Card(
            key: _resultsKey,
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var index = 0;
                    index < widget.state.predictions.length;
                    index++)
                  ListTile(
                    key: ValueKey('${widget.endpoint.name}-prediction-$index'),
                    leading: const Icon(Icons.location_on_outlined),
                    title: Text(widget.state.predictions[index].primaryText),
                    subtitle: widget
                            .state.predictions[index].secondaryText.isEmpty
                        ? null
                        : Text(widget.state.predictions[index].secondaryText),
                    onTap: () => widget.onPredictionSelected(index),
                  ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.xs,
                    AppSpacing.md,
                    AppSpacing.sm,
                  ),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: const GoogleMapsAttribution(),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (widget.state.message != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.state.message!,
                  key: ValueKey('${widget.endpoint.name}-search-message'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (widget.state.status == PlaceSearchStatus.failure)
                TextButton(
                    onPressed: widget.onRetry, child: const Text('Retry'))
              else if (widget.state.status == PlaceSearchStatus.selected &&
                  widget.state.selected?.address == 'Address unavailable')
                TextButton(
                  onPressed: widget.onRetryAddress,
                  child: const Text('Retry address'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
