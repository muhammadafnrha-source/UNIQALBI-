import 'package:flutter/material.dart';

/// The official UniQalbi logo, bundled by each app as
/// `assets/images/uniqalbi_logo.png`.
///
/// Sized squares keep the logo crisp in app bars, splash screens and startup
/// gates without shipping a second, differently cropped asset.
class UniQalbiLogo extends StatelessWidget {
  const UniQalbiLogo({
    super.key,
    this.size = 96,
    this.radius = 16,
    this.semanticLabel = 'UniQalbi logo',
  });

  final double size;
  final double radius;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.asset(
          'assets/images/uniqalbi_logo.png',
          width: size,
          height: size,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFFF8609),
              borderRadius: BorderRadius.circular(radius),
            ),
            child: Text(
              'UQ',
              style: TextStyle(
                color: Colors.white,
                fontSize: size * 0.36,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
