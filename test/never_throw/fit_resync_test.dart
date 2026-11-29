// SPDX-License-Identifier: BSD-3-Clause
/// Bytes the FIT parser cannot make sense of are scanned once, so a long run
/// of them costs about as much as reading a normal file of that size.
library;

import 'dart:typed_data';

import 'package:activity_files/activity_files.dart';
import 'package:test/test.dart';

/// A valid 14-byte FIT header announcing [data], then [data] and a trailer.
Uint8List _withHeader(Uint8List data) {
  final header = ByteData(14)
    ..setUint8(0, 14)
    ..setUint8(1, 0x10)
    ..setUint16(2, 2132, Endian.little)
    ..setUint32(4, data.length, Endian.little);
  final bytes = header.buffer.asUint8List()..setAll(8, '.FIT'.codeUnits);
  return Uint8List.fromList([...bytes, ...data, 0, 0]);
}

void main() {
  test('4 MB of zeros after a header parse within 2 s', () {
    final payload = _withHeader(Uint8List(4 << 20));
    final watch = Stopwatch()..start();
    final result = const FitParser().parseBytes(payload);
    watch.stop();

    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    expect(result.activity.points, isEmpty);
    final codes = result.diagnostics.map((d) => d.code).toSet();
    expect(codes, contains('fit.data.unknown_definition'));
    expect(codes, contains('fit.data.resync_failed'));
  });
}
