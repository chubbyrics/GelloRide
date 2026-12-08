import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/auth.dart';
import 'auth_gate.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.role});
  final Role role;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();
  bool _registering = false;
  bool _hidden = true;
  bool _busy = false;
  String? _error;

  bool get _isCustomer => widget.role == Role.customer;

  @override
  void dispose() {
    _name.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final session = _registering
        ? await Auth.register(_name.text, _user.text, _password.text)
        : await Auth.login(widget.role, _user.text, _password.text);
    if (!mounted) return;
    if (session != null) return restart(context);
    setState(() {
      _busy = false;
      _error = _registering
          ? 'That mobile number already has an account.'
          : 'Wrong login details.';
    });
  }

  String? _required(String? v) =>
      v == null || v.trim().isEmpty ? 'Required' : null;

  @override
  Widget build(BuildContext context) {
    final staff = demoStaff[widget.role];
    return Scaffold(
      appBar: AppBar(title: Text('${widget.role.label} login')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: heroGradient,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                children: [
                  Icon(
                    switch (widget.role) {
                      Role.customer => Icons.person,
                      Role.driver => Icons.two_wheeler,
                      Role.admin => Icons.admin_panel_settings,
                    },
                    size: 56,
                    color: Colors.white,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _registering
                        ? 'Create your account'
                        : 'Welcome to GelloRide',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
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
              keyboardType: _isCustomer
                  ? TextInputType.phone
                  : TextInputType.text,
              autocorrect: false,
              validator: (v) {
                if (_registering &&
                    !RegExp(r'^09\d{9}$').hasMatch(v?.trim() ?? '')) {
                  return 'Use an 11-digit number starting with 09';
                }
                return _required(v);
              },
              decoration: InputDecoration(
                labelText: _isCustomer ? 'Mobile number' : 'Username',
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _password,
              obscureText: _hidden,
              validator: (v) => _registering && (v?.length ?? 0) < 6
                  ? 'At least 6 characters'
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
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: Text(_registering ? 'Sign up' : 'Log in'),
            ),
            if (_isCustomer)
              TextButton(
                onPressed: () => setState(() {
                  _registering = !_registering;
                  _error = null;
                }),
                child: Text(
                  _registering
                      ? 'I already have an account'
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
