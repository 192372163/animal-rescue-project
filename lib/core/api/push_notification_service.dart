import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../firebase_options.dart';
import 'api_client.dart';
import 'firebase_auth_service.dart';

@pragma('vm:entry-point')
Future<void> pawsosFirebaseMessagingBackgroundHandler(
  RemoteMessage message,
) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
}

class PawPushNotificationService {
  const PawPushNotificationService();

  static StreamSubscription<String>? _registrationSubscription;
  static StreamSubscription<String>? _unregistrationSubscription;
  static String? _installationId;
  static const _installationIdKey = 'pawsos.fcm_installation_id';

  static void configureBackgroundHandler() {
    if (PawFirebaseAuthService.configured && !kIsWeb) {
      FirebaseMessaging.onBackgroundMessage(
        pawsosFirebaseMessagingBackgroundHandler,
      );
    }
  }

  Stream<RemoteMessage> get foregroundMessages => FirebaseMessaging.onMessage;

  Future<bool> enable() async {
    if (!PawFirebaseAuthService.configured) {
      throw StateError('Firebase Authentication is not configured');
    }
    await ApiClient.fromEnvironment().syncFirebaseProfile();
    const vapidKey = String.fromEnvironment('PAWSOS_FIREBASE_VAPID_KEY');
    if (kIsWeb && vapidKey.isEmpty) {
      throw StateError(
        'Web push requires PAWSOS_FIREBASE_VAPID_KEY from Firebase project settings.',
      );
    }

    final messaging = FirebaseMessaging.instance;
    final permission = await messaging.requestPermission();
    if (permission.authorizationStatus != AuthorizationStatus.authorized &&
        permission.authorizationStatus != AuthorizationStatus.provisional) {
      return false;
    }
    _installationId = await _registerInstance(messaging, vapidKey);
    await _saveInstallation(_installationId!);
    _listenForRegistrationChanges(messaging);
    return true;
  }

  Future<void> disable() async {
    if (!PawFirebaseAuthService.configured) return;
    const vapidKey = String.fromEnvironment('PAWSOS_FIREBASE_VAPID_KEY');
    if (kIsWeb && vapidKey.isEmpty) return;

    final messaging = FirebaseMessaging.instance;
    final preferences = await SharedPreferences.getInstance();
    final installationId =
        _installationId ?? preferences.getString(_installationIdKey);
    Object? cleanupError;
    StackTrace? cleanupStack;
    await _registrationSubscription?.cancel();
    await _unregistrationSubscription?.cancel();
    _registrationSubscription = null;
    _unregistrationSubscription = null;
    if (installationId != null) {
      try {
        await ApiClient.fromEnvironment().unregisterPushToken(installationId);
      } catch (error, stackTrace) {
        cleanupError = error;
        cleanupStack = stackTrace;
      }
      try {
        await messaging.unregister();
      } catch (error, stackTrace) {
        cleanupError ??= error;
        cleanupStack ??= stackTrace;
      }
    }
    await preferences.remove(_installationIdKey);
    _installationId = null;
    if (cleanupError != null) {
      Error.throwWithStackTrace(cleanupError, cleanupStack!);
    }
  }

  Future<String> _registerInstance(
    FirebaseMessaging messaging,
    String vapidKey,
  ) async {
    final registration = messaging.onRegistered.first.timeout(
      const Duration(seconds: 20),
      onTimeout: () => throw StateError(
        'Firebase did not register this device for push notifications.',
      ),
    );
    await messaging.register(
      vapidKey: kIsWeb ? vapidKey : null,
      serviceWorkerScriptPath: kIsWeb ? 'firebase-messaging-sw.js' : null,
    );
    return registration;
  }

  Future<void> _saveInstallation(String installationId) async {
    await ApiClient.fromEnvironment().registerPushToken(
      token: installationId,
      platform: kIsWeb ? 'web' : 'android',
    );
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString(
      _installationIdKey,
      installationId,
    );
    if (!saved) {
      throw StateError('Could not persist the push installation identifier.');
    }
  }

  void _listenForRegistrationChanges(FirebaseMessaging messaging) {
    _registrationSubscription ??= messaging.onRegistered.listen((id) {
      _installationId = id;
      _saveInstallation(id).catchError((Object error, StackTrace stackTrace) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            library: 'PawSOS push notifications',
          ),
        );
      });
    });
    _unregistrationSubscription ??= messaging.onUnregistered.listen((id) {
      ApiClient.fromEnvironment().unregisterPushToken(id).catchError((
        Object error,
        StackTrace stackTrace,
      ) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            library: 'PawSOS push notifications',
          ),
        );
      });
    });
  }
}
