import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

String authenticationErrorMessage(Object error) {
  if (error is DioException) {
    switch (error.response?.statusCode) {
      case 401:
        return 'PawSOS could not verify your Firebase sign-in. Ensure the app and backend use the same Firebase project and valid backend credentials.';
      case 403:
        return 'This account is not authorized for PawSOS. Verify its email and contact an administrator if the account should be active.';
    }

    if (error.response?.statusCode case final statusCode?) {
      return 'PawSOS could not complete sign-in (HTTP $statusCode). Please try again.';
    }

    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.connectionError =>
        'Could not reach the PawSOS server. Check your connection and try again.',
      _ => 'PawSOS sign-in is temporarily unavailable. Please try again.',
    };
  }

  if (error is FirebaseAuthException) {
    switch (error.code.replaceFirst('auth/', '')) {
      case 'unauthorized-domain':
        final domain = kIsWeb ? Uri.base.host : 'this app';
        return 'Google sign-in is not authorized for $domain. Add this domain in Firebase Authentication settings.';
      case 'operation-not-allowed':
        return 'Google sign-in is disabled. Enable the Google provider in Firebase Authentication.';
      case 'popup-blocked':
        return 'The browser blocked Google sign-in. Allow pop-ups or open PawSOS in a full browser.';
      case 'popup-closed-by-user':
        return 'Google sign-in was cancelled before it completed.';
      case 'wrong-password':
      case 'user-not-found':
        return 'The email or password is incorrect.';
      default:
        return error.message ?? 'Sign-in failed (${error.code}).';
    }
  }

  if (error is StateError) return error.message.toString();
  return 'Sign-in could not be completed. Please try again.';
}
