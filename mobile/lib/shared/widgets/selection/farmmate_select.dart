import 'package:flutter/material.dart';
import 'package:mobile/app/theme/farm_motion.dart';
import 'package:mobile/shared/widgets/press_scale.dart';

import '../../../app/localization/app_localizations.dart';
import '../../../app/theme/farmmate_theme.dart';

/// One selectable option shared by the compact select field and the
/// searchable selection sheet.
@immutable
class FarmMateSelectOption<T> {
  final T value;
  final String label;
  final String? description;
  final IconData? icon;
  final bool enabled;

  const FarmMateSelectOption({
    required this.value,
    required this.label,
    this.description,
    this.icon,
    this.enabled = true,
  });
}

InputDecoration farmMateSelectDecoration(
  BuildContext context, {
  String? label,
  String? hint,
  String? helperText,
  bool requiredField = false,
  bool optionalField = false,
  IconData? leadingIcon,
  Widget? suffixIcon,
}) {
  final colors = context.colors;

  final resolvedLabel = label == null
      ? null
      : requiredField
      ? '$label *'
      : optionalField
      ? '$label (optional)'
      : label;

  final borderRadius = BorderRadius.circular(14);

  return InputDecoration(
    labelText: resolvedLabel,
    hintText: hint,
    helperText: helperText,
    helperMaxLines: 2,
    prefixIcon: leadingIcon == null ? null : Icon(leadingIcon, size: 20),
    suffixIcon: suffixIcon,
    filled: true,
    fillColor: colors.surface,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    border: OutlineInputBorder(
      borderRadius: borderRadius,
      borderSide: BorderSide(color: colors.separator),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: borderRadius,
      borderSide: BorderSide(color: colors.separator),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: borderRadius,
      borderSide: BorderSide(color: colors.primaryAction, width: 1.6),
    ),
    disabledBorder: OutlineInputBorder(
      borderRadius: borderRadius,
      borderSide: BorderSide(color: colors.separator.withValues(alpha: 0.7)),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: borderRadius,
      borderSide: BorderSide(color: colors.critical),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: borderRadius,
      borderSide: BorderSide(color: colors.critical, width: 1.6),
    ),
  );
}

/// Compact premium dropdown for short option lists.
///
/// Keeps the Material dropdown's focus, validation and accessibility
/// semantics while enforcing one visual language: 14 dp radius, theme
/// surface menu, subtle highlight, green check on the selected option and a
/// consistent chevron.
class FarmMateSelectField<T> extends StatelessWidget {
  const FarmMateSelectField({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.label,
    this.hint,
    this.helperText,
    this.requiredField = false,
    this.optionalField = false,
    this.leadingIcon,
    this.enabled = true,
    this.isLoading = false,
    this.validator,
    this.menuMaxHeight = 320,
    this.fieldKey,
  });

  final T? value;
  final List<FarmMateSelectOption<T>> options;
  final ValueChanged<T?>? onChanged;

  final String? label;
  final String? hint;
  final String? helperText;

  final bool requiredField;
  final bool optionalField;

  final IconData? leadingIcon;

  final bool enabled;
  final bool isLoading;

  final FormFieldValidator<T>? validator;

  final double menuMaxHeight;

  final Key? fieldKey;

  bool get _hasValue => options.any((option) => option.value == value);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final effectiveValue = _hasValue ? value : null;

    return Theme(
      data: Theme.of(context).copyWith(
        highlightColor: colors.fillSubtle,
        splashColor: colors.fillSubtle.withValues(alpha: 0.5),
      ),
      child: DropdownButtonFormField<T>(
        key: fieldKey,
        initialValue: effectiveValue,
        isExpanded: true,
        menuMaxHeight: menuMaxHeight,
        borderRadius: BorderRadius.circular(16),
        dropdownColor: colors.surface,
        elevation: 8,
        icon: Icon(
          Icons.keyboard_arrow_down_rounded,
          color: colors.textSecondary,
          size: 22,
        ),
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: 14.5,
          fontWeight: FontWeight.w500,
        ),
        decoration: farmMateSelectDecoration(
          context,
          label: label,
          hint: hint,
          helperText: helperText,
          requiredField: requiredField,
          optionalField: optionalField,
          leadingIcon: leadingIcon,
          suffixIcon: isLoading
              ? const Padding(
                  padding: EdgeInsets.all(13),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : null,
        ),
        selectedItemBuilder: (context) => [
          for (final option in options)
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                option.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        items: [
          for (final option in options)
            DropdownMenuItem<T>(
              value: option.value,
              enabled: option.enabled,
              child: _OptionRow(
                option: option,
                selected: option.value == effectiveValue,
              ),
            ),
        ],
        onChanged: enabled && !isLoading ? onChanged : null,
        validator: validator,
      ),
    );
  }
}

class _OptionRow<T> extends StatelessWidget {
  const _OptionRow({required this.option, required this.selected});

  final FarmMateSelectOption<T> option;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Row(
      children: [
        if (option.icon != null) ...[
          Icon(
            option.icon,
            size: 19,
            color: selected ? colors.primaryAction : colors.textSecondary,
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                option.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: option.enabled
                      ? colors.textPrimary
                      : colors.textTertiary,
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
              if (option.description != null)
                Text(
                  option.description!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.textSecondary, fontSize: 13),
                ),
            ],
          ),
        ),
        if (selected)
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Icon(
              Icons.check_rounded,
              size: 18,
              color: colors.primaryAction,
            ),
          ),
      ],
    );
  }
}

/// Premium searchable selection sheet for long or complex lists.
///
/// Filtering is local: it never triggers network requests. Loading, error and
/// empty states are explicit; the caller owns retry behavior.
Future<T?> showFarmMateSearchableSheet<T>(
  BuildContext context, {
  required String title,
  required List<FarmMateSelectOption<T>> options,
  T? selected,
  String? searchHint,
  bool isLoading = false,
  String? errorMessage,
  VoidCallback? onRetry,
  String? emptyMessage,
  bool requireConfirmation = false,
}) {
  final colors = context.colors;

  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: colors.isDark
        ? Colors.black.withValues(alpha: 0.55)
        : colors.textPrimary.withValues(alpha: 0.35),
    builder: (_) => _SearchableSelectionSheet<T>(
      title: title,
      options: options,
      selected: selected,
      searchHint: searchHint ?? context.l10n.t('commonSearch'),
      isLoading: isLoading,
      errorMessage: errorMessage,
      onRetry: onRetry,
      emptyMessage: emptyMessage,
      requireConfirmation: requireConfirmation,
    ),
  );
}

class _SearchableSelectionSheet<T> extends StatefulWidget {
  const _SearchableSelectionSheet({
    required this.title,
    required this.options,
    required this.selected,
    required this.searchHint,
    required this.isLoading,
    required this.errorMessage,
    required this.onRetry,
    required this.emptyMessage,
    required this.requireConfirmation,
  });

  final String title;
  final List<FarmMateSelectOption<T>> options;
  final T? selected;
  final String searchHint;
  final bool isLoading;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final String? emptyMessage;
  final bool requireConfirmation;

  @override
  State<_SearchableSelectionSheet<T>> createState() =>
      _SearchableSelectionSheetState<T>();
}

class _SearchableSelectionSheetState<T>
    extends State<_SearchableSelectionSheet<T>> {
  final TextEditingController _searchController = TextEditingController();

  String _query = '';
  late T? _pending = widget.selected;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<FarmMateSelectOption<T>> get _filtered {
    final query = _query.trim().toLowerCase();

    if (query.isEmpty) {
      return widget.options;
    }

    return widget.options
        .where((option) {
          return option.label.toLowerCase().contains(query) ||
              (option.description?.toLowerCase().contains(query) ?? false);
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    final mediaQuery = MediaQuery.of(context);
    final maxHeight = mediaQuery.size.height * 0.85;

    final filtered = _filtered;

    return Padding(
      padding: EdgeInsets.only(bottom: mediaQuery.viewInsets.bottom),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight, maxWidth: 640),
          child: Material(
            color: colors.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            clipBehavior: Clip.antiAlias,
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.separator,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.title,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: l10n.t('commonClose'),
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(
                            Icons.close_rounded,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: TextField(
                      key: const Key('farmmate_sheet_search'),
                      controller: _searchController,
                      onChanged: (value) => setState(() => _query = value),
                      decoration: farmMateSelectDecoration(
                        context,
                        hint: widget.searchHint,
                        leadingIcon: Icons.search_rounded,
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
                                tooltip: l10n.t('commonClearSearch'),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _query = '');
                                },
                                icon: const Icon(Icons.close_rounded),
                              ),
                      ),
                    ),
                  ),
                  Flexible(child: _buildBody(filtered)),
                  if (widget.requireConfirmation)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: _pending == null
                              ? null
                              : () => Navigator.of(context).pop(_pending),
                          child: Text(l10n.t('commonConfirmSelection')),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(List<FarmMateSelectOption<T>> filtered) {
    final colors = context.colors;
    final l10n = context.l10n;

    if (widget.isLoading) {
      return const Padding(
        padding: EdgeInsets.all(40),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final error = widget.errorMessage;

    if (error != null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, color: colors.critical, size: 30),
            const SizedBox(height: 10),
            Text(
              error,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13,
                height: 1.4,
              ),
            ),
            if (widget.onRetry != null) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: widget.onRetry,
                child: Text(l10n.t('tryAgain')),
              ),
            ],
          ],
        ),
      );
    }

    if (filtered.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.search_off_rounded,
              color: colors.textTertiary,
              size: 30,
            ),
            const SizedBox(height: 10),
            Text(
              _query.trim().isEmpty
                  ? widget.emptyMessage ?? l10n.t('commonNoOptions')
                  : l10n.t('commonNoResultsFor', {'query': _query}),
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 12),
      itemCount: filtered.length,
      itemBuilder: (context, index) {
        final option = filtered[index];
        final isSelected = option.value == _pending;
        final isConfirmed = option.value == widget.selected;

        return ListEntrance(
          index: index,
          child: PressScale(
            enabled: option.enabled,
            child: ListTile(
              enabled: option.enabled,
              onTap: option.enabled
                  ? () {
                      if (widget.requireConfirmation) {
                        setState(() => _pending = option.value);
                      } else {
                        Navigator.of(context).pop(option.value);
                      }
                    }
                  : null,
              tileColor: isSelected
                  ? colors.primaryAction.withValues(alpha: 0.10)
                  : null,
              leading: option.icon == null
                  ? null
                  : Icon(
                      option.icon,
                      size: 21,
                      color: isSelected
                          ? colors.primaryAction
                          : colors.textSecondary,
                    ),
              title: Text(
                option.label,
                style: TextStyle(
                  color: option.enabled
                      ? colors.textPrimary
                      : colors.textTertiary,
                  fontSize: 14.5,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
              subtitle: option.description == null
                  ? null
                  : Text(
                      option.description!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
              trailing: isSelected || isConfirmed
                  ? Icon(
                      Icons.check_rounded,
                      color: colors.primaryAction,
                      size: 20,
                    )
                  : null,
            ),
          ),
        );
      },
    );
  }
}
