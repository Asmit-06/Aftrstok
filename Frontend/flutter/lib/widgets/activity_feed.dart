import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/format.dart';
import '../core/tokens.dart';

/// App-bar bell button showing unread realtime event count and opening the
/// right-side activity panel.
class ActivityBellButton extends StatelessWidget {
  const ActivityBellButton({super.key, required this.state});

  final LoopKitchenState state;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final c = LKColors.active;
          final unread = state.unreadActivity;
          return IconButton(
            tooltip: unread > 0
                ? 'Network activity ($unread unread)'
                : 'Network activity',
            onPressed: () => openActivitySidePanel(context, state),
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  unread > 0
                      ? Icons.notifications_active_outlined
                      : Icons.notifications_none_outlined,
                  size: 19,
                  color: c.inkMuted,
                ),
                if (unread > 0)
                  Positioned(
                    right: -5,
                    top: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: c.brand,
                        borderRadius: BorderRadius.circular(LKRadius.pill),
                      ),
                      child: Text(
                        unread > 99 ? '99+' : '$unread',
                        style: lkMonoText(
                          size: 9,
                          weight: FontWeight.w600,
                          color: c.onBrand,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      );
}

Future<void> openActivitySidePanel(
  BuildContext context,
  LoopKitchenState state,
) async {
  state.markActivityRead();
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close activity feed',
    barrierColor: const Color(0x55000000),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      return AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final c = LKColors.active;
          final width =
              math.min(380.0, MediaQuery.sizeOf(context).width * 0.92);
          return Align(
            alignment: Alignment.centerRight,
            child: Material(
              color: c.surface1,
              child: Container(
                width: width,
                height: double.infinity,
                decoration: BoxDecoration(
                  color: c.surface1,
                  border: Border(left: BorderSide(color: c.hairline, width: 1)),
                  boxShadow: [c.overlayShadow],
                ),
                child: SafeArea(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(LKSpace.s16),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'LIVE ACTIVITY',
                                    style: lkUiText(
                                      size: 11,
                                      weight: FontWeight.w600,
                                      letterSpacing: 0.6,
                                      color: c.muted,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Realtime domain events',
                                    style: lkUiText(
                                      size: 16,
                                      weight: FontWeight.w600,
                                      color: c.primaryText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Close',
                              onPressed: () => Navigator.pop(dialogContext),
                              icon: Icon(
                                Icons.close,
                                size: 18,
                                color: c.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, thickness: 1, color: c.hairline),
                      Expanded(
                        child: ActivityFeedList(
                          items: state.activity,
                          scrollable: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (disable) return child;
      final offset = Tween<Offset>(
        begin: const Offset(1, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut));
      return SlideTransition(position: offset, child: child);
    },
  );
  state.markActivityRead();
}

/// Renders `List<ActivityItem>` either inside the right-side drawer or inline
/// on `/ops` above the telemetry stream.
class ActivityFeedList extends StatelessWidget {
  const ActivityFeedList({
    super.key,
    required this.items,
    this.scrollable = false,
    this.maxVisible = 50,
  });

  final List<ActivityItem> items;
  final bool scrollable;
  final int maxVisible;

  @override
  Widget build(BuildContext context) {
    final c = LKColors.active;
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(LKSpace.s16),
        child: Text(
          'No realtime events received in this session yet.',
          style: lkMonoText(size: 12, color: c.muted),
        ),
      );
    }

    final count = math.min(maxVisible, items.length);
    Widget rowAt(int i) {
      final item = items[i];
      final palette = c.forState(item.event);
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: LKSpace.s16,
          vertical: LKSpace.s12,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: palette.color,
                ),
              ),
            ),
            const SizedBox(width: LKSpace.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.sentence,
                    style: lkUiText(
                      size: 13,
                      weight: FontWeight.w500,
                      color: c.primaryText,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${item.event} · ${relTime(item.ts)}',
                    style: lkMonoText(
                      size: 11,
                      weight: FontWeight.w400,
                      color: c.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (scrollable) {
      return ListView.separated(
        itemCount: count,
        separatorBuilder: (_, __) =>
            Divider(height: 1, thickness: 1, color: c.hairline),
        itemBuilder: (_, i) => rowAt(i),
      );
    }

    return Column(
      children: [
        for (var i = 0; i < count; i++) ...[
          if (i > 0) Divider(height: 1, thickness: 1, color: c.hairline),
          rowAt(i),
        ],
      ],
    );
  }
}
