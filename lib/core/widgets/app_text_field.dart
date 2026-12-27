import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_spacing.dart';

class AppTextField extends StatefulWidget {
  const AppTextField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.validator,
    this.obscureText = false,
    this.enableObscureToggle = true,
    this.keyboardType,
    this.prefixIcon,
    this.textInputAction,
    this.suffixIcon,
    this.helperText,
    this.errorText,
    this.enabled = true,
    this.readOnly = false,
    this.focusNode,
    this.onChanged,
    this.onFieldSubmitted,
    this.autofillHints,
    this.maxLines = 1,
    this.minLines,
    this.semanticLabel,
    this.inputFormatters,
    this.textDirection,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final String? Function(String?)? validator;
  final bool obscureText;
  final bool enableObscureToggle;
  final TextInputType? keyboardType;
  final IconData? prefixIcon;
  final TextInputAction? textInputAction;
  final Widget? suffixIcon;
  final String? helperText;
  final String? errorText;
  final bool enabled;
  final bool readOnly;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onFieldSubmitted;
  final Iterable<String>? autofillHints;
  final int? maxLines;
  final int? minLines;
  final String? semanticLabel;
  final List<TextInputFormatter>? inputFormatters;
  final TextDirection? textDirection;

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  late bool _obscured;

  @override
  void initState() {
    super.initState();
    _obscured = widget.obscureText;
  }

  @override
  void didUpdateWidget(covariant AppTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.obscureText != widget.obscureText) {
      _obscured = widget.obscureText;
    }
  }

  @override
  Widget build(BuildContext context) {
    final showToggle = widget.obscureText &&
        widget.enableObscureToggle &&
        widget.suffixIcon == null;
    final effectiveSuffix = showToggle
        ? IconButton(
            tooltip: _obscured
                ? context.l10n.showPassword
                : context.l10n.hidePassword,
            onPressed: widget.enabled
                ? () => setState(() => _obscured = !_obscured)
                : null,
            icon: Icon(
              _obscured
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              size: 20,
            ),
          )
        : widget.suffixIcon;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.label, style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: AppSpacing.xs),
        Semantics(
          textField: true,
          label: widget.semanticLabel ?? widget.label,
          enabled: widget.enabled,
          child: TextFormField(
            controller: widget.controller,
            validator: widget.validator,
            obscureText: widget.obscureText ? _obscured : false,
            keyboardType: widget.keyboardType,
            textInputAction: widget.textInputAction,
            enabled: widget.enabled,
            readOnly: widget.readOnly,
            focusNode: widget.focusNode,
            onChanged: widget.onChanged,
            onFieldSubmitted: widget.onFieldSubmitted,
            autofillHints: widget.autofillHints,
            maxLines: widget.obscureText ? 1 : widget.maxLines,
            minLines: widget.minLines,
            inputFormatters: widget.inputFormatters,
            textDirection: widget.textDirection,
            decoration: InputDecoration(
              hintText: widget.hint,
              hintTextDirection: widget.textDirection,
              helperText: widget.helperText,
              errorText: widget.errorText,
              prefixIcon:
                  widget.prefixIcon == null ? null : Icon(widget.prefixIcon),
              suffixIcon: effectiveSuffix,
              constraints: const BoxConstraints(minHeight: 52),
            ),
          ),
        ),
      ],
    );
  }
}
