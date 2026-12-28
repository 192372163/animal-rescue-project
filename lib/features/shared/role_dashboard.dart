import 'package:flutter/material.dart';

class RolePage extends StatelessWidget {
  const RolePage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.cards,
    required this.sections,
  });

  final String title;
  final String subtitle;
  final List<MetricCard> cards;
  final List<(String, List<String>)> sections;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 700;
    return ListView(
      padding: EdgeInsets.all(compact ? 16 : 28),
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: const TextStyle(color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, constraints) {
            final count = compact ? 2 : 4;
            final itemWidth = (constraints.maxWidth - (count - 1) * 12) / count;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: cards
                  .map((card) => SizedBox(width: itemWidth, child: card))
                  .toList(),
            );
          },
        ),
        const SizedBox(height: 20),
        for (final section in sections) ...[
          Text(
            section.$1,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 8),
          Card(
            margin: const EdgeInsets.only(bottom: 14),
            child: Column(
              children: [
                for (final line in section.$2) ListTile(title: Text(line)),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class RoleModuleScreen extends StatelessWidget {
  const RoleModuleScreen({super.key, required this.role, required this.module});

  final String role;
  final String module;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(module)),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_off_outlined,
                size: 44,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 14),
              Text(
                '$role • $module',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'This section is not implemented yet. It shows no sample records and performs no simulated actions.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 18),
              OutlinedButton.icon(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Operation unavailable'),
                    content: const Text(
                      'This screen has no connected workflow yet. Ask an administrator to configure the required service before using it.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ),
                icon: const Icon(Icons.info_outline),
                label: const Text('Why is this unavailable?'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class MetricCard extends StatelessWidget {
  const MetricCard(this.label, this.value, this.icon, this.color, {super.key});
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: color.withValues(alpha: 0.12),
              child: Icon(icon, color: color, size: 19),
            ),
            const SizedBox(height: 12),
            Text(
              value,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
            ),
            Text(
              label,
              style: const TextStyle(
                color: Color(0xFF64748B),
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
