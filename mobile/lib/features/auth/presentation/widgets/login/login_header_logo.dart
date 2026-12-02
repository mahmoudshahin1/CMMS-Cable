import 'package:flutter/material.dart';

/// Real Energya logo inside a white rounded chip, shown at the top of the
/// gradient login header.
class LoginHeaderLogo extends StatelessWidget {
  final bool isDark;

  const LoginHeaderLogo({
    super.key,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.10),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Image.asset(
        'assets/images/logo.png',
        height: 34,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const Text(
          'Energya Cables',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w900,
            color: Color(0xFF0C4595),
          ),
        ),
      ),
    );
  }
}
