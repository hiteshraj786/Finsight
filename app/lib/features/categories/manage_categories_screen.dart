import 'package:flutter/material.dart';

import '../../core/constants/category_icons.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/category_definition.dart';
import '../../data/repositories/category_repository.dart';
import '../../services/categories/category_registry.dart';
import '../phase3/core/phase3_strings.dart';
import '../phase3/core/phase3_theme.dart';
import '../phase3/core/phase3_widgets.dart';

enum _CategoryFilter { all, custom, defaults }

/// Abstraction over [CategoryRegistry] so UI can run against production SQLite
/// or lightweight fakes in widget tests without altering business rules.
abstract class CategoryManageDelegate {
  Listenable get listenable;
  List<CategoryDefinition> get all;

  Future<void> add({
    required String name,
    required String iconKey,
    required String keywords,
  });

  Future<void> update(
    CategoryDefinition existing, {
    required String name,
    required String iconKey,
    required String keywords,
  });

  Future<void> delete(CategoryDefinition existing);

  Future<int> restoreBuiltIns();

  /// Merges [source]'s keyword rules into [target] and removes [source].
  Future<void> mergeCategories(
    CategoryDefinition source,
    CategoryDefinition target,
  );
}

class _RegistryCategoryDelegate implements CategoryManageDelegate {
  final CategoryRegistry _registry = CategoryRegistry.instance;

  @override
  Listenable get listenable => _registry;

  @override
  List<CategoryDefinition> get all => _registry.all;

  @override
  Future<void> add({
    required String name,
    required String iconKey,
    required String keywords,
  }) {
    return _registry.add(name: name, iconKey: iconKey, keywords: keywords);
  }

  @override
  Future<void> update(
    CategoryDefinition existing, {
    required String name,
    required String iconKey,
    required String keywords,
  }) {
    return _registry.update(
      existing,
      name: name,
      iconKey: iconKey,
      keywords: keywords,
    );
  }

  @override
  Future<void> delete(CategoryDefinition existing) {
    return _registry.delete(existing);
  }

  @override
  Future<int> restoreBuiltIns() {
    return _registry.restoreBuiltIns();
  }

  @override
  Future<void> mergeCategories(
    CategoryDefinition source,
    CategoryDefinition target,
  ) async {
    final mergedKeywords = <String>{
      ...target.keywords,
      ...source.keywords,
      source.name.trim().toLowerCase(),
    }.join(', ');
    await _registry.update(
      target,
      name: target.name,
      iconKey: target.iconKey,
      keywords: mergedKeywords,
    );
    await _registry.delete(source);
  }
}

/// Phase 1/2 Manage Categories screen upgraded with Phase 3 design tokens (`MC-1..4`).
class ManageCategoriesScreen extends StatefulWidget {
  final CategoryManageDelegate? delegate;

  const ManageCategoriesScreen({super.key, this.delegate});

  @override
  State<ManageCategoriesScreen> createState() => _ManageCategoriesScreenState();
}

class _ManageCategoriesScreenState extends State<ManageCategoriesScreen> {
  late final CategoryManageDelegate _delegate;
  _CategoryFilter _filter = _CategoryFilter.all;

  @override
  void initState() {
    super.initState();
    _delegate = widget.delegate ?? _RegistryCategoryDelegate();
  }

  Future<void> _restoreBuiltIns() async {
    final added = await _delegate.restoreBuiltIns();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added == 0
              ? 'All built-in categories are already there.'
              : 'Restored $added built-in ${added == 1 ? 'category' : 'categories'}.',
        ),
      ),
    );
  }

  Future<void> _confirmArchiveOrDelete(CategoryDefinition category) async {
    final p3 = context.p3;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Archive "${category.name}"?'),
        content: const Text(
          'Existing transactions in this category will move to Uncategorized.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            style: TextButton.styleFrom(
              minimumSize: Size(64, p3.minTouchTarget),
            ),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: p3.negativeFg,
              foregroundColor: Colors.white,
              minimumSize: Size(64, p3.minTouchTarget),
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Archive'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _delegate.delete(category);
  }

  Future<void> _openMergeFlow(
    CategoryDefinition source,
    List<CategoryDefinition> candidates,
  ) async {
    final p3 = context.p3;
    final targets = candidates
        .where((c) => c.name.toLowerCase() != source.name.toLowerCase())
        .toList();
    if (targets.isEmpty) return;

    CategoryDefinition? selectedTarget = targets.first;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final target = selectedTarget!;
          final previewKeywords = <String>{
            ...target.keywords,
            ...source.keywords,
          };
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                p3.pagePadding,
                20,
                p3.pagePadding,
                24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      'Merge "${source.name}" into',
                      style: TextStyle(
                        color: p3.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Combined rule keywords (${previewKeywords.length}): '
                      '${previewKeywords.isEmpty ? 'None' : previewKeywords.join(', ')}',
                      style: TextStyle(color: p3.textSecondary, fontSize: 13),
                    ),
                    const SizedBox(height: 12),
                    for (final c in targets) ...<Widget>[
                      Phase3RadioRow<String>(
                        value: c.name,
                        groupValue: selectedTarget?.name,
                        onChanged: (_) => setSheetState(() => selectedTarget = c),
                        title: c.name,
                        trailingText: '${c.keywords.length} rules',
                      ),
                      const SizedBox(height: 8),
                    ],
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: () => Navigator.of(sheetCtx).pop(true),
                      style: FilledButton.styleFrom(
                        minimumSize: Size.fromHeight(p3.minTouchTarget),
                      ),
                      child: Text('Confirm Merge into ${target.name}'),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    if (confirmed == true && selectedTarget != null && mounted) {
      await _delegate.mergeCategories(source, selectedTarget!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;

    return StickyBottomScaffold(
      appBar: Phase3AppBar(
        title: Phase3Strings.t('Manage Categories'),
        trailingAction: PopupMenuButton<String>(
          tooltip: 'Category options',
          onSelected: (value) {
            if (value == 'restore') {
              _restoreBuiltIns();
            }
          },
          itemBuilder: (_) => const <PopupMenuEntry<String>>[
            PopupMenuItem<String>(
              value: 'restore',
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(Icons.restore_rounded, size: 20),
                  SizedBox(width: 12),
                  Flexible(
                    child: Text('Restore built-in categories'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      body: ListenableBuilder(
        listenable: _delegate.listenable,
        builder: (context, _) {
          final all = _delegate.all;
          final customCats = all.where((c) => c.isCustom).toList();
          final defaultCats = all.where((c) => !c.isCustom).toList();
          final visible = switch (_filter) {
            _CategoryFilter.all => all,
            _CategoryFilter.custom => customCats,
            _CategoryFilter.defaults => defaultCats,
          };

          // MC-1: Computed live stats (no hardcoded "98%" / "34 rules")
          final totalRules = all.fold<int>(0, (s, c) => s + c.keywords.length);
          final withRules = all.where((c) => c.keywords.isNotEmpty).length;
          final ruleRatio = all.isEmpty ? 0.0 : withRules / all.length;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Phase3HeroCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${all.length} Active Categories',
                      style: TextStyle(
                        color: p3.heroPrimaryText,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '$totalRules merchant keyword rules across ${customCats.length} custom categories',
                      style: TextStyle(
                        color: p3.heroSecondaryText,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 12),
                    LabeledProgressBar(
                      progress: ruleRatio,
                      onHero: true,
                      leftLabel: 'Categories with auto-tag rules',
                      rightLabel: '${(ruleRatio * 100).round()}%',
                    ),
                  ],
                ),
              ),
              SizedBox(height: p3.sectionGap),
              // MC-4: All / Custom / Default filter tabs
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  ChoiceChip(
                    label: Text('All (${all.length})'),
                    selected: _filter == _CategoryFilter.all,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: (_) =>
                        setState(() => _filter = _CategoryFilter.all),
                  ),
                  ChoiceChip(
                    label: Text('Custom (${customCats.length})'),
                    selected: _filter == _CategoryFilter.custom,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: (_) =>
                        setState(() => _filter = _CategoryFilter.custom),
                  ),
                  ChoiceChip(
                    label: Text('Default (${defaultCats.length})'),
                    selected: _filter == _CategoryFilter.defaults,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: (_) =>
                        setState(() => _filter = _CategoryFilter.defaults),
                  ),
                ],
              ),
              SizedBox(height: p3.sectionGap),
              if (visible.isEmpty)
                Phase3EmptyState(
                  icon: Icons.category_outlined,
                  title: 'No categories in this filter',
                  message:
                      'Create a custom category or switch filter tabs to view built-in ones.',
                  actionLabel: 'New Category',
                  onAction: () =>
                      CategoryEditorSheet.show(context, delegate: _delegate),
                )
              else
                for (var i = 0; i < visible.length; i++) ...<Widget>[
                  _buildCategoryCard(p3, visible[i], all),
                  if (i < visible.length - 1) const SizedBox(height: 10),
                ],
            ],
          );
        },
      ),
      stickyBar: FilledButton.icon(
        onPressed: () =>
            CategoryEditorSheet.show(context, delegate: _delegate),
        icon: const Icon(Icons.add_rounded),
        label: Text(Phase3Strings.t('New Category')),
        style: FilledButton.styleFrom(
          minimumSize: Size.fromHeight(p3.minTouchTarget),
        ),
      ),
    );
  }

  Widget _buildCategoryCard(
    Phase3ThemeExtension p3,
    CategoryDefinition category,
    List<CategoryDefinition> all,
  ) {
    final isEditable = category.isCustom;
    final keywordsText = category.keywords.isEmpty
        ? (isEditable ? 'No auto-tag rules yet' : 'Built-in fallback category')
        : category.keywords.join(', ');

    final card = Phase3SurfaceCard(
      padding: const EdgeInsets.all(6),
      child: SettingRow(
        leadingIcon: CategoryIcons.of(category.iconKey),
        leadingTone:
            isEditable ? Phase3SemanticTone.brand : Phase3SemanticTone.neutral,
        title: category.name,
        subtitle: keywordsText,
        trailingText: isEditable ? '${category.keywords.length} rules' : 'Default',
        showChevron: isEditable,
        onTap: isEditable
            ? () => CategoryEditorSheet.show(
                  context,
                  existing: category,
                  delegate: _delegate,
                )
            : null,
        overflowItems: isEditable
            ? const <PopupMenuEntry<String>>[
                PopupMenuItem<String>(value: 'edit', child: Text('Edit')),
                PopupMenuItem<String>(
                  value: 'merge',
                  child: Text('Merge into...'),
                ),
                PopupMenuItem<String>(value: 'archive', child: Text('Archive')),
              ]
            : null,
        onOverflowSelected: isEditable
            ? (action) {
                switch (action) {
                  case 'edit':
                    CategoryEditorSheet.show(
                      context,
                      existing: category,
                      delegate: _delegate,
                    );
                  case 'merge':
                    _openMergeFlow(category, all);
                  case 'archive':
                    _confirmArchiveOrDelete(category);
                }
              }
            : null,
      ),
    );

    if (!isEditable) return card;

    // Swipe convenience with overflow menu equivalent guaranteed above (GB-10 / MC-3)
    return Dismissible(
      key: ValueKey<String>('cat_${category.name}_${category.id ?? ''}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) async {
        await _confirmArchiveOrDelete(category);
        return false;
      },
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: p3.negativeBg,
          borderRadius: BorderRadius.circular(p3.cardRadius),
        ),
        child: Icon(Icons.archive_outlined, color: p3.negativeFg),
      ),
      child: card,
    );
  }
}

/// Bottom sheet to create a custom category or edit [existing] (`MC-4`).
class CategoryEditorSheet extends StatefulWidget {
  final CategoryDefinition? existing;
  final CategoryManageDelegate? delegate;

  const CategoryEditorSheet({
    super.key,
    this.existing,
    this.delegate,
  });

  /// Returns the saved category name, or null if cancelled.
  static Future<String?> show(
    BuildContext context, {
    CategoryDefinition? existing,
    CategoryManageDelegate? delegate,
  }) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => CategoryEditorSheet(
        existing: existing,
        delegate: delegate,
      ),
    );
  }

  @override
  State<CategoryEditorSheet> createState() => _CategoryEditorSheetState();
}

class _CategoryEditorSheetState extends State<CategoryEditorSheet> {
  static const List<(String label, Color color)> _accentPalette =
      <(String, Color)>[
    ('Violet', Color(0xFF702CE8)),
    ('Emerald', Color(0xFF007A4D)),
    ('Amber', Color(0xFFB45309)),
    ('Crimson', Color(0xFFC81E2B)),
    ('Cobalt', Color(0xFF1D4ED8)),
    ('Slate', Color(0xFF475569)),
  ];

  late final CategoryManageDelegate _delegate;
  late final TextEditingController _name;
  late final TextEditingController _keywords;
  late String _iconKey;
  Color _selectedColor = _accentPalette.first.$2;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _delegate = widget.delegate ?? _RegistryCategoryDelegate();
    final existing = widget.existing;
    _name = TextEditingController(text: existing?.name ?? '');
    _keywords = TextEditingController(
      text: existing?.keywords.join(', ') ?? '',
    );
    _iconKey = existing?.iconKey ?? 'home';
  }

  @override
  void dispose() {
    _name.dispose();
    _keywords.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final existing = widget.existing;
      if (existing == null) {
        await _delegate.add(
          name: _name.text,
          iconKey: _iconKey,
          keywords: _keywords.text,
        );
      } else {
        await _delegate.update(
          existing,
          name: _name.text,
          iconKey: _iconKey,
          keywords: _keywords.text,
        );
      }
      if (mounted) {
        Navigator.pop(
          context,
          _name.text.trim().replaceAll(RegExp(r'\s+'), ' '),
        );
      }
    } on CategoryException catch (error) {
      setState(() => _error = error.message);
    } catch (_) {
      setState(() => _error = 'Could not save the category. Please try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    final isEditing = widget.existing != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        p3.pagePadding,
        0,
        p3.pagePadding,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              isEditing ? 'Edit category' : 'New category',
              style: TextStyle(
                color: p3.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              autofocus: !isEditing,
              textCapitalization: TextCapitalization.words,
              maxLength: 24,
              decoration: const InputDecoration(
                labelText: 'Name',
                hintText: 'e.g. Rent',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _keywords,
              decoration: const InputDecoration(
                labelText: 'Keywords (optional)',
                hintText: 'e.g. nobroker, landlord',
                helperText:
                    'Comma-separated. New SMS from merchants containing a '
                    'keyword go into this category.',
                helperMaxLines: 2,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Accent color',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: p3.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: <Widget>[
                for (final entry in _accentPalette)
                  Semantics(
                    button: true,
                    selected: _selectedColor == entry.$2,
                    label: '${entry.$1} color',
                    child: InkWell(
                      onTap: () => setState(() => _selectedColor = entry.$2),
                      borderRadius: BorderRadius.circular(999),
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: entry.$2,
                              shape: BoxShape.circle,
                              border: _selectedColor == entry.$2
                                  ? Border.all(
                                      color: p3.textPrimary,
                                      width: 2.5,
                                    )
                                  : null,
                            ),
                            child: _selectedColor == entry.$2
                                ? const Icon(
                                    Icons.check_rounded,
                                    color: Colors.white,
                                    size: 18,
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            Text(
              'Icon',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: p3.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: <Widget>[
                for (final entry in CategoryIcons.byKey.entries)
                  Semantics(
                    button: true,
                    selected: _iconKey == entry.key,
                    label: '${entry.key} icon',
                    child: InkWell(
                      onTap: () => setState(() => _iconKey = entry.key),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: _iconKey == entry.key
                              ? _selectedColor
                              : p3.surfaceMuted,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          entry.value,
                          size: 22,
                          color: _iconKey == entry.key
                              ? Colors.white
                              : p3.textSecondary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 14),
              Text(
                _error!,
                style: TextStyle(color: p3.negativeFg, fontSize: 13),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                minimumSize: Size.fromHeight(p3.minTouchTarget),
              ),
              child: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(isEditing ? 'Save changes' : 'Create category'),
            ),
          ],
        ),
      ),
    );
  }
}
