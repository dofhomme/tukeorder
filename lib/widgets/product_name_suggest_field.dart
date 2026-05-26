import 'dart:async';

import 'package:flutter/material.dart';

import '../config/app_colors.dart';
import '../models/product.dart';
import '../services/database_service.dart';
import '../utils/formatters.dart';

/// 商品名输入框：逐字模糊搜索，浮层展示候选商品。
class ProductNameSuggestField extends StatefulWidget {
  const ProductNameSuggestField({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.onProductSelected,
    this.onSubmitted,
    this.onFocusLost,
    this.nextFocusNode,
    this.notebookStyle = false,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final ValueChanged<Product> onProductSelected;
  final VoidCallback? onSubmitted;
  /// 失焦时回调（用于自动保存当前输入）
  final VoidCallback? onFocusLost;
  /// 选中商品后聚焦下一格（如数量）
  final FocusNode? nextFocusNode;
  final bool notebookStyle;

  /// 滚动或其它全局操作时关闭所有浮层。
  static void dismissAll() => _ProductNameSuggestFieldState.dismissAll();

  @override
  State<ProductNameSuggestField> createState() =>
      _ProductNameSuggestFieldState();
}

class _ProductNameSuggestFieldState extends State<ProductNameSuggestField> {
  static final Set<_ProductNameSuggestFieldState> _active =
      <_ProductNameSuggestFieldState>{};
  static bool _suppressNextFocusLost = false;

  final LayerLink _layerLink = LayerLink();
  final FocusNode _focusNode = FocusNode();
  OverlayEntry? _overlayEntry;
  Timer? _debounce;
  List<Product> _suggestions = const [];
  String _lastQuery = '';

  @override
  void initState() {
    super.initState();
    _active.add(this);
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _active.remove(this);
    _debounce?.cancel();
    _removeOverlay();
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    super.dispose();
  }

  static void dismissAll() {
    for (final state in _active.toList()) {
      state._removeOverlay();
      state._focusNode.unfocus();
    }
  }

  void _onFocusChanged() {
    if (!_focusNode.hasFocus) {
      _removeOverlay();
      if (_suppressNextFocusLost) {
        _suppressNextFocusLost = false;
      } else {
        widget.onFocusLost?.call();
      }
      if (mounted) setState(() {});
    } else {
      _scheduleSearch(widget.controller.text);
      if (mounted) setState(() {});
    }
  }

  void _scheduleSearch(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 120), () {
      if (!mounted) return;
      _search(text);
    });
  }

  Future<void> _search(String text) async {
    final query = text.trim();
    if (!_focusNode.hasFocus) return;

    if (query.isEmpty) {
      setState(() => _suggestions = const []);
      _removeOverlay();
      return;
    }

    if (query == _lastQuery && _overlayEntry != null) return;
    _lastQuery = query;

    final list =
        await DatabaseService.instance.searchProducts(query, limit: 30);
    if (!mounted || !_focusNode.hasFocus) return;
    if (widget.controller.text.trim() != query) return;

    setState(() => _suggestions = list);
    _showOverlay();
  }

  void _showOverlay() {
    _removeOverlay();
    if (!_focusNode.hasFocus) return;

    final overlay = Overlay.of(context);
    _overlayEntry = OverlayEntry(
      builder: (overlayContext) => _SuggestOverlayPanel(
        layerLink: _layerLink,
        suggestions: _suggestions,
        query: widget.controller.text.trim(),
        onPick: _pickProduct,
        onDismiss: _removeOverlay,
      ),
    );
    overlay.insert(_overlayEntry!);
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  void _pickProduct(Product product) {
    _removeOverlay();
    _lastQuery = '';
    _suppressNextFocusLost = true;
    widget.onProductSelected(product);
    final next = widget.nextFocusNode;
    if (next != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        next.requestFocus();
      });
    } else {
      _focusNode.unfocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final decoration = widget.notebookStyle
        ? const InputDecoration(
            isDense: true,
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            disabledBorder: InputBorder.none,
            contentPadding: EdgeInsets.symmetric(horizontal: 6),
          )
        : const InputDecoration(
            isDense: true,
            filled: true,
            fillColor: Colors.white,
            contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            border: OutlineInputBorder(
              borderSide: BorderSide(color: AppColors.tableBorder),
            ),
            enabledBorder: OutlineInputBorder(
              borderSide: BorderSide(color: AppColors.tableBorder),
            ),
            focusedBorder: OutlineInputBorder(
              borderSide: BorderSide(color: AppColors.toolbarBlue, width: 1.5),
            ),
          );

    final field = TextField(
      controller: widget.controller,
      focusNode: _focusNode,
      expands: widget.notebookStyle,
      maxLines: widget.notebookStyle ? null : 1,
      decoration: decoration,
      style: const TextStyle(fontSize: 14, color: Color(0xFF333333)),
      textAlign: TextAlign.center,
      textAlignVertical:
          widget.notebookStyle ? TextAlignVertical.center : null,
      textInputAction: TextInputAction.next,
      onChanged: (value) {
        widget.onChanged(value);
        _lastQuery = '';
        _scheduleSearch(value);
      },
      onSubmitted: (_) => widget.onSubmitted?.call(),
    );

    return CompositedTransformTarget(
      link: _layerLink,
      child: widget.notebookStyle ? field : Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: field,
      ),
    );
  }
}

class _SuggestOverlayPanel extends StatelessWidget {
  const _SuggestOverlayPanel({
    required this.layerLink,
    required this.suggestions,
    required this.query,
    required this.onPick,
    required this.onDismiss,
  });

  final LayerLink layerLink;
  final List<Product> suggestions;
  final String query;
  final ValueChanged<Product> onPick;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: onDismiss,
          ),
        ),
        CompositedTransformFollower(
          link: layerLink,
          showWhenUnlinked: false,
          offset: const Offset(0, 44),
          child: Material(
            elevation: 8,
            shadowColor: Colors.black26,
            borderRadius: BorderRadius.circular(8),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: 280,
                maxWidth: MediaQuery.sizeOf(context).width - 24,
                maxHeight: 260,
              ),
              child: suggestions.isEmpty
                  ? _emptyPanel(query)
                  : ListView.separated(
                      padding: EdgeInsets.zero,
                      shrinkWrap: true,
                      itemCount: suggestions.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final p = suggestions[i];
                        return InkWell(
                          onTap: () => onPick(p),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        p.code.isNotEmpty ? p.code : p.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          fontFamily: 'monospace',
                                        ),
                                      ),
                                      if (p.code.isNotEmpty &&
                                          p.name.isNotEmpty &&
                                          p.name != p.code) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          p.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: Colors.grey.shade600,
                                          ),
                                        ),
                                      ],
                                      if ((p.spec ?? '').isNotEmpty ||
                                          (p.barcode ?? '').isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          [
                                            if ((p.spec ?? '').isNotEmpty) p.spec!,
                                            if ((p.barcode ?? '').isNotEmpty)
                                              p.barcode!,
                                          ].join(' · '),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: Colors.grey.shade500,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '¥${Formatters.money(p.price)}',
                                  style: const TextStyle(
                                    color: Colors.redAccent,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _emptyPanel(String query) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Text(
        query.isEmpty ? '输入品名/货号/条码搜索' : '未找到「$query」相关货号',
        style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
      ),
    );
  }
}
