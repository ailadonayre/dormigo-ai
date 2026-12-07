import 'package:material_ui/material_ui.dart';

import '../services/waste_risk_service.dart';
import '../utils/theme.dart';

/// Small pill showing an item's waste-risk level, e.g. "High risk".
/// Renders nothing when [risk] is null (model not loaded).
class WasteRiskBadge extends StatelessWidget {
  final WasteRisk? risk;

  const WasteRiskBadge({super.key, required this.risk});

  @override
  Widget build(BuildContext context) {
    final r = risk;
    if (r == null) return const SizedBox.shrink();

    final (bg, fg, label) = switch (r.level) {
      WasteRiskLevel.high => (
        AppColors.alertBg,
        AppColors.alertText,
        'High risk',
      ),
      WasteRiskLevel.medium => (
        const Color(0xFFF6E2B3),
        const Color(0xFF9E6B00),
        'Med risk',
      ),
      WasteRiskLevel.low => (AppColors.paleGreen, AppColors.green, 'Low risk'),
    };

    return Tooltip(
      message: '${(r.risk * 100).round()}% chance this gets thrown away',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            color: fg,
          ),
        ),
      ),
    );
  }
}
