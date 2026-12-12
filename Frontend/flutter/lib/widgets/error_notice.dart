import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/error_copy.dart';
import '../core/format.dart';
import '../core/tokens.dart';

/// Shared human-readable error notice used across every screen.
///
/// Renders:
/// - Human plain-English headline & guidance from `error_copy.dart`
/// - Context-appropriate recovery button (including `Retry-After` countdown)
/// - `request_id` in small tabular monospace text
/// - Collapsed `Details` row exposing raw error code and backend developer message
class ErrorNotice extends StatefulWidget {
  const ErrorNotice(
    this.error, {
    super.key,
    this.state,
    this.onRetry,
    this.onPrefillAvailable,
    this.onReloadBin,
    this.onRetakePhoto,
    this.onChoosePhoto,
    this.onBack,
  });

  final Object error;
  final LoopKitchenState? state;
  final VoidCallback? onRetry;
  final void Function(num availableKg)? onPrefillAvailable;
  final VoidCallback? onReloadBin;
  final VoidCallback? onRetakePhoto;
  final VoidCallback? onChoosePhoto;
  final VoidCallback? onBack;

  @override
  State<ErrorNotice> createState() => _ErrorNoticeState();
}

class _ErrorNoticeState extends State<ErrorNotice> {
  bool _detailsOpen = false;

  ApiFailure _resolveFailure() {
    final raw = widget.error;
    if (raw is ApiFailure) return raw;
    if (raw is String) {
      return ApiFailure('CLIENT_NOTICE', raw);
    }
    return asFailure(raw);
  }

  @override
  Widget build(BuildContext context) {
    final listenable = widget.state;
    if (listenable != null) {
      return AnimatedBuilder(
        animation: listenable,
        builder: (context, _) => _buildBody(context, listenable),
      );
    }
    return _buildBody(context, null);
  }

  Widget _buildBody(BuildContext context, LoopKitchenState? appState) {
    final c = LKColors.active;
    final failure = _resolveFailure();
    final isPlainClientString =
        widget.error is String && failure.code == 'CLIENT_NOTICE';
    final copy = isPlainClientString
        ? ErrorCopy('Action unavailable', failure.message, RecoveryAction.none)
        : copyFor(failure.code);
    final showRawCodeInHeader = !isPlainClientString &&
        (failure.code == 'INTERNAL_ERROR' || !isMappedCode(failure.code));

    final availNum = toNum(failure.details['available_kg']);
    final shortNum = toNum(failure.details['shortfall_kg']);
    final validationMap = fieldErrors(failure);
    final reqId = failure.requestId ?? '';

    final extraLines = <String>[];
    if (failure.code == 'INSUFFICIENT_SUPPLY' &&
        (availNum != null || shortNum != null)) {
      extraLines.add(
        'Available now: ${kg(availNum)} · Shortfall: ${kg(shortNum)}. No bins were locked.',
      );
    }
    if (validationMap.isNotEmpty) {
      for (final entry in validationMap.entries) {
        extraLines.add('${entry.key}: ${entry.value}');
      }
    }

    final recovery = _buildRecoveryButton(
      context: context,
      c: c,
      copy: copy,
      failure: failure,
      availNum: availNum,
      appState: appState,
    );

    final hasDeveloperDetails = !isPlainClientString &&
        (failure.message.isNotEmpty ||
            failure.code.isNotEmpty ||
            reqId.isNotEmpty);

    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.errorTint,
        borderRadius: BorderRadius.circular(LKRadius.card),
        border: Border.all(color: c.error.withValues(alpha: 0.35), width: 1),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ColoredBox(
              color: c.error,
              child: const SizedBox(width: 3),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(LKSpace.s16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: LKSpace.s8,
                      runSpacing: LKSpace.s4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          copy.title,
                          style: lkUiText(
                            size: 14,
                            weight: FontWeight.w600,
                            color: c.error,
                          ),
                        ),
                        if (showRawCodeInHeader)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: LKSpace.s8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: c.surface1,
                              borderRadius:
                                  BorderRadius.circular(LKRadius.chip),
                              border: Border.all(
                                color: c.error.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Text(
                              failure.code,
                              style: lkMonoText(
                                size: 11,
                                weight: FontWeight.w600,
                                color: c.error,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: LKSpace.s4),
                    Text(
                      copy.body,
                      style: lkUiText(
                        size: 13,
                        height: 1.5,
                        color: c.primaryText,
                      ),
                    ),
                    for (final line in extraLines) ...[
                      const SizedBox(height: LKSpace.s4),
                      Text(
                        line,
                        style: lkMonoText(
                          size: 12,
                          weight: FontWeight.w500,
                          color: c.inkMuted,
                        ),
                      ),
                    ],
                    if (recovery != null || reqId.isNotEmpty || hasDeveloperDetails) ...[
                      const SizedBox(height: LKSpace.s12),
                      Wrap(
                        spacing: LKSpace.s12,
                        runSpacing: LKSpace.s8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (recovery != null) recovery,
                          if (reqId.isNotEmpty)
                            Text(
                              'request_id: $reqId',
                              style: lkMonoText(
                                size: 11,
                                weight: FontWeight.w400,
                                color: c.muted,
                              ),
                            ),
                          if (hasDeveloperDetails)
                            InkWell(
                              borderRadius:
                                  BorderRadius.circular(LKRadius.chip),
                              onTap: () =>
                                  setState(() => _detailsOpen = !_detailsOpen),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: LKSpace.s4,
                                  vertical: 2,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _detailsOpen ? 'Hide details' : 'Details',
                                      style: lkUiText(
                                        size: 12,
                                        weight: FontWeight.w600,
                                        color: c.inkMuted,
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    Icon(
                                      _detailsOpen
                                          ? Icons.expand_less
                                          : Icons.expand_more,
                                      size: 15,
                                      color: c.inkMuted,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                    if (_detailsOpen && hasDeveloperDetails) ...[
                      const SizedBox(height: LKSpace.s8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(LKSpace.s12),
                        decoration: BoxDecoration(
                          color: c.surface1,
                          borderRadius: BorderRadius.circular(LKRadius.chip),
                          border: Border.all(color: c.hairline),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'code: ${failure.code}',
                              style: lkMonoText(size: 11, color: c.inkMuted),
                            ),
                            if (failure.message.isNotEmpty) ...[
                              const SizedBox(height: LKSpace.s4),
                              Text(
                                'message: ${failure.message}',
                                style: lkMonoText(size: 11, color: c.inkMuted),
                              ),
                            ],
                            if (reqId.isNotEmpty) ...[
                              const SizedBox(height: LKSpace.s4),
                              Text(
                                'request_id: $reqId',
                                style: lkMonoText(size: 11, color: c.muted),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget? _buildRecoveryButton({
    required BuildContext context,
    required LKColors c,
    required ErrorCopy copy,
    required ApiFailure failure,
    required num? availNum,
    required LoopKitchenState? appState,
  }) {
    switch (copy.action) {
      case RecoveryAction.none || RecoveryAction.fixFields:
        return null;
      case RecoveryAction.prefillAvailable:
        if (widget.onPrefillAvailable == null ||
            availNum == null ||
            availNum <= 0) {
          return null;
        }
        return OutlinedButton(
          onPressed: () => widget.onPrefillAvailable!(availNum),
          child: Text('Use ${kg(availNum)}'),
        );
      case RecoveryAction.countdown:
        final left = appState?.rateLimitSecondsLeft ??
            failure.retryAfterSeconds ??
            0;
        final locked = left > 0;
        if (locked) {
          return OutlinedButton(
            onPressed: null,
            child: Text('Retry in ${left}s'),
          );
        }
        if (widget.onRetry == null) return null;
        return OutlinedButton(
          onPressed: widget.onRetry,
          child: Text(copy.actionLabel ?? 'Try again'),
        );
      case RecoveryAction.reloadBin:
        final cb = widget.onReloadBin ?? widget.onRetry;
        if (cb == null) return null;
        return OutlinedButton(
          onPressed: cb,
          child: Text(copy.actionLabel ?? 'Reload bin'),
        );
      case RecoveryAction.retakePhoto:
        final cb = widget.onRetakePhoto ?? widget.onChoosePhoto;
        if (cb == null) return null;
        return OutlinedButton(
          onPressed: cb,
          child: Text(copy.actionLabel ?? 'Retake photo'),
        );
      case RecoveryAction.choosePhoto:
        final cb = widget.onChoosePhoto ?? widget.onRetakePhoto;
        if (cb == null) return null;
        return OutlinedButton(
          onPressed: cb,
          child: Text(copy.actionLabel ?? 'Choose another photo'),
        );
      case RecoveryAction.openKitchen:
        return OutlinedButton(
          onPressed: widget.onBack ?? () => _safeGo(context, '/kitchen'),
          child: Text(copy.actionLabel ?? 'Open kitchen screen'),
        );
      case RecoveryAction.openOps:
        return OutlinedButton(
          onPressed: widget.onBack ?? () => _safeGo(context, '/ops'),
          child: Text(copy.actionLabel ?? 'Open Demo operations'),
        );
      case RecoveryAction.goBack:
        final target =
            failure.code == 'ORDER_NOT_FOUND' ? '/buyer' : '/';
        return OutlinedButton(
          onPressed: widget.onBack ?? () => _safeGo(context, target),
          child: Text(copy.actionLabel ?? 'Back'),
        );
      case RecoveryAction.reload || RecoveryAction.retry:
        if (widget.onRetry == null) return null;
        return OutlinedButton(
          onPressed: widget.onRetry,
          child: Text(copy.actionLabel ?? 'Retry'),
        );
    }
  }

  void _safeGo(BuildContext context, String route) {
    try {
      context.go(route);
    } catch (_) {}
  }
}
