import 'api_client.dart';

/// What the UI offers as the next step after a failure.
enum RecoveryAction {
  none,
  retry,
  prefillAvailable,
  countdown,
  reloadBin,
  retakePhoto,
  choosePhoto,
  openKitchen,
  goBack,
  fixFields,
  reload,
  openOps,
}

class ErrorCopy {
  const ErrorCopy(this.title, this.body, this.action, [this.actionLabel]);

  final String title;
  final String body;
  final RecoveryAction action;
  final String? actionLabel;
}

/// Plain-English copy for every `ErrorCode` in `app/core/errors.py`, plus the
/// client-side codes (`NOT_CONFIGURED`, `HTTP_ERROR`, `NETWORK_ERROR`).
/// The backend's developer-facing `message` is never the headline; it stays
/// available in the collapsed Details row.
const Map<String, ErrorCopy> errorCopy = {
  'INSUFFICIENT_SUPPLY': ErrorCopy(
    'Not enough verified supply',
    'The pool does not hold enough verified material for this request right now. No bins were locked.',
    RecoveryAction.prefillAvailable,
    'Use available amount',
  ),
  'RATE_LIMITED': ErrorCopy(
    'Too many requests',
    'The server is limiting how often this can be done. The action unlocks when the wait is over.',
    RecoveryAction.countdown,
    'Try again',
  ),
  'AI_UNAVAILABLE': ErrorCopy(
    'Purity service unavailable',
    'The purity check could not run. Retry — the server may answer with its deterministic fallback instead of the AI.',
    RecoveryAction.retry,
    'Retry',
  ),
  'STALE_STATE': ErrorCopy(
    'This bin changed while you were working',
    'Someone else updated this bin. Reload it to see its current state before trying again.',
    RecoveryAction.reloadBin,
    'Reload bin',
  ),
  'STALE_VERIFICATION': ErrorCopy(
    'This bin changed while you were working',
    'The verification you started no longer matches the bin. Reload it to see its current state.',
    RecoveryAction.reloadBin,
    'Reload bin',
  ),
  'ILLEGAL_STATE_TRANSITION': ErrorCopy(
    'Not allowed from this bin state',
    'The bin is not in a state that allows this step. Reload it to see what can be done now.',
    RecoveryAction.reloadBin,
    'Reload bin',
  ),
  'CATEGORY_MISMATCH': ErrorCopy(
    "Photo does not match the bin's category",
    'The photo looks like a different material from the one this bin collects. Take a new photo of this bin.',
    RecoveryAction.retakePhoto,
    'Retake photo',
  ),
  'IMAGE_TOO_LARGE': ErrorCopy(
    'Photo rejected',
    'The photo file is too large for the server. Choose a smaller photo.',
    RecoveryAction.choosePhoto,
    'Choose another photo',
  ),
  'UNSUPPORTED_IMAGE_TYPE': ErrorCopy(
    'Photo rejected',
    'The server does not accept this image format. Choose a JPEG or PNG photo.',
    RecoveryAction.choosePhoto,
    'Choose another photo',
  ),
  'INVALID_QR_SIGNATURE': ErrorCopy(
    'This QR link is not valid',
    'The link is incomplete or its signature does not check out. Open the bin from the kitchen screen instead.',
    RecoveryAction.openKitchen,
    'Open kitchen screen',
  ),
  'BIN_NOT_FOUND': ErrorCopy(
    'Not found',
    'This bin does not exist on the connected server.',
    RecoveryAction.openKitchen,
    'Back to kitchen',
  ),
  'KITCHEN_NOT_FOUND': ErrorCopy(
    'Not found',
    'The configured kitchen does not exist on this server. Check the kitchen UUID.',
    RecoveryAction.openOps,
    'Back to connection settings',
  ),
  'BUYER_NOT_FOUND': ErrorCopy(
    'Not found',
    'The configured buyer does not exist on this server. Check the buyer UUID.',
    RecoveryAction.openOps,
    'Back to connection settings',
  ),
  'ORDER_NOT_FOUND': ErrorCopy(
    'Not found',
    'This order does not exist on the connected server.',
    RecoveryAction.goBack,
    'Back to buyer marketplace',
  ),
  'NOT_FOUND': ErrorCopy(
    'Not found',
    'The server has no resource at this address.',
    RecoveryAction.goBack,
    'Back',
  ),
  'METHOD_NOT_ALLOWED': ErrorCopy(
    'Something went wrong',
    'The server refused this kind of request. This usually means the client and server versions differ.',
    RecoveryAction.retry,
    'Retry',
  ),
  'RESET_DISABLED': ErrorCopy(
    'Reset is disabled on this server',
    'This server does not allow the demo data to be reset.',
    RecoveryAction.none,
  ),
  'VALIDATION_ERROR': ErrorCopy(
    'Check the highlighted fields',
    'Some values were not accepted. Fix the highlighted fields and submit again.',
    RecoveryAction.fixFields,
  ),
  'IDEMPOTENCY_KEY_REUSED': ErrorCopy(
    'This request was already submitted',
    'The same request key was used for different data. Reload to see the current result.',
    RecoveryAction.reload,
    'Reload',
  ),
  'IDEMPOTENCY_KEY_REQUIRED': ErrorCopy(
    'Something went wrong',
    'The request was missing its safe-retry key. Retry to send it again.',
    RecoveryAction.retry,
    'Retry',
  ),
  'INTERNAL_ERROR': ErrorCopy(
    'Something went wrong',
    'The server hit an unexpected error. Retry; if it keeps happening, share the request ID below.',
    RecoveryAction.retry,
    'Retry',
  ),
  'NOT_CONFIGURED': ErrorCopy(
    'Backend not connected',
    'Connect an Aftrstok backend in Demo operations first.',
    RecoveryAction.openOps,
    'Open Demo operations',
  ),
  'NETWORK_ERROR': ErrorCopy(
    'Could not reach the server',
    'The backend did not answer. It may be waking up — retry shortly.',
    RecoveryAction.retry,
    'Retry',
  ),
};

const ErrorCopy _fallback = ErrorCopy(
  'Something went wrong',
  'The request failed. Retry, and share the code and request ID below if it keeps happening.',
  RecoveryAction.retry,
  'Retry',
);

ErrorCopy copyFor(String code) => errorCopy[code] ?? _fallback;

bool isMappedCode(String code) => errorCopy.containsKey(code);

/// Converts any thrown object into an [ApiFailure] so every failure renders
/// through the same notice.
ApiFailure asFailure(Object error) {
  if (error is ApiFailure) return error;
  return ApiFailure('NETWORK_ERROR', error.toString());
}

/// Maps `details.fields[].loc` (e.g. `body.items.0.quantity`) to the last
/// named segment so forms can highlight the matching input.
Map<String, String> fieldErrors(Object? error) {
  if (error is! ApiFailure || error.code != 'VALIDATION_ERROR') return const {};
  final fields = error.details['fields'];
  if (fields is! List) return const {};
  final out = <String, String>{};
  for (final f in fields.whereType<Map>()) {
    final loc = f['loc']?.toString() ?? '';
    final parts = loc.split('.').where((p) => p.isNotEmpty && int.tryParse(p) == null && p != 'body' && p != 'query');
    final key = parts.isEmpty ? loc : parts.last;
    out[key] = f['msg']?.toString() ?? 'Invalid value';
  }
  return out;
}
