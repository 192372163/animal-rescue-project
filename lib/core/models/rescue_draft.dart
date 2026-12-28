class RescueDraft {
  const RescueDraft({required this.animal, required this.emergency});

  final String animal;
  final String emergency;

  Map<String, Object?> toJson() => {'animal': animal, 'emergency': emergency};

  factory RescueDraft.fromJson(Map<String, Object?> json) => RescueDraft(
    animal: json['animal'] as String? ?? 'Unknown',
    emergency: json['emergency'] as String? ?? 'Other emergency',
  );
}
