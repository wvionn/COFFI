import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';

Future<String?> saveReceiptJpgImpl(Uint8List jpgBytes, String fileName) async {
  Directory? targetDir;
  try {
    targetDir = await getDownloadsDirectory();
  } catch (_) {}

  if (targetDir == null && Platform.isAndroid) {
    final publicDownloads = Directory('/storage/emulated/0/Download');
    if (await publicDownloads.exists()) {
      targetDir = publicDownloads;
    } else {
      targetDir = await getExternalStorageDirectory();
    }
  }

  targetDir ??= await getApplicationDocumentsDirectory();

  final filePath = '${targetDir.path}${Platform.pathSeparator}$fileName';
  final file = File(filePath);
  await file.writeAsBytes(jpgBytes, flush: true);
  return file.path;
}
