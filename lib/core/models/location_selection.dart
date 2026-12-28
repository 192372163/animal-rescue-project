class LocationSelection {
  const LocationSelection({
    required this.label,
    required this.latitude,
    required this.longitude,
    this.accuracyMeters,
    this.updatedAt,
  });

  final String label;
  final double latitude;
  final double longitude;
  final double? accuracyMeters;
  final DateTime? updatedAt;

  LocationSelection copyWith({
    String? label,
    double? accuracyMeters,
    DateTime? updatedAt,
  }) => LocationSelection(
    label: label ?? this.label,
    latitude: latitude,
    longitude: longitude,
    accuracyMeters: accuracyMeters ?? this.accuracyMeters,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  String get displayLabel =>
      '$label · ${latitude.toStringAsFixed(5)}, '
      '${longitude.toStringAsFixed(5)}';

  String get accuracyLabel => accuracyMeters == null
      ? 'Accuracy unavailable'
      : 'Accuracy ±${accuracyMeters!.round()} m';

  String get updatedLabel {
    final timestamp = updatedAt;
    if (timestamp == null) return 'Update time unavailable';
    final local = timestamp.toLocal();
    final date =
        '${local.year}-${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
    final time =
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
    return 'Updated $date $time';
  }
}
