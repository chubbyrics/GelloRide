import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/config.dart';
import '../core/theme.dart';
import '../services/api.dart';
import '../services/auth.dart';
import '../services/payments.dart';
import '../services/safety.dart';
import 'auth_gate.dart';
import 'earnings_screen.dart';
import 'meter_screen.dart';
import 'payments.dart';
import 'terms_screen.dart';
import 'fingerprint_tile.dart';

class AccountTab extends StatefulWidget {
  const AccountTab({super.key, required this.session});
  final Session session;

  @override
  State<AccountTab> createState() => _AccountTabState();
}

class _AccountTabState extends State<AccountTab> {
  late Session _s = widget.session;
  int _version = 0;
  bool _busy = false;
  String? _error;
  Map<String, String>? _headers;

  @override
  void initState() {
    super.initState();
    if (isOnline) {
      Api.authHeaders().then((h) {
        if (mounted) setState(() => _headers = h);
      });
      Auth.current().then((s) {
        if (mounted && s != null) setState(() => _s = s);
      });
    }
  }

  Future<void> _retake() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final shot = await ImagePicker().pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.front,
        maxWidth: 900,
        maxHeight: 900,
        imageQuality: 75,
      );
      if (shot != null) {
        await Auth.uploadPhoto('selfie', await shot.readAsBytes());
        _version++;
        final s = await Auth.current();
        if (s != null) _s = s;
      }
    } on AuthError catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'The camera could not open. Check its permission.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _delete() async {
    final password = TextEditingController();
    final confirm = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete your account?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'This removes your name, contact details, photos, documents, messages and location history for good. '
                'Trip and fare records stay, without your name or contact. It cannot be undone.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: password,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Password',
                  helperText: 'Signed in with Google? Leave this empty.',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: confirm,
                decoration: const InputDecoration(labelText: 'Type DELETE'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Keep my account'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, confirm.text.trim() == 'DELETE'),
            child: const Text('Delete', style: TextStyle(color: Brand.accent)),
          ),
        ],
      ),
    );
    final pw = password.text;
    password.dispose();
    confirm.dispose();
    if (go != true || !mounted) return;
    try {
      await Safety.deleteAccount(pw);
      if (mounted) restart(context);
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, 'Could not delete. Check your internet.');
    }
  }

  Widget _avatar() {
    const fallback = CircleAvatar(
      radius: 48,
      backgroundColor: Brand.blue,
      foregroundColor: Colors.white,
      child: Icon(Icons.person, size: 52),
    );
    if (!isOnline || _headers == null) return fallback;
    return ClipOval(
      child: Image.network(
        '$apiUrl/me/photo/selfie?v=$_version',
        headers: _headers,
        width: 96,
        height: 96,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stack) => fallback,
      ),
    );
  }

  Widget _doc(String label, String kind) {
    final ok = _s.photos.contains(kind);
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        ok ? Icons.check_circle : Icons.error_outline,
        color: ok ? Colors.green : Brand.accent,
      ),
      title: Text(label),
      trailing: Text(
        ok ? 'Submitted' : 'Missing',
        style: const TextStyle(color: Brand.muted),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final driver = _s.role == Role.driver;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Center(child: _avatar()),
        const SizedBox(height: 10),
        Center(
          child: Text(
            _s.name,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: Brand.deep,
            ),
          ),
        ),
        Center(
          child: Text(
            _s.role.label,
            style: const TextStyle(color: Brand.muted),
          ),
        ),
        if (isOnline && _s.role != Role.admin)
          Center(
            child: TextButton.icon(
              onPressed: _busy ? null : _retake,
              icon: const Icon(Icons.photo_camera),
              label: Text(_busy ? 'Please wait...' : 'Retake selfie'),
            ),
          ),
        if (_error != null)
          Center(
            child: Text(_error!, style: const TextStyle(color: Brand.accent)),
          ),
        const SizedBox(height: 8),
        if (_s.phone.isNotEmpty)
          Card(
            child: ListTile(
              leading: const Icon(Icons.phone_android, color: Brand.blue),
              title: const Text('Mobile number'),
              subtitle: Text(_s.phone),
            ),
          ),
        if (driver && _s.plate.isNotEmpty)
          Card(
            child: ListTile(
              leading: const Icon(Icons.two_wheeler, color: Brand.blue),
              title: Text('${_s.color} ${_s.vehicle}'.trim()),
              subtitle: Text('Plate ${_s.plate}'),
            ),
          ),
        if (driver && isOnline)
          Card(
            child: ListTile(
              leading: const Icon(Icons.payments_outlined, color: Brand.blue),
              title: const Text('My earnings'),
              subtitle: const Text('Weekly income and the GelloRide share'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const EarningsScreen()),
              ),
            ),
          ),
        if (driver && isOnline)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'My documents',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: Brand.deep,
                    ),
                  ),
                  _doc('Selfie', 'selfie'),
                  _doc("Driver's license", 'license'),
                  _doc('OR/CR', 'orcr'),
                  _doc('Valid government ID', 'valid_id'),
                ],
              ),
            ),
          ),
        if (_s.role != Role.admin) FingerprintTile(userId: _s.id),
        if (!isOnline)
          const Card(
            child: ListTile(
              leading: Icon(Icons.cloud_off, color: Brand.accent),
              title: Text('Demo mode'),
              subtitle: Text('Data is saved on this phone only.'),
            ),
          ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.speed, color: Brand.blue),
            title: const Text('Fare meter'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const MeterScreen()),
            ),
          ),
        ),
        if (_s.role == Role.customer)
          for (final p in Payments.methods)
            Card(
              child: ListTile(
                leading: Icon(paymentIcons[p], color: Brand.blue),
                title: Text(p.label),
                subtitle: Text(paymentHint(p)),
              ),
            ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.gavel, color: Brand.blue),
            title: const Text('Terms and Conditions'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const TermsScreen()),
            ),
          ),
        ),
        if (isOnline)
          Card(
            child: ListTile(
              leading: const Icon(Icons.privacy_tip, color: Brand.blue),
              title: const Text('Privacy Policy'),
              trailing: const Icon(Icons.open_in_new),
              onTap: () => launchUrl(
                Uri.parse('$apiUrl/privacy'),
                mode: LaunchMode.externalApplication,
              ),
            ),
          ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => signOut(context),
          icon: const Icon(Icons.logout),
          label: const Text('Log out'),
        ),
        if (isOnline && _s.role != Role.admin)
          TextButton.icon(
            onPressed: _delete,
            style: TextButton.styleFrom(foregroundColor: Brand.accent),
            icon: const Icon(Icons.delete_forever),
            label: const Text('Delete my account'),
          ),
      ],
    );
  }
}
