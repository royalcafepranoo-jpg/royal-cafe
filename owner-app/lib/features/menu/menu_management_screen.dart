import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/network/dio_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/state_views.dart';
import '../../core/widgets/dish_thumbnail.dart';
import '../../core/utils/formatters.dart';
import '../../models/management_models.dart';

class MenuManagementScreen extends ConsumerStatefulWidget {
  const MenuManagementScreen({super.key});

  @override
  ConsumerState<MenuManagementScreen> createState() => _MenuManagementScreenState();
}

class _MenuManagementScreenState extends ConsumerState<MenuManagementScreen> {
  List<CategoryModel> _categories = const [];
  List<MenuItemModel> _items = const [];
  bool _loading = true;
  String? _error;
  final _searchCtrl = TextEditingController();
  String _query = '';
  bool _outOfStockOnly = false;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final dio = ref.read(dioProvider);
      final res = await Future.wait([dio.get('/owner/categories'), dio.get('/owner/menu-items')]);
      if (!mounted) return;
      setState(() {
        _categories = (res[0].data as List<dynamic>)
            .whereType<Map<String, dynamic>>()
            .map(CategoryModel.fromJson)
            .toList();
        _items = (res[1].data as List<dynamic>)
            .whereType<Map<String, dynamic>>()
            .map(MenuItemModel.fromJson)
            .toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = extractApiError(e);
        _loading = false;
      });
    }
  }

  Future<void> _addOrEditCategory([CategoryModel? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    final sortCtrl = TextEditingController(
      text: '${existing?.sortOrder ?? _categories.length + 1}',
    );

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add Category' : 'Edit Category'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Name *'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: descCtrl,
              decoration: const InputDecoration(labelText: 'Description'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: sortCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Sort Order'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (nameCtrl.text.trim().isNotEmpty) Navigator.pop(ctx, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (saved == true) {
      try {
        final dio = ref.read(dioProvider);
        final body = {
          'name': nameCtrl.text.trim(),
          'description': descCtrl.text.trim().isEmpty ? null : descCtrl.text.trim(),
          'sort_order': int.tryParse(sortCtrl.text.trim()) ?? 0,
        };
        if (existing == null) {
          await dio.post('/owner/categories', data: body);
        } else {
          await dio.patch('/owner/categories/${existing.id}', data: body);
        }
        await _loadData();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(extractApiError(e)), backgroundColor: AppColors.danger),
          );
        }
      }
    }
    nameCtrl.dispose();
    descCtrl.dispose();
    sortCtrl.dispose();
  }

  Future<void> _openItemEditor([MenuItemModel? existing]) async {
    if (_categories.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Create a category first before adding food items.')),
      );
      return;
    }

    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => _MenuItemEditorScreen(categories: _categories, existing: existing),
      ),
    );
    if (result == true) {
      await _loadData();
    }
  }

  Future<void> _toggleAvailability(MenuItemModel item, bool nextVal, {bool isUndo = false}) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(dioProvider)
          .patch('/owner/menu-items/${item.id}/availability', data: {'is_available': nextVal});
      await _loadData();
      if (!isUndo) {
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            content: Text('${item.name} is ${nextVal ? 'back in stock' : 'out of stock'}'),
            action: SnackBarAction(
              label: 'UNDO',
              textColor: AppColors.gold,
              onPressed: () => _toggleAvailability(item, !nextVal, isUndo: true),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(extractApiError(e)), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  /// Dishes grouped under their category, in category sort order. Dishes
  /// whose category is missing go last under "Other".
  List<({String name, List<MenuItemModel> items})> _groupByCategory(List<MenuItemModel> items) {
    final sorted = [..._categories]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final known = {for (final c in sorted) c.id};
    return [
      for (final c in sorted)
        (name: c.name, items: items.where((i) => i.categoryId == c.id).toList()),
      (name: 'Other', items: items.where((i) => !known.contains(i.categoryId)).toList()),
    ].where((g) => g.items.isNotEmpty).toList();
  }

  Widget _dishCard(MenuItemModel item) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: InkWell(
          onTap: () => _openItemEditor(item),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Opacity(
                  opacity: item.isAvailable ? 1 : 0.45,
                  child: DishThumbnail(imageUrl: item.imageUrl, size: 72),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _DietaryDot(type: item.dietaryType),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              item.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${item.variants.length > 1 ? 'From ' : ''}'
                        '${formatInr(item.basePricePaise)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppColors.accent,
                        ),
                      ),
                      if (item.variants.isNotEmpty || item.addons.isNotEmpty)
                        Text(
                          [
                            if (item.variants.isNotEmpty) '${item.variants.length} sizes/options',
                            if (item.addons.isNotEmpty) '${item.addons.length} add-ons',
                          ].join(' · '),
                          style: const TextStyle(fontSize: 12, color: AppColors.muted),
                        ),
                    ],
                  ),
                ),
                Switch(value: item.isAvailable, onChanged: (val) => _toggleAvailability(item, val)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final outOfStockCount = _items.where((i) => !i.isAvailable).length;
    final visibleItems = _items.where((i) {
      if (_outOfStockOnly && i.isAvailable) return false;
      return _query.isEmpty || i.name.toLowerCase().contains(_query);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Menu Management'),
        actions: [
          TextButton.icon(
            onPressed: () => _addOrEditCategory(),
            icon: const Icon(Icons.create_new_folder_outlined, size: 18),
            label: const Text('Category'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openItemEditor(),
        icon: const Icon(Icons.add),
        label: const Text('Add Dish'),
      ),
      body: _loading
          ? const SkeletonList(itemCount: 6, itemHeight: 92, header: true)
          : _error != null
          ? ErrorView(message: _error!, onRetry: _loadData)
          : RefreshIndicator(
              onRefresh: _loadData,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                children: [
                  Text(
                    'Categories (${_categories.length})',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _categories
                        .map(
                          (c) => ActionChip(
                            label: Text(c.name),
                            onPressed: () => _addOrEditCategory(c),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 20),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
                    decoration: InputDecoration(
                      hintText: 'Search dishes',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Icons.close),
                              onPressed: () => setState(() {
                                _searchCtrl.clear();
                                _query = '';
                              }),
                            ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: Text('All dishes (${_items.length})'),
                        selected: !_outOfStockOnly,
                        onSelected: (_) => setState(() => _outOfStockOnly = false),
                      ),
                      ChoiceChip(
                        label: Text('Out of stock ($outOfStockCount)'),
                        selected: _outOfStockOnly,
                        onSelected: (_) => setState(() => _outOfStockOnly = true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (visibleItems.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 32),
                      child: Text(
                        'No dishes match',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.muted),
                      ),
                    ),
                  for (final group in _groupByCategory(visibleItems)) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
                      child: Text(
                        '${group.name} (${group.items.length})',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    for (final item in group.items) _dishCard(item),
                  ],
                ],
              ),
            ),
    );
  }
}

class _MenuItemEditorScreen extends ConsumerStatefulWidget {
  const _MenuItemEditorScreen({required this.categories, this.existing});

  final List<CategoryModel> categories;
  final MenuItemModel? existing;

  @override
  ConsumerState<_MenuItemEditorScreen> createState() => _MenuItemEditorScreenState();
}

class _MenuItemEditorScreenState extends ConsumerState<_MenuItemEditorScreen> {
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();

  late String _categoryId;
  String _dietaryType = 'VEG';
  bool _isFeatured = false;
  String? _imageUrl;
  bool _uploading = false;
  bool _saving = false;

  final List<Map<String, dynamic>> _pendingVariants = [];
  final List<Map<String, dynamic>> _pendingAddons = [];

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _categoryId = e?.categoryId ?? widget.categories.first.id;
    if (e != null) {
      _nameCtrl.text = e.name;
      _descCtrl.text = e.description ?? '';
      _priceCtrl.text = (e.basePricePaise / 100).toStringAsFixed(0);
      _dietaryType = e.dietaryType;
      _isFeatured = e.isFeatured;
      _imageUrl = e.imageUrl;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _priceCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAndUploadImage() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(source: ImageSource.gallery, maxWidth: 1400);
    if (file == null) return;

    setState(() => _uploading = true);
    try {
      final form = FormData.fromMap({
        'file': await MultipartFile.fromFile(file.path, filename: file.name),
      });
      final resp = await ref.read(dioProvider).post('/owner/uploads/image', data: form);
      final data = resp.data as Map<String, dynamic>;
      if (mounted) {
        setState(() => _imageUrl = data['url'] as String?);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(extractApiError(e)), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _save() async {
    final rupees = double.tryParse(_priceCtrl.text.trim());
    if (_nameCtrl.text.trim().isEmpty || rupees == null || rupees < 0) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Enter a valid dish name and price.')));
      return;
    }
    setState(() => _saving = true);
    try {
      final dio = ref.read(dioProvider);
      final pricePaise = (rupees * 100).round();

      if (widget.existing == null) {
        await dio.post(
          '/owner/menu-items',
          data: {
            'category_id': _categoryId,
            'name': _nameCtrl.text.trim(),
            'description': _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
            'image_url': _imageUrl,
            'base_price_paise': pricePaise,
            'dietary_type': _dietaryType,
            'is_featured': _isFeatured,
            'variants': _pendingVariants,
            'addons': _pendingAddons,
          },
        );
      } else {
        await dio.patch(
          '/owner/menu-items/${widget.existing!.id}',
          data: {
            'category_id': _categoryId,
            'name': _nameCtrl.text.trim(),
            'description': _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
            'image_url': _imageUrl,
            'base_price_paise': pricePaise,
            'dietary_type': _dietaryType,
            'is_featured': _isFeatured,
          },
        );
        for (final v in _pendingVariants) {
          await dio.post('/owner/menu-items/${widget.existing!.id}/variants', data: v);
        }
        for (final a in _pendingAddons) {
          await dio.post('/owner/menu-items/${widget.existing!.id}/addons', data: a);
        }
      }

      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(extractApiError(e)), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addVariantDialog() async {
    final nameCtrl = TextEditingController();
    final deltaCtrl = TextEditingController(text: '0');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Variation'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Name (e.g. Full)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: deltaCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Extra Price (₹)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    if (ok == true && nameCtrl.text.trim().isNotEmpty) {
      final deltaRupees = double.tryParse(deltaCtrl.text.trim()) ?? 0;
      setState(() {
        _pendingVariants.add({
          'name': nameCtrl.text.trim(),
          'price_delta_paise': (deltaRupees * 100).round(),
        });
      });
    }
    nameCtrl.dispose();
    deltaCtrl.dispose();
  }

  Future<void> _addAddonDialog() async {
    final nameCtrl = TextEditingController();
    final priceCtrl = TextEditingController(text: '30');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Optional Add-on'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Name (e.g. Extra Cheese)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: priceCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Price (₹)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    if (ok == true && nameCtrl.text.trim().isNotEmpty) {
      final rupees = double.tryParse(priceCtrl.text.trim()) ?? 0;
      setState(() {
        _pendingAddons.add({'name': nameCtrl.text.trim(), 'price_paise': (rupees * 100).round()});
      });
    }
    nameCtrl.dispose();
    priceCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.existing == null ? 'New Dish' : 'Edit Dish')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButtonFormField<String>(
            initialValue: _categoryId,
            decoration: const InputDecoration(labelText: 'Category'),
            items: widget.categories
                .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name)))
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _categoryId = v);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(labelText: 'Dish Name *'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _descCtrl,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Description'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _priceCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Base Price (₹) *'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _dietaryType,
            decoration: const InputDecoration(labelText: 'Dietary Type'),
            items: const [
              DropdownMenuItem(value: 'VEG', child: Text('Vegetarian')),
              DropdownMenuItem(value: 'NON_VEG', child: Text('Non-Vegetarian')),
              DropdownMenuItem(value: 'EGG', child: Text('Contains Egg')),
              DropdownMenuItem(value: 'NONE', child: Text('Unspecified')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _dietaryType = v);
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Featured on Homepage'),
            value: _isFeatured,
            onChanged: (v) => setState(() => _isFeatured = v),
          ),
          const SizedBox(height: 8),
          DishThumbnail(imageUrl: _imageUrl, width: double.infinity, height: 180, radius: 16),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _uploading ? null : _pickAndUploadImage,
            icon: const Icon(Icons.photo_library_outlined),
            label: Text(
              _uploading
                  ? 'Uploading...'
                  : _imageUrl != null
                  ? 'Replace Photo'
                  : 'Upload Food Photo',
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _addVariantDialog,
                  icon: const Icon(Icons.add),
                  label: Text('Variant (${_pendingVariants.length})'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _addAddonDialog,
                  icon: const Icon(Icons.add),
                  label: Text('Add-on (${_pendingAddons.length})'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving...' : 'Save Dish'),
          ),
        ],
      ),
    );
  }
}

class _DietaryDot extends StatelessWidget {
  const _DietaryDot({required this.type});

  final String type;

  @override
  Widget build(BuildContext context) {
    if (type == 'NONE') return const SizedBox.shrink();
    final color = type == 'VEG'
        ? AppColors.success
        : type == 'EGG'
        ? AppColors.accent
        : AppColors.danger;
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        border: Border.all(color: color, width: 1.4),
        borderRadius: BorderRadius.circular(3),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 6,
        height: 6,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }
}
