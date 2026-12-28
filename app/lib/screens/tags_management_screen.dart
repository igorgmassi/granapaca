import 'package:material_ui/material_ui.dart';

import '../api/api_models.dart';
import '../api/granapaca_api_client.dart';
import '../finance/queries.dart';
import '../state/app_state.dart';
import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';

/// Dedicated household tag management screen backed by `/api/v1/tags`.
class TagsManagementScreen extends StatefulWidget {
  const TagsManagementScreen({super.key});

  @override
  State<TagsManagementScreen> createState() => _TagsManagementScreenState();
}

class _TagsManagementScreenState extends State<TagsManagementScreen> {
  static const int _maxTagNameLength = 60;
  static const List<({String hex, String label})> _tagPalette = [
    (hex: '#A0521A', label: 'Terracota'),
    (hex: '#0C5E43', label: 'Verde mata'),
    (hex: '#1D4ED8', label: 'Azul cobalto'),
    (hex: '#6D28D9', label: 'Roxo ameixa'),
    (hex: '#9B2C00', label: 'Ferrugem'),
    (hex: '#494952', label: 'Cinza ardósia'),
  ];

  bool _isLoading = false;
  bool _isMutating = false;
  int _requestId = 0;
  int _mutationId = 0;
  String? _lastSessionKey;
  String? _fallbackMessage;
  List<TagItemDto>? _serverTags;

  bool _isSelfHostedOnline(AppState state) =>
      state.isServerMode && state.isAuthenticated && !state.isOffline;

  String _sessionKey(AppState state) => _isSelfHostedOnline(state)
      ? '${state.serverUrl ?? ''}|${state.authTokens?.sessionId ?? ''}'
      : 'local';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    final key = _sessionKey(state);
    if (_lastSessionKey != key) {
      _lastSessionKey = key;
      _requestId++;
      _mutationId++;
      _serverTags = null;
      _fallbackMessage = null;
      _isLoading = false;
      _isMutating = false;
      if (_isSelfHostedOnline(state)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _lastSessionKey == key) {
            _loadTags(state, expectedSessionKey: key);
          }
        });
      }
    }
  }

  Future<void> _loadTags(
    AppState state, {
    required String expectedSessionKey,
  }) async {
    if (!_isSelfHostedOnline(state) ||
        _sessionKey(state) != expectedSessionKey) {
      return;
    }
    final requestId = ++_requestId;
    setState(() {
      _isLoading = true;
      _fallbackMessage = null;
    });
    bool isStale() =>
        !mounted ||
        requestId != _requestId ||
        _lastSessionKey != expectedSessionKey ||
        !_isSelfHostedOnline(state) ||
        _sessionKey(state) != expectedSessionKey;
    try {
      final fetched = await state.apiClient.fetchTags();
      if (isStale()) return;
      final sorted = List<TagItemDto>.from(fetched)
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      setState(() {
        _serverTags = sorted;
        _fallbackMessage = null;
      });
    } on ApiException catch (error) {
      if (isStale()) return;
      setState(() {
        _serverTags = null;
        _fallbackMessage = error.message;
      });
    } catch (_) {
      if (isStale()) return;
      setState(() {
        _serverTags = null;
        _fallbackMessage = 'Não foi possível carregar as tags do servidor.';
      });
    } finally {
      if (mounted && requestId == _requestId) {
        setState(() => _isLoading = false);
      }
    }
  }

  List<TagItemDto> _localTags(AppState state) {
    final counts = <String, int>{};
    final labels = <String, String>{};
    for (final tx in state.effectiveTransactions) {
      for (final tag in tx.tags) {
        final key = normalizeText(tag);
        labels.putIfAbsent(key, () => tag);
        counts[key] = (counts[key] ?? 0) + 1;
      }
    }
    final items = [
      for (final entry in labels.entries)
        TagItemDto(
          id: 'local:${entry.key}',
          name: entry.value,
          color: '#A0521A',
          transactionCount: counts[entry.key] ?? 0,
        ),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return items;
  }

  Future<void> _openCreateTagDialog(AppState state) async {
    if (_isMutating || !_isSelfHostedOnline(state)) return;
    final expectedKey = _sessionKey(state);
    final result = await showDialog<({String name, String color})>(
      context: context,
      builder: (_) => const _CreateTagDialog(
        maxLength: _maxTagNameLength,
        palette: _tagPalette,
      ),
    );
    if (result == null || !mounted || _sessionKey(state) != expectedKey) {
      return;
    }

    _requestId++;
    final mutationId = ++_mutationId;
    setState(() => _isMutating = true);
    bool isStaleMutation() =>
        !mounted ||
        mutationId != _mutationId ||
        _sessionKey(state) != expectedKey;
    try {
      final created = await state.apiClient.createTag(
        name: result.name,
        color: result.color,
      );
      if (!mounted || isStaleMutation()) return;
      final next = List<TagItemDto>.from(_serverTags ?? const [])
        ..add(created)
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      setState(() {
        _serverTags = next;
        _fallbackMessage = null;
      });
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(content: Text('Tag "${created.name}" criada com sucesso.')),
      );
    } on ApiException catch (error) {
      if (!mounted || isStaleMutation()) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } catch (_) {
      if (!mounted || isStaleMutation()) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível criar a tag no servidor.'),
        ),
      );
    } finally {
      if (mounted && mutationId == _mutationId) {
        setState(() => _isMutating = false);
      }
    }
  }

  Future<void> _confirmAndDeleteTag(AppState state, TagItemDto tag) async {
    if (_isLoading || _isMutating || !_isSelfHostedOnline(state)) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final expectedKey = _sessionKey(state);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final scheme = Theme.of(dialogContext).colorScheme;
        final tokens = GranaTokens.of(dialogContext);
        final isDark = scheme.brightness == Brightness.dark;
        final cancelFg = isDark
            ? scheme.onPrimaryContainer
            : (tokens.highContrast ? scheme.primary : tokens.essencial);
        final usageLabel = _formatUsageCount(tag.transactionCount).toLowerCase();
        final extraNote = tag.transactionCount > 0
            ? ' Desfazer recria a tag, mas não restaura vínculos antigos automaticamente.'
            : '';
        return AlertDialog(
          title: const Text('Excluir tag?'),
          content: Text(
            'A tag "${tag.name}" será excluída ($usageLabel).$extraNote',
          ),
          actions: [
            TextButton(
              key: const Key('cancel_delete_tag'),
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: cancelFg,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              key: const Key('confirm_delete_tag'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 48),
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Excluir'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted || _sessionKey(state) != expectedKey) {
      return;
    }

    _requestId++;
    final mutationId = ++_mutationId;
    setState(() => _isMutating = true);
    bool isStaleMutation() =>
        !mounted ||
        mutationId != _mutationId ||
        _sessionKey(state) != expectedKey;
    try {
      await state.apiClient.deleteTag(tag.id);
      if (!mounted || isStaleMutation()) return;
      final next = List<TagItemDto>.from(_serverTags ?? const [])
        ..removeWhere((t) => t.id == tag.id);
      setState(() => _serverTags = next);

      final snackScheme = Theme.of(context).colorScheme;
      final snackTokens = GranaTokens.of(context);
      final snackIsDark = snackScheme.brightness == Brightness.dark;
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text('Tag "${tag.name}" excluída.'),
          action: SnackBarAction(
            label: 'Desfazer',
            textColor: snackIsDark && !snackTokens.highContrast
                ? snackScheme.onPrimaryContainer
                : snackScheme.inversePrimary,
            onPressed: () => _undoDeleteTag(
              state,
              tag,
              expectedSessionKey: expectedKey,
            ),
          ),
        ),
      );
    } on ApiException catch (error) {
      if (!mounted || isStaleMutation()) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } catch (_) {
      if (!mounted || isStaleMutation()) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível excluir a tag no servidor.'),
        ),
      );
    } finally {
      if (mounted && mutationId == _mutationId) {
        setState(() => _isMutating = false);
      }
    }
  }

  Future<void> _undoDeleteTag(
    AppState state,
    TagItemDto deletedTag, {
    required String expectedSessionKey,
  }) async {
    if (_isLoading ||
        _isMutating ||
        !mounted ||
        !_isSelfHostedOnline(state) ||
        _sessionKey(state) != expectedSessionKey) {
      return;
    }
    _requestId++;
    final mutationId = ++_mutationId;
    setState(() => _isMutating = true);
    bool isStaleMutation() =>
        !mounted ||
        mutationId != _mutationId ||
        _sessionKey(state) != expectedSessionKey;
    try {
      final restored = await state.apiClient.createTag(
        name: deletedTag.name,
        color: deletedTag.color,
      );
      if (!mounted || isStaleMutation()) return;
      final hadFallback = _serverTags == null;
      if (hadFallback) {
        setState(() => _isMutating = false);
        await _loadTags(state, expectedSessionKey: expectedSessionKey);
      } else {
        final next = List<TagItemDto>.from(_serverTags!)
          ..removeWhere((t) => t.id == restored.id)
          ..add(restored)
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
        setState(() {
          _serverTags = next;
          _fallbackMessage = null;
        });
      }
      if (!mounted || _sessionKey(state) != expectedSessionKey) return;
      final message = deletedTag.transactionCount > 0
          ? 'Tag "${restored.name}" recriada sem os vínculos anteriores.'
          : 'Tag "${restored.name}" restaurada.';
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(content: Text(message)));
    } on ApiException catch (error) {
      if (!mounted || isStaleMutation()) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } catch (_) {
      if (!mounted || isStaleMutation()) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível restaurar a tag no servidor.'),
        ),
      );
    } finally {
      if (mounted && mutationId == _mutationId) {
        setState(() => _isMutating = false);
      }
    }
  }

  static String _formatUsageCount(int count) {
    if (count == 0) return 'Sem lançamentos vinculados';
    if (count == 1) return '1 lançamento vinculado';
    return '$count lançamentos vinculados';
  }

  static Color _colorFromHex(String hex) {
    final normalized = TagItemDto.normalizeColor(hex).substring(1);
    return Color(int.parse('FF$normalized', radix: 16));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final isOnline = _isSelfHostedOnline(state);
    final sessionKey = _sessionKey(state);
    final usingServer = isOnline && _serverTags != null;
    final tags = usingServer ? _serverTags! : _localTags(state);
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final retryForeground = isDark ? tokens.milho : scheme.onPrimaryContainer;
    final canMutate = usingServer && !_isMutating && !_isLoading;
    final fabBg = tokens.highContrast || isDark
        ? scheme.primary
        : tokens.essencial;
    final fabFg = tokens.highContrast || isDark
        ? scheme.onPrimary
        : granaOnAccentColor(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tags personalizadas'),
        actions: [
          if (isOnline)
            IconButton(
              key: const Key('refresh_tags'),
              tooltip: 'Atualizar tags do servidor',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: _isLoading || _isMutating
                  ? null
                  : () => _loadTags(state, expectedSessionKey: sessionKey),
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      floatingActionButton: canMutate
          ? FloatingActionButton.extended(
              key: const Key('create_tag_fab'),
              elevation: 0,
              backgroundColor: fabBg,
              foregroundColor: fabFg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(GranaRadius.pill),
              ),
              onPressed: () => _openCreateTagDialog(state),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Nova tag'),
            )
          : null,
      body: Column(
        children: [
          if (state.isDemoMode)
            const DemoBanner()
          else if (state.isServerMode && state.isOffline)
            OfflineBanner(
              lastSyncedAt: state.lastSyncedAt,
              onRetry: state.syncFromServer,
            ),
          if (_isLoading || _isMutating)
            Semantics(
              label: _isLoading
                  ? 'Carregando tags no servidor'
                  : 'Atualizando tags no servidor',
              child: const LinearProgressIndicator(
                key: Key('tags_loading_bar'),
                minHeight: 2,
              ),
            ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: GranaSpacing.maxContentWidth,
                ),
                child: _isLoading && tags.isEmpty
                    ? Center(
                        child: Semantics(
                          label: 'Carregando lista de tags',
                          child: const CircularProgressIndicator(),
                        ),
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(
                          GranaSpacing.lg,
                          GranaSpacing.lg,
                          GranaSpacing.lg,
                          96,
                        ),
                        children: [
                          if (isOnline && _fallbackMessage != null) ...[
                            Semantics(
                              liveRegion: true,
                              child: DecoratedBox(
                                key: const Key('tags_fallback_banner'),
                                decoration: BoxDecoration(
                                  color: tokens.milho.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(
                                    GranaRadius.card,
                                  ),
                                  border: Border.all(
                                    color: tokens.milho.withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(
                                    GranaSpacing.md,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '$_fallbackMessage Exibindo tags locais em leitura.',
                                        style: TextStyle(
                                          fontFamily: granaUiFontFamily,
                                          fontSize: 12.5,
                                          color: scheme.onSurface,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: TextButton.icon(
                                          key: const Key('retry_tags'),
                                          style: TextButton.styleFrom(
                                            minimumSize: const Size(48, 48),
                                            foregroundColor: retryForeground,
                                          ),
                                          onPressed: _isLoading || _isMutating
                                              ? null
                                              : () => _loadTags(
                                                  state,
                                                  expectedSessionKey:
                                                      sessionKey,
                                                ),
                                          icon: const Icon(
                                            Icons.refresh_rounded,
                                            size: 18,
                                          ),
                                          label: const Text('Tentar novamente'),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: GranaSpacing.md),
                          ] else if (!isOnline) ...[
                            DecoratedBox(
                              key: const Key('tags_local_notice'),
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(
                                  GranaRadius.card,
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(GranaSpacing.md),
                                child: Text(
                                  'Modo somente leitura: conecte-se ao seu servidor '
                                  'para criar ou excluir tags globais.',
                                  style: TextStyle(
                                    fontFamily: granaUiFontFamily,
                                    fontSize: 12.5,
                                    color: scheme.onSurface,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: GranaSpacing.md),
                          ],
                          if (tags.isEmpty)
                            EmptyStateView(
                              eyebrow: 'ORGANIZAÇÃO',
                              icon: Icons.label_outline_rounded,
                              title: 'Nenhuma tag cadastrada',
                              subtitle: usingServer
                                  ? 'Crie tags para agrupar viagens, projetos ou gastos recorrentes.'
                                  : 'Quando você aplicar tags em lançamentos, elas aparecerão aqui.',
                              actionLabel: canMutate ? 'Criar primeira tag' : null,
                              onAction: canMutate
                                  ? () => _openCreateTagDialog(state)
                                  : null,
                            )
                          else
                            for (final tag in tags) ...[
                              Card(
                                key: Key('tag_card_${tag.id}'),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    GranaRadius.card,
                                  ),
                                  side: granaLuxuryBorderSide(scheme),
                                ),
                                child: ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: GranaSpacing.md,
                                    vertical: GranaSpacing.xs,
                                  ),
                                  leading: Semantics(
                                    label: 'Cor da tag ${tag.name}',
                                    child: Container(
                                      width: 28,
                                      height: 28,
                                      decoration: BoxDecoration(
                                        color: _colorFromHex(tag.color),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: scheme.outlineVariant,
                                        ),
                                      ),
                                    ),
                                  ),
                                  title: Text(
                                    tag.name,
                                    style: const TextStyle(
                                      fontFamily: granaBrandFontFamily,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  subtitle: Text(
                                    _formatUsageCount(tag.transactionCount),
                                    style: TextStyle(
                                      fontFamily: granaUiFontFamily,
                                      fontSize: 12.5,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  trailing: usingServer
                                      ? IconButton(
                                          key: Key('delete_tag_${tag.id}'),
                                          tooltip: 'Excluir tag ${tag.name}',
                                          constraints: const BoxConstraints(
                                            minWidth: 48,
                                            minHeight: 48,
                                          ),
                                          onPressed: canMutate
                                              ? () => _confirmAndDeleteTag(
                                                  state,
                                                  tag,
                                                )
                                              : null,
                                          icon: Icon(
                                            Icons.delete_outline_rounded,
                                            color: scheme.error,
                                          ),
                                        )
                                      : null,
                                ),
                              ),
                              const SizedBox(height: GranaSpacing.sm),
                            ],
                        ],
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CreateTagDialog extends StatefulWidget {
  const _CreateTagDialog({
    required this.maxLength,
    required this.palette,
  });

  final int maxLength;
  final List<({String hex, String label})> palette;

  @override
  State<_CreateTagDialog> createState() => _CreateTagDialogState();
}

class _CreateTagDialogState extends State<_CreateTagDialog> {
  final TextEditingController _nameController = TextEditingController();
  late String _selectedColor;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    _selectedColor = widget.palette.first.hex;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _nameController.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _validationError = 'Informe o nome da tag.');
      return;
    }
    if (trimmed.length > widget.maxLength) {
      setState(
        () => _validationError =
            'O nome da tag deve ter no máximo ${widget.maxLength} caracteres.',
      );
      return;
    }
    Navigator.of(context).pop((name: trimmed, color: _selectedColor));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final accentFg = isDark
        ? scheme.onPrimaryContainer
        : (tokens.highContrast ? scheme.primary : tokens.essencial);
    final submitBg = tokens.highContrast || isDark
        ? scheme.primary
        : tokens.essencial;
    final submitFg = tokens.highContrast || isDark
        ? scheme.onPrimary
        : granaOnAccentColor(context);
    return AlertDialog(
      title: const Text('Nova tag'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const Key('tag_name_input'),
              controller: _nameController,
              maxLength: widget.maxLength,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              onChanged: (_) {
                if (_validationError != null) {
                  setState(() => _validationError = null);
                }
              },
              decoration: InputDecoration(
                labelText: 'Nome da tag',
                floatingLabelStyle: TextStyle(color: accentFg),
                hintText: 'Ex.: Viagem férias',
                errorText: _validationError,
              ),
            ),
            const SizedBox(height: GranaSpacing.sm),
            Text(
              'Cor',
              style: TextStyle(
                fontFamily: granaUiFontFamily,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: GranaSpacing.xs),
            Wrap(
              spacing: GranaSpacing.xs,
              runSpacing: GranaSpacing.xs,
              children: [
                for (final entry in widget.palette)
                  Semantics(
                    label: entry.label,
                    selected: _selectedColor == entry.hex,
                    button: true,
                    child: InkResponse(
                      key: Key('tag_color_${entry.hex.substring(1)}'),
                      radius: 24,
                      onTap: () => setState(() => _selectedColor = entry.hex),
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: Color(
                                int.parse(
                                  'FF${entry.hex.substring(1)}',
                                  radix: 16,
                                ),
                              ),
                              shape: BoxShape.circle,
                              border: _selectedColor == entry.hex
                                  ? Border.all(
                                      color: scheme.onSurface,
                                      width: 3,
                                    )
                                  : Border.all(
                                      color: isDark
                                          ? Colors.white.withValues(alpha: 0.45)
                                          : scheme.outlineVariant,
                                    ),
                            ),
                            child: _selectedColor == entry.hex
                                ? const Icon(
                                    Icons.check_rounded,
                                    size: 16,
                                    color: Colors.white,
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('cancel_create_tag'),
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            foregroundColor: accentFg,
          ),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('submit_create_tag'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(48, 48),
            backgroundColor: submitBg,
            foregroundColor: submitFg,
          ),
          onPressed: _submit,
          child: const Text('Criar tag'),
        ),
      ],
    );
  }
}
