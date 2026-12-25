import 'package:flutter/material.dart';

import '../core/theme.dart';

const customerCancelReasons = [
  'The rider is taking too long',
  'I booked by mistake',
  'I changed my plans',
  'I found another ride',
  'Wrong pickup or destination',
];

const riderCancelReasons = [
  'The customer is not at the pickup',
  'The customer is not answering',
  'I cannot reach the pickup point',
  'Problem with my motorcycle',
  'Emergency',
];

/// Asks why a trip is being cancelled. Returns the reason, or null if the
/// person chose to keep the trip.
Future<String?> askCancelReason(
  BuildContext context, {
  required bool rider,
  required String title,
  String? message,
  String confirm = 'Cancel booking',
}) {
  final reasons = rider ? riderCancelReasons : customerCancelReasons;
  return showDialog<String>(
    context: context,
    builder: (c) {
      String? pick;
      final other = TextEditingController();
      return StatefulBuilder(
        builder: (c, setState) {
          final text = pick == 'Other' ? other.text.trim() : pick;
          return AlertDialog(
            title: Text(title),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (message != null && message.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        message,
                        style: const TextStyle(color: Brand.muted),
                      ),
                    ),
                  const Text(
                    'Why are you cancelling?',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  RadioGroup<String>(
                    groupValue: pick,
                    onChanged: (v) => setState(() => pick = v),
                    child: Column(
                      children: [
                        for (final r in [...reasons, 'Other'])
                          RadioListTile<String>(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(r),
                            value: r,
                          ),
                      ],
                    ),
                  ),
                  if (pick == 'Other')
                    TextField(
                      controller: other,
                      maxLength: 150,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Tell us the reason',
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Keep it'),
              ),
              TextButton(
                onPressed: text == null || text.length < 2
                    ? null
                    : () => Navigator.pop(c, text),
                child: Text(confirm),
              ),
            ],
          );
        },
      );
    },
  );
}
