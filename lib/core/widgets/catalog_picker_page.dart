import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:material_ui/material_ui.dart';

import '../network/api_failure.dart';

/// Tela de escolha com busca local sobre um catálogo salvo no aparelho.
///
/// Trata carregando, erro e vazio; "Atualizar" baixa o catálogo de novo.
class CatalogPickerPage<T> extends ConsumerStatefulWidget {
  const CatalogPickerPage({
    super.key,
    required this.title,
    required this.searchHint,
    required this.emptyText,
    required this.provider,
    required this.matches,
    required this.itemBuilder,
    required this.onRefresh,
  });

  final String title;
  final String searchHint;
  final String emptyText;
  final ProviderListenable<AsyncValue<List<T>>> provider;

  /// [query] já vem em minúsculas e sem espaços nas pontas.
  final bool Function(T item, String query) matches;
  final Widget Function(BuildContext context, T item, VoidCallback onTap)
  itemBuilder;
  final Future<void> Function() onRefresh;

  @override
  ConsumerState<CatalogPickerPage<T>> createState() =>
      _CatalogPickerPageState<T>();
}

class _CatalogPickerPageState<T> extends ConsumerState<CatalogPickerPage<T>> {
  String _query = '';
  bool _refreshing = false;

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    try {
      await widget.onRefresh();
    } on ApiFailure catch (failure) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Não foi possível atualizar: ${failure.message} '
              'A lista salva continua disponível.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(widget.provider);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: 'Atualizar do servidor',
            onPressed: _refreshing ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(68),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: TextField(
              autofocus: true,
              decoration: InputDecoration(
                hintText: widget.searchHint,
                prefixIcon: const Icon(Icons.search),
                isDense: true,
              ),
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          if (_refreshing) const LinearProgressIndicator(),
          Expanded(
            child: switch (items) {
              AsyncData(:final value) => _list(value),
              AsyncError() => _Message(
                text: 'Não foi possível ler a lista salva no aparelho.',
                action: FilledButton(
                  onPressed: _refresh,
                  child: const Text('Tentar de novo'),
                ),
              ),
              _ => const Center(child: CircularProgressIndicator()),
            },
          ),
        ],
      ),
    );
  }

  Widget _list(List<T> all) {
    if (all.isEmpty) {
      return _Message(
        text: widget.emptyText,
        action: FilledButton.icon(
          onPressed: _refreshing ? null : _refresh,
          icon: const Icon(Icons.cloud_download_outlined),
          label: const Text('Baixar agora'),
        ),
      );
    }
    final filtered = _query.isEmpty
        ? all
        : [
            for (final item in all)
              if (widget.matches(item, _query)) item,
          ];
    if (filtered.isEmpty) {
      return const _Message(text: 'Nada encontrado para essa busca.');
    }
    return ListView.separated(
      itemCount: filtered.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final item = filtered[index];
        return widget.itemBuilder(
          context,
          item,
          () => Navigator.of(context).pop(item),
        );
      },
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    ),
  );
}
