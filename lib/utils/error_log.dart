import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Keeps screen errors in a file on this phone, so the first one can be read
/// after a red screen. (A red screen often shows only a later error, caused
/// by the first.) Nothing is sent anywhere.
class ErrorLog {
  ErrorLog(this._file);

  final File _file;

  static const fileName = 'error_log.txt';

  /// Errors kept per run of the app: the first ones matter, and a broken
  /// screen can repeat the same error on every frame.
  static const maxPerRun = 10;
  static const _maxBytes = 200 * 1024;

  var _count = 0;

  /// Starts recording. Failing to is ignored: the app works without it.
  static Future<void> start() async {
    try {
      final dir = await getApplicationSupportDirectory();
      ErrorLog(File('${dir.path}/$fileName')).attach();
    } catch (e) {
      debugPrint('Error log not started: $e');
    }
  }

  /// Records every Flutter error as well as handling it as before.
  void attach() {
    final before = FlutterError.onError;
    FlutterError.onError = (details) {
      record(details);
      before?.call(details);
    };
  }

  void record(FlutterErrorDetails details) {
    if (_count >= maxPerRun) return;
    _count++;
    try {
      final tooBig = _file.existsSync() && _file.lengthSync() > _maxBytes;
      _file.writeAsStringSync(
        '${DateTime.now().toIso8601String()} #$_count '
        '${details.context?.toDescription() ?? ''}\n'
        '${details.exceptionAsString()}\n${details.stack}\n\n',
        mode: tooBig ? FileMode.write : FileMode.append,
        flush: true,
      );
    } catch (_) {
      // Never let recording an error cause another.
    }
  }
}
