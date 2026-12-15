import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pennywise/utils/error_log.dart';

void main() {
  late Directory dir;
  late File file;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('error_log');
    file = File('${dir.path}/${ErrorLog.fileName}');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('keeps the first errors of a run, in order, and no flood', () {
    final log = ErrorLog(file);
    for (var i = 0; i < 50; i++) {
      log.record(FlutterErrorDetails(exception: 'problem $i.'));
    }
    final text = file.readAsStringSync();
    expect(text.indexOf('problem 0.'), lessThan(text.indexOf('problem 1.')));
    expect(text, isNot(contains('problem ${ErrorLog.maxPerRun}.')));
  });

  test('errors are still handled as before', () {
    final before = FlutterError.onError;
    addTearDown(() => FlutterError.onError = before);
    final seen = <Object>[];
    FlutterError.onError = (d) => seen.add(d.exception);
    ErrorLog(file).attach();
    FlutterError.onError!(const FlutterErrorDetails(exception: 'oops'));
    expect(seen, ['oops']);
    expect(file.readAsStringSync(), contains('oops'));
  });
}
