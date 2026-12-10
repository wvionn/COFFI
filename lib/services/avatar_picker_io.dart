import 'dart:io';
import 'package:flutter/services.dart';

const MethodChannel _androidAvatarChannel = MethodChannel('coffi/avatar_picker');

Future<Uint8List?> pickAvatarImageBytesImpl() async {
  if (Platform.isAndroid) {
    try {
      final result = await _androidAvatarChannel.invokeMethod<Uint8List>(
        'pickImageBytes',
      );
      return result;
    } catch (_) {
      return null;
    }
  }
  if (Platform.isWindows) {
    try {
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-STA',
        '-Command',
        r'''
Add-Type -AssemblyName System.Windows.Forms
$dialog = New-Object System.Windows.Forms.OpenFileDialog
$dialog.Title = 'Pilih Foto Profil'
$dialog.Filter = 'Gambar (*.jpg;*.jpeg;*.png;*.webp)|*.jpg;*.jpeg;*.png;*.webp'
if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  Write-Output $dialog.FileName
}
''',
      ]);
      final path = result.stdout.toString().trim();
      if (path.isNotEmpty) {
        final file = File(path);
        if (await file.exists()) {
          return await file.readAsBytes();
        }
      }
    } catch (_) {}
  }
  return null;
}
