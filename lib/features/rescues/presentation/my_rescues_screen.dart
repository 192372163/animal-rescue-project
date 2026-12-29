import 'dart:async';

import 'package:flutter/material.dart';
import '../../../core/api/api_client.dart';

class MyRescuesScreen extends StatefulWidget {
  const MyRescuesScreen({
    super.key,
    this.title = 'My rescues',
    this.rescueLoader,
  });

  final String title;
  final Future<List<Map<String, dynamic>>> Function()? rescueLoader;

  @override
  State<MyRescuesScreen> createState() => _MyRescuesScreenState();
}

class _MyRescuesScreenState extends State<MyRescuesScreen>
    with WidgetsBindingObserver {
  static const _refreshInterval = Duration(seconds: 30);

  Timer? _refreshTimer;
  bool _loading = true;
  bool _refreshing = false;
  String? _error;
  List<Map<String, dynamic>> _rescues = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _refreshTimer = Timer.periodic(_refreshInterval, (_) => _load());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      final rescues =
          await (widget.rescueLoader ??
              ApiClient.fromEnvironment().listRescues)();
      if (!mounted) return;
      setState(() {
        _rescues = rescues;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = backendErrorMessage(error);
        _loading = false;
      });
    } finally {
      _refreshing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 800;
    return Padding(
      padding: EdgeInsets.all(compact ? 12 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                ),
              ),
              IconButton(
                tooltip: 'Refresh (automatic refresh every 30 seconds)',
                onPressed: _load,
                icon: const Icon(Icons.refresh),
              ),
            ],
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
          if (!_loading && _error == null && _rescues.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('No rescue records have been submitted.'),
              ),
            ),
          if (!_loading)
            Expanded(
              child: ListView.separated(
                itemCount: _rescues.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final rescue = _rescues[index];
                  return Card(
                    child: ListTile(
                      leading: const CircleAvatar(
                        child: Icon(Icons.pets_outlined),
                      ),
                      title: Text(
                        '${rescue['public_id']} • ${rescue['animal']}',
                      ),
                      subtitle: Text(
                        '${rescue['emergency']} • ${rescue['status']}',
                      ),
                      trailing: Text(
                        rescue['location_text']?.toString() ?? 'No location',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
