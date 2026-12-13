import 'package:flutter/material.dart';

import '../core/booking.dart';
import '../core/config.dart';
import '../core/theme.dart';
import '../services/payments.dart';

const paymentIcons = {
  Payment.cash: Icons.payments,
  Payment.gcash: Icons.account_balance_wallet,
  Payment.maya: Icons.wallet,
  Payment.card: Icons.credit_card,
};

/// Money goes straight to the rider or business; the app charges nothing.
String paymentHint(Payment p) {
  if (p == Payment.cash) return 'Pay the rider in cash';
  if (Payments.usesPayMongo) return 'Pay securely online after you book';
  if (p == Payment.card) return 'Not available yet';
  final number = p == Payment.gcash ? gcashNumber : mayaNumber;
  return number.isEmpty
      ? 'Ask the rider for the ${p.label} number'
      : 'Send to $number';
}

Future<Payment?> pickPayment(BuildContext context, Payment selected) =>
    showModalBottomSheet<Payment>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final p in Payments.methods)
              ListTile(
                leading: Icon(paymentIcons[p], color: Brand.blue),
                title: Text(p.label),
                subtitle: Text(paymentHint(p)),
                trailing: p == selected ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(c, p),
              ),
          ],
        ),
      ),
    );
