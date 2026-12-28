import 'package:flutter/material.dart';
import '../../../core/api/api_client.dart';

class MyRescuesScreen extends StatefulWidget {
  const MyRescuesScreen({super.key, this.title = 'My rescues'});

  final String title;

  @override
  State<MyRescuesScreen> createState() => _MyRescuesScreenState();
}

class _MyRescuesScreenState extends State<MyRescuesScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _rescues = const [];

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
      final rescues = await client.listRescues();
      if (!mounted) return;
      setState(() {
        _rescues = rescues;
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
                tooltip: 'Refresh',
                onPressed: _loading ? null : _load,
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
