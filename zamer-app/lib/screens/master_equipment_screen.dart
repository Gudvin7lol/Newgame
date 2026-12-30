import 'package:flutter/material.dart';


import '../design_system/zamer_tokens.dart';
import '../services/object_catalog.dart';
import '../widgets/zamer157_photo.dart';
import '../widgets/model_thumbnail.dart';
import '../widgets/catalog_artwork_preview.dart';

class MasterEquipmentScreen extends StatefulWidget {
  const MasterEquipmentScreen({
    super.key,
    required this.projectTitle,
    this.onBack,
    this.onAdd,
    this.renderModelPreviews = true,
    this.embedded = false,
    this.singleFurnitureView = false,
  });

  final String projectTitle;
  final VoidCallback? onBack;
  final ValueChanged<ObjectCatalogItem>? onAdd;
  final bool renderModelPreviews;
  final bool embedded;
  /// Single unified model browser used by the UI Kit 1.2 Furniture window.
  /// No Kitchen / Decor / Plumbing sub-navigation in this mode.
  final bool singleFurnitureView;

  @override
  State<MasterEquipmentScreen> createState() => _MasterEquipmentScreenState();
}

class _MasterEquipmentScreenState extends State<MasterEquipmentScreen> {
  final TextEditingController _search = TextEditingController();
  String _category = 'Все';
  String _filter = 'Все';
  final Set<String> _favorites = <String>{};
  bool _favoritesOnly = false;

  static const _filters = ['Все', 'Мебель', 'Сантехника', 'Освещение', 'Электрика'];
  static const _categories = <(String, IconData)>[
    ('Мягкая мебель', Icons.weekend_outlined),
    ('Кровати', Icons.bed_outlined),
    ('Столы и стулья', Icons.table_restaurant_outlined),
    ('Хранение', Icons.inventory_2_outlined),
    ('Кухня', Icons.kitchen_outlined),
    ('Сантехника', Icons.plumbing_outlined),
    ('Бытовая техника', Icons.local_laundry_service_outlined),
    ('Освещение', Icons.lightbulb_outline_rounded),
    ('Декор', Icons.local_florist_outlined),
    ('Инженерия', Icons.settings_outlined),
    ('Электрика', Icons.bolt_outlined),
    ('Архитектура', Icons.stairs_outlined),

  ];

  @override
  void initState() {
    super.initState();
    _search.addListener(_refresh);
  }

  @override
  void dispose() {
    _search
      ..removeListener(_refresh)
      ..dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  bool _matchesTopFilter(ObjectCatalogItem item) {
    if (_filter == 'Все') return true;
    if (_filter == 'Мебель') {
      return const {'Мягкая мебель','Кровати','Хранение','Столы и стулья','Кухня'}.contains(item.group);
    }
    return item.group.toLowerCase().contains(_filter.toLowerCase());
  }

  bool _matchesCategory(ObjectCatalogItem item) {
    if (_category == 'Все') return true;
    return item.group == _category || item.group.contains(_category);
  }

  List<ObjectCatalogItem> get _items {
    final query = _search.text.trim().toLowerCase();
    final items = ObjectCatalog.items.where((item) {
      if (item.requiresOpening) return false;
      if (!widget.singleFurnitureView &&
          (!_matchesTopFilter(item) || !_matchesCategory(item))) return false;
      if (_favoritesOnly && !_favorites.contains(item.id)) return false;
      return query.isEmpty ||
          item.id.toLowerCase().contains(query) ||
          item.name.toLowerCase().contains(query) ||
          item.group.toLowerCase().contains(query);
    }).toList();
    return items;
  }


  void _add(ObjectCatalogItem item) {
    final callback = widget.onAdd;
    if (callback != null) {
      callback(item);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${item.name}: открой каталог из рабочего проекта для добавления')),
    );
  }

  Future<void> _showFilters() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: ZamerColors.surface,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Фильтры каталога', style: ZamerTypography.h3),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: [
                    if (!widget.singleFurnitureView)
                      for (final label in _filters)
                      ChoiceChip(
                        selected: _filter == label,
                        label: Text(label),
                        onSelected: (_) {
                          setState(() { _filter = label; _category = 'Все'; });
                          setSheetState(() {});
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Только избранное'),
                  value: _favoritesOnly,
                  onChanged: (value) {
                    setState(() => _favoritesOnly = value);
                    setSheetState(() {});
                  },
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    setState(() {
                      _filter = 'Все';
                      _category = 'Все';
                      _favoritesOnly = false;
                      _search.clear();
                    });
                    Navigator.pop(sheetContext);
                  },
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: const Text('Сбросить фильтры'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _count(int n) {
    final tail = n % 100;
    if (tail >= 11 && tail <= 14) return '$n моделей';
    if (n % 10 == 1) return '$n модель';
    if (n % 10 >= 2 && n % 10 <= 4) return '$n модели';
    return '$n моделей';
  }

  Widget _group(String name, IconData icon) {
    final active = _category == name;
    final ink = active ? ZamerColors.accentInk : ZamerColors.gray300;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(button: true, selected: active, child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() { _category = name; _filter = 'Все'; }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 190),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
              colors: active ? const [ZamerColors.cream, ZamerColors.beige]
                  : const [ZamerColors.surfaceHigh, ZamerColors.surface]),
            border: Border.all(color: active ? ZamerColors.cream : ZamerColors.outline),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            AnimatedScale(scale: active ? 1.08 : 1, duration: const Duration(milliseconds: 180),
              child: Icon(icon, size: 18, color: ink)),
            const SizedBox(width: 7),
            Text(name, style: TextStyle(color: ink, fontSize: 12, fontWeight: FontWeight.w600)),
          ]),
        ),
      )),
    );
  }

  Widget _content(List<ObjectCatalogItem> items) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final columns = (MediaQuery.sizeOf(context).width / 177).floor().clamp(2, 6).toInt();
    final footer = 32 + MediaQuery.textScalerOf(context).scale(30);
    final filterKey = (_category, _filter, _favoritesOnly, _search.text.trim());
    return Column(
        children: [
          if (!widget.embedded)
            Padding(padding: const EdgeInsets.only(right: 6, top: 3, bottom: 8),
              child: Row(children: [
                BackButton(onPressed: widget.onBack ?? () => Navigator.maybePop(context)),
                const Expanded(child: Text('Каталог', maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 24, letterSpacing: -.7, fontWeight: FontWeight.w700))),
                AnimatedSwitcher(duration: Duration(milliseconds: reduce ? 0 : 160),
                  child: Text(_count(items.length), key: ValueKey(items.length),
                    style: ZamerTypography.caption.copyWith(color: ZamerColors.beige))),
                const SizedBox(width: 5),
                IconButton(tooltip: 'Избранное', isSelected: _favoritesOnly,
                  icon: const Icon(Icons.favorite_border_rounded),
                  selectedIcon: const Icon(Icons.favorite_rounded, color: ZamerColors.accent),
                  onPressed: () => setState(() => _favoritesOnly = !_favoritesOnly)),
              ])),
          if(widget.embedded)
          Padding(
            padding: EdgeInsets.fromLTRB(16, widget.embedded ? 10 : 0, 16, 8),
            child: Row(
              children: [
                Expanded(child: Text(widget.singleFurnitureView
                    ? 'Мебель' : 'Оснащение', style: ZamerTypography.h2)),
                Text(_count(items.length), style: ZamerTypography.caption),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: TextField(
                      controller: _search,
                      decoration: InputDecoration(
                        hintText: 'Диван, ванна, холодильник…',
                        filled: true, fillColor: ZamerColors.surface,
                        contentPadding: const EdgeInsets.symmetric(vertical: 10),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(color: ZamerColors.outline)),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(color: ZamerColors.accent)),
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _search.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Очистить',
                                onPressed: _search.clear,
                                icon: const Icon(Icons.close_rounded),
                              ),
                      ),
                    ),
                  ),
                ),
                if(widget.embedded)const SizedBox(width: 8),
                if(widget.embedded)SizedBox(
                  width: 46,
                  height: 46,
                  child: OutlinedButton(
                    onPressed: _showFilters,
                    style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                    child: Badge(
                      isLabelVisible: _favoritesOnly || _filter != 'Все',
                      child: const Icon(Icons.tune_rounded, size: 21),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (widget.embedded && !widget.singleFurnitureView) SizedBox(
            height: 38,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: _filters.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (_, index) {
                final label = _filters[index];
                return ChoiceChip(
                  selected: label == _filter,
                  label: Text(label),
                  onSelected: (_) => setState(() { _filter = label; _category = 'Все'; }),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          if (!widget.singleFurnitureView) SizedBox(
            height: 41,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              scrollDirection: Axis.horizontal,
              children: [
                _group('Все', Icons.grid_view_rounded),
                for (final (label, icon) in _categories) _group(label, icon),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Expanded(child: items.isEmpty
            ? Center(child: SingleChildScrollView(child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(_favoritesOnly ? Icons.favorite_border : Icons.search_off,
                    size: 36, color: ZamerColors.accent),
                  const SizedBox(height: 10),
                  Text(_favoritesOnly && _favorites.isEmpty
                      ? 'Нажми на сердечко, чтобы добавить модель в избранное'
                      : 'По этим фильтрам ничего не найдено', textAlign: TextAlign.center),
                  TextButton(onPressed: () => setState(() {
                    _filter = _category = 'Все';
                    _favoritesOnly = false;
                    _search.clear();
                  }), child: const Text('Показать все модели')),
                ]),
              )))
            : LayoutBuilder(builder: (context, box) {
                final side = (box.maxWidth - 28 - (columns - 1) * 12) / columns;
                return GridView.builder(
                  key: ValueKey(filterKey),
                  primary: false,
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(14, 0, 14, 14 + MediaQuery.viewInsetsOf(context).bottom),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns, mainAxisExtent: side + footer,
                    crossAxisSpacing: 12, mainAxisSpacing: 14,
                  ),
                  itemCount: items.length,
                  itemBuilder: (_, index) {
                    final item = items[index];
                    final card = _EquipmentCard(
                      item: item, favorite: _favorites.contains(item.id),
                      renderModelPreview: widget.renderModelPreviews,
                      onFavorite: () => setState(() {
                        if (!_favorites.add(item.id)) _favorites.remove(item.id);
                      }),
                      onAdd: () => _add(item),
                    );
                    if (reduce || index >= 3 * columns) return card;
                    // Animate the first screen only. Scrolling never waits for a reveal.
                    final delay = (index ~/ columns) * 36 + (index % columns) * 14;
                    return TweenAnimationBuilder<double>(
                      key: ValueKey('catalog-card-${item.id}'),
                      tween: Tween(begin: 0.0, end: 1.0),
                      duration: Duration(milliseconds: 240 + delay),
                      curve: Interval(delay / (240 + delay), 1, curve: Curves.easeOutCubic),
                      child: card,
                      builder: (context, progress, child) => Opacity(opacity: progress,
                        child: Transform.translate(offset: Offset(0, 13 * (1 - progress)),
                          child: Transform.scale(scale: .975 + .025 * progress, child: child))),
                    );
                  },
                );
              })),
        ],
      );
  }

  @override
  Widget build(BuildContext context) {
    final content = _content(_items);
    if (widget.embedded) {
      return ColoredBox(color: ZamerColors.background, child: content);
    }
    return Scaffold(
      backgroundColor: ZamerColors.background,
      resizeToAvoidBottomInset: false,
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Color(0xff352a22), ZamerColors.background, Color(0xff1e1a16)],
          stops: [0, .39, 1],
        )),
        child: SafeArea(child: content),
      ),
    );
  }
}

class _EquipmentCard extends StatelessWidget {
  const _EquipmentCard({
    required this.item,
    required this.favorite,
    required this.renderModelPreview,
    required this.onFavorite,
    required this.onAdd,
  });

  final ObjectCatalogItem item;
  final bool favorite;
  final bool renderModelPreview;
  final VoidCallback onFavorite;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Material(
        color: ZamerColors.surface,
        elevation: 3,
        shadowColor: const Color(0x66000000),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(19),
          side: BorderSide(color: favorite ? ZamerColors.beige : ZamerColors.outline)),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AspectRatio(aspectRatio: 1, child: Stack(fit: StackFit.expand, children: [
                    const ColoredBox(color: Color(0xffe7dfd4)),
                    if (renderModelPreview && item.id.startsWith('zm_'))
                      Zamer157Photo(id: item.id, fallback: _FallbackPreview(item: item))
                    else if (renderModelPreview)
                      ZamerCatalogArtwork(
                        catalogId: item.id,
                        loadingFallback: ZamerCatalogVectorFallback(item: item),
                        fallback: ZamerModelThumbnail(
                          catalogId: item.id,
                          size: 180,
                          fallback: ZamerCatalogVectorFallback(item: item),
                        ),
                      )
                    else
                      _FallbackPreview(item: item),
            Positioned(top: 2, right: 2, child: IconButton(
              tooltip: favorite ? 'Убрать из избранного' : 'В избранное',
              onPressed: onFavorite,
              icon: DecoratedBox(decoration: const BoxDecoration(
                shape: BoxShape.circle, color: Color(0xeafffaf2)),
                child: Padding(padding: const EdgeInsets.all(7),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 195),
                    transitionBuilder: (child, a) => ScaleTransition(
                      scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack), child: child),
                    child: Icon(favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                      key: ValueKey(favorite), color: favorite ? const Color(0xffa44a27) : ZamerColors.graphite,
                      size: 18),
                  ),
                )),
            )),
            Positioned(right: 7, bottom: 7, child: SizedBox.square(
              dimension: 40,
              child: FilledButton(
                onPressed: onAdd,
                style: FilledButton.styleFrom(
                  backgroundColor: ZamerColors.graphite, foregroundColor: ZamerColors.cream,
                  elevation: 3, padding: EdgeInsets.zero, shape: const CircleBorder(),
                ),
                child: const Icon(Icons.add_rounded, size: 24),
              ),
            )),
          ])),
          Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 11),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: ZamerTypography.bodySmall.copyWith(fontSize: 14, height: 1.2,
                    color: ZamerColors.textPrimary, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
                  child: Text('${item.widthMm.round()} × ${item.depthMm.round()} × ${item.heightMm.round()} мм',
                    maxLines: 1, style: ZamerTypography.caption.copyWith(color: ZamerColors.beige))),
              ],
            ),
          )),
        ]),
      );
}

class _FallbackPreview extends StatelessWidget {
  const _FallbackPreview({required this.item});
  final ObjectCatalogItem item;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: ZamerColors.surfaceHigh,
        child: Icon(_fallbackIcon(item), size: 42, color: ZamerColors.textFaint),
      );
}

IconData _fallbackIcon(ObjectCatalogItem item) {
  final group = item.group.toLowerCase();
  if (group.contains('сантех')) return Icons.plumbing_outlined;
  if (group.contains('кух')) return Icons.kitchen_outlined;
  if (group.contains('кров')) return Icons.bed_outlined;
  if (group.contains('освещ')) return Icons.lightbulb_outline_rounded;
  if (group.contains('двер')) return Icons.door_front_door_outlined;
  return Icons.chair_alt_outlined;
}
