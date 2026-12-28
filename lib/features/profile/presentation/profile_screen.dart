import 'package:flutter/material.dart';
import '../../../core/api/firebase_auth_service.dart';
import '../../../core/api/push_notification_service.dart';
import '../../../core/api/api_client.dart';
import '../../services/presentation/feature_screens.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({
    super.key,
    required this.themeMode,
    required this.onThemeChanged,
  });
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 700;
    return ListView(
      padding: EdgeInsets.all(compact ? 16 : 28),
      children: [
        StreamBuilder(
          stream: const PawFirebaseAuthService().authStateChanges,
          initialData: const PawFirebaseAuthService().currentUser,
          builder: (context, snapshot) {
            final user = snapshot.data;
            return Row(
              children: [
                const CircleAvatar(
                  radius: 34,
                  child: Icon(Icons.person_outline, size: 34),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user?.displayName ?? user?.email ?? 'Guest profile',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        user?.email ?? 'Sign in to manage your account',
                        style: const TextStyle(color: Color(0xFF64748B)),
                      ),
                      if (user != null && !user.emailVerified)
                        TextButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const EmailVerificationScreen(),
                            ),
                          ),
                          child: const Text('Verify email'),
                        ),
                    ],
                  ),
                ),
                if (user == null)
                  FilledButton.tonal(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const RoleSelectionScreen(),
                      ),
                    ),
                    child: const Text('Sign in'),
                  )
                else
                  TextButton(
                    onPressed: () async {
                      Object? pushCleanupError;
                      try {
                        await const PawPushNotificationService().disable();
                      } catch (error) {
                        pushCleanupError = error;
                      }
                      try {
                        await const PawFirebaseAuthService().logout();
                      } catch (error) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Sign out failed: $error')),
                        );
                        return;
                      }
                      if (context.mounted) {
                        Navigator.of(context).pushAndRemoveUntil(
                          MaterialPageRoute(
                            builder: (_) => const RoleSelectionScreen(),
                          ),
                          (route) => false,
                        );
                      }
                      if (pushCleanupError != null && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Signed out, but push-token cleanup failed: $pushCleanupError',
                            ),
                          ),
                        );
                      }
                    },
                    child: const Text('Sign out'),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        const Text(
          'Account',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Edit profile'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final firebaseUser =
                      const PawFirebaseAuthService().currentUser;
                  if (firebaseUser == null) return;
                  final controller = TextEditingController(
                    text: firebaseUser.displayName ?? firebaseUser.email,
                  );
                  final name = await showDialog<String>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('Edit profile'),
                      content: TextField(
                        controller: controller,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Display name',
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () =>
                              Navigator.pop(context, controller.text.trim()),
                          child: const Text('Save'),
                        ),
                      ],
                    ),
                  );
                  controller.dispose();
                  if (name == null || name.isEmpty) return;
                  try {
                    await ApiClient.fromEnvironment().updateProfile(
                      displayName: name,
                    );
                    await firebaseUser.updateDisplayName(name);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Profile updated.')),
                    );
                  } catch (error) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Could not update profile: $error'),
                      ),
                    );
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.location_on_outlined),
                title: const Text('Saved locations'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const SavedLocationsScreen(),
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.favorite_border),
                title: const Text('Adoption'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const AdoptionScreen()),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.volunteer_activism_outlined),
                title: const Text('Donations'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const DonationsScreen()),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.forum_outlined),
                title: const Text('Rescue conversations'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const ChatScreen())),
              ),
              ListTile(
                leading: const Icon(Icons.help_outline),
                title: const Text('Help and safety'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const HelpScreen())),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const Text(
          'Preferences',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.dark_mode_outlined),
                title: const Text('Appearance'),
                trailing: DropdownButton<ThemeMode>(
                  value: themeMode,
                  underline: const SizedBox(),
                  items: const [
                    DropdownMenuItem(
                      value: ThemeMode.system,
                      child: Text('System'),
                    ),
                    DropdownMenuItem(
                      value: ThemeMode.light,
                      child: Text('Light'),
                    ),
                    DropdownMenuItem(
                      value: ThemeMode.dark,
                      child: Text('Dark'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) onThemeChanged(value);
                  },
                ),
              ),
              const ListTile(
                leading: Icon(Icons.language_outlined),
                title: Text('Language'),
                trailing: Text('Localization unavailable'),
              ),
              ListTile(
                leading: const Icon(Icons.notifications_outlined),
                title: const Text('Push notifications'),
                subtitle: const Text('Enable alerts on this device'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  try {
                    final enabled = await const PawPushNotificationService()
                        .enable();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          enabled
                              ? 'Push notifications enabled.'
                              : 'Notification permission was not granted.',
                        ),
                      ),
                    );
                  } catch (error) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Could not enable push: $error')),
                    );
                  }
                },
              ),
              const ListTile(
                leading: Icon(Icons.lock_outline),
                title: Text('Privacy and security'),
                subtitle: Text('Firebase authentication'),
                trailing: Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
      ],
    );
  }
}
