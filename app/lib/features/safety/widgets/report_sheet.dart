import 'package:material_ui/material_ui.dart';

import '../services/user_safety_service.dart';

/// What the user filled in. [details] is null when left blank.
class ReportDraft {
  const ReportDraft({required this.reason, this.details});

  final ReportReason reason;
  final String? details;
}

/// Bottom sheet that collects a report: a reason from a fixed list plus
/// optional details (Apple guideline 1.2).
///
/// Same shape as `FeedbackSheet` (drag handle, title, subtitle, field,
/// counter, full-width Send with a spinner) but deliberately not built on
/// it: the feedback sheet falls back to an offline queue whose write can
/// fail silently, and a report must never be reported as sent when it was
/// not. [onSubmit] does the sending and the snackbars; this widget only
/// collects input and shows progress.
class ReportSheet extends StatefulWidget {
  const ReportSheet({
    super.key,
    required this.title,
    required this.onSubmit,
  });

  /// e.g. `Report @alice` or `Report "Pad Thai"`.
  final String title;

  /// Sends the report. The sheet closes when it completes, whatever the
  /// outcome — the caller has already told the user which it was.
  final Future<void> Function(ReportDraft draft) onSubmit;

  /// Server limit for `details` (`CreateReport.Params.details`).
  static const int maxDetailsLength = 1000;

  @override
  State<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<ReportSheet> {
  final _detailsController = TextEditingController();
  ReportReason? _reason;
  bool _isSending = false;

  @override
  void dispose() {
    _detailsController.dispose();
    super.dispose();
  }

  bool get _canSend => !_isSending && _reason != null;

  Future<void> _submit() async {
    final reason = _reason;
    if (reason == null) return;
    setState(() => _isSending = true);
    final details = _detailsController.text.trim();
    await widget.onSubmit(
      ReportDraft(reason: reason, details: details.isEmpty ? null : details),
    );
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        20,
        24,
        MediaQuery.of(context).viewInsets.bottom + 36,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colorScheme.onSurface.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Center(
              child: Text(
                widget.title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: colorScheme.onSurface,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Center(
              child: Text(
                "Reports go to the Palateful team, not to the person you're reporting.",
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: colorScheme.onSurface.withValues(alpha: 0.65),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              "What's wrong?",
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final reason in ReportReason.values)
                  ChoiceChip(
                    key: Key('report_reason_${reason.wire}'),
                    label: Text(reason.label),
                    selected: _reason == reason,
                    onSelected: _isSending
                        ? null
                        : (selected) =>
                            setState(() => _reason = selected ? reason : null),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('report_details_field'),
              controller: _detailsController,
              enabled: !_isSending,
              maxLines: 4,
              minLines: 2,
              maxLength: ReportSheet.maxDetailsLength,
              style: TextStyle(color: colorScheme.onSurface),
              decoration: InputDecoration(
                hintText: 'Add details (optional)',
                hintStyle: TextStyle(
                  color: colorScheme.onSurface.withValues(alpha: 0.5),
                ),
                enabledBorder: OutlineInputBorder(
                  borderSide: BorderSide(color: colorScheme.primaryContainer),
                  borderRadius: BorderRadius.circular(8),
                ),
                focusedBorder: OutlineInputBorder(
                  borderSide: BorderSide(color: colorScheme.tertiary),
                  borderRadius: BorderRadius.circular(8),
                ),
                filled: true,
                fillColor: colorScheme.onSurface.withValues(alpha: 0.05),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('report_send_button'),
              onPressed: _canSend ? _submit : null,
              style: FilledButton.styleFrom(
                backgroundColor: colorScheme.tertiary,
                foregroundColor: colorScheme.onSurface,
                minimumSize: const Size.fromHeight(48),
              ),
              child: _isSending
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        color: colorScheme.onSurface,
                        strokeWidth: 2,
                      ),
                    )
                  : const Text('Send report'),
            ),
          ],
        ),
      ),
    );
  }
}
