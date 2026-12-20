import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Asks for 1 to 5 stars and an optional comment. Null means "later".
Future<({int stars, String comment})?> askRating(BuildContext context) async {
  var stars = 5;
  final comment = TextEditingController();
  final send = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setStars) => AlertDialog(
        title: const Text('Rate your rider'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 1; i <= 5; i++)
                  IconButton(
                    tooltip: '$i stars',
                    onPressed: () => setStars(() => stars = i),
                    icon: Icon(
                      i <= stars ? Icons.star : Icons.star_border,
                      color: Brand.accent,
                      size: 32,
                    ),
                  ),
              ],
            ),
            TextField(
              controller: comment,
              maxLength: 300,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Comment (optional)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Later'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Send'),
          ),
        ],
      ),
    ),
  );
  final text = comment.text;
  comment.dispose();
  return send == true ? (stars: stars, comment: text) : null;
}
