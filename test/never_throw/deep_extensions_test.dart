// SPDX-License-Identifier: BSD-3-Clause
// ignore_for_file: deprecated_member_use_from_same_package
/// Deeply nested GPX and TCX extensions are read, kept and written without
/// overflowing the call stack, and export stays about the size of the input.
library;

import 'package:activity_files/activity_files.dart';
import 'package:test/test.dart';

const _pointCount = 20;

String _nested(int depth) =>
    '${List.filled(depth, '<x:e a="1">').join()}leaf'
    '${List.filled(depth, '</x:e>').join()}';

String _deepGpx(int depth) {
  final points = [
    for (var i = 0; i < _pointCount; i++)
      '<trkpt lat="47.0" lon="${8 + i / 1000}">'
          '<time>2024-01-01T00:00:${'$i'.padLeft(2, '0')}Z</time>'
          '${i == 0 ? '<extensions>${_nested(depth)}</extensions>' : ''}'
          '</trkpt>',
  ].join();
  return '<?xml version="1.0"?>'
      '<gpx version="1.1" creator="test" '
      'xmlns="http://www.topografix.com/GPX/1/1" xmlns:x="urn:test">'
      '<trk><trkseg>$points</trkseg></trk></gpx>';
}

String _deepTcx(int depth) {
  final points = [
    for (var i = 0; i < _pointCount; i++)
      '<Trackpoint><Time>2024-01-01T00:00:${'$i'.padLeft(2, '0')}Z</Time>'
          '<Position><LatitudeDegrees>47</LatitudeDegrees>'
          '<LongitudeDegrees>${8 + i / 1000}</LongitudeDegrees></Position>'
          '</Trackpoint>',
  ].join();
  return '<?xml version="1.0"?>'
      '<TrainingCenterDatabase '
      'xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2" '
      'xmlns:x="urn:test"><Activities><Activity Sport="Running">'
      '<Id>2024-01-01T00:00:00Z</Id>'
      '<Lap StartTime="2024-01-01T00:00:00Z"><Track>$points</Track></Lap>'
      '<Extensions>${_nested(depth)}</Extensions>'
      '</Activity></Activities></TrainingCenterDatabase>';
}

/// The extension tree the format keeps: on the first point for GPX, on the
/// activity for TCX.
GpxExtensionNode _root(RawActivity activity, ActivityFileFormat format) =>
    format == ActivityFileFormat.gpx
    ? activity.points.first.gpxExtensions!.single
    : activity.gpxMetadataExtensions.single;

/// The depth of [node]'s single chain, and the text at its end.
(int, String?) _chain(GpxExtensionNode node) {
  var depth = 1;
  var current = node;
  while (current.children.isNotEmpty) {
    current = current.children.single;
    depth++;
  }
  return (depth, current.value);
}

void main() {
  final sources = {
    ActivityFileFormat.gpx: _deepGpx,
    ActivityFileFormat.tcx: _deepTcx,
  };

  for (final MapEntry(key: format, value: build) in sources.entries) {
    group('${format.name} extensions nested 100,000 deep', () {
      const depth = 100000;
      final source = build(depth);

      void expectKept(RawActivity activity) {
        expect(activity.points, hasLength(_pointCount));
        expect(_chain(_root(activity, format)), (depth, 'leaf'));
      }

      test('parse keeps every level', () {
        final result = ActivityParser.parse(source, format);
        expect(
          result.diagnostics.where((d) => d.severity == ParseSeverity.error),
          isEmpty,
        );
        expectKept(result.activity);
      });

      test('parseBytes keeps every level', () {
        expectKept(
          ActivityParser.parseBytes(source.codeUnits, format).activity,
        );
      });

      test('import keeps every level, with and without an isolate', () async {
        for (final useIsolate in [false, true]) {
          final result = await ActivityFiles.import(
            source,
            format: format,
            useIsolate: useIsolate,
          );
          expect(result.hasErrors, isFalse);
          expectKept(result.activity);
        }
      });

      test('export round-trips every level', () async {
        final activity = ActivityParser.parse(source, format).activity;
        for (final useIsolate in [false, true]) {
          final export = await ActivityFiles.exportAsync(
            activity: activity,
            to: format,
            useIsolate: useIsolate,
          );
          expect(export.hasErrors, isFalse);
          final text = export.asString();
          expect(text.length, lessThan(source.length * 2));
          expectKept(ActivityParser.parse(text, format).activity);
        }
      });

      test('every other format exports without error', () {
        final activity = ActivityParser.parse(source, format).activity;
        for (final to in ActivityFileFormat.values) {
          final export = ActivityFiles.export(activity: activity, to: to);
          expect(export.hasErrors, isFalse, reason: to.name);
        }
      });
    });

    test('${format.name} export of 1,000-deep extensions stays small', () {
      final source = build(1000);
      final activity = ActivityParser.parse(source, format).activity;
      final text = ActivityFiles.export(
        activity: activity,
        to: format,
      ).asString();
      expect(text.length, lessThan(source.length * 10));
    });
  }

  test('extension namespaces resolve from the nearest declaration', () {
    const source =
        '<?xml version="1.0"?>'
        '<gpx version="1.1" creator="test" '
        'xmlns="http://www.topografix.com/GPX/1/1" xmlns:a="urn:a">'
        '<trk><trkseg><trkpt lat="47" lon="8">'
        '<time>2024-01-01T00:00:00Z</time><extensions>'
        '<a:x><b:y/><xml:z/><w xmlns="urn:w"><a:v xmlns:a="urn:a2"/>'
        '<u/></w><q xmlns=""/></a:x>'
        '</extensions></trkpt></trkseg></trk></gpx>';
    final root = ActivityParser.parse(
      source,
      ActivityFileFormat.gpx,
    ).activity.points.single.gpxExtensions!.single;
    final uris = <String, String?>{};
    void collect(GpxExtensionNode node) {
      uris[node.name] = node.namespaceUri;
      node.children.forEach(collect);
    }

    collect(root);
    expect(uris, {
      'x': 'urn:a',
      'y': null,
      'z': 'http://www.w3.org/XML/1998/namespace',
      'w': 'urn:w',
      'v': 'urn:a2',
      'u': 'urn:w',
      'q': null,
    });
  });

  test('extension text and attributes are escaped on export', () {
    final activity = RawActivity(
      points: [
        GeoPoint(
          latitude: 47,
          longitude: 8,
          time: DateTime.utc(2024),
          gpxExtensions: [
            GpxExtensionNode(
              name: 'note',
              namespacePrefix: 'x',
              namespaceUri: 'urn:test',
              value: 'a < b & c ]]> d',
              attributes: {'q': 'say "hi" & <go>'},
              children: [GpxExtensionNode(name: 'empty')],
            ),
          ],
        ),
      ],
    );
    final text = ActivityFiles.export(
      activity: activity,
      to: ActivityFileFormat.gpx,
    ).asString();
    final node = ActivityParser.parse(
      text,
      ActivityFileFormat.gpx,
    ).activity.points.single.gpxExtensions!.single;
    expect(node.name, 'note');
    expect(node.namespacePrefix, 'x');
    expect(node.value, 'a < b & c ]]> d');
    expect(node.attributes, {'q': 'say "hi" & <go>'});
    expect(node.children.single.name, 'empty');
  });
}
