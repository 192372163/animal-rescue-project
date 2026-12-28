class AppConfiguration {
  const AppConfiguration({required this.apiBaseUri});

  final Uri? apiBaseUri;

  factory AppConfiguration.fromEnvironment() {
    const raw = String.fromEnvironment('PAWSOS_API_BASE_URL');
    final trimmed = raw.trim();
    return AppConfiguration(
      apiBaseUri: trimmed.isEmpty ? null : Uri.tryParse(trimmed),
    );
  }
}
