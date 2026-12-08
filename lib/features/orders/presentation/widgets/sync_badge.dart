import 'package:material_ui/material_ui.dart';

import '../../domain/sync_status.dart';

/// Situação de sincronização do pedido (FR-009).
class SyncBadge extends StatelessWidget {
  const SyncBadge({super.key, required this.status});

  final SyncStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, background, foreground) = switch (status) {
      SyncStatus.synced => (
        Icons.cloud_done_outlined,
        scheme.surfaceContainerHighest,
        scheme.onSurfaceVariant,
      ),
      SyncStatus.pending => (
        Icons.cloud_upload_outlined,
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
      ),
      SyncStatus.conflict => (
        Icons.sync_problem_outlined,
        scheme.errorContainer,
        scheme.onErrorContainer,
      ),
    };

    return Semantics(
      label: 'Situação: ${status.label}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: foreground),
            const SizedBox(width: 4),
            Text(
              status.label,
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: foreground),
            ),
          ],
        ),
      ),
    );
  }
}
