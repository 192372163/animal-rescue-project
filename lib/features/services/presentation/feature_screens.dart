import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/api/api_client.dart';
import '../../../core/api/authentication_error_message.dart';
import '../../../core/api/firebase_auth_service.dart';
import '../../../core/location/current_location_service.dart';
import '../../../core/validation/form_validators.dart';

class RoleSelectionScreen extends StatelessWidget {
  const RoleSelectionScreen({super.key});

  static const _roles = [
    ('Citizen', Icons.person_outline, 'Sign in or create a citizen account'),
    (
      'Volunteer',
      Icons.volunteer_activism_outlined,
      'Sign in or apply for volunteer verification',
    ),
    (
      'Organization / NGO',
      Icons.apartment_outlined,
      'Sign in or apply for NGO verification',
    ),
    (
      'Veterinarian',
      Icons.medical_services_outlined,
      'Sign in or apply for veterinarian verification',
    ),
    (
      'Hospital',
      Icons.local_hospital_outlined,
      'Sign in or apply for hospital verification',
    ),
    (
      'Administrator',
      Icons.admin_panel_settings_outlined,
      'Login for an existing provisioned administrator',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 700;
    return Scaffold(
      appBar: AppBar(title: const Text('Select Your Role')),
      body: ListView(
        padding: EdgeInsets.all(compact ? 16 : 28),
        children: [
          const Text(
            'Select Your Role',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          const Text(
            'Choose how you use PawSOS. Role selection does not grant permissions.',
            style: TextStyle(color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 20),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = compact ? 1 : 2;
              final cardWidth =
                  (constraints.maxWidth - (columns - 1) * 12) / columns;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final role in _roles)
                    SizedBox(
                      width: cardWidth,
                      child: Card(
                        child: InkWell(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => LoginScreen(initialRole: role.$1),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                Icon(role.$2, size: 32),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        role.$1,
                                        style: const TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        role.$3,
                                        style: const TextStyle(
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.chevron_right),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.initialRole = 'Citizen'});

  final String initialRole;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _register = false;
  String _selectedRole = 'Citizen';
  final _organizationName = TextEditingController();
  final _hospitalName = TextEditingController();
  final _name = TextEditingController();

  @override
  void initState() {
    super.initState();
    _selectedRole = widget.initialRole;
  }

  Future<void> _finishAuthentication({
    required String successMessage,
    required bool enforceLoginType,
  }) async {
    final profile = await ApiClient.fromEnvironment().syncFirebaseProfile();
    final backendRole = (profile['role'] as String?)?.toLowerCase();
    final selectedBackendRole = switch (_selectedRole) {
      'Organization / NGO' => 'ngo',
      'Veterinarian' => 'veterinarian',
      'Hospital' => 'hospital',
      'Administrator' => 'administrator',
      'Volunteer' => 'volunteer',
      _ => 'citizen',
    };
    if (enforceLoginType && backendRole != selectedBackendRole) {
      await const PawFirebaseAuthService().logout();
      throw StateError(
        'This account is assigned the $backendRole role, not $_selectedRole. '
        'Choose the matching role.',
      );
    }

    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(successMessage)));
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _submitAuthentication() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_register && _selectedRole == 'Administrator') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Administrator accounts cannot be registered in the app.'),
        ),
      );
      return;
    }
    try {
      final auth = const PawFirebaseAuthService();
      if (_register) {
        final selectedBackendRole = switch (_selectedRole) {
          'Organization / NGO' => 'ngo',
          'Veterinarian' => 'veterinarian',
          'Hospital' => 'hospital',
          'Administrator' => 'administrator',
          'Volunteer' => 'volunteer',
          _ => 'citizen',
        };
        await auth.register(
          email: _email.text.trim(),
          password: _password.text,
          displayName: _name.text.trim(),
          role: selectedBackendRole,
        );
      } else {
        await auth.login(email: _email.text.trim(), password: _password.text);
      }

      if (_register &&
          _selectedRole != 'Citizen' &&
          _selectedRole != 'Administrator') {
        await ApiClient.fromEnvironment().syncFirebaseProfile();
        final api = ApiClient.fromEnvironment();
        switch (_selectedRole) {
          case 'Volunteer':
            await api.registerVolunteer();
            break;
          case 'Organization / NGO':
            await api.createOrganization(
              name: _organizationName.text.trim(),
            );
            break;
          case 'Veterinarian':
            await api.registerVeterinarian();
            break;
          case 'Hospital':
            await api.registerHospital(name: _hospitalName.text.trim());
            break;
        }
      }

      await _finishAuthentication(
        successMessage: _register
            ? (_selectedRole == 'Citizen'
                  ? 'Account created. Verification email requested.'
                  : 'Professional application submitted. Administrator approval is required.')
            : 'Signed in successfully.',
        enforceLoginType: !_register,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(authenticationErrorMessage(error))),
      );
    }
  }

  Future<void> _submitGoogleLogin() async {
    try {
      await const PawFirebaseAuthService().googleLogin();
      await _finishAuthentication(
        successMessage: 'Signed in with Google.',
        enforceLoginType: !_register,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(authenticationErrorMessage(error))),
      );
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    _organizationName.dispose();
    _hospitalName.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text('PawSOS $_selectedRole login'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const RoleSelectionScreen()),
          ),
          child: const Text('Change Role'),
        ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: ListView(
          padding: const EdgeInsets.all(24),
          shrinkWrap: true,
          children: [
            const _FeatureHeader(
              icon: Icons.pets_rounded,
              title: 'Welcome to PawSOS',
              subtitle: 'Every Life Matters. Every Second Counts.',
            ),
            const SizedBox(height: 20),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Log in')),
                ButtonSegment(value: true, label: Text('Create account')),
              ],
              selected: {_register},
              onSelectionChanged: (value) => setState(() {
                  if (value.first && _selectedRole == 'Administrator') {
                    _register = false;
                    return;
                  }
                  _register = value.first;
              }),
            ),
            const SizedBox(height: 18),
            const Text(
              'Choose role',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final role in const [
                  'Citizen',
                  'Volunteer',
                  'Organization / NGO',
                  'Veterinarian',
                  'Hospital',
                  'Administrator',
                ])
                  ChoiceChip(
                    label: Text(role),
                    selected: _selectedRole == role,
                    onSelected: (selected) {
                      if (!selected) return;
                      setState(() {
                        _selectedRole = role;
                        if (_register && role == 'Administrator') {
                          _register = false;
                        }
                      });
                    },
                  ),
              ],
            ),
            if (_selectedRole == 'Administrator') ...[
              const SizedBox(height: 10),
              const Text(
                'Administrator registration is restricted. Login only for an existing provisioned administrator account.',
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 18),
            Form(
              key: _formKey,
              child: Column(
                children: [
                  if (_register) ...[
                    TextFormField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(labelText: 'Full name'),
                      validator: (value) => _register
                          ? FormValidators.required(value, label: 'Name')
                          : null,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'New accounts start as citizens. Other roles require administrator verification.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    if (_selectedRole == 'Organization / NGO') ...[
                      TextFormField(
                        controller: _organizationName,
                        decoration: const InputDecoration(
                          labelText: 'Organization / NGO name',
                        ),
                        validator: (value) => value == null ||
                                value.trim().isEmpty
                            ? 'Enter the organization name.'
                            : null,
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (_selectedRole == 'Hospital') ...[
                      TextFormField(
                        controller: _hospitalName,
                        decoration: const InputDecoration(
                          labelText: 'Hospital name',
                        ),
                        validator: (value) => value == null ||
                                value.trim().isEmpty
                            ? 'Enter the hospital name.'
                            : null,
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                  TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(
                      labelText: 'Email address',
                    ),
                    validator: FormValidators.email,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _password,
                    obscureText: true,
                    autofillHints: const [AutofillHints.password],
                    decoration: const InputDecoration(labelText: 'Password'),
                    validator: (value) => _register
                        ? FormValidators.password(value)
                        : FormValidators.required(value, label: 'Password'),
                  ),
                ],
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const AccountRecoveryScreen(),
                  ),
                ),
                child: const Text('Forgot password?'),
              ),
            ),
            FilledButton(
              onPressed: _submitAuthentication,
              child: Text(
                _register
                    ? 'Create account'
                    : _selectedRole == 'Administrator'
                    ? 'Log in as Admin'
                    : 'Log in as $_selectedRole',
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _submitGoogleLogin,
              icon: const Icon(Icons.g_mobiledata, size: 28),
              label: const Text('Continue with Google'),
            ),
            if (_register)
              TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const EmailVerificationScreen(),
                  ),
                ),
                child: const Text('Verify an email address'),
              ),
            const SizedBox(height: 14),
            if (!PawFirebaseAuthService.configured)
              const Text(
                'Sign-in, verification and account creation are unavailable until Firebase client configuration is enabled.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF64748B)),
              ),
          ],
        ),
      ),
    ),
  );
}

class AccountRecoveryScreen extends StatelessWidget {
  const AccountRecoveryScreen({super.key});

  @override
  Widget build(BuildContext context) => const _EmailActionScreen(
    title: 'Account recovery',
    action: 'Send recovery link',
    explanation: 'Enter your account email to request a password reset link.',
  );
}

class EmailVerificationScreen extends StatefulWidget {
  const EmailVerificationScreen({super.key});

  @override
  State<EmailVerificationScreen> createState() =>
      _EmailVerificationScreenState();
}

class _EmailVerificationScreenState extends State<EmailVerificationScreen> {
  static const _cooldownSeconds = 60;
  Timer? _timer;
  int _cooldown = 0;
  bool _busy = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _cooldown = _cooldownSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _cooldown--;
        if (_cooldown <= 0) {
          _cooldown = 0;
          _timer?.cancel();
        }
      });
    });
  }

  Future<void> _sendVerification({bool resend = false}) async {
    if (_busy || _cooldown > 0) return;
    setState(() => _busy = true);
    try {
      await const PawFirebaseAuthService().sendVerificationEmail();
      if (!mounted) return;
      _startCooldown();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            resend
                ? 'Verification email resent. Check your inbox and spam folder.'
                : 'Verification email sent. Check your inbox and spam folder.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not send verification email: $error')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refreshVerification() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final verified = await const PawFirebaseAuthService()
          .refreshEmailVerification();
      if (!verified) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Email is not verified yet. Open the verification link, then try again.',
            ),
          ),
        );
        return;
      }
      ApiClient.clearFirebaseProfileCache();
      await ApiClient.fromEnvironment().syncFirebaseProfile();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Email verified and account synchronized.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not refresh verification: $error')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = const PawFirebaseAuthService().currentUser;
    return Scaffold(
      appBar: AppBar(title: const Text('Verify email')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: [
              const Text(
                'Send a verification link to the signed-in account email.',
              ),
              const SizedBox(height: 12),
              Text(
                user?.email ?? 'No signed-in email address',
                style: const TextTheme().titleMedium,
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: _busy || _cooldown > 0
                    ? null
                    : () => _sendVerification(),
                child: Text(
                  _cooldown > 0
                      ? 'Resend in $_cooldown s'
                      : 'Send Verification Email',
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _busy || _cooldown > 0
                    ? null
                    : () => _sendVerification(resend: true),
                child: Text(
                  _cooldown > 0
                      ? 'Resend available in $_cooldown s'
                      : 'Resend Verification Email',
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _busy ? null : _refreshVerification,
                child: const Text('I have verified my email'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmailActionScreen extends StatefulWidget {
  const _EmailActionScreen({
    required this.title,
    required this.action,
    required this.explanation,
  });

  final String title;
  final String action;
  final String explanation;

  @override
  State<_EmailActionScreen> createState() => _EmailActionScreenState();
}

class _EmailActionScreenState extends State<_EmailActionScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Form(
          key: _formKey,
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: [
              Text(widget.explanation),
              if (widget.title == 'Account recovery') ...[
                const SizedBox(height: 18),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email address'),
                  validator: FormValidators.email,
                ),
              ],
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () async {
                  if (widget.title == 'Account recovery' &&
                      !(_formKey.currentState?.validate() ?? false)) {
                    return;
                  }
                  try {
                    if (widget.title == 'Account recovery') {
                      await const PawFirebaseAuthService().recoverPassword(
                        _email.text.trim(),
                      );
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Recovery email requested.'),
                        ),
                      );
                    } else {
                      await const PawFirebaseAuthService()
                          .sendVerificationEmail();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Verification email requested.'),
                        ),
                      );
                    }
                  } catch (error) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text('$error')));
                  }
                },
                child: Text(widget.action),
              ),
              if (widget.title == 'Verify email')
                TextButton(
                  onPressed: () async {
                    try {
                      final verified = await const PawFirebaseAuthService()
                          .refreshEmailVerification();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            verified
                                ? 'Email address verified.'
                                : 'Email address is not verified yet.',
                          ),
                        ),
                      );
                    } catch (error) {
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text('$error')));
                    }
                  },
                  child: const Text('I verified, refresh status'),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class AdoptionScreen extends StatefulWidget {
  const AdoptionScreen({super.key});

  @override
  State<AdoptionScreen> createState() => _AdoptionScreenState();
}

class _AdoptionScreenState extends State<AdoptionScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _listings = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = ApiClient.fromEnvironment();
      final listings = await client.listAdoptions();
      if (!mounted) return;
      setState(() {
        _listings = listings;
        _loading = false;
      });
    } on BackendUnavailableException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _apply(
    BuildContext context,
    Map<String, dynamic> listing,
  ) async {
    final controller = TextEditingController();
    final message = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Adoption application'),
        content: TextField(
          controller: controller,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Why can you provide a safe home?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Submit'),
          ),
        ],
      ),
    );
    if (message == null || message.isEmpty) return;
    try {
      await ApiClient.fromEnvironment().submitAdoptionApplication(
        listingId: listing['id'].toString(),
        message: message,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Adoption application submitted')),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Adoption')),
    body: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Meet animals approved for adoption by verified rescue partners.',
            style: TextStyle(color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 12),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(_error!),
              ),
            ),
          if (!_loading && _error == null && _listings.isEmpty)
            Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('No adoptable animals are currently listed.'),
              ),
            ),
          if (!_loading)
            Expanded(
              child: ListView.separated(
                itemCount: _listings.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final listing = _listings[index];
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.pets_rounded),
                      title: Text(
                        listing['title']?.toString() ?? 'Adoptable animal',
                      ),
                      subtitle: Text(
                        '${listing['animal_type']} • ${listing['description']}',
                      ),
                      trailing: TextButton(
                        onPressed: () => _apply(context, listing),
                        child: const Text('Apply'),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    ),
  );
}

class AdoptionModerationScreen extends StatefulWidget {
  const AdoptionModerationScreen({super.key});

  @override
  State<AdoptionModerationScreen> createState() =>
      _AdoptionModerationScreenState();
}

class _AdoptionModerationScreenState extends State<AdoptionModerationScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _applications = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final applications = await ApiClient.fromEnvironment()
          .adoptionApplications();
      if (!mounted) return;
      setState(() {
        _applications = applications;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _review(Map<String, dynamic> application, String status) async {
    try {
      await ApiClient.fromEnvironment().reviewAdoptionApplicationStatus(
        application['id'].toString(),
        status,
      );
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Application $status.')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update application: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Adoption moderation'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) Text(_error!),
        if (!_loading && _error == null && _applications.isEmpty)
          const Card(child: ListTile(title: Text('No adoption applications'))),
        for (final application in _applications)
          Card(
            child: ExpansionTile(
              leading: const Icon(Icons.favorite_border),
              title: Text('Listing ${application['listing_id']}'),
              subtitle: Text(application['status']?.toString() ?? 'submitted'),
              children: [
                ListTile(
                  title: Text(application['message']?.toString() ?? ''),
                  subtitle: Text('Applicant ${application['applicant_id']}'),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: () => _review(application, 'rejected'),
                        child: const Text('Reject'),
                      ),
                      FilledButton(
                        onPressed: () => _review(application, 'approved'),
                        child: const Text('Approve'),
                      ),
                      FilledButton.tonal(
                        onPressed: () => _review(application, 'completed'),
                        child: const Text('Complete'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class DonationsScreen extends StatefulWidget {
  const DonationsScreen({super.key});

  @override
  State<DonationsScreen> createState() => _DonationsScreenState();
}

class _DonationsScreenState extends State<DonationsScreen> {
  static const String _upiId = '9949881730-2@ybl';
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _campaigns = const [];
  List<Map<String, dynamic>> _donations = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = ApiClient.fromEnvironment();
      final campaigns = await client.donationCampaigns();
      var donations = <Map<String, dynamic>>[];
      if (const PawFirebaseAuthService().currentUser != null) {
        try {
          donations = await client.donations();
        } catch (_) {
          donations = const [];
        }
      }
      if (!mounted) return;
      setState(() {
        _campaigns = campaigns;
        _donations = donations;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _copyUpiId() async {
    await Clipboard.setData(const ClipboardData(text: _upiId));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('UPI ID copied.')),
    );
  }

  Future<void> _openUpiApp(Map<String, dynamic> campaign) async {
    final amount = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final controller = TextEditingController();
        return AlertDialog(
          title: const Text('Donate by UPI'),
          content: TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Donation amount',
              prefixText: '₹ ',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, controller.text.trim()),
              child: const Text('Open UPI app'),
            ),
          ],
        );
      },
    );
    final parsedAmount = double.tryParse(amount ?? '');
    if (parsedAmount == null || parsedAmount <= 0) return;

    try {
      await ApiClient.fromEnvironment().registerDonationIntent(
        campaignId: campaign['id'].toString(),
        amount: parsedAmount,
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not record UPI intent: $error')),
      );
      return;
    }

    final uri = Uri.parse(
      'upi://pay'
      '?pa=${Uri.encodeComponent(_upiId)}'
      '&pn=${Uri.encodeComponent('PawSOS')}'
      '&am=${Uri.encodeComponent(parsedAmount.toStringAsFixed(2))}'
      '&cu=INR'
      '&tn=${Uri.encodeComponent(campaign['title']?.toString() ?? 'Animal rescue donation')}',
    );
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No UPI app available. Copy the UPI ID instead.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Donations'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: ListTile(
            leading: Icon(Icons.qr_code_2_rounded),
            title: Text('UPI donation'),
            subtitle: Text('UPI ID: $_upiId'),
            trailing: IconButton(
              tooltip: 'Copy UPI ID',
              onPressed: _copyUpiId,
              icon: Icon(Icons.copy_rounded),
            ),
          ),
        ),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) Text(_error!),
        if (!_loading && _error == null && _campaigns.isEmpty)
          const Card(
            child: ListTile(title: Text('No active fundraising campaigns')),
          ),
        for (final campaign in _campaigns)
          Card(
            child: ListTile(
              leading: const Icon(Icons.volunteer_activism_outlined),
              title: Text(campaign['title']?.toString() ?? 'Campaign'),
              subtitle: Text(
                'Raised ${campaign['raised_amount']} / ${campaign['target_amount']}',
              ),
              trailing: TextButton(
                onPressed: () => _openUpiApp(campaign),
                child: const Text('Donate'),
              ),
            ),
          ),
        const SizedBox(height: 16),
        const Text(
          'Donation history',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        if (!_loading && _donations.isEmpty)
          const Card(
            child: ListTile(title: Text('No UPI donation history')),
          ),
        for (final donation in _donations)
          Card(
            child: ListTile(
              leading: const Icon(Icons.receipt_long_outlined),
              title: Text('${donation['amount']} • ${donation['status']}'),
              subtitle: Text('Order ${donation['provider_order_id']}'),
            ),
          ),
      ],
    ),
  );
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  String? _conversationId;
  List<Map<String, dynamic>> _conversations = const [];
  List<Map<String, dynamic>> _messages = const [];
  final _message = TextEditingController();
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = ApiClient.fromEnvironment();
      final conversations = await client.conversations();
      if (!mounted) return;
      final selectedConversation = conversations.firstWhere(
        (conversation) => conversation['id']?.toString() == _conversationId,
        orElse: () =>
            conversations.isEmpty ? <String, dynamic>{} : conversations.first,
      );
      final selectedId = selectedConversation['id']?.toString();
      setState(() {
        _conversations = conversations;
        _conversationId = selectedId;
        _messages = const [];
      });
      if (selectedId != null) {
        final messages = await client.chatMessages(conversationId: selectedId);
        if (!mounted) return;
        setState(() => _messages = messages);
      }
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _sendMessage() async {
    final body = _message.text.trim();
    final conversationId = _conversationId;
    if (body.isEmpty || conversationId == null) return;
    try {
      await ApiClient.fromEnvironment().sendChatMessage(
        conversationId: conversationId,
        body: body,
      );
      if (!mounted) return;
      _message.clear();
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not send message: $error')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Rescue conversations')),
    body: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: Colors.red)),
          if (!_loading && _error == null && _conversations.isEmpty)
            const Expanded(
              child: Center(
                child: Text(
                  'No authorized rescue conversations are available.',
                ),
              ),
            ),
          if (_conversationId != null) ...[
            Expanded(
              child: ListView(
                children: [
                  for (final message in _messages)
                    Align(
                      alignment: message['is_mine'] == true
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(message['body']?.toString() ?? ''),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _message,
                    decoration: const InputDecoration(hintText: 'Message'),
                    onSubmitted: (_) => _sendMessage(),
                  ),
                ),
                IconButton(
                  tooltip: 'Send',
                  icon: const Icon(Icons.send),
                  onPressed: _loading ? null : _sendMessage,
                ),
              ],
            ),
          ],
        ],
      ),
    ),
  );
}

class SavedLocationsScreen extends StatefulWidget {
  const SavedLocationsScreen({super.key});

  @override
  State<SavedLocationsScreen> createState() => _SavedLocationsScreenState();
}

class _SavedLocationsScreenState extends State<SavedLocationsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _locations = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final locations = await ApiClient.fromEnvironment().savedLocations();
      if (!mounted) return;
      setState(() {
        _locations = locations;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _saveCurrentLocation() async {
    if (const PawFirebaseAuthService().currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign in to save a location.')),
      );
      return;
    }

    final controller = TextEditingController(text: 'Current location');
    try {
      final location = await CurrentLocationService.getCurrentLocation();
      if (!mounted) return;
      final label = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Save location'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Location name'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('Save'),
            ),
          ],
        ),
      );
      if (label == null || label.isEmpty) return;
      await ApiClient.fromEnvironment().createSavedLocation(
        label: label,
        latitude: location.latitude,
        longitude: location.longitude,
      );
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Location saved.')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save location: $error')),
      );
    } finally {
      controller.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Saved locations'),
      actions: [
        IconButton(
          tooltip: 'Save current location',
          onPressed: _loading ? null : _saveCurrentLocation,
          icon: const Icon(Icons.add_location_alt_outlined),
        ),
      ],
    ),
    body: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(_error!),
              ),
            ),
          if (!_loading && _error == null && _locations.isEmpty)
            const Card(child: ListTile(title: Text('No saved locations'))),
          Expanded(
            child: ListView(
              children: [
                for (final location in _locations)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.location_on_outlined),
                      title: Text(location['label']?.toString() ?? 'Location'),
                      subtitle: Text(
                        '${location['latitude']}, ${location['longitude']}',
                      ),
                      trailing: IconButton(
                        tooltip: 'Delete',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          try {
                            await ApiClient.fromEnvironment()
                                .deleteSavedLocation(location['id'].toString());
                            await _load();
                          } catch (error) {
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Could not delete location: $error',
                                ),
                              ),
                            );
                          }
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class AdminSupportScreen extends StatefulWidget {
  const AdminSupportScreen({super.key});

  @override
  State<AdminSupportScreen> createState() => _AdminSupportScreenState();
}

class _AdminSupportScreenState extends State<AdminSupportScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _tickets = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tickets = await ApiClient.fromEnvironment().supportTickets();
      if (!mounted) return;
      setState(() {
        _tickets = tickets;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _updateStatus(Map<String, dynamic> ticket, String status) async {
    try {
      await ApiClient.fromEnvironment().updateSupportTicket(
        ticketId: ticket['id'].toString(),
        status: status,
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update ticket: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Support management'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_loading) const LinearProgressIndicator(),
        if (_error != null)
          Text(
            'Could not load support tickets: $_error',
            style: const TextStyle(color: Color(0xFFB91C1C)),
          ),
        if (const PawFirebaseAuthService().currentUser != null &&
            !_loading &&
            _error == null &&
            _tickets.isEmpty)
          const Card(child: ListTile(title: Text('No support tickets'))),
        for (final ticket in _tickets)
          Card(
            child: ExpansionTile(
              leading: const Icon(Icons.support_agent_outlined),
              title: Text(ticket['subject']?.toString() ?? 'Support ticket'),
              subtitle: Text(ticket['status']?.toString() ?? 'open'),
              children: [
                ListTile(
                  title: Text(ticket['message']?.toString() ?? ''),
                  subtitle: Text(ticket['category']?.toString() ?? 'support'),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final status in const [
                        'pending',
                        'resolved',
                        'closed',
                      ])
                        OutlinedButton(
                          onPressed: () => _updateStatus(ticket, status),
                          child: Text(status),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key});

  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  final _formKey = GlobalKey<FormState>();
  final _subject = TextEditingController();
  final _message = TextEditingController();
  StreamSubscription<User?>? _authSubscription;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _tickets = const [];

  @override
  void initState() {
    super.initState();
    _authSubscription = const PawFirebaseAuthService().authStateChanges.listen((
      user,
    ) {
      if (!mounted) return;
      if (user == null) {
        setState(() {
          _tickets = const [];
          _error = null;
          _loading = false;
        });
      } else {
        _load();
      }
    });
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _subject.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final user = const PawFirebaseAuthService().currentUser;
    if (user == null) {
      if (!mounted) return;
      setState(() {
        _tickets = const [];
        _error = null;
        _loading = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tickets = await ApiClient.fromEnvironment().supportTickets();
      if (!mounted ||
          const PawFirebaseAuthService().currentUser?.uid != user.uid) {
        return;
      }
      setState(() {
        _tickets = tickets;
        _loading = false;
      });
    } catch (error) {
      if (!mounted ||
          const PawFirebaseAuthService().currentUser?.uid != user.uid) {
        return;
      }
      setState(() {
        _error = authenticationErrorMessage(error);
        _loading = false;
      });
    }
  }

  void _openSignIn() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const RoleSelectionScreen()));
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (const PawFirebaseAuthService().currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign in to submit a support ticket.')),
      );
      _openSignIn();
      return;
    }
    try {
      await ApiClient.fromEnvironment().createSupportTicket(
        subject: _subject.text.trim(),
        message: _message.text.trim(),
      );
      _subject.clear();
      _message.clear();
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Support ticket submitted.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not submit ticket: ${authenticationErrorMessage(error)}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = const PawFirebaseAuthService().currentUser != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Support')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!signedIn)
            Card(
              child: ListTile(
                leading: const Icon(Icons.lock_outline),
                title: const Text('Sign in to submit a support ticket'),
                subtitle: const Text(
                  'Tickets are linked to your PawSOS account.',
                ),
                trailing: TextButton(
                  onPressed: _openSignIn,
                  child: const Text('Sign in'),
                ),
              ),
            ),
          if (signedIn)
            Form(
              key: _formKey,
              child: Column(
                children: [
                  TextFormField(
                    controller: _subject,
                    decoration: const InputDecoration(labelText: 'Subject'),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Enter a subject.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _message,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Describe the issue',
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Enter a message.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _submit,
                    child: const Text('Submit ticket'),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 20),
          const Text(
            'My tickets',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            Text(
              'Could not load support tickets: $_error',
              style: const TextStyle(color: Color(0xFFB91C1C)),
            ),
          if (!signedIn)
            const Card(
              child: ListTile(title: Text('Sign in to view submitted tickets')),
            ),
          if (signedIn && !_loading && _error == null && _tickets.isEmpty)
            const Card(child: ListTile(title: Text('No support tickets'))),
          for (final ticket in _tickets)
            Card(
              child: ListTile(
                leading: const Icon(Icons.support_agent_outlined),
                title: Text(ticket['subject']?.toString() ?? 'Support ticket'),
                subtitle: Text('${ticket['status']} • ${ticket['message']}'),
              ),
            ),
        ],
      ),
    );
  }
}

class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  @override
  Widget build(BuildContext context) => const _UnavailableListScreen(
    title: 'Help and safety',
    subtitle: 'Stay safe while waiting for trained rescue professionals.',
    icon: Icons.health_and_safety_outlined,
    message:
        'PawSOS can create a rescue record when the API is available, but does not automatically contact or dispatch emergency services. If there is immediate danger, contact your local emergency services.',
  );
}

class _UnavailableListScreen extends StatelessWidget {
  const _UnavailableListScreen({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.message,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 48,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF64748B)),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _FeatureHeader extends StatelessWidget {
  const _FeatureHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      CircleAvatar(
        radius: 30,
        backgroundColor: Theme.of(
          context,
        ).colorScheme.primary.withValues(alpha: 0.1),
        child: Icon(
          icon,
          size: 30,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
      const SizedBox(height: 12),
      Text(
        title,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
      ),
      const SizedBox(height: 6),
      Text(
        subtitle,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Color(0xFF64748B)),
      ),
    ],
  );
}
