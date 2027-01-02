import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/theme.dart';
import '../services/auth.dart';
import 'auth_gate.dart';
import 'terms_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.role,
    this.startRegistering = false,
  });
  final Role role;
  final bool startRegistering;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();
  final _phone = TextEditingController();
  final _plate = TextEditingController();
  final _vehicle = TextEditingController();
  final _color = TextEditingController();
  bool _agreed = false;
  bool _agreeError = false;
  late bool _registering = widget.startRegistering;
  bool _hidden = true;
  bool _busy = false;
  String? _message;

  bool get _isCustomer => widget.role == Role.customer;
  bool get _usesEmail => isOnline || _isCustomer;

  /// Customers sign up here. Drivers can apply when the server is connected.
  bool get _canRegister =>
      _isCustomer || (isOnline && widget.role == Role.driver);

  @override
  void dispose() {
    _name.dispose();
    _user.dispose();
    _password.dispose();
    _phone.dispose();
    _plate.dispose();
    _vehicle.dispose();
    _color.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final valid = _form.currentState!.validate();
    if (_registering && !_agreed) {
      setState(() => _agreeError = true);
      return;
    }
    if (!valid) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (_registering) {
        final confirm = await Auth.register(
          _name.text,
          _user.text,
          _password.text,
          role: widget.role,
          phone: _phone.text,
          plate: _plate.text,
          vehicle: _vehicle.text,
          color: _color.text,
          acceptTerms: _agreed,
        );
        if (!mounted) return;
        if (confirm) {
          setState(() {
            _busy = false;
            _registering = false;
            _message = 'Check your email to confirm, then log in.';
          });
          return;
        }
      } else {
        await Auth.login(widget.role, _user.text, _password.text);
      }
      if (mounted) restart(context);
    } on AuthError catch (e) {
      _fail(e.message);
    } catch (_) {
      _fail('Could not connect. Check your internet.');
    }
  }

  Future<void> _google() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await Auth.google(role: widget.role);
      if (mounted) restart(context);
    } on AuthError catch (e) {
      _fail(e.message);
    } catch (_) {
      _fail('Google sign-in failed. Please try again.');
    }
  }

  Future<void> _forgot() async {
    final email = TextEditingController(text: _user.text.trim());
    final send = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Forgot password?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Send your request, then message the GelloRide team. They will '
              'check it is you and give you a temporary password.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: email,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Your email'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Send request'),
          ),
        ],
      ),
    );
    final address = email.text.trim();
    if (send != true || address.isEmpty || !mounted) return;
    try {
      await Auth.forgot(address);
      if (mounted) {
        setState(
          () => _message = 'Request sent. Please message the GelloRide team.',
        );
      }
    } on AuthError catch (e) {
      _fail(e.message);
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
    });
  }

  /// Philippine mobile: 09171234567, +639171234567 or 639171234567.
  String? _phoneCheck(String? v) {
    final d = (v ?? '').replaceAll(RegExp(r'[\s\-()]'), '');
    return RegExp(r'^(09|\+639|639)\d{9}$').hasMatch(d)
        ? null
        : 'Enter a mobile number like 09171234567';
  }

  String? _required(String? v) =>
      v == null || v.trim().isEmpty ? 'Required' : null;

  @override
  Widget build(BuildContext context) {
    final staff = isOnline ? null : demoStaff[widget.role];
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              _registering
                  ? (widget.role == Role.driver
                        ? 'Create a rider account'
                        : 'Create your passenger account')
                  : _isCustomer
                  ? 'Log in with email'
                  : 'Rider login',
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                color: Brand.deep,
              ),
            ),
            const SizedBox(height: 24),
            if (_registering) ...[
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                validator: _required,
                decoration: const InputDecoration(labelText: 'Full name'),
              ),
              const SizedBox(height: 12),
            ],
            TextFormField(
              controller: _user,
              keyboardType: _usesEmail
                  ? TextInputType.emailAddress
                  : TextInputType.text,
              autocorrect: false,
              validator: (v) {
                if (_registering && !(v ?? '').contains('@')) {
                  return 'Enter a valid email';
                }
                return _required(v);
              },
              decoration: InputDecoration(
                labelText: _usesEmail ? 'Email' : 'Username',
              ),
            ),
            const SizedBox(height: 12),
            if (_registering) ...[
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                validator: _phoneCheck,
                decoration: const InputDecoration(
                  labelText: 'Mobile number',
                  hintText: '09171234567',
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (_registering && widget.role == Role.driver) ...[
              TextFormField(
                controller: _plate,
                textCapitalization: TextCapitalization.characters,
                validator: _required,
                decoration: const InputDecoration(labelText: 'Plate number'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _vehicle,
                textCapitalization: TextCapitalization.words,
                validator: _required,
                decoration: const InputDecoration(
                  labelText: 'Motorcycle model',
                  hintText: 'Honda Click 125',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _color,
                textCapitalization: TextCapitalization.words,
                validator: _required,
                decoration: const InputDecoration(
                  labelText: 'Motorcycle color',
                  hintText: 'Red',
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextFormField(
              controller: _password,
              obscureText: _hidden,
              validator: (v) => _registering && (v?.length ?? 0) < 8
                  ? 'At least 8 characters'
                  : _required(v),
              decoration: InputDecoration(
                labelText: 'Password',
                suffixIcon: IconButton(
                  tooltip: 'Show password',
                  onPressed: () => setState(() => _hidden = !_hidden),
                  icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
                ),
              ),
            ),
            if (!_registering && isOnline)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _busy ? null : _forgot,
                  child: const Text('Forgot password?'),
                ),
              ),
            if (_registering && isOnline)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  widget.role == Role.driver
                      ? 'Next, you will add a selfie, your driver\'s license, the OR/CR and one valid government ID (National ID is fine).'
                      : 'Next, you will take a quick selfie so riders know who they are picking up.',
                  style: const TextStyle(color: Brand.muted),
                ),
              ),
            if (_registering)
              TermsCheck(
                value: _agreed,
                error: _agreeError && !_agreed,
                onChanged: (v) => setState(() {
                  _agreed = v;
                  _agreeError = false;
                }),
              ),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _message!,
                  style: const TextStyle(color: Brand.accent),
                ),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: Text(_registering ? 'Sign up' : 'Log in'),
            ),
            if (!_isCustomer &&
                isOnline &&
                googleServerClientId.isNotEmpty) ...[
              const SizedBox(height: 4),
              OutlinedButton.icon(
                onPressed: _busy ? null : _google,
                icon: const Text(
                  'G',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                ),
                label: const Text('Continue with Google'),
              ),
              if (_registering)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'With Google you will add your mobile number, motorcycle and documents next.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Brand.muted),
                  ),
                ),
            ],
            if (_canRegister)
              TextButton(
                onPressed: () => setState(() {
                  _registering = !_registering;
                  _message = null;
                }),
                child: Text(
                  _registering
                      ? 'I already have an account'
                      : widget.role == Role.driver
                      ? 'New rider? Create a rider account'
                      : 'New here? Create an account',
                ),
              ),
            if (staff != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  'Test account: ${staff.user} / ${staff.password}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Brand.muted),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
