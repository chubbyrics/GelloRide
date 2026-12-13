import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme.dart';

const _seenKey = 'intro_seen';

Future<bool> introSeen() async {
  try {
    return (await SharedPreferences.getInstance()).getBool(_seenKey) ?? false;
  } catch (_) {
    return true;
  }
}

Future<void> markIntroSeen() async {
  try {
    await (await SharedPreferences.getInstance()).setBool(_seenKey, true);
  } catch (_) {}
}

/// Three short slides shown the first time the app opens.
class IntroScreen extends StatefulWidget {
  const IntroScreen({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<IntroScreen> createState() => _IntroScreenState();
}

class _IntroScreenState extends State<IntroScreen>
    with SingleTickerProviderStateMixin {
  static const _slides = [
    (
      title: 'Ride across Southern Leyte',
      text:
          'Pick your pickup and destination and see the price before you book.',
    ),
    (
      title: 'Pabili and Padala',
      text: 'Need something bought or delivered? Send a rider in a few taps.',
    ),
    (
      title: 'Track and pay your way',
      text: 'Watch your rider arrive on the map. Pay by GCash, Maya, card or cash.',
    ),
  ];

  final _pages = PageController();
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  )..repeat();
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    _loop.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    await markIntroSeen();
    widget.onDone();
  }

  void _next() {
    if (_page == _slides.length - 1) {
      _finish();
    } else {
      _pages.nextPage(
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = _page == _slides.length - 1;
    return Scaffold(
      body: Container(
        decoration: brandBackground,
        child: SafeArea(
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 200),
                  opacity: last ? 0 : 1,
                  child: TextButton(
                    onPressed: last ? null : _finish,
                    child: const Text('Skip'),
                  ),
                ),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _pages,
                  itemCount: _slides.length,
                  onPageChanged: (i) => setState(() => _page = i),
                  itemBuilder: (context, i) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(
                      children: [
                        Expanded(
                          child: AnimatedBuilder(
                            animation: _loop,
                            builder: (_, __) =>
                                _Scene(index: i, t: _loop.value),
                          ),
                        ),
                        Text(
                          _slides[i].title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            color: Brand.deep,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _slides[i].text,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 16,
                            height: 1.4,
                            color: Brand.muted,
                          ),
                        ),
                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < _slides.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: i == _page ? 26 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: i == _page
                            ? Brand.blue
                            : Brand.sky.withAlpha(110),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 20, 28, 24),
                child: SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: FilledButton(
                    onPressed: _next,
                    child: Text(last ? 'Get started' : 'Next'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The looping picture for each slide, drawn from icons so it needs no files.
class _Scene extends StatelessWidget {
  const _Scene({required this.index, required this.t});

  final int index;
  final double t;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth;
      final h = box.maxHeight;
      final wave = math.sin(t * 2 * math.pi);
      Widget bubble(IconData icon, Color color, double size) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          boxShadow: const [
            BoxShadow(
              color: Color(0x22000000),
              blurRadius: 12,
              offset: Offset(0, 5),
            ),
          ],
        ),
        child: Icon(icon, color: Colors.white, size: size * 0.5),
      );
      Widget tag(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 8)],
        ),
        child: Text(
          text,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            color: Brand.deep,
          ),
        ),
      );
      final backdrop = Center(
        child: Container(
          width: math.min(w, h) * 0.9,
          height: math.min(w, h) * 0.9,
          decoration: const BoxDecoration(
            color: Brand.ice,
            shape: BoxShape.circle,
          ),
        ),
      );
      switch (index) {
        case 0:
          // A car drives from the pickup pin to the destination pin.
          final x = Curves.easeInOut.transform(t);
          final left = 40.0 + (w - 160) * x;
          return Stack(
            alignment: Alignment.center,
            children: [
              backdrop,
              Positioned(
                left: 24,
                right: 24,
                top: h / 2 + 22,
                child: Container(
                  height: 6,
                  decoration: BoxDecoration(
                    color: Brand.sky.withAlpha(140),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
              Positioned(
                left: 8,
                top: h / 2 - 34,
                child: const Icon(
                  Icons.trip_origin,
                  color: Brand.blue,
                  size: 34,
                ),
              ),
              Positioned(
                right: 8,
                top: h / 2 - 48,
                child: const Icon(
                  Icons.location_on,
                  color: Brand.accent,
                  size: 48,
                ),
              ),
              Positioned(
                left: left,
                top: h / 2 - 34,
                child: bubble(Icons.directions_car, Brand.blue, 64),
              ),
              Positioned(
                top: h * 0.12 + wave * 4,
                child: Opacity(
                  opacity: x < 0.15 ? x / 0.15 : 1,
                  child: tag('Est. fare ₱85'),
                ),
              ),
            ],
          );
        case 1:
          // Shopping bag and parcel float in turns.
          return Stack(
            alignment: Alignment.center,
            children: [
              backdrop,
              Transform.translate(
                offset: Offset(-w * 0.2, wave * 10 - 5),
                child: bubble(Icons.shopping_bag, Brand.accent, 92),
              ),
              Transform.translate(
                offset: Offset(w * 0.2, -wave * 10 + 20),
                child: bubble(Icons.inventory_2, Brand.blue, 92),
              ),
              Positioned(
                top: h * 0.14 + wave * 4,
                left: w * 0.12,
                child: tag('Pabili'),
              ),
              Positioned(
                bottom: h * 0.14 - wave * 4,
                right: w * 0.12,
                child: tag('Padala'),
              ),
              Transform.translate(
                offset: Offset(0, -h * 0.28),
                child: Transform.rotate(
                  angle: wave * 0.2,
                  child: const Icon(
                    Icons.two_wheeler,
                    color: Brand.deep,
                    size: 40,
                  ),
                ),
              ),
            ],
          );
        default:
          // The rider approaches the pin while the pin pulses.
          final pulse = t;
          final approach = Curves.easeOut.transform(t);
          return Stack(
            alignment: Alignment.center,
            children: [
              backdrop,
              for (final p in [pulse, (pulse + 0.5) % 1])
                Container(
                  width: 40 + 150 * p,
                  height: 40 + 150 * p,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Brand.blue.withAlpha((160 * (1 - p)).round()),
                      width: 3,
                    ),
                  ),
                ),
              const Icon(Icons.location_on, color: Brand.accent, size: 52),
              Transform.translate(
                offset: Offset(
                  -w * 0.34 * (1 - approach),
                  h * 0.2 * (1 - approach) - 10,
                ),
                child: bubble(Icons.two_wheeler, Brand.blue, 56),
              ),
              Positioned(
                top: h * 0.1 + wave * 4,
                child: tag('Rider arrives in 4 min'),
              ),
              Positioned(
                bottom: h * 0.08,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    tag('GCash'),
                    const SizedBox(width: 6),
                    tag('Maya'),
                    const SizedBox(width: 6),
                    tag('Cash'),
                  ],
                ),
              ),
            ],
          );
      }
    },
  );
}
