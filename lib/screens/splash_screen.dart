import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Opening page: the GelloRide artwork with a loading bar.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  static const _top = Color(0xFFE4E5DD);
  static const _bottom = Color(0xFFE9E1D0);

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Stack(
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [_top, _bottom],
            ),
          ),
          child: SizedBox.expand(),
        ),
        Center(
          child: AspectRatio(
            aspectRatio: 736 / 1319,
            // Softens the picture's top and bottom edges into the backdrop.
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Colors.white,
                  Colors.white,
                  Colors.transparent,
                ],
                stops: [0, 0.06, 0.94, 1],
              ).createShader(rect),
              child: Image.asset('assets/images/splash.jpg', fit: BoxFit.fill),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 190,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: const LinearProgressIndicator(
                        minHeight: 7,
                        color: Brand.blue,
                        backgroundColor: Colors.white70,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Loading...',
                    style: TextStyle(
                      color: Brand.deep,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
