import 'dart:typed_data';
import 'receipt_image_saver_io.dart'
    if (dart.library.js_interop) 'receipt_image_saver_web.dart'
    as impl;

/// Saves/downloads a JPEG receipt image across Web, Android, iOS, and Desktop.
/// Returns a human-readable saved path on native platforms, or null on Web.
Future<String?> saveReceiptJpg(Uint8List jpgBytes, String fileName) {
  return impl.saveReceiptJpgImpl(jpgBytes, fileName);
}
