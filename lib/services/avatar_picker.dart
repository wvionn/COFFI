import 'dart:convert';
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import 'avatar_picker_io.dart'
    if (dart.library.js_interop) 'avatar_picker_web.dart';

/// Picks an image from the user's device and encodes it as a compact
/// square JPEG data URI (`data:image/jpeg;base64,...`) suitable for storing
/// in Supabase user metadata / `profiles.avatar_url` and local cache.
class AvatarPickerService {
  static Future<Uint8List?> pickImageBytes() => pickAvatarImageBytesImpl();

  /// Crops and resizes raw image bytes into a 240x240 JPEG data URI (~12-25 KB).
  /// Returns `null` if the bytes cannot be decoded as a supported image.
  static String? encodeAvatarDataUrl(Uint8List rawBytes) {
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) return null;
    final oriented = img.bakeOrientation(decoded);
    final square = img.copyResizeCropSquare(oriented, size: 240);
    final jpgBytes = img.encodeJpg(square, quality: 80);
    return 'data:image/jpeg;base64,${base64Encode(jpgBytes)}';
  }

  /// Decodes a `data:image/...;base64,...` URI back to raw image bytes.
  static Uint8List? decodeDataUrl(String? avatarUrl) {
    if (avatarUrl == null || !avatarUrl.startsWith('data:image/')) {
      return null;
    }
    final commaIdx = avatarUrl.indexOf(',');
    if (commaIdx == -1 || commaIdx + 1 >= avatarUrl.length) return null;
    try {
      return base64Decode(avatarUrl.substring(commaIdx + 1));
    } catch (_) {
      return null;
    }
  }
}
