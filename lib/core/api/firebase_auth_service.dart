import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

class PawFirebaseAuthService {
  const PawFirebaseAuthService();

  static const configured = bool.fromEnvironment('PAWSOS_FIREBASE_CONFIGURED');
  static String? _pendingRegistrationRole;

  static String? get pendingRegistrationRole => _pendingRegistrationRole;

  static void clearPendingRegistrationRole() {
    _pendingRegistrationRole = null;
  }

  User? get currentUser =>
      configured ? FirebaseAuth.instance.currentUser : null;

  Stream<User?> get authStateChanges => configured
      ? FirebaseAuth.instance.authStateChanges()
      : Stream<User?>.value(null);

  Future<UserCredential> register({
    required String email,
    required String password,
    required String displayName,
    String role = 'citizen',
  }) async {
    if (!configured) {
      throw StateError('Firebase Authentication is not configured');
    }
    _pendingRegistrationRole = role;
    final credential = await FirebaseAuth.instance
        .createUserWithEmailAndPassword(email: email, password: password);
    await credential.user?.updateDisplayName(displayName);
    await credential.user?.sendEmailVerification();
    return credential;
  }

  Future<UserCredential> login({
    required String email,
    required String password,
  }) async {
    if (!configured) {
      throw StateError('Firebase Authentication is not configured');
    }
    return FirebaseAuth.instance.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
  }

  Future<void> recoverPassword(String email) async {
    if (!configured) {
      throw StateError('Firebase Authentication is not configured');
    }
    await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
  }

  Future<void> sendVerificationEmail() async {
    if (!configured) {
      throw StateError('Firebase Authentication is not configured');
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('Sign in before requesting email verification.');
    }
    await user.sendEmailVerification();
  }

  Future<bool> refreshEmailVerification() async {
    if (!configured) {
      throw StateError('Firebase Authentication is not configured');
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('Sign in before refreshing email verification.');
    }
    await user.reload();
    final refreshedUser = FirebaseAuth.instance.currentUser;
    await refreshedUser?.getIdToken(true);
    return refreshedUser?.emailVerified ?? false;
  }

  Future<void> logout() async {
    if (!configured) {
      throw StateError('Firebase Authentication is not configured');
    }
    await FirebaseAuth.instance.signOut();
    if (!kIsWeb) {
      await GoogleSignIn.instance.initialize();
      await GoogleSignIn.instance.signOut();
    }
  }

  Future<UserCredential> googleLogin() async {
    if (!configured) {
      throw StateError('Firebase Authentication is not configured');
    }
    if (kIsWeb) {
      return FirebaseAuth.instance.signInWithPopup(GoogleAuthProvider());
    }
    await GoogleSignIn.instance.initialize();
    final account = await GoogleSignIn.instance.authenticate();
    final googleAuth = account.authentication;
    final credential = GoogleAuthProvider.credential(
      idToken: googleAuth.idToken,
    );
    return FirebaseAuth.instance.signInWithCredential(credential);
  }

  Future<String?> idToken({bool forceRefresh = false}) async {
    if (!configured) return null;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    return await user.getIdToken(forceRefresh);
  }
}
