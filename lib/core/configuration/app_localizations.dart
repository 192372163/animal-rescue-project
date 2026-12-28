import 'package:flutter/widgets.dart';

class PawLocalizations {
  PawLocalizations(this.locale);

  final Locale locale;

  static const supportedLocales = [
    Locale('en'),
    Locale('te'),
    Locale('ta'),
    Locale('hi'),
  ];

  static const _strings = {
    'en': {
      'home': 'Home',
      'rescue_map': 'Rescue Map',
      'sos': 'Report SOS',
      'rescues': 'My Rescues',
      'profile': 'Profile',
      'notifications': 'Notifications',
    },
    'te': {
      'home': 'హోమ్',
      'rescue_map': 'రక్షణ మ్యాప్',
      'sos': 'SOS నివేదించండి',
      'rescues': 'నా రక్షణలు',
      'profile': 'ప్రొఫైల్',
      'notifications': 'నోటిఫికేషన్లు',
    },
    'ta': {
      'home': 'முகப்பு',
      'rescue_map': 'மீட்பு வரைபடம்',
      'sos': 'SOS தெரிவி',
      'rescues': 'என் மீட்புகள்',
      'profile': 'சுயவிவரம்',
      'notifications': 'அறிவிப்புகள்',
    },
    'hi': {
      'home': 'होम',
      'rescue_map': 'रेस्क्यू मैप',
      'sos': 'SOS दर्ज करें',
      'rescues': 'मेरे रेस्क्यू',
      'profile': 'प्रोफ़ाइल',
      'notifications': 'सूचनाएं',
    },
  };

  String text(String key) =>
      _strings[locale.languageCode]?[key] ?? _strings['en']![key] ?? key;
}

class PawLocalizationsDelegate
    extends LocalizationsDelegate<PawLocalizations> {
  const PawLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      PawLocalizations.supportedLocales.any(
        (supported) => supported.languageCode == locale.languageCode,
      );

  @override
  Future<PawLocalizations> load(Locale locale) async =>
      PawLocalizations(locale);

  @override
  bool shouldReload(PawLocalizationsDelegate old) => false;
}
