class AppConfiguration {
  const AppConfiguration({
    required this.apiBaseUri,
    required this.apiConfigurationError,
  });

  final Uri? apiBaseUri;
  final String? apiConfigurationError;

  factory AppConfiguration.fromEnvironment() {
    const raw = String.fromEnvironment('PAWSOS_API_BASE_URL');
    return AppConfiguration.fromValue(raw);
  }

  factory AppConfiguration.fromValue(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return const AppConfiguration(
        apiBaseUri: null,
        apiConfigurationError:
            'PawSOS API is not configured for this build. Set '
            'PAWSOS_API_BASE_URL to the deployed HTTPS backend and rebuild.',
      );
    }

    final uri = Uri.tryParse(trimmed);
    final error = validateApiBaseUri(uri);
    return AppConfiguration(
      apiBaseUri: error == null ? uri : null,
      apiConfigurationError: error,
    );
  }

  static String? validateApiBaseUri(Uri? uri) {
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return 'PawSOS API URL is invalid. Provide an absolute HTTPS URL with a '
          'hostname and no embedded credentials.';
    }

    if (uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      return 'PawSOS API URL must be the backend origin only, without a path, '
          'query, or fragment.';
    }

    final localHttpHost = const {
      'localhost',
      '127.0.0.1',
      '10.0.2.2',
    }.contains(uri.host);
    if (uri.scheme != 'https' && !(uri.scheme == 'http' && localHttpHost)) {
      return 'PawSOS API URL must use HTTPS. HTTP is allowed only for local '
          'development hosts.';
    }

    return null;
  }
}
