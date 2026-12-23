import 'package:flutter/material.dart';

import 'package:url_launcher/url_launcher.dart';

import '../core/config.dart';
import '../core/theme.dart';
import '../services/auth.dart';

/// Terms and Conditions and Privacy Notice.
/// Plain-language draft for testing. Have a lawyer review it before launch.
class TermsScreen extends StatelessWidget {
  const TermsScreen({super.key});

  static const _sections = <(String, String)>[
    (
      '1. About GelloRide',
      'GelloRide connects passengers with independent motorcycle and vehicle '
          'drivers in Southern Leyte for rides, pabili (buy for me) and padala '
          '(deliver for me). GelloRide is a booking platform. Drivers are '
          'independent and are not employees of GelloRide.',
    ),
    (
      '2. Your account',
      'Give true information. Keep your password private. You are responsible '
          'for what happens under your account. One person, one account.',
    ),
    (
      '3. Fares and payment',
      'You see an estimated fare before you book. The fare is based on distance '
          'and the service you choose, and the meter during the trip follows the '
          'same rates. For now you pay the driver in cash unless the app shows '
          'another method. Tolls, parking and purchases for pabili are paid by '
          'the passenger.',
    ),
    (
      '4. Safety rules',
      'Passengers: be at the pickup point, be respectful, and do not carry '
          'illegal or dangerous items. Drivers: carry a valid license and '
          'registration, drive safely, follow traffic laws, wear a helmet and '
          'provide one to the passenger. We may suspend any account that puts '
          'people at risk.\n\nAccidents and insurance: GelloRide has just '
          'started and is still working on insurance for drivers and '
          'passengers. We plan to offer Palawan Life accident insurance for '
          'drivers soon. Until insurance is in place, and to the extent '
          'allowed by law, GelloRide is not liable for any accident, injury, '
          'death, or loss or damage to property that happens to a driver, a '
          'passenger or anyone else during a trip. By using the app you accept '
          'this. Please ride and drive carefully.',
    ),
    (
      '5. Driver requirements',
      'Drivers must give a mobile number, selfie, motorcycle model, color and '
          'plate number, a valid driver\'s license, the motorcycle\'s OR/CR, and '
          'one valid government ID (a National ID is fine). An admin checks '
          'these before the driver can go online.',
    ),
    (
      '6. Cancellations',
      'You may cancel or change a booking before the trip starts. Repeated '
          'cancellations or no-shows may limit your account.',
    ),
    (
      '7. Your data (Privacy Notice)',
      'We collect your name, email, mobile number, selfie, your location while '
          'you use the app, and your bookings. Drivers also give document '
          'photos. We use them to run the service, keep trips safe, show your '
          'name, selfie and rating to the other person on your trip, and let '
          'the admin verify drivers. Document photos are seen only by the '
          'GelloRide admin. Trip chat messages are deleted when the trip ends. '
          'We do not sell your data. We handle it as required by the Data '
          'Privacy Act of 2012 (RA 10173). You may ask us to correct or delete '
          'your data.',
    ),
    (
      '8. Location',
      'The app uses your phone\'s GPS to set your pickup point, show the '
          'driver on the map, and run the fare meter. Drivers\' location is '
          'shared with the passenger only during an active trip.',
    ),
    (
      '9. Changes',
      'We may update these terms. If we do, the app will ask you to accept '
          'them again.',
    ),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Terms and Conditions')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Terms and Conditions and Privacy Notice',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: Brand.deep,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Test version. To be reviewed by a lawyer before launch.',
          style: TextStyle(color: Brand.muted),
        ),
        for (final (title, body) in _sections) ...[
          const SizedBox(height: 18),
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              color: Brand.deep,
            ),
          ),
          const SizedBox(height: 4),
          Text(body, style: const TextStyle(height: 1.4)),
        ],
        const SizedBox(height: 18),
        if (isOnline)
          OutlinedButton.icon(
            onPressed: () => launchUrl(
              Uri.parse('$apiUrl/privacy'),
              mode: LaunchMode.externalApplication,
            ),
            icon: const Icon(Icons.privacy_tip),
            label: const Text('Read the Privacy Policy'),
          ),
        const SizedBox(height: 24),
      ],
    ),
  );
}

/// A tick box with "I agree to the Terms and Conditions" and a link to read.
class TermsCheck extends StatelessWidget {
  const TermsCheck({
    super.key,
    required this.value,
    required this.onChanged,
    this.error = false,
  });
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool error;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Checkbox(
            value: value,
            onChanged: (v) => onChanged(v ?? false),
            isError: error,
          ),
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('I agree to the '),
                GestureDetector(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const TermsScreen(),
                    ),
                  ),
                  child: const Text(
                    'Terms and Conditions',
                    style: TextStyle(
                      color: Brand.blue,
                      fontWeight: FontWeight.w700,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      if (error)
        const Padding(
          padding: EdgeInsets.only(left: 12),
          child: Text(
            'Please tick the box to continue.',
            style: TextStyle(color: Brand.accent, fontSize: 12),
          ),
        ),
    ],
  );
}
