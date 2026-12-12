import 'package:material_ui/material_ui.dart';

import '../core/tokens.dart';

/// Grey `surface2` skeleton rows rendered at the real row height during the
/// initial user-initiated fetch — never a centred spinner over existing data.
class SkeletonRows extends StatelessWidget {
  const SkeletonRows({
    super.key,
    this.rows = 3,
    this.rowHeight = 56,
    this.gap = LKSpace.s12,
  });

  final int rows;
  final double rowHeight;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final c = LKColors.active;
    return Semantics(
      label: 'Loading',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < rows; i++) ...[
            if (i > 0) SizedBox(height: gap),
            Container(
              height: rowHeight,
              padding: const EdgeInsets.symmetric(
                horizontal: LKSpace.s16,
                vertical: LKSpace.s12,
              ),
              decoration: BoxDecoration(
                color: c.surface2,
                borderRadius: BorderRadius.circular(LKRadius.card),
                border: Border.all(color: c.hairline, width: 1),
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: Container(
                      height: 12,
                      decoration: BoxDecoration(
                        color: c.surface3,
                        borderRadius: BorderRadius.circular(LKRadius.pill),
                      ),
                    ),
                  ),
                  const Spacer(flex: 3),
                  Expanded(
                    flex: 2,
                    child: Container(
                      height: 12,
                      decoration: BoxDecoration(
                        color: c.surface3,
                        borderRadius: BorderRadius.circular(LKRadius.pill),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
