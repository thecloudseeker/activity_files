// SPDX-License-Identifier: BSD-3-Clause
/// A FIT payload handed over as a view into a larger buffer parses exactly
/// like the same bytes in a buffer of their own.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:activity_files/activity_files.dart';
import 'package:test/test.dart';

/// [bytes] copied into the middle of a larger buffer, as a view.
Uint8List _asOffsetView(Uint8List bytes, {int offset = 13}) {
  final buffer = Uint8List(bytes.length + offset + 7);
  buffer.fillRange(0, buffer.length, 0xA5);
  buffer.setRange(offset, offset + bytes.length, bytes);
  return Uint8List.sublistView(buffer, offset, offset + bytes.length);
}

String _fingerprint(ActivityParseResult result) {
  final activity = result.activity;
  return [
    activity.points.length,
    activity.points.map((p) => '${p.latitude},${p.longitude},${p.time}'),
    activity.channels.map((c, s) => MapEntry(c.id, s.map((e) => e.value))),
    activity.laps.length,
    result.diagnostics.map((d) => d.code),
  ].join('|');
}

void main() {
  final fixtures = [
    'test/fixtures/real_world/garmin-fenix-5-bike.fit',
    'test/fixtures/real_world/sample.fit',
  ];
  for (final path in fixtures) {
    test('$path parses the same from an offset view', () {
      final bytes = File(path).readAsBytesSync();
      final view = _asOffsetView(bytes);
      expect(view.offsetInBytes, isNot(0));

      final fromCopy = const FitParser().parseBytes(Uint8List.fromList(bytes));
      final fromView = const FitParser().parseBytes(view);

      expect(fromCopy.activity.points, isNotEmpty);
      expect(_fingerprint(fromView), _fingerprint(fromCopy));
    });

    test('$path imports the same from an offset view', () async {
      final bytes = File(path).readAsBytesSync();
      final fromCopy = await ActivityFiles.import(Uint8List.fromList(bytes));
      final fromView = await ActivityFiles.import(_asOffsetView(bytes));

      expect(fromCopy.activity.points, isNotEmpty);
      expect(fromView.activity.points.length, fromCopy.activity.points.length);
      expect(
        fromView.diagnostics.map((d) => d.code),
        fromCopy.diagnostics.map((d) => d.code),
      );
    });
  }
}
