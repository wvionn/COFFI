import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;

Future<Uint8List?> pickAvatarImageBytesImpl() async {
  final completer = Completer<Uint8List?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = 'image/*'
    ..style.display = 'none';

  void finish(Uint8List? bytes) {
    if (!completer.isCompleted) {
      completer.complete(bytes);
    }
    input.remove();
  }

  input.onChange.listen((_) async {
    final files = input.files;
    if (files == null || files.length == 0) {
      finish(null);
      return;
    }
    final file = files.item(0);
    if (file == null) {
      finish(null);
      return;
    }
    try {
      final arrayBuffer = await file.arrayBuffer().toDart;
      finish(arrayBuffer.toDart.asUint8List());
    } catch (_) {
      finish(null);
    }
  });

  // Handle user cancelling the browser file dialog
  input.addEventListener(
    'cancel',
    ((web.Event _) {
      finish(null);
    }).toJS,
  );

  web.document.body?.append(input);
  input.click();

  return completer.future;
}
