/// Situação local de sincronização (data-model.md `orders.sync_status`).
enum SyncStatus {
  synced('Sincronizado'),
  pending('Pendente'),
  conflict('Em conflito');

  const SyncStatus(this.label);

  final String label;

  static SyncStatus fromDb(String value) => SyncStatus.values.firstWhere(
    (status) => status.name == value,
    orElse: () => SyncStatus.pending,
  );
}
