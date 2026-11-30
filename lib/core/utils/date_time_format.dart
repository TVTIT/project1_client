/// Formats [dt] in the user's local timezone as `dd/MM/yyyy HH:mm:ss` (24-hour).
/// Appends `.ffffff` only when [includeMicroseconds] is true and sub-second
/// precision is non-zero.
String formatLocalDateTime(DateTime dt, {bool includeMicroseconds = false}) {
  final local = dt.toLocal();
  final d = local.day.toString().padLeft(2, '0');
  final m = local.month.toString().padLeft(2, '0');
  final y = local.year.toString().padLeft(4, '0');
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  final ss = local.second.toString().padLeft(2, '0');
  if (includeMicroseconds) {
    final fracUs = local.millisecond * 1000 + local.microsecond;
    if (fracUs > 0) {
      return '$d/$m/$y $hh:$mm:$ss.${fracUs.toString().padLeft(6, '0')}';
    }
  }
  return '$d/$m/$y $hh:$mm:$ss';
}

/// Formats nullable [dt] in the user's local timezone as `dd/MM/yyyy HH:mm:ss`,
/// returning [fallback] when [dt] is null.
String formatLocalDateTimeOrDash(DateTime? dt, {String fallback = '—'}) =>
    dt == null ? fallback : formatLocalDateTime(dt);
