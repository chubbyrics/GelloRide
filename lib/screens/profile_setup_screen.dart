import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/theme.dart';
import '../services/auth.dart';
import 'auth_gate.dart';
import 'terms_screen.dart';

/// Asks for whatever is still missing: Terms, mobile number, selfie, and for
/// drivers the motorcycle details, license, OR/CR and a valid government ID.
class ProfileSetupScreen extends StatefulWidget {
  const ProfileSetupScreen({super.key, required this.session});
  final Session session;

  @override
  State<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen> {
  late List<String> _needs = List.of(widget.session.needs);
  final _phone = TextEditingController();
  final _plate = TextEditingController();
  final _vehicle = TextEditingController();
  final _color = TextEditingController();
  final _newPassword = TextEditingController();
  bool _agreed = false;
  String? _busy;
  String? _error;

  bool get _driver => widget.session.role == Role.driver;

  @override
  void dispose() {
    _phone.dispose();
    _plate.dispose();
    _vehicle.dispose();
    _color.dispose();
    _newPassword.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final s = await Auth.current();
    if (!mounted) return;
    if (s == null || s.needs.isEmpty) {
      restart(context);
      return;
    }
    setState(() {
      _needs = s.needs;
      _busy = null;
    });
  }

  Future<void> _run(String what, Future<void> Function() job) async {
    setState(() {
      _busy = what;
      _error = null;
    });
    try {
      await job();
      await _refresh();
    } on AuthError catch (e) {
      _fail(e.message);
    } catch (_) {
      _fail('That did not work. Check your internet and try again.');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _busy = null;
      _error = message;
    });
  }

  Future<void> _photo(String kind, ImageSource source) => _run(kind, () async {
    final big = kind != 'selfie';
    final XFile? shot;
    try {
      shot = await ImagePicker().pickImage(
        source: source,
        preferredCameraDevice: kind == 'selfie'
            ? CameraDevice.front
            : CameraDevice.rear,
        maxWidth: big ? 1600 : 900,
        maxHeight: big ? 1600 : 900,
        imageQuality: 75,
      );
    } catch (_) {
      throw const AuthError('The camera could not open. Check its permission.');
    }
    if (shot == null) return; // cancelled
    await Auth.uploadPhoto(kind, await shot.readAsBytes());
  });

  Widget _card({
    required IconData icon,
    required String title,
    required String help,
    required List<Widget> children,
    required String key,
  }) => Card(
    margin: const EdgeInsets.only(bottom: 14),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: Brand.blue),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: Brand.deep,
                  ),
                ),
              ),
              if (_busy == key)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(help, style: const TextStyle(color: Brand.muted)),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final busy = _busy != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Finish your profile'),
        actions: [
          TextButton(
            onPressed: busy ? null : () => signOut(context),
            child: const Text('Log out'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            _driver
                ? 'A few things before you can drive'
                : 'A few things before you can book',
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: Brand.deep,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _driver
                ? 'This keeps riders and drivers safe. An admin checks them before you go online.'
                : 'This keeps riders and passengers safe. You only do this once.',
            style: const TextStyle(color: Brand.muted),
          ),
          const SizedBox(height: 18),
          if (_needs.contains('password'))
            _card(
              key: 'password',
              icon: Icons.password,
              title: 'Choose a new password',
              help: 'You signed in with a temporary one. Use at least 8 characters.',
              children: [
                TextField(
                  controller: _newPassword,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'New password'),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () => _run(
                          'password',
                          () => Auth.choosePassword(_newPassword.text),
                        ),
                  child: const Text('Save password'),
                ),
              ],
            ),
          if (_needs.contains('terms'))
            _card(
              key: 'terms',
              icon: Icons.gavel,
              title: 'Terms and Conditions',
              help: 'Please read and agree to continue.',
              children: [
                TermsCheck(
                  value: _agreed,
                  onChanged: (v) => setState(() => _agreed = v),
                ),
                FilledButton(
                  onPressed: busy || !_agreed
                      ? null
                      : () => _run('terms', Auth.acceptTerms),
                  child: const Text('Agree and continue'),
                ),
              ],
            ),
          if (_needs.contains('phone'))
            _card(
              key: 'phone',
              icon: Icons.phone_android,
              title: 'Mobile number',
              help: 'Saved to your account, so you never type it again.',
              children: [
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Mobile number',
                    hintText: '09171234567',
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () => _run('phone', () => Auth.setPhone(_phone.text)),
                  child: const Text('Save number'),
                ),
              ],
            ),
          if (_needs.contains('vehicle'))
            _card(
              key: 'vehicle',
              icon: Icons.two_wheeler,
              title: 'Your motorcycle',
              help: 'Customers see this when you accept their booking.',
              children: [
                TextField(
                  controller: _plate,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: 'Plate number'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _vehicle,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Motorcycle model',
                    hintText: 'Honda Click 125',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _color,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Motorcycle color',
                    hintText: 'Red',
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () => _run(
                          'vehicle',
                          () => Auth.setVehicle(
                            _plate.text,
                            _vehicle.text,
                            _color.text,
                          ),
                        ),
                  child: const Text('Save motorcycle'),
                ),
              ],
            ),
          if (_needs.contains('selfie'))
            _card(
              key: 'selfie',
              icon: Icons.face,
              title: 'Selfie',
              help: 'Face the camera in good light. No hat or sunglasses.',
              children: [
                FilledButton.icon(
                  onPressed: busy
                      ? null
                      : () => _photo('selfie', ImageSource.camera),
                  icon: const Icon(Icons.photo_camera),
                  label: const Text('Take a selfie'),
                ),
              ],
            ),
          if (_needs.contains('license'))
            _card(
              key: 'license',
              icon: Icons.badge,
              title: "Driver's license",
              help: 'A clear photo of the front of your valid license. All the words must be readable.',
              children: [
                FilledButton.icon(
                  onPressed: busy
                      ? null
                      : () => _photo('license', ImageSource.camera),
                  icon: const Icon(Icons.photo_camera),
                  label: const Text('Take a photo'),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => _photo('license', ImageSource.gallery),
                  child: const Text('Choose from my photos'),
                ),
              ],
            ),
          for (final d in const [
            (
              'orcr',
              Icons.description,
              'OR/CR',
              'A clear photo of the motorcycle\'s Official Receipt and Certificate of Registration.',
            ),
            (
              'valid_id',
              Icons.credit_card,
              'Valid government ID',
              'Any valid ID with your photo, such as the National ID, UMID, passport or postal ID.',
            ),
          ])
            if (_needs.contains(d.$1))
              _card(
                key: d.$1,
                icon: d.$2,
                title: d.$3,
                help: d.$4,
                children: [
                  FilledButton.icon(
                    onPressed: busy
                        ? null
                        : () => _photo(d.$1, ImageSource.camera),
                    icon: const Icon(Icons.photo_camera),
                    label: const Text('Take a photo'),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => _photo(d.$1, ImageSource.gallery),
                    child: const Text('Choose from my photos'),
                  ),
                ],
              ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(_error!, style: const TextStyle(color: Brand.accent)),
            ),
        ],
      ),
    );
  }
}
