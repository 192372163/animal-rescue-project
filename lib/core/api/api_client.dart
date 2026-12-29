import 'package:dio/dio.dart';
import '../configuration/app_configuration.dart';
import 'firebase_auth_service.dart';

class BackendUnavailableException implements Exception {
  const BackendUnavailableException(this.message);

  final String message;

  @override
  String toString() => message;
}

String backendErrorMessage(Object error) {
  if (error is BackendUnavailableException) return error.message;
  if (error is DioException) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return 'PawSOS server timed out. Check your connection and try again.';
      case DioExceptionType.connectionError:
        return 'PawSOS server could not be reached. Check your internet '
            'connection and confirm the production API URL is correct.';
      case DioExceptionType.unknown:
        if (error.response == null) {
          return 'PawSOS server could not be reached. Check your internet '
              'connection and confirm the production API URL is correct.';
        }
        break;
      case DioExceptionType.badResponse:
      case DioExceptionType.cancel:
        break;
      case DioExceptionType.badCertificate:
        return 'PawSOS could not verify the backend HTTPS certificate. '
            'Check the configured API host and certificate.';
    }

    final status = error.response?.statusCode;
    if (status == 401) return 'Sign in again to continue.';
    if (status == 403) {
      return 'Your account does not have permission to perform this action.';
    }
    if (status != null && status >= 500) {
      return 'PawSOS server is temporarily unavailable. Try again later.';
    }
    if (status == 404) {
      return 'PawSOS API returned 404. Check that the configured backend is '
          'deployed with the expected API routes.';
    }
    if (status != null) return 'PawSOS request failed (HTTP $status).';
  }
  return error.toString();
}

class ApiClient {
  static String? _firebaseProfileUid;
  static Map<String, dynamic>? _firebaseProfile;
  static String? _profileSyncUid;
  static Future<Map<String, dynamic>>? _profileSync;

  factory ApiClient.fromEnvironment({
    Future<String?> Function()? tokenProvider,
  }) {
    final configuration = AppConfiguration.fromEnvironment();
    return ApiClient(
      baseUri: configuration.apiBaseUri,
      tokenProvider: tokenProvider ?? const PawFirebaseAuthService().idToken,
      configurationError: configuration.apiConfigurationError,
    );
  }

  ApiClient({
    required Uri? baseUri,
    required Future<String?> Function() tokenProvider,
    String? configurationError,
  }) : _baseUri = baseUri,
       _configurationError =
           configurationError ?? AppConfiguration.validateApiBaseUri(baseUri),
       _tokenProvider = tokenProvider;

  final Uri? _baseUri;
  final String? _configurationError;
  final Future<String?> Function() _tokenProvider;
  Dio? _dio;

  bool get isConfigured => _configurationError == null;

  Dio get dio {
    final baseUri = _baseUri;
    final configurationError = _configurationError;
    if (configurationError != null || baseUri == null) {
      throw BackendUnavailableException(
        configurationError ?? 'PawSOS API is not configured for this build.',
      );
    }

    return _dio ??=
        Dio(
            BaseOptions(
              baseUrl: baseUri.toString(),
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 20),
              sendTimeout: const Duration(seconds: 30),
              headers: const {'Accept': 'application/json'},
            ),
          )
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (options, handler) async {
                final token = await _tokenProvider();
                if (token != null && token.isNotEmpty) {
                  options.headers['Authorization'] = 'Bearer $token';
                }
                handler.next(options);
              },
            ),
          );
  }

  Future<Map<String, dynamic>> createRescue({
    required String animal,
    required String emergency,
    String? locationText,
    double? latitude,
    double? longitude,
  }) async {
    final idempotencyKey = 'flutter-${DateTime.now().microsecondsSinceEpoch}';
    final response = await dio.post<Map<String, dynamic>>(
      '/api/v1/rescues',
      data: {
        'animal': animal,
        'emergency': emergency,
        'location_text': locationText,
        'latitude': latitude,
        'longitude': longitude,
        'source': 'flutter',
      },
      options: Options(headers: {'Idempotency-Key': idempotencyKey}),
    );
    return response.data ?? const {};
  }

  Future<List<Map<String, dynamic>>> listRescues() async {
    final response = await dio.get<List<dynamic>>('/api/v1/rescues');
    return [
      for (final item in response.data ?? const <dynamic>[])
        if (item is Map<String, dynamic>)
          item
        else if (item is Map)
          item.map((key, value) => MapEntry(key.toString(), value)),
    ];
  }

  Future<List<Map<String, dynamic>>> getRescueHistory(String rescueId) async {
    final response = await dio.get<List<dynamic>>(
      '/api/v1/rescues/$rescueId/history',
    );
    return [
      for (final item in (response.data ?? const <dynamic>[]).whereType<Map>())
        item.map((key, value) => MapEntry(key.toString(), value)),
    ];
  }

  Future<Map<String, dynamic>> adminRescues({
    String? query,
    String? status,
    int limit = 25,
    int offset = 0,
  }) async {
    final queryParameters = <String, dynamic>{'limit': limit, 'offset': offset};
    final trimmedQuery = query?.trim();
    if (trimmedQuery != null && trimmedQuery.isNotEmpty) {
      queryParameters['q'] = trimmedQuery;
    }
    if (status != null) queryParameters['status'] = status;
    final response = await dio.get<Map<String, dynamic>>(
      '/api/v1/admin/rescues',
      queryParameters: queryParameters,
    );
    return response.data ?? const {};
  }

  Future<List<Map<String, dynamic>>> listAdoptions({String? animalType}) async {
    final response = await dio.get<List<dynamic>>(
      '/api/v1/adoptions',
      queryParameters: animalType == null
          ? null
          : <String, dynamic>{'animal_type': animalType},
    );
    return [
      for (final item in (response.data ?? const <dynamic>[]).whereType<Map>())
        item.map((key, value) => MapEntry(key.toString(), value)),
    ];
  }

  Future<Map<String, dynamic>> reviewAdoptionApplicationStatus(
    String applicationId,
    String status,
  ) async {
    final response = await dio.patch<Map<String, dynamic>>(
      '/api/v1/adoption-applications/$applicationId',
      queryParameters: {'status': status},
    );
    return response.data ?? const {};
  }

  Future<List<Map<String, dynamic>>> donationCampaigns() async {
    final response = await dio.get<List<dynamic>>('/api/v1/donation-campaigns');
    return [
      for (final item in (response.data ?? const <dynamic>[]).whereType<Map>())
        item.map((key, value) => MapEntry(key.toString(), value)),
    ];
  }

  Future<List<Map<String, dynamic>>> donations() async {
    final response = await dio.get<List<dynamic>>('/api/v1/donations');
    return [
      for (final item in (response.data ?? const <dynamic>[]).whereType<Map>())
        item.map((key, value) => MapEntry(key.toString(), value)),
    ];
  }

  Future<Map<String, dynamic>> registerDonationIntent({
    required String campaignId,
    required double amount,
  }) async {
    final response = await dio.post<Map<String, dynamic>>(
      '/api/v1/donation-campaigns/$campaignId/orders',
      queryParameters: {'amount': amount},
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> createSupportTicket({
    required String subject,
    required String message,
    String category = 'support',
  }) async {
    final response = await dio.post<Map<String, dynamic>>(
      '/api/v1/support-tickets',
      queryParameters: {
        'subject': subject,
        'message': message,
        'category': category,
      },
    );
    return response.data ?? const {};
  }

  Future<List<Map<String, dynamic>>> supportTickets() async {
    final response = await dio.get<List<dynamic>>('/api/v1/support-tickets');
    return [
      for (final item in (response.data ?? const <dynamic>[]).whereType<Map>())
        item.map((key, value) => MapEntry(key.toString(), value)),
    ];
  }

  Future<Map<String, dynamic>> updateSupportTicket({
    required String ticketId,
    required String status,
  }) async {
    final response = await dio.patch<Map<String, dynamic>>(
      '/api/v1/support-tickets/$ticketId',
      queryParameters: {'status': status},
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> adminReports() async {
    final response = await dio.get<Map<String, dynamic>>(
      '/api/v1/admin/reports',
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> registerVolunteer({
    String? organizationId,
  }) async {
    final response = await dio.post<Map<String, dynamic>>(
      '/api/v1/volunteers',
      queryParameters: organizationId == null
          ? null
          : <String, dynamic>{'organization_id': organizationId},
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> createOrganization({
    required String name,
    String organizationType = 'ngo',
  }) async {
    final response = await dio.post<Map<String, dynamic>>(
      '/api/v1/organizations',
      queryParameters: {'name': name, 'organization_type': organizationType},
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> organizationProfile() async {
    final response = await dio.get<Map<String, dynamic>>(
      '/api/v1/organizations/mine',
    );
    return response.data ?? const {};
  }

  Future<List<Map<String, dynamic>>> availableVolunteers() async {
    final response = await dio.get<List<dynamic>>(
      '/api/v1/volunteers/available',
    );
    return [
      for (final item in (response.data ?? const <dynamic>[]).whereType<Map>())
        item.map((key, value) => MapEntry(key.toString(), value)),
    ];
  }

  Future<Map<String, dynamic>> registerHospital({required String name}) async {
    final response = await dio.post<Map<String, dynamic>>(
      '/api/v1/hospitals',
      queryParameters: {'name': name},
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> hospitalProfile() async {
    final response = await dio.get<Map<String, dynamic>>(
      '/api/v1/hospitals/mine',
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> setVolunteerAvailability({
    required String volunteerId,
    required bool available,
  }) async {
    final response = await dio.patch<Map<String, dynamic>>(
      '/api/v1/volunteers/$volunteerId/availability',
      queryParameters: {'available': available},
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> createMedicalRecord({
    required String animalId,
    required String diagnosis,
    required String treatment,
    String? hospitalId,
  }) async {
    final queryParameters = <String, dynamic>{
      'animal_id': animalId,
      'diagnosis': diagnosis,
      'treatment': treatment,
    };
    if (hospitalId != null) {
      queryParameters['hospital_id'] = hospitalId;
    }
    final response = await dio.post<Map<String, dynamic>>(
      '/api/v1/medical-records',
      queryParameters: queryParameters,
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> updateMedicalRecord({
    required String recordId,
    required String recoveryStatus,
    required bool discharged,
  }) async {
    final response = await dio.patch<Map<String, dynamic>>(
      '/api/v1/medical-records/$recordId',
      queryParameters: {
        'recovery_status': recoveryStatus,
        'discharged': discharged,
      },
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> registerVeterinarian({
    String? hospitalId,
  }) async {
    final response = await dio.post<Map<String, dynamic>>(
      '/api/v1/veterinarians',
      queryParameters: hospitalId == null
          ? null
          : <String, dynamic>{'hospital_id': hospitalId},
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> veterinarianProfile() async {
    final response = await dio.get<Map<String, dynamic>>(
      '/api/v1/veterinarians/mine',
    );
    return response.data ?? const {};
  }

  Future<List<Map<String, dynamic>>> adminAuditLogs() async {
    final response = await dio.get<List<dynamic>>('/api/v1/admin/audit-logs');
    return [
      for (final item in (response.data ?? const <dynamic>[]).whereType<Map>())
        item.map((key, value) => MapEntry(key.toString(), value)),
    ];
  }

  Future<List<Map<String, dynamic>>> listNotifications() async {
    final response = await dio.get<List<dynamic>>('/api/v1/notifications');
    return [
      for (final item in response.data ?? const <dynamic>[])
        if (item is Map)
          item.map((key, value) => MapEntry(key.toString(), value)),
    ];
  }

  Future<void> markNotificationRead(String notificationId) async {
    await dio.patch('/api/v1/notifications/$notificationId/read');
  }

  Future<void> markAllNotificationsRead() async {
    await dio.patch('/api/v1/notifications/read-all');
  }

  Future<void> registerPushToken({
    required String token,
    required String platform,
  }) async {
    await dio.post(
      '/api/v1/notifications/device-token',
      data: {'token': token, 'platform': platform},
    );
  }

  Future<void> unregisterPushToken(String token) async {
    await dio.post(
      '/api/v1/notifications/device-token/unregister',
      data: {'token': token},
    );
  }

  Future<Map<String, dynamic>> currentProfile() async {
    final response = await dio.get<Map<String, dynamic>>('/api/v1/users/me');
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> updateProfile({
    String? displayName,
    String? profilePhotoUrl,
    bool? pushNotifications,
    bool? inAppNotifications,
  }) async {
    final queryParameters = <String, dynamic>{};
    if (displayName != null) {
      queryParameters['display_name'] = displayName;
    }
    if (profilePhotoUrl != null) {
      queryParameters['profile_photo_url'] = profilePhotoUrl;
    }
    if (pushNotifications != null) {
      queryParameters['push_notifications'] = pushNotifications;
    }
    if (inAppNotifications != null) {
      queryParameters['in_app_notifications'] = inAppNotifications;
    }
    final response = await dio.patch<Map<String, dynamic>>(
      '/api/v1/users/me',
      queryParameters: queryParameters,
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> adminAnalytics() async {
    final response = await dio.get<Map<String, dynamic>>(
      '/api/v1/admin/analytics',
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> adminActivity() async {
    final response = await dio.get<Map<String, dynamic>>(
      '/api/v1/admin/activity',
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> adminUsers({
    String? query,
    String? role,
    bool? active,
    int limit = 50,
    int offset = 0,
  }) async {
    final queryParameters = <String, dynamic>{'limit': limit, 'offset': offset};
    final trimmedQuery = query?.trim();
    if (trimmedQuery != null && trimmedQuery.isNotEmpty) {
      queryParameters['q'] = trimmedQuery;
    }
    if (role != null) queryParameters['role'] = role;
    if (active != null) queryParameters['active'] = active;
    final response = await dio.get<Map<String, dynamic>>(
      '/api/v1/admin/users',
      queryParameters: queryParameters,
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> updateAdminUser({
    required String userId,
    bool? active,
    String? role,
  }) async {
    final data = <String, dynamic>{};
    if (active != null) data['active'] = active;
    if (role != null) data['role'] = role;
    final response = await dio.patch<Map<String, dynamic>>(
      '/api/v1/admin/users/$userId',
      data: data,
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> adminVerifications({
    String entityType = 'all',
    String? status = 'pending',
    int limit = 50,
    int offset = 0,
  }) async {
    final queryParameters = <String, dynamic>{
      'entity_type': entityType,
      'limit': limit,
      'offset': offset,
    };
    if (status != null) queryParameters['status'] = status;
    final response = await dio.get<Map<String, dynamic>>(
      '/api/v1/admin/verifications',
      queryParameters: queryParameters,
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> reviewAdminVerification({
    required String entityType,
    required String entityId,
    required String status,
    String? reason,
  }) async {
    final data = <String, dynamic>{'status': status};
    if (reason != null) data['reason'] = reason;
    final response = await dio.patch<Map<String, dynamic>>(
      '/api/v1/admin/verifications/$entityType/$entityId',
      data: data,
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> syncFirebaseProfile() async {
    final user = const PawFirebaseAuthService().currentUser;
    if (user == null) {
      throw StateError('Sign in before synchronizing the Firebase profile.');
    }
    final requestedRole = PawFirebaseAuthService.pendingRegistrationRole;
    if (_firebaseProfileUid == user.uid &&
        _firebaseProfile != null &&
        (requestedRole == null ||
            (_firebaseProfile!['role'] as String?) == requestedRole)) {
      return Map<String, dynamic>.of(_firebaseProfile!);
    }
    if (_profileSyncUid == user.uid &&
        _profileSync != null &&
        requestedRole == null) {
      return _profileSync!;
    }

    final request = dio.post<Map<String, dynamic>>(
      '/api/v1/auth/firebase/sync',
      data: <String, dynamic>{
        'display_name': user.displayName,
        'role': requestedRole,
      }..removeWhere((_, value) => value == null),
    );
    late final Future<Map<String, dynamic>> inFlight;
    inFlight = request
        .then((response) {
          final profile = response.data ?? const <String, dynamic>{};
          if (const PawFirebaseAuthService().currentUser?.uid == user.uid) {
            _firebaseProfileUid = user.uid;
            _firebaseProfile = Map<String, dynamic>.of(profile);
            if (PawFirebaseAuthService.pendingRegistrationRole ==
                profile['role']) {
              PawFirebaseAuthService.clearPendingRegistrationRole();
            }
          }
          return profile;
        })
        .whenComplete(() {
          if (identical(_profileSync, inFlight)) {
            _profileSync = null;
            _profileSyncUid = null;
          }
        });
    _profileSyncUid = user.uid;
    _profileSync = inFlight;
    return inFlight;
  }

  static void clearFirebaseProfileCache() {
    _firebaseProfileUid = null;
    _firebaseProfile = null;
  }

  Future<Map<String, dynamic>> acceptRescue(
    String rescueId,
    String organizationId,
  ) async {
    final response = await dio.post<Map<String, dynamic>>(
      '/api/v1/rescues/$rescueId/accept',
      queryParameters: {'organization_id': organizationId},
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> assignVolunteer(
    String rescueId,
    String volunteerId,
  ) async {
    final response = await dio.post<Map<String, dynamic>>(
      '/api/v1/rescues/$rescueId/assign-volunteer',
      queryParameters: {'volunteer_id': volunteerId},
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> updateRescueStatus(
    String rescueId,
    String status, {
    String? note,
  }) async {
    final data = <String, dynamic>{'status': status};
    if (note != null) data['note'] = note;
    final response = await dio.patch<Map<String, dynamic>>(
      '/api/v1/rescues/$rescueId/status',
      data: data,
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> assignAdminRescue({
    required String rescueId,
    required String organizationId,
    required String volunteerId,
    String? reason,
  }) async {
    final data = <String, dynamic>{
      'organization_id': organizationId,
      'volunteer_id': volunteerId,
    };
    if (reason != null) data['reason'] = reason;
    final response = await dio.patch<Map<String, dynamic>>(
      '/api/v1/admin/rescues/$rescueId/assignment',
      data: data,
    );
    return response.data ?? const {};
  }

  Future<void> escalateAdminRescue({
    required String rescueId,
    required String reason,
  }) async {
    await dio.post<void>(
      '/api/v1/admin/rescues/$rescueId/escalate',
      data: {'reason': reason},
    );
  }

  Future<List<Map<String, dynamic>>> volunteerRescues() async {
    final response = await dio.get<List<dynamic>>('/api/v1/volunteer/rescues');
    return [
      for (final item in (response.data ?? const <dynamic>[]).whereType<Map>())
        item.map((key, value) => MapEntry(key.toString(), value)),
    ];
  }

  Future<List<Map<String, dynamic>>> medicalRecords() async {
    final response = await dio.get<List<dynamic>>('/api/v1/medical-records');
    return [
      for (final item in (response.data ?? const <dynamic>[]).whereType<Map>())
        item.map((key, value) => MapEntry(key.toString(), value)),
    ];
  }

  Future<List<Map<String, dynamic>>> appointments() async {
    final response = await dio.get<List<dynamic>>('/api/v1/appointments');
    return [
      for (final item in (response.data ?? const <dynamic>[]).whereType<Map>())
        item.map((key, value) => MapEntry(key.toString(), value)),
    ];
  }

  Future<Map<String, dynamic>> createAppointment({
    required String animalId,
    required DateTime scheduledAt,
    required String reason,
    String? veterinarianId,
    String? hospitalId,
  }) async {
    final queryParameters = <String, dynamic>{
      'animal_id': animalId,
      'scheduled_at': scheduledAt.toUtc().toIso8601String(),
      'reason': reason,
    };
    if (veterinarianId != null) {
      queryParameters['veterinarian_id'] = veterinarianId;
    }
    if (hospitalId != null) {
      queryParameters['hospital_id'] = hospitalId;
    }
    final response = await dio.post<Map<String, dynamic>>(
      '/api/v1/appointments',
      queryParameters: queryParameters,
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> assignClinicalTeam({
    required String rescueId,
    required String hospitalId,
    required String veterinarianId,
  }) async {
    final response = await dio.post<Map<String, dynamic>>(
      '/api/v1/rescues/$rescueId/clinical-assignment',
      queryParameters: {
        'hospital_id': hospitalId,
        'veterinarian_id': veterinarianId,
      },
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> updateAppointment({
    required String appointmentId,
    required String status,
    DateTime? scheduledAt,
    String? reason,
  }) async {
    final queryParameters = <String, dynamic>{'status': status};
    if (scheduledAt != null) {
      queryParameters['scheduled_at'] = scheduledAt.toUtc().toIso8601String();
    }
    if (reason != null) {
      queryParameters['reason'] = reason;
    }
    final response = await dio.patch<Map<String, dynamic>>(
      '/api/v1/appointments/$appointmentId',
      queryParameters: queryParameters,
    );
    return response.data ?? const {};
  }

  Future<List<Map<String, dynamic>>> adoptionApplications({
    String? listingId,
  }) async {
    final response = await dio.get<List<dynamic>>(
      '/api/v1/adoption-applications',
      queryParameters: listingId == null
          ? null
          : <String, dynamic>{'listing_id': listingId},
    );
    return [
      for (final item in (response.data ?? const <dynamic>[]).whereType<Map>())
        item.map((key, value) => MapEntry(key.toString(), value)),
    ];
  }

  Future<void> reviewAdoptionApplication(
    String applicationId,
    String status,
  ) async {
    await dio.patch(
      '/api/v1/adoption-applications/$applicationId',
      queryParameters: {'status': status},
    );
  }

  Future<Map<String, dynamic>> submitAdoptionApplication({
    required String listingId,
    required String message,
  }) async {
    final response = await dio.post<Map<String, dynamic>>(
      '/api/v1/adoptions/$listingId/applications',
      queryParameters: {'message': message},
    );
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> createSavedLocation({
    required String label,
    required double latitude,
    required double longitude,
  }) async {
    final response = await dio.post<Map<String, dynamic>>(
      '/api/v1/saved-locations',
      queryParameters: {
        'label': label,
        'latitude': latitude,
        'longitude': longitude,
      },
    );
    return response.data ?? const {};
  }

  Future<List<Map<String, dynamic>>> nearbyOrganizations({
    required double latitude,
    required double longitude,
    double radiusKm = 25,
  }) async {
    final response = await dio.get<List<dynamic>>(
      '/api/v1/organizations/nearby',
      queryParameters: {
        'latitude': latitude,
        'longitude': longitude,
        'radius_km': radiusKm,
      },
    );
    return [
      for (final item in (response.data ?? const <dynamic>[]).whereType<Map>())
        item.map((key, value) => MapEntry(key.toString(), value)),
    ];
  }

  Future<List<Map<String, dynamic>>> searchLocations(String query) async {
    final response = await dio.get<List<dynamic>>(
      '/api/v1/geocoding/search',
      queryParameters: {'q': query},
    );
    return [
      for (final item in (response.data ?? const <dynamic>[]).whereType<Map>())
        item.map((key, value) => MapEntry(key.toString(), value)),
    ];
  }

  Future<String> reverseGeocode({
    required double latitude,
    required double longitude,
  }) async {
    final response = await dio.get<Map<String, dynamic>>(
      '/api/v1/geocoding/reverse',
      queryParameters: {'latitude': latitude, 'longitude': longitude},
    );
    final address = response.data?['address'];
    if (address is! String || address.trim().isEmpty) {
      throw StateError('Address lookup returned no readable address.');
    }
    return address;
  }

  Future<Map<String, dynamic>> drivingRoute({
    required double originLatitude,
    required double originLongitude,
    required double destinationLatitude,
    required double destinationLongitude,
  }) async {
    final response = await dio.get<Map<String, dynamic>>(
      '/api/v1/routing/route',
      queryParameters: {
        'origin_latitude': originLatitude,
        'origin_longitude': originLongitude,
        'destination_latitude': destinationLatitude,
        'destination_longitude': destinationLongitude,
      },
    );
    return response.data ?? const {};
  }

  Future<List<Map<String, dynamic>>> savedLocations() async {
    final response = await dio.get<List<dynamic>>('/api/v1/saved-locations');
    return [
      for (final item in (response.data ?? const <dynamic>[]).whereType<Map>())
        item.map((key, value) => MapEntry(key.toString(), value)),
    ];
  }

  Future<void> deleteSavedLocation(String locationId) async {
    await dio.delete('/api/v1/saved-locations/$locationId');
  }

  Future<List<Map<String, dynamic>>> conversations() async {
    final response = await dio.get<List<dynamic>>('/api/v1/conversations');
    return [
      for (final item in (response.data ?? const <dynamic>[]).whereType<Map>())
        item.map((key, value) => MapEntry(key.toString(), value)),
    ];
  }

  Future<List<Map<String, dynamic>>> chatMessages({
    required String conversationId,
  }) async {
    final response = await dio.get<List<dynamic>>(
      '/api/v1/conversations/$conversationId/messages',
    );
    return [
      for (final item in (response.data ?? const <dynamic>[]).whereType<Map>())
        item.map((key, value) => MapEntry(key.toString(), value)),
    ];
  }

  Future<void> sendChatMessage({
    required String conversationId,
    required String body,
  }) async {
    await dio.post(
      '/api/v1/conversations/$conversationId/messages',
      queryParameters: {'body': body},
    );
  }
}
