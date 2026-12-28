import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'core/api/push_notification_service.dart';
import 'firebase_options.dart';
import 'app/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const firebaseConfigured = bool.fromEnvironment('PAWSOS_FIREBASE_CONFIGURED');
  if (firebaseConfigured) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    PawPushNotificationService.configureBackgroundHandler();
  }
  runApp(const PawSOSApp());
}
