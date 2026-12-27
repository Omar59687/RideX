import 'package:flutter/material.dart';

/// Shared compliment tag metadata used across completed-trip rating submission,
/// rating history, and canonical trip completion surfaces.
@immutable
class HeritageRatingTag {
  const HeritageRatingTag({
    required this.id,
    required this.icon,
    required this.en,
    required this.ar,
  });

  final String id;
  final IconData icon;
  final String en;
  final String ar;

  String label({required bool isArabic}) => isArabic ? ar : en;
}

const List<HeritageRatingTag> kHeritageRatingTags = [
  HeritageRatingTag(
    id: 'professional',
    icon: Icons.thumb_up_outlined,
    en: 'Professional',
    ar: 'محترف',
  ),
  HeritageRatingTag(
    id: 'on_time',
    icon: Icons.schedule_rounded,
    en: 'On time',
    ar: 'في الوقت المحدد',
  ),
  HeritageRatingTag(
    id: 'clean_car',
    icon: Icons.auto_awesome_outlined,
    en: 'Clean car',
    ar: 'سيارة نظيفة',
  ),
  HeritageRatingTag(
    id: 'friendly',
    icon: Icons.people_outline_rounded,
    en: 'Friendly',
    ar: 'ودود',
  ),
];

final Map<String, HeritageRatingTag> kHeritageRatingTagsById = {
  for (final tag in kHeritageRatingTags) tag.id: tag,
};

/// Unified star rating labels for English and Arabic rating surfaces.
String heritageStarRatingLabel(
  int stars, {
  required bool isArabic,
}) =>
    switch (stars) {
      1 => isArabic ? 'سيئ' : 'Poor',
      2 => isArabic ? 'مقبول' : 'Fair',
      3 => isArabic ? 'جيد' : 'Good',
      4 => isArabic ? 'رائع' : 'Great',
      5 => isArabic ? 'ممتاز!' : 'Excellent!',
      _ => isArabic ? 'اضغط على نجمة للتقييم' : 'Tap a star to rate',
    };

/// Combines selected compliment tag IDs and optional custom comment text so
/// neither is silently dropped on submission.
String? formatHeritageRatingComment({
  required Iterable<String> selectedTags,
  String? customComment,
}) {
  final parts = <String>[
    ...selectedTags.map((t) => t.trim()).where((t) => t.isNotEmpty),
  ];
  final trimmed = customComment?.trim() ?? '';
  if (trimmed.isNotEmpty) {
    parts.add(trimmed);
  }
  if (parts.isEmpty) return null;
  return parts.join(', ');
}

/// Extracts known compliment tags and any remaining free-form comment text
/// from a stored rating comment string.
({List<HeritageRatingTag> tags, String? customComment})
    parseHeritageRatingComment(String rawComment) {
  final tokens = rawComment
      .split(',')
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList();
  final matchedTags = <HeritageRatingTag>[];
  final remainder = <String>[];
  for (final token in tokens) {
    final tag = kHeritageRatingTagsById[token.toLowerCase()];
    if (tag != null) {
      if (!matchedTags.any((existing) => existing.id == tag.id)) {
        matchedTags.add(tag);
      }
    } else {
      remainder.add(token);
    }
  }
  return (
    tags: matchedTags,
    customComment: remainder.isEmpty ? null : remainder.join(', '),
  );
}

final RegExp _uuidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

/// Formats a trip identifier cleanly without dumping full 36-char UUIDs.
String formatHeritageTripRef(String tripId, {required bool isArabic}) {
  final trimmed = tripId.trim();
  if (_uuidPattern.hasMatch(trimmed)) {
    final shortCode = trimmed.split('-').first.toUpperCase();
    return isArabic ? 'الرحلة #$shortCode' : 'Trip #$shortCode';
  }
  if (trimmed.length > 20) {
    final shortCode = trimmed.substring(0, 8).toUpperCase();
    return isArabic ? 'الرحلة #$shortCode' : 'Trip #$shortCode';
  }
  return isArabic ? 'الرحلة: $trimmed' : 'Trip: $trimmed';
}
