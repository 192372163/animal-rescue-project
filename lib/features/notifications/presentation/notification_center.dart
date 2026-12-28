import 'package:flutter/material.dart';
import '../../../core/api/api_client.dart';

class NotificationCenter extends StatefulWidget {
  const NotificationCenter({super.key});

  @override
  State<NotificationCenter> createState() => _NotificationCenterState();
}

class _NotificationCenterState extends State<NotificationCenter> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _notifications = const [];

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
      final notifications = await client.listNotifications();
      if (!mounted) return;
      setState(() {
        _notifications = notifications;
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

  int get _unread =>
      _notifications.where((item) => item['read'] != true).length;

  Future<void> _markRead(String notificationId) async {
    try {
      await ApiClient.fromEnvironment().markNotificationRead(notificationId);
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Could not mark notification as read: $error');
    }
  }

  Future<void> _markAllRead() async {
    try {
      await ApiClient.fromEnvironment().markAllNotificationsRead();
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Could not mark notifications as read: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            const Text(
              'Notifications',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: Text('$_unread unread')),
                TextButton(
                  onPressed: _notifications.isEmpty || _loading
                      ? null
                      : _markAllRead,
                  child: const Text('Mark all read'),
                ),
              ],
            ),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(_error!),
                ),
              ),
            if (!_loading && _error == null && _notifications.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No in-app notifications yet.'),
                ),
              ),
            for (final item in _notifications)
              Card(
                child: ListTile(
                  leading: Icon(
                    item['read'] == true
                        ? Icons.notifications_none
                        : Icons.notifications_active,
                  ),
                  title: Text(item['title']?.toString() ?? 'Notification'),
                  subtitle: Text(item['body']?.toString() ?? ''),
                  onTap: () => _markRead(item['id'].toString()),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
