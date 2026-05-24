import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 笔记本表格单元格：未聚焦显示文字，点击后编辑，失焦自动保存。
class NotebookEditableCell extends StatefulWidget {
  const NotebookEditableCell({
    super.key,
    required this.controller,
    required this.onCommit,
    this.numeric = false,
    this.hintText = '点击编辑',
    this.textAlign = TextAlign.center,
  });

  final TextEditingController controller;
  final ValueChanged<String> onCommit;
  final bool numeric;
  final String hintText;
  final TextAlign textAlign;

  @override
  State<NotebookEditableCell> createState() => _NotebookEditableCellState();
}

class _NotebookEditableCellState extends State<NotebookEditableCell> {
  final FocusNode _focusNode = FocusNode();

  static const _decoration = InputDecoration(
    isDense: true,
    filled: false,
    border: InputBorder.none,
    enabledBorder: InputBorder.none,
    focusedBorder: InputBorder.none,
    disabledBorder: InputBorder.none,
    contentPadding: EdgeInsets.symmetric(horizontal: 6),
  );

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (!_focusNode.hasFocus) {
      widget.onCommit(widget.controller.text);
    }
    setState(() {});
  }

  void _startEdit() {
    _focusNode.requestFocus();
    widget.controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.controller.text.length,
    );
  }

  void _finishEdit() {
    widget.onCommit(widget.controller.text);
    _focusNode.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    if (!_focusNode.hasFocus) {
      final text = widget.controller.text.trim();
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _startEdit,
        child: Center(
          child: Text(
            text.isEmpty ? widget.hintText : text,
            textAlign: widget.textAlign,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              color: text.isEmpty
                  ? const Color(0xFFBBBBBB)
                  : const Color(0xFF333333),
            ),
          ),
        ),
      );
    }

    return TextField(
      controller: widget.controller,
      focusNode: _focusNode,
      autofocus: true,
      expands: true,
      maxLines: null,
      decoration: _decoration,
      style: const TextStyle(fontSize: 14, color: Color(0xFF333333)),
      textAlign: widget.textAlign,
      textAlignVertical: TextAlignVertical.center,
      keyboardType: widget.numeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      inputFormatters: widget.numeric
          ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))]
          : null,
      onChanged: widget.onCommit,
      onSubmitted: (_) => _finishEdit(),
    );
  }
}
