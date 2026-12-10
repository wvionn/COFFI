import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';

Future<String?> saveReceiptJpgImpl(Uint8List jpgBytes, String fileName) async {
  final candidates = <Directory>[];

  try {
    final dl = await getDownloadsDirectory();
    if (dl != null) candidates.add(dl);
  } catch (_) {}

  if (Platform.isAndroid) {
    final publicDownloads = Directory('/storage/emulated/0/Download');
    try {
      if (await publicDownloads.exists()) {
        candidates.add(publicDownloads);
      }
    } catch (_) {}
    try {
      final ext = await getExternalStorageDirectory();
      if (ext != null) candidates.add(ext);
    } catch (_) {}
  }

  try {
    candidates.add(await getApplicationDocumentsDirectory());
  } catch (_) {}

  Object? lastError;
  for (final dir in candidates) {
    try {
      final filePath = '${dir.path}${Platform.pathSeparator}$fileName';
      final file = File(filePath);
      await file.writeAsBytes(jpgBytes, flush: true);
      return file.path;
    } catch (e) {
      lastError = e;
    }
  }

  throw lastError ?? StateError('Tidak dapat menemukan folder penyimpanan receipt.');
}
