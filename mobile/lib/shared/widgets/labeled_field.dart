import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:wereda_connect/shared/theme/app_theme.dart';

// Form fields as the boards draw them: the label above the field
// (it wraps instead of being cut, which Afaan Oromoo labels need), and two
// fields side by side when they fit (Create trip, Create listing).

/// The look of a grid field: its label sits above it, not inside.
InputDecoration labeledFieldDecoration({
  String? suffixText,
  String? hintText,
}) =>
    InputDecoration(
      suffixText: suffixText,
      hintText: hintText,
      errorMaxLines: 4,
      // The fill, the radius 16 edge and the padding come from the theme.
    );

/// A label above its field. Screen readers hear the label as the field's
/// own (one merged node), as they would a floating label.
class LabeledField extends StatelessWidget {
  const LabeledField({
    required this.label,
    required this.field,
    this.labelHeight,
    this.mergeSemantics = true,
    super.key,
  });

  final String label;
  final Widget field;

  /// False for a field with a suggestion list (a place search): on some
  /// Flutter versions the list's overlay counts as the field's semantic
  /// child, and a merge would fold every suggestion into the field's node,
  /// so a screen reader could not pick one. The label is then read on its
  /// own, just before the field.
  final bool mergeSemantics;

  /// The height the label takes, so two fields side by side line up when
  /// only one label wraps; null lets the label size itself.
  final double? labelHeight;

  static const labelStyle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w700,
    color: AppTheme.inkSoft,
  );

  /// The small muted line the boards put under a field ("Buyers can book
  /// until 24 h before you leave.").
  static const helperStyle = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    color: AppTheme.slate,
  );

  LabeledField withLabelHeight(double height) => LabeledField(
        label: label,
        field: field,
        labelHeight: height,
        mergeSemantics: mergeSemantics,
      );

  @override
  Widget build(BuildContext context) {
    final text = Text(label, style: labelStyle);
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (labelHeight == null)
          text
        else
          SizedBox(
            height: labelHeight,
            child: Align(
              alignment: AlignmentDirectional.bottomStart,
              child: text,
            ),
          ),
        const SizedBox(height: 6),
        // Flutter 3.47 asserts once text is typed in a field with a prefix
        // or suffix right under MergeSemantics (flutter#191095, fixed in
        // 3.50). A container node in between avoids it, and the merged
        // node then reads the unit too: "Price in Birr, ETB/kg, 45".
        if (mergeSemantics) Semantics(container: true, child: field) else field,
      ],
    );
    return mergeSemantics ? MergeSemantics(child: column) : column;
  }
}

/// Two grid fields side by side, top aligned; on a very narrow screen (or
/// with large text) they stack.
class LabeledFieldPair extends StatelessWidget {
  const LabeledFieldPair({
    required this.first,
    required this.second,
    super.key,
  });

  final LabeledField first;
  final LabeledField second;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scaled = MediaQuery.textScalerOf(context).scale(1) > 1.3;
        if (constraints.maxWidth < 300 || scaled) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, const SizedBox(height: 16), second],
          );
        }
        const gap = 10.0;
        final columnWidth = (constraints.maxWidth - gap) / 2;
        // Measure with the page's font (Bricolage Grotesque), not the painter's default,
        // or a label that wraps on the page measures as one line here.
        final labelStyle =
            DefaultTextStyle.of(context).style.merge(LabeledField.labelStyle);
        double heightOf(String label) => (TextPainter(
              text: TextSpan(text: label, style: labelStyle),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            )..layout(maxWidth: columnWidth))
                .height;
        final labelHeight =
            math.max(heightOf(first.label), heightOf(second.label));
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first.withLabelHeight(labelHeight)),
            const SizedBox(width: gap),
            Expanded(child: second.withLabelHeight(labelHeight)),
          ],
        );
      },
    );
  }
}

/// A date picked from a sheet, drawn like the boards' fields: the chosen day
/// (or the placeholder, muted) and a calendar glyph at the end, on the
/// paper fill of a text field, 52 tall.
class DateFieldButton extends StatelessWidget {
  const DateFieldButton({
    required this.text,
    required this.onTap,
    this.placeholder = false,
    this.onClear,
    super.key,
  });

  final String text;
  final VoidCallback onTap;

  /// Whether [text] is the prompt rather than a picked day.
  final bool placeholder;

  /// Shown as a small clear glyph before the calendar when set.
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: Material(
        color: AppTheme.paper,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          // A field's edge, as the text fields beside it.
          side: const BorderSide(color: AppTheme.fieldBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsetsDirectional.only(start: 16, end: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    text,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: placeholder ? AppTheme.slate : AppTheme.ink,
                    ),
                  ),
                ),
                if (onClear != null)
                  IconButton(
                    onPressed: onClear,
                    tooltip:
                        MaterialLocalizations.of(context).deleteButtonTooltip,
                    icon: const Icon(Icons.close, size: 18),
                    visualDensity: VisualDensity.compact,
                  ),
                const Icon(
                  Icons.calendar_today_outlined,
                  size: 18,
                  color: AppTheme.slate,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
