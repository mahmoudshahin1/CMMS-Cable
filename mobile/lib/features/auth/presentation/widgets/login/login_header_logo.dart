import 'package:flutter/material.dart';

/// White Energya logo + Cable CMMS lockup shown directly on the navy login header.
class LoginHeaderLogo extends StatelessWidget {
  final bool isDark;

  const LoginHeaderLogo({
    super.key,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Image.asset(
            'assets/images/energya_logo_white.png',
            height: 40,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Text(
              'energya',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Container(
            width: 1,
            height: 36,
            color: Colors.white.withValues(alpha: 0.30),
          ),
          const SizedBox(width: 12),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RichText(
                text: const TextSpan(
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.8,
                    height: 1.0,
                    color: Colors.white,
                  ),
                  children: [
                    TextSpan(text: 'CABLE MAINTENANCE'),
                    TextSpan(
                      text: '.',
                      style: TextStyle(color: Color(0xFFFF8A73)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'MAINTENANCE & OPERATIONS',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 8.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.1,
                  color: Colors.white.withValues(alpha: 0.78),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
