import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import '../design_system/theme/app_theme.dart';
import '../core/configuration/app_localizations.dart';
import '../core/api/api_client.dart';
import '../core/api/authentication_error_message.dart';
import '../core/api/firebase_auth_service.dart';
import '../core/api/push_notification_service.dart';
import '../core/location/current_location_service.dart';
import '../core/models/location_selection.dart';
import '../features/home/presentation/home_screen.dart';
import '../features/maps/presentation/rescue_map_screen.dart';
import '../features/sos/presentation/sos_screen.dart';
import '../features/rescues/presentation/my_rescues_screen.dart';
import '../features/profile/presentation/profile_screen.dart';
import '../features/notifications/presentation/notification_center.dart';
import '../features/ngo/presentation/dashboard.dart';
import '../features/volunteer/presentation/dashboard.dart';
import '../features/veterinary/presentation/veterinary_workspace.dart';
import '../features/hospital/presentation/hospital_workspace.dart';
import '../features/administration/presentation/dashboard.dart';
import '../features/administration/presentation/admin_management_screens.dart';
import '../features/services/presentation/feature_screens.dart';

class PawSOSApp extends StatefulWidget {
  const PawSOSApp({super.key, this.locationProvider});

  final Future<LocationSelection> Function()? locationProvider;

  @override
  State<PawSOSApp> createState() => _PawSOSAppState();
}

class _PawSOSAppState extends State<PawSOSApp> {
  ThemeMode _themeMode = ThemeMode.light;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'PawSOS',
      theme: PawTheme.light,
      darkTheme: PawTheme.dark,
      themeMode: _themeMode,
      locale: const Locale('en'),
      supportedLocales: PawLocalizations.supportedLocales,
      localizationsDelegates: const [
        PawLocalizationsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: PawShell(
        themeMode: _themeMode,
        onThemeChanged: (mode) => setState(() => _themeMode = mode),
        locationProvider: widget.locationProvider,
      ),
    );
  }
}

enum UserRole { citizen, ngo, volunteer, veterinarian, hospital, administrator }

extension on UserRole {
  String get label => switch (this) {
    UserRole.citizen => 'Citizen',
    UserRole.ngo => 'NGO',
    UserRole.volunteer => 'Volunteer',
    UserRole.veterinarian => 'Veterinarian',
    UserRole.hospital => 'Hospital',
    UserRole.administrator => 'Administrator',
  };
}

class PawShell extends StatefulWidget {
  const PawShell({
    super.key,
    required this.themeMode,
    required this.onThemeChanged,
    this.locationProvider,
  });

  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final Future<LocationSelection> Function()? locationProvider;

  @override
  State<PawShell> createState() => _PawShellState();
}

class _PawShellState extends State<PawShell> {
  int _index = 0;
  UserRole _role = UserRole.citizen;
  LocationSelection? _selectedLocation;
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<RemoteMessage>? _pushMessageSubscription;
  bool _initialWebAuthStateHandled = false;

  @override
  void initState() {
    super.initState();
    _authSubscription = const PawFirebaseAuthService().authStateChanges.listen(
      _handleAuthStateChange,
    );
    if (PawFirebaseAuthService.configured) {
      _pushMessageSubscription = const PawPushNotificationService()
          .foregroundMessages
          .listen((message) {
            if (!mounted) return;
            final title = message.notification?.title ?? 'PawSOS notification';
            final body = message.notification?.body ?? '';
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(body.isEmpty ? title : '$title: $body')),
            );
          });
    }
  }

  void _handleAuthStateChange(User? user) {
    if (kIsWeb && !_initialWebAuthStateHandled) {
      _initialWebAuthStateHandled = true;
      if (user == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || const PawFirebaseAuthService().currentUser != null) {
            return;
          }
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const LoginScreen()));
        });
      }
    }
    _syncAuthenticatedProfile(user);
  }

  Future<void> _syncAuthenticatedProfile(User? user) async {
    if (user == null) {
      ApiClient.clearFirebaseProfileCache();
      if (mounted) {
        setState(() {
          _role = UserRole.citizen;
          _index = 0;
          _selectedLocation = null;
        });
      }
      return;
    }
    try {
      final profile = await ApiClient.fromEnvironment().syncFirebaseProfile();
      final role = switch (profile['role']) {
        'ngo' => UserRole.ngo,
        'volunteer' => UserRole.volunteer,
        'veterinarian' => UserRole.veterinarian,
        'hospital' => UserRole.hospital,
        'administrator' => UserRole.administrator,
        _ => UserRole.citizen,
      };
      if (!mounted) return;
      setState(() {
        _role = role;
        _index = 0;
      });
      if (role == UserRole.administrator) return;
      try {
        final location =
            await (widget.locationProvider ??
                CurrentLocationService.getCurrentLocation)();
        if (!mounted) return;
        setState(() => _selectedLocation = location);
        final api = ApiClient.fromEnvironment();
        if (api.isConfigured) {
          try {
            final address = await api.reverseGeocode(
              latitude: location.latitude,
              longitude: location.longitude,
            );
            if (mounted) {
              setState(
                () => _selectedLocation = location.copyWith(label: address),
              );
            }
          } catch (error) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'GPS is available, but address lookup failed. Coordinates are kept: $error',
                ),
              ),
            );
          }
        }
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Current location is unavailable. You can choose it from a map or enter it manually. $error',
            ),
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _role = UserRole.citizen;
        _index = 0;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(
        SnackBar(
          content: Text(
            'Profile sync failed: ${authenticationErrorMessage(error)}',
          ),
        ),
      );
    }
  }

  Future<void> _signOut() async {
    if (PawFirebaseAuthService.configured) {
      try {
        await const PawFirebaseAuthService().logout();
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Sign out failed: $error')),
        );
        return;
      }
    }
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const RoleSelectionScreen()),
      (route) => false,
    );
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _pushMessageSubscription?.cancel();
    super.dispose();
  }

  List<_NavItem> get _citizenNav => const [
    _NavItem('Home', Icons.home_rounded),
    _NavItem('Rescue Map', Icons.map_rounded),
    _NavItem('SOS', Icons.emergency_rounded),
    _NavItem('My Rescues', Icons.favorite_border_rounded),
    _NavItem('Adoption', Icons.favorite_rounded),
    _NavItem('Donations', Icons.volunteer_activism_outlined),
    _NavItem('Support', Icons.support_agent_outlined),
    _NavItem('Profile', Icons.person_outline_rounded),
  ];

  List<_NavItem> get _roleNav => switch (_role) {
    UserRole.citizen => _citizenNav,
    UserRole.ngo => const [
      _NavItem('Operations', Icons.grid_view_rounded),
      _NavItem('Incoming', Icons.inbox_rounded),
      _NavItem('Map', Icons.map_rounded),
      _NavItem('Shelter', Icons.house_rounded),
      _NavItem('Analytics', Icons.analytics_outlined),
      _NavItem('Profile', Icons.person_outline_rounded),
    ],
    UserRole.volunteer => const [
      _NavItem('Tasks', Icons.assignment_outlined),
      _NavItem('Nearby', Icons.near_me_rounded),
      _NavItem('Rescues', Icons.favorite_border_rounded),
      _NavItem('Training', Icons.school_outlined),
      _NavItem('Profile', Icons.person_outline_rounded),
    ],
    UserRole.hospital => const [
      _NavItem('Patients', Icons.pets_rounded),
      _NavItem('Admissions', Icons.medical_services_outlined),
      _NavItem('Appointments', Icons.calendar_month_outlined),
      _NavItem('Records', Icons.folder_outlined),
      _NavItem('Profile', Icons.person_outline_rounded),
    ],
    UserRole.veterinarian => const [
      _NavItem('Patients', Icons.pets_rounded),
      _NavItem('Admissions', Icons.medical_services_outlined),
      _NavItem('Appointments', Icons.calendar_month_outlined),
      _NavItem('Records', Icons.folder_outlined),
      _NavItem('Profile', Icons.person_outline_rounded),
    ],
    UserRole.administrator => const [
      _NavItem('Overview', Icons.dashboard_outlined),
      _NavItem('Users', Icons.people_outline_rounded),
      _NavItem('Verifications', Icons.verified_user_outlined),
      _NavItem('Rescues', Icons.emergency_outlined),
      _NavItem('Reports', Icons.description_outlined),
      _NavItem('Adoptions', Icons.favorite_outline_rounded),
      _NavItem('Donations', Icons.payments_outlined),
      _NavItem('Audit', Icons.history_rounded),
      _NavItem('Support', Icons.support_agent_outlined),
    ],
  };

  void _handleSearch(String query) {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return;

    if (normalized.contains('adopt') && _role == UserRole.citizen) {
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const AdoptionScreen()));
      return;
    }

    final nav = _roleNav;
    var destination = -1;
    if (normalized.contains('sos') || normalized.contains('emergency')) {
      destination = nav.indexWhere((item) => item.label == 'SOS');
    } else if (normalized.contains('map') ||
        normalized.contains('nearby') ||
        normalized.contains('veterinary') ||
        normalized.contains('ngo')) {
      destination = nav.indexWhere(
        (item) => item.label == 'Rescue Map' || item.label == 'Map',
      );
      if (destination < 0) {
        destination = nav.indexWhere((item) => item.label == 'Nearby');
      }
    } else if (normalized.contains('rescue')) {
      destination = nav.indexWhere(
        (item) => item.label == 'My Rescues' || item.label == 'Rescues',
      );
    } else if (normalized.contains('profile')) {
      destination = nav.indexWhere((item) => item.label == 'Profile');
    } else if (normalized.contains('home')) {
      destination = nav.indexWhere((item) => item.label == 'Home');
    } else {
      destination = nav.indexWhere(
        (item) => item.label.toLowerCase().contains(normalized),
      );
    }

    if (destination >= 0) {
      setState(() => _index = destination);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'No matching PawSOS section. Try rescue, map, SOS, adoption, or profile.',
        ),
      ),
    );
  }

  Widget _roleScreen() => switch (_role) {
    UserRole.citizen => _citizenScreen(),
    UserRole.ngo when _index == 0 => const NgoDashboard(),
    UserRole.ngo when _index == 1 => const NgoDashboard(incomingOnly: true),
    UserRole.ngo when _index == 2 => RescueMapScreen(
      embedded: true,
      initialLocation: _selectedLocation,
      locationProvider: widget.locationProvider,
    ),
    UserRole.ngo when _index == 3 =>
      const NgoDashboard(section: 'Shelter'),
    UserRole.ngo when _index == 4 =>
      const NgoDashboard(section: 'Analytics'),
    UserRole.ngo when _index == 5 => ProfileScreen(
      themeMode: widget.themeMode,
      onThemeChanged: widget.onThemeChanged,
    ),
    UserRole.volunteer when _index == 0 || _index == 2 =>
      const VolunteerDashboard(),
    UserRole.volunteer when _index == 1 => RescueMapScreen(
      embedded: true,
      initialLocation: _selectedLocation,
      locationProvider: widget.locationProvider,
    ),
    UserRole.volunteer when _index == 4 => ProfileScreen(
      themeMode: widget.themeMode,
      onThemeChanged: widget.onThemeChanged,
    ),
    UserRole.volunteer when _index == 3 => const VolunteerTrainingScreen(),
    UserRole.veterinarian when _index >= 0 && _index <= 3 => switch (_index) {
      0 => const VeterinaryWorkspace(section: 'Patients'),
      1 => const VeterinaryWorkspace(section: 'Admissions'),
      2 => const VeterinaryWorkspace(section: 'Appointments'),
      _ => const VeterinaryWorkspace(section: 'Records'),
    },
    UserRole.hospital when _index >= 0 && _index <= 3 => switch (_index) {
      0 => const HospitalWorkspace(section: 'Patients'),
      1 => const HospitalWorkspace(section: 'Admissions'),
      2 => const HospitalWorkspace(section: 'Appointments'),
      _ => const HospitalWorkspace(section: 'Records'),
    },
    UserRole.veterinarian when _index == 4 => ProfileScreen(
      themeMode: widget.themeMode,
      onThemeChanged: widget.onThemeChanged,
    ),
    UserRole.hospital when _index == 4 =>
      const HospitalWorkspace(section: 'Profile'),
    UserRole.administrator when _index == 0 => AdminDashboard(
      onNavigate: (index) => setState(() => _index = index),
    ),
    UserRole.administrator when _index == 1 => const AdminUsersScreen(),
    UserRole.administrator when _index == 2 => const AdminVerificationsScreen(),
    UserRole.administrator when _index == 3 => const AdminRescuesScreen(),
    UserRole.administrator when _index == 4 => const AdminReportsScreen(),
    UserRole.administrator when _index == 5 => const AdoptionModerationScreen(),
    UserRole.administrator when _index == 6 => const AdminDonationsScreen(),
    UserRole.administrator when _index == 7 => const AdminAuditScreen(),
    UserRole.administrator when _index == 8 => const AdminSupportScreen(),
    UserRole.ngo => NgoDashboard(
      section: _roleNav[_index.clamp(0, _roleNav.length - 1)].label,
    ),
    UserRole.volunteer =>
      const VolunteerDashboard(),
    UserRole.veterinarian =>
      VeterinaryWorkspace(
        section: _roleNav[_index.clamp(0, _roleNav.length - 1)].label,
      ),
    UserRole.hospital => HospitalWorkspace(
      section: _roleNav[_index.clamp(0, _roleNav.length - 1)].label,
    ),
    UserRole.administrator => AdminDashboard(
      onNavigate: (index) => setState(() => _index = index),
    ),
  };

  Widget _citizenScreen() => switch (_index) {
    0 => CitizenHome(
      selectedLocation: _selectedLocation,
      locationProvider: widget.locationProvider,
      onLocationSelected: (location) =>
          setState(() => _selectedLocation = location),
    ),
    1 => RescueMapScreen(
      embedded: true,
      initialLocation: _selectedLocation,
      locationProvider: widget.locationProvider,
    ),
    2 => SOSScreen(
      initialLocation: _selectedLocation,
      locationProvider: widget.locationProvider,
      onLocationSelected: (location) =>
          setState(() => _selectedLocation = location),
    ),
    3 => const MyRescuesScreen(),
    4 => const AdoptionScreen(),
    5 => const DonationsScreen(),
    6 => const SupportScreen(),
    _ => ProfileScreen(
      themeMode: widget.themeMode,
      onThemeChanged: widget.onThemeChanged,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final desktop = width >= 1024;
    final nav = _roleNav;
    final safeIndex = _index.clamp(0, nav.length - 1);

    final body = _roleScreen();

    if (desktop) {
      return Scaffold(
        body: Row(
          children: [
            _DesktopSidebar(
              nav: nav,
              index: safeIndex,
              role: _role,
              onTap: (value) => setState(() => _index = value),
              onSignOut: _signOut,
            ),
            Expanded(
              child: Column(
                children: [
                  _TopBar(
                    role: _role,
                    location: _selectedLocation,
                    onSearch: _handleSearch,
                    onSignOut: _signOut,
                  ),
                  Expanded(child: body),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const _BrandMark(),
        actions: [
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => _openNotifications(context),
            icon: const Badge(
              smallSize: 8,
              child: Icon(Icons.notifications_none_rounded),
            ),
          ),
          StreamBuilder<User?>(
            stream: const PawFirebaseAuthService().authStateChanges,
            initialData: const PawFirebaseAuthService().currentUser,
            builder: (context, snapshot) => snapshot.data == null
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'Sign out',
                    onPressed: _signOut,
                    icon: const Icon(Icons.logout_rounded),
                  ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: body,
      bottomNavigationBar: BottomNavigationBar(
        type: BottomNavigationBarType.fixed,
        currentIndex: safeIndex,
        selectedFontSize: 10,
        unselectedFontSize: 9,
        selectedItemColor: Theme.of(context).colorScheme.primary,
        showUnselectedLabels: false,
        onTap: (value) => setState(() => _index = value),
        items: [
          for (final item in nav)
            BottomNavigationBarItem(
              icon: Icon(item.icon, size: 21),
              activeIcon: Icon(
                item.icon,
                size: 21,
                color: Theme.of(context).colorScheme.primary,
              ),
              label: item.label,
            ),
        ],
      ),
    );
  }

  void _openNotifications(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const NotificationCenter(),
    );
  }
}

class _NavItem {
  const _NavItem(this.label, this.icon);
  final String label;
  final IconData icon;
}

class _BrandMark extends StatelessWidget {
  const _BrandMark();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(Icons.pets_rounded, color: Colors.white, size: 21),
        ),
        const SizedBox(width: 10),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'PawSOS',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
              ),
              Text(
                'Every life matters',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10, color: Color(0xFF64748B)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({
    required this.nav,
    required this.index,
    required this.role,
    required this.onTap,
    required this.onSignOut,
  });

  final List<_NavItem> nav;
  final int index;
  final UserRole role;
  final ValueChanged<int> onTap;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 236,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          right: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _BrandMark(),
          const SizedBox(height: 28),
          Expanded(
            child: ListView(
              children: [
                for (var i = 0; i < nav.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: _SideNavItem(
                      item: nav[i],
                      selected: i == index,
                      emergency: nav[i].label == 'SOS',
                      onTap: () => onTap(i),
                    ),
                  ),
              ],
            ),
          ),
          StreamBuilder<User?>(
            stream: const PawFirebaseAuthService().authStateChanges,
            initialData: const PawFirebaseAuthService().currentUser,
            builder: (context, snapshot) {
              final user = snapshot.data;
              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    const CircleAvatar(child: Icon(Icons.person_outline)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user?.displayName ?? user?.email ?? 'Guest',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          Text(
                            role.label,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          StreamBuilder<User?>(
            stream: const PawFirebaseAuthService().authStateChanges,
            initialData: const PawFirebaseAuthService().currentUser,
            builder: (context, snapshot) => snapshot.data == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: OutlinedButton.icon(
                      onPressed: onSignOut,
                      icon: const Icon(Icons.logout_rounded),
                      label: const Text('Sign out'),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _SideNavItem extends StatelessWidget {
  const _SideNavItem({
    required this.item,
    required this.selected,
    required this.emergency,
    required this.onTap,
  });

  final _NavItem item;
  final bool selected;
  final bool emergency;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final foreground = emergency
        ? const Color(0xFFE5484D)
        : selected
        ? primary
        : Theme.of(context).textTheme.bodyMedium?.color;
    final background = emergency
        ? const Color(0xFFFFECEC)
        : selected
        ? primary.withValues(alpha: 0.10)
        : Colors.transparent;
    return Material(
      color: background,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Icon(item.icon, size: 20, color: foreground),
              const SizedBox(width: 12),
              Text(
                item.label,
                style: TextStyle(
                  fontWeight: selected || emergency
                      ? FontWeight.w800
                      : FontWeight.w600,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.role,
    required this.location,
    required this.onSearch,
    required this.onSignOut,
  });
  final UserRole role;
  final LocationSelection? location;
  final ValueChanged<String> onSearch;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 72,
      padding: const EdgeInsets.symmetric(horizontal: 28),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          bottom: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Welcome to PawSOS',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
          SizedBox(
            width: 260,
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Search PawSOS',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                filled: true,
                fillColor: Theme.of(context).scaffoldBackgroundColor,
              ),
              textInputAction: TextInputAction.search,
              onSubmitted: onSearch,
            ),
          ),
          const SizedBox(width: 12),
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              showDragHandle: true,
              builder: (_) => const NotificationCenter(),
            ),
            icon: const Badge(
              smallSize: 8,
              child: Icon(Icons.notifications_none_rounded),
            ),
          ),
          const SizedBox(width: 8),
          StreamBuilder<User?>(
            stream: const PawFirebaseAuthService().authStateChanges,
            initialData: const PawFirebaseAuthService().currentUser,
            builder: (context, snapshot) => snapshot.data == null
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'Sign out',
                    onPressed: onSignOut,
                    icon: const Icon(Icons.logout_rounded),
                  ),
          ),
          const SizedBox(width: 8),
          Chip(
            avatar: const Icon(Icons.location_on_outlined, size: 16),
            label: Text(location?.displayLabel ?? 'Location not shared'),
            side: BorderSide(color: Theme.of(context).dividerColor),
          ),
        ],
      ),
    );
  }
}
