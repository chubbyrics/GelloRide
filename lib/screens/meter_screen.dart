import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../core/config.dart';
import '../core/fare.dart';
import '../core/meter.dart';
import '../core/theme.dart';
import '../services/geo.dart';

class MeterScreen extends StatefulWidget {
  const MeterScreen({super.key, this.service = Service.sakay});
  final Service service;

  @override
  State<MeterScreen> createState() => _MeterScreenState();
}

class _MeterScreenState extends State<MeterScreen> {
  late Service _service = widget.service;
  TripMeter _meter = TripMeter();
  final _clock = Stopwatch();
  StreamSubscription<Position>? _positions;
  Timer? _ticker;
  bool _starting = false;
  String? _error;

  bool get _running => _positions != null;

  LocationSettings get _settings {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        intervalDuration: const Duration(seconds: 2),
        // Keeps the meter counting while the screen is off.
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'GelloRide meter is running',
          notificationText: 'Tracking your trip distance',
          enableWakeLock: true,
        ),
      );
    }
    return AppleSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      allowBackgroundLocationUpdates: true,
      showBackgroundLocationIndicator: true,
    );
  }

  Future<void> _start() async {
    setState(() {
      _starting = true;
      _error = null;
    });
    final problem = await locationProblem();
    if (!mounted) return;
    if (problem != null) {
      setState(() {
        _starting = false;
        _error = problem;
      });
      return;
    }
    _meter = TripMeter();
    _clock
      ..reset()
      ..start();
    _positions = Geolocator.getPositionStream(locationSettings: _settings)
        .listen(
          (p) => setState(() {
            _error = null;
            _meter.add(Fix(p.latitude, p.longitude, p.accuracy, p.timestamp));
          }),
          onError: (Object _) =>
              setState(() => _error = 'GPS signal lost. Check your Location.'),
        );
    _ticker = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() {}),
    );
    setState(() => _starting = false);
  }

  void _release() {
    _positions?.cancel();
    _positions = null;
    _ticker?.cancel();
    _clock.stop();
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Stop the meter?'),
        content: const Text('Leaving this screen ends the current trip.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Keep running'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Stop and leave'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) {
      setState(_release);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.pop(context);
      });
    }
  }

  String _time(Duration d) =>
      '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  Widget _stat(String label, String value) => Expanded(
    child: Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Column(
          children: [
            Text(
              value,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: Brand.navy,
              ),
            ),
            Text(label, style: const TextStyle(color: Brand.slate)),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final rate = rates[_service]!;
    final status =
        _error ??
        (_running
            ? (_meter.hasSignal
                  ? 'Meter running'
                  : 'Waiting for a good GPS signal...')
            : _clock.elapsed > Duration.zero
            ? 'Trip finished'
            : 'Press start when the trip begins');

    return PopScope(
      canPop: !_running,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Fare meter')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<Service>(
              segments: [
                for (final s in Service.values)
                  ButtonSegment(value: s, label: Text(s.label)),
              ],
              selected: {_service},
              onSelectionChanged: _running
                  ? null
                  : (v) => setState(() => _service = v.first),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 32),
              decoration: BoxDecoration(
                color: Brand.navy,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                children: [
                  Text(
                    '₱${rate.fare(_meter.km, _meter.waiting)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 72,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    status,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Brand.peach),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _stat('km', _meter.km.toStringAsFixed(2)),
                _stat('trip time', _time(_clock.elapsed)),
                _stat('waiting', _time(_meter.waiting)),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: _running ? Brand.terracotta : Brand.navy,
              ),
              onPressed: _starting
                  ? null
                  : _running
                  ? () => setState(_release)
                  : _start,
              child: Text(_running ? 'Stop' : 'Start trip'),
            ),
            const SizedBox(height: 16),
            Text(
              '₱${rate.base.toStringAsFixed(0)} for the first '
              '${rate.includedKm.toStringAsFixed(0)} km, then '
              '₱${rate.perKm.toStringAsFixed(0)} per km. Waiting '
              '₱${rate.perWaitMin.toStringAsFixed(0)} per minute.'
              '${rate.serviceFee > 0 ? ' Service fee ₱${rate.serviceFee.toStringAsFixed(0)}.' : ''}'
              '\nSample rates for testing.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Brand.slate),
            ),
          ],
        ),
      ),
    );
  }
}
