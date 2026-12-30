/// Lives past dismissal of the input form. Each continuation is bound to
/// the same owner and Review request. Neither read has any write capability.
Future<void> refreshAfterFood({
  required bool Function() current,
  required Future<void> Function() diary,
  required Future<void> Function() review,
}) async {
  if (!current()) return;
  try {
    await diary();
  } catch (_) {
    /* Still refresh the independent Review read. */
  }
  if (!current()) return;
  try {
    await review();
  } catch (_) {
    /* Preserve the known receipt. Never resubmit. */
  }
}
