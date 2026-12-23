import 'package:flutter/material.dart';
import 'package:ridex/features/driver_application/presentation/screens/become_driver_screen.dart';

/// Compatibility entry point for older callers; the Heritage presentation is
/// the sole application form and submits through the Phase 10 repository.
class DriverApplicationSubmitScreen extends StatelessWidget {
  const DriverApplicationSubmitScreen({super.key});

  @override
  Widget build(BuildContext context) => const BecomeDriverScreen();
}
