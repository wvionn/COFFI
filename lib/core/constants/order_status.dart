/// Single source of truth for order lifecycle statuses shared across
/// Customer Checkout/Orders, Kasir Validasi/POS, Dapur KDS, and Admin History.
class OrderStatuses {
  OrderStatuses._();

  // Canonical DB values matching `order_status` ENUM in Supabase
  static const String waitingValidation = 'menunggu_validasi';
  static const String pending = 'pending';
  static const String processing = 'diproses';
  static const String ready = 'siap';
  static const String delivering = 'dikirim';
  static const String completed = 'selesai';
  static const String cancelled = 'dibatalkan';

  /// Normalizes raw status strings (supporting Indonesian/English variants,
  /// uppercase, and extra whitespace) into canonical [OrderStatuses] codes.
  /// Unrecognized non-empty values are returned as trimmed lowercase strings
  /// rather than defaulting to [cancelled].
  static String normalize(String? rawStatus) {
    final normalized = (rawStatus ?? '').toLowerCase().trim();
    switch (normalized) {
      case waitingValidation:
      case 'waiting_validation':
        return waitingValidation;
      case pending:
        return pending;
      case processing:
      case 'processing':
      case 'in_kitchen':
        return processing;
      case ready:
      case 'ready':
        return ready;
      case delivering:
      case 'delivering':
        return delivering;
      case completed:
      case 'completed':
      case 'done':
        return completed;
      case cancelled:
      case 'cancelled':
      case 'canceled':
      case 'rejected':
        return cancelled;
      default:
        return normalized;
    }
  }
}
