// SPDX-License-Identifier: BSD-3-Clause
/// Unit tests for GPX encoder.
///
/// Tests GPX v1.0/v1.1 output with tracks, extensions, and metadata.
library;

import 'package:activity_files/activity_files.dart';
import 'package:activity_files/src/parse/activity_parser.dart'
    show ParserRouter;
import 'package:activity_files/src/parse/gpx_parser.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';

void main() {
  group('GPX Encoder', () {
    group('Basic GPX encoding', () {
      test('encodes activity as GPX 1.1 track', () {
        final activity = RawActivity(
          points: [
            GeoPoint(
              latitude: 40.0,
              longitude: -105.0,
              elevation: 1600,
              time: DateTime.utc(2024, 1, 1, 10, 0, 0),
            ),
            GeoPoint(
              latitude: 40.0005,
              longitude: -105.0005,
              elevation: 1605,
              time: DateTime.utc(2024, 1, 1, 10, 0, 10),
            ),
          ],
          creator: 'test-device',
        );

        final gpxString = ActivityEncoder.encode(
          activity,
          ActivityFileFormat.gpx,
        );

        expect(gpxString, contains('<?xml'));
        expect(gpxString, contains('<gpx'));
        expect(gpxString, contains('version="1.1"'));
        expect(gpxString, contains('<trk>'));
        expect(gpxString, contains('<trkpt'));
      });

      test('encodes trackpoints with coordinates', () {
        final activity = RawActivity(
          points: [
            GeoPoint(
              latitude: 40.0,
              longitude: -105.0,
              time: DateTime.utc(2024, 1, 1, 10, 0, 0),
            ),
          ],
        );

        final gpxString = ActivityEncoder.encode(
          activity,
          ActivityFileFormat.gpx,
        );
        final doc = XmlDocument.parse(gpxString);
        final trkpts = doc.findAllElements('trkpt').toList();

        expect(trkpts.length, equals(1));
        expect(
          double.parse(trkpts[0].getAttribute('lat')!),
          closeTo(40.0, 1e-6),
        );
        expect(
          double.parse(trkpts[0].getAttribute('lon')!),
          closeTo(-105.0, 1e-6),
        );
      });

      test('encodes elevation in trackpoint', () {
        final activity = RawActivity(
          points: [
            GeoPoint(
              latitude: 40.0,
              longitude: -105.0,
              elevation: 1600.5,
              time: DateTime.utc(2024, 1, 1, 10, 0, 0),
            ),
          ],
        );

        final gpxString = ActivityEncoder.encode(
          activity,
          ActivityFileFormat.gpx,
        );
        final doc = XmlDocument.parse(gpxString);
        final eleElement = doc.findAllElements('ele').first;

        expect(eleElement.innerText, isNotEmpty);
      });

      test('encodes timestamp in trackpoint', () {
        final activity = RawActivity(
          points: [
            GeoPoint(
              latitude: 40.0,
              longitude: -105.0,
              time: DateTime.utc(2024, 1, 1, 10, 0, 0),
            ),
          ],
        );

        final gpxString = ActivityEncoder.encode(
          activity,
          ActivityFileFormat.gpx,
        );
        final doc = XmlDocument.parse(gpxString);
        final timeElement = doc.findAllElements('time').first;

        expect(timeElement.innerText, contains('2024-01-01'));
      });
    });

    group('GPX version support', () {
      test('encodes as GPX 1.0 with option', () {
        final activity = RawActivity(
          points: [
            GeoPoint(
              latitude: 40.0,
              longitude: -105.0,
              time: DateTime.utc(2024, 1, 1, 10, 0, 0),
            ),
          ],
        );
        final options = EncoderOptions(gpxVersion: GpxVersion.v1_0);

        final gpxString = ActivityEncoder.encode(
          activity,
          ActivityFileFormat.gpx,
          options: options,
        );

        expect(gpxString, contains('version="1.0"'));
        expect(gpxString, contains('http://www.topografix.com/GPX/1/0'));
      });

      test('defaults to GPX 1.1', () {
        final activity = RawActivity(
          points: [
            GeoPoint(
              latitude: 40.0,
              longitude: -105.0,
              time: DateTime.utc(2024, 1, 1, 10, 0, 0),
            ),
          ],
        );

        final gpxString = ActivityEncoder.encode(
          activity,
          ActivityFileFormat.gpx,
        );

        expect(gpxString, contains('version="1.1"'));
      });
    });

    group('Garmin TrackPointExtension', () {
      test('includes TrackPointExtension for heart rate', () {
        final activity = RawActivity(
          points: [
            GeoPoint(
              latitude: 40.0,
              longitude: -105.0,
              time: DateTime.utc(2024, 1, 1, 10, 0, 0),
            ),
          ],
          channels: {
            Channel.heartRate: [
              Sample(time: DateTime.utc(2024, 1, 1, 10, 0, 0), value: 140),
            ],
          },
        );

        final gpxString = ActivityEncoder.encode(
          activity,
          ActivityFileFormat.gpx,
        );

        expect(gpxString, contains('gpxtpx'));
        expect(gpxString, contains('<gpxtpx:hr>'));
      });

      test('includes cadence in TrackPointExtension', () {
        final activity = RawActivity(
          points: [
            GeoPoint(
              latitude: 40.0,
              longitude: -105.0,
              time: DateTime.utc(2024, 1, 1, 10, 0, 0),
            ),
          ],
          channels: {
            Channel.cadence: [
              Sample(time: DateTime.utc(2024, 1, 1, 10, 0, 0), value: 82),
            ],
          },
        );

        final gpxString = ActivityEncoder.encode(
          activity,
          ActivityFileFormat.gpx,
        );

        expect(gpxString, contains('gpxtpx'));
        expect(gpxString, contains('<gpxtpx:cad>'));
      });

      test('writes a channel no Garmin extension defines in the library '
          'namespace', () {
        final time = DateTime.utc(2024, 1, 1, 10, 0, 0);
        final activity = RawActivity(
          points: [GeoPoint(latitude: 40.0, longitude: -105.0, time: time)],
          channels: {
            Channel.custom('grade'): [Sample(time: time, value: 3.2)],
            Channel.distance: [Sample(time: time, value: 100.0)],
          },
        );

        final gpxString = ActivityEncoder.encode(
          activity,
          ActivityFileFormat.gpx,
        );

        expect(gpxString, isNot(contains('gpxtpx:grade')));
        expect(gpxString, isNot(contains('gpxtpx:distance')));
        final channels = XmlDocument.parse(
          gpxString,
        ).descendantElements.singleWhere((e) => e.localName == 'channels');
        expect(channels.namespaceUri, _libraryNamespace);
        expect(
          {
            for (final c in channels.childElements)
              c.getAttribute('id'): c.innerText,
          },
          {'distance': '100.0', 'grade': '3.2'},
        );
      });

      test('keeps a channel id that is not an XML name as it is', () {
        final time = DateTime.utc(2024, 1, 1, 10, 0, 0);
        final activity = RawActivity(
          points: [GeoPoint(latitude: 40.0, longitude: -105.0, time: time)],
          channels: {
            Channel.custom('left leg power'): [Sample(time: time, value: 210)],
          },
        );

        final back = _roundTrip(activity);

        expect(
          back.channel(Channel.custom('left leg power')).single.value,
          210,
        );
      });

      test('writes power to Garmin PowerExtension', () {
        final time = DateTime.utc(2024, 1, 1, 10, 0, 0);
        final activity = RawActivity(
          points: [GeoPoint(latitude: 40.0, longitude: -105.0, time: time)],
          channels: {
            Channel.power: [Sample(time: time, value: 250)],
          },
        );

        final gpxString = ActivityEncoder.encode(
          activity,
          ActivityFileFormat.gpx,
        );

        expect(gpxString, isNot(contains('gpxtpx:power')));
        final power = XmlDocument.parse(
          gpxString,
        ).descendantElements.singleWhere((e) => e.localName == 'PowerInWatts');
        expect(
          power.namespaceUri,
          'http://www.garmin.com/xmlschemas/PowerExtension/v1',
        );
        expect(power.innerText, '250');
        expect(_roundTrip(activity).channel(Channel.power).single.value, 250);
      });

      test('writes TrackPointExtension fields in schema order', () {
        final time = DateTime.utc(2024, 1, 1, 10, 0, 0);
        Map<Channel, List<Sample>> one(Map<Channel, double> values) => {
          for (final e in values.entries)
            e.key: [Sample(time: time, value: e.value)],
        };
        final activity = RawActivity(
          points: [GeoPoint(latitude: 40.0, longitude: -105.0, time: time)],
          channels: one({
            Channel.heartRate: 140,
            Channel.cadence: 85,
            Channel.temperature: 18.5,
            Channel.speed: 3.1,
            Channel.bearing: 12,
            Channel.course: 10,
            Channel.depth: 2,
            Channel.waterTemperature: 12,
          }),
        );

        final tpx =
            XmlDocument.parse(
              ActivityEncoder.encode(activity, ActivityFileFormat.gpx),
            ).descendantElements.singleWhere(
              (e) => e.localName == 'TrackPointExtension',
            );

        expect(
          [for (final e in tpx.childElements) e.localName],
          [
            'atemp',
            'wtemp',
            'depth',
            'hr',
            'cad',
            'speed',
            'course',
            'bearing',
          ],
        );
      });

      test('a value the Garmin type cannot hold goes to the library '
          'namespace', () {
        final time = DateTime.utc(2024, 1, 1, 10, 0, 0);
        final activity = RawActivity(
          points: [GeoPoint(latitude: 40.0, longitude: -105.0, time: time)],
          channels: {
            Channel.cadence: [Sample(time: time, value: 300)],
            Channel.course: [Sample(time: time, value: 400)],
          },
        );

        final gpxString = ActivityEncoder.encode(
          activity,
          ActivityFileFormat.gpx,
        );

        expect(gpxString, isNot(contains('gpxtpx:cad')));
        expect(gpxString, isNot(contains('gpxtpx:course')));
        final back = _roundTrip(activity);
        expect(back.channel(Channel.cadence).single.value, 300);
        expect(back.channel(Channel.course).single.value, 400);
      });

      test('a heart rate below 1 bpm is left out and reported', () {
        final t0 = DateTime.utc(2024, 1, 1, 10, 0, 0);
        final t1 = t0.add(const Duration(seconds: 1));
        final activity = RawActivity(
          points: [
            GeoPoint(latitude: 40.0, longitude: -105.0, time: t0),
            GeoPoint(latitude: 40.001, longitude: -105.0, time: t1),
          ],
          channels: {
            Channel.heartRate: [
              Sample(time: t0, value: 0),
              Sample(time: t1, value: 120),
            ],
          },
        );

        final result = ActivityFiles.export(
          activity: activity,
          to: ActivityFileFormat.gpx,
        );

        expect(
          XmlDocument.parse(result.encoded).descendantElements
              .where((e) => e.localName == 'hr')
              .map((e) => e.innerText),
          ['120'],
        );
        expect(
          result.diagnostics.map((d) => d.code),
          contains('lossy.heart_rate_zero_dropped'),
        );
      });

      test('a file written with every channel in TrackPointExtension still '
          'reads', () {
        const gpx = '''
<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="activity_files"
  xmlns="http://www.topografix.com/GPX/1/1"
  xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v2">
  <trk><trkseg>
    <trkpt lat="40.0" lon="-105.0">
      <time>2024-01-01T10:00:00Z</time>
      <extensions><gpxtpx:TrackPointExtension>
        <gpxtpx:hr>140</gpxtpx:hr>
        <gpxtpx:power>250</gpxtpx:power>
        <gpxtpx:distance>100.0</gpxtpx:distance>
        <gpxtpx:grade>3.2</gpxtpx:grade>
      </gpxtpx:TrackPointExtension></extensions>
    </trkpt>
  </trkseg></trk>
</gpx>''';

        final parsed = GpxParser().parse(gpx).activity;

        expect(parsed.channel(Channel.heartRate).single.value, 140);
        expect(parsed.channel(Channel.power).single.value, 250);
        expect(parsed.channel(Channel.distance).single.value, 100);
        expect(parsed.channel(Channel.custom('grade')).single.value, 3.2);
      });
    });

    group('Metadata', () {
      test('includes creator attribute', () {
        final activity = RawActivity(
          points: [
            GeoPoint(
              latitude: 40.0,
              longitude: -105.0,
              time: DateTime.utc(2024, 1, 1, 10, 0, 0),
            ),
          ],
          creator: 'Garmin BaseCamp',
        );

        final gpxString = ActivityEncoder.encode(
          activity,
          ActivityFileFormat.gpx,
        );

        expect(gpxString, contains('creator="Garmin BaseCamp"'));
      });

      test('defaults to activity_files creator if not provided', () {
        final activity = RawActivity(
          points: [
            GeoPoint(
              latitude: 40.0,
              longitude: -105.0,
              time: DateTime.utc(2024, 1, 1, 10, 0, 0),
            ),
          ],
        );

        final gpxString = ActivityEncoder.encode(
          activity,
          ActivityFileFormat.gpx,
        );

        expect(gpxString, contains('creator="activity_files"'));
      });

      test('includes metadata with name and description', () {
        final activity = RawActivity(
          points: [
            GeoPoint(
              latitude: 40.0,
              longitude: -105.0,
              time: DateTime.utc(2024, 1, 1, 10, 0, 0),
            ),
          ],
          gpxMetadataName: 'Morning Run',
          gpxMetadataDescription: 'Sample activity',
        );

        final gpxString = ActivityEncoder.encode(
          activity,
          ActivityFileFormat.gpx,
        );

        expect(gpxString, contains('<metadata>'));
        expect(gpxString, contains('Morning Run'));
        expect(gpxString, contains('Sample activity'));
      });
    });

    group('Empty activities', () {
      test('encodes empty activity as valid GPX', () {
        final activity = RawActivity();

        final gpxString = ActivityEncoder.encode(
          activity,
          ActivityFileFormat.gpx,
        );

        // Should parse without error
        final doc = XmlDocument.parse(gpxString);
        expect(doc.rootElement.name.local, equals('gpx'));
      });
    });

    group('Precision', () {
      test('preserves coordinate precision', () {
        final activity = RawActivity(
          points: [
            GeoPoint(
              latitude: 40.123456,
              longitude: -105.654321,
              time: DateTime.utc(2024, 1, 1, 10, 0, 0),
            ),
          ],
        );

        final gpxString = ActivityEncoder.encode(
          activity,
          ActivityFileFormat.gpx,
        );
        final doc = XmlDocument.parse(gpxString);
        final trkpts = doc.findAllElements('trkpt').toList();

        // Check precision is maintained
        final lat = double.parse(trkpts[0].getAttribute('lat')!);
        final lon = double.parse(trkpts[0].getAttribute('lon')!);
        expect(lat, closeTo(40.123456, 1e-6));
        expect(lon, closeTo(-105.654321, 1e-6));
      });

      test('preserves elevation precision', () {
        final activity = RawActivity(
          points: [
            GeoPoint(
              latitude: 40.0,
              longitude: -105.0,
              elevation: 1600.123,
              time: DateTime.utc(2024, 1, 1, 10, 0, 0),
            ),
          ],
        );

        final gpxString = ActivityEncoder.encode(
          activity,
          ActivityFileFormat.gpx,
        );
        final doc = XmlDocument.parse(gpxString);
        final eleText = doc.findAllElements('ele').first.innerText;

        expect(eleText, contains('1600'));
      });
    });

    group('Roundtrip', () {
      test('encode/decode roundtrip preserves trackpoints', () {
        final original = RawActivity(
          points: [
            GeoPoint(
              latitude: 40.0,
              longitude: -105.0,
              elevation: 1600,
              time: DateTime.utc(2024, 1, 1, 10, 0, 0),
            ),
            GeoPoint(
              latitude: 40.0005,
              longitude: -105.0005,
              elevation: 1605,
              time: DateTime.utc(2024, 1, 1, 10, 0, 10),
            ),
          ],
        );

        final gpxString = ActivityEncoder.encode(
          original,
          ActivityFileFormat.gpx,
        );
        final parsed = ParserRouter.parse(gpxString, ActivityFileFormat.gpx);

        expect(parsed.activity.points.length, equals(original.points.length));
      });
    });

    group('Default extension namespace', () {
      const legacy = 'https://schemas.activityfiles.dev/extensions';
      const current = ActivityFiles.gpxDefaultExtensionNamespace;
      final time = DateTime.utc(2024, 1, 1, 10);

      RawActivity withTrackExtensions(List<GpxExtensionNode> nodes) =>
          RawActivity(
            points: [GeoPoint(latitude: 40.0, longitude: -105.0, time: time)],
            gpxTrackExtensions: nodes,
          );

      test('a node carrying the previous default is exported under the '
          'current one and survives a round-trip', () {
        const source =
            '<?xml version="1.0"?>'
            '<gpx version="1.1" creator="x" '
            'xmlns="http://www.topografix.com/GPX/1/1" xmlns:ext="$legacy">'
            '<metadata><extensions><ext:activity>Morning run</ext:activity>'
            '</extensions></metadata>'
            '<trk><extensions><ext:activity>Run</ext:activity></extensions>'
            '<trkseg><trkpt lat="40.0" lon="-105.0">'
            '<time>2024-01-01T10:00:00Z</time></trkpt></trkseg></trk></gpx>';
        final parsed = ParserRouter.parse(source, ActivityFileFormat.gpx);
        expect(
          parsed.activity.gpxTrackExtensions.single.namespaceUri,
          equals(legacy),
        );

        final gpx = ActivityEncoder.encode(
          parsed.activity,
          ActivityFileFormat.gpx,
        );

        expect(gpx, contains('xmlns:ext="$current"'));
        expect(gpx, isNot(contains(legacy)));
        final reparsed = ParserRouter.parse(gpx, ActivityFileFormat.gpx);
        expect(reparsed.diagnostics, isEmpty);
        final metadataNode = reparsed.activity.gpxMetadataExtensions.single;
        expect(metadataNode.namespaceUri, equals(current));
        expect(metadataNode.value, equals('Morning run'));
        final trackNode = reparsed.activity.gpxTrackExtensions.single;
        expect(trackNode.namespaceUri, equals(current));
        expect(trackNode.value, equals('Run'));
      });

      test('previous-default and current nodes share one declaration', () {
        final activity = withTrackExtensions([
          GpxExtensionNode(
            name: 'activity',
            namespacePrefix: 'ext',
            namespaceUri: legacy,
            value: 'Old',
          ),
          RawActivityBuilder.activityLabelNode('New'),
        ]);

        final gpx = ActivityEncoder.encode(activity, ActivityFileFormat.gpx);

        expect(gpx, contains('xmlns:ext="$current"'));
        expect(gpx, isNot(contains(legacy)));
        final reparsed = ParserRouter.parse(gpx, ActivityFileFormat.gpx);
        expect(
          reparsed.activity.gpxTrackExtensions.map((n) => n.namespaceUri),
          everyElement(equals(current)),
        );
        expect(reparsed.activity.gpxTrackExtensions.map((n) => n.value), [
          'Old',
          'New',
        ]);
      });

      test('a namespace from another tool is written unchanged', () {
        const foreign = 'https://example.com/schemas/other';
        final activity = withTrackExtensions([
          GpxExtensionNode(
            name: 'note',
            namespacePrefix: 'other',
            namespaceUri: foreign,
            value: 'kept',
          ),
        ]);

        final gpx = ActivityEncoder.encode(activity, ActivityFileFormat.gpx);

        expect(gpx, contains('xmlns:other="$foreign"'));
      });

      test('TCX export declares the current namespace for a '
          'previous-default node', () {
        final activity = withTrackExtensions([
          GpxExtensionNode(
            name: 'activity',
            namespacePrefix: 'ext',
            namespaceUri: legacy,
            value: 'Old',
          ),
        ]);

        final tcx = ActivityEncoder.encode(activity, ActivityFileFormat.tcx);

        expect(tcx, contains('xmlns:ext="$current"'));
        expect(tcx, isNot(contains(legacy)));
      });
    });

    group('Track segments', () {
      test('overlapping-in-time segments keep their own points on re-encode '
          'instead of getting scrambled by a global time sort', () {
        const gpx = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="test" xmlns="http://www.topografix.com/GPX/1/1">
  <trk><name>Workout</name>
    <trkseg>
      <trkpt lat="10.0" lon="10.0"><time>2024-01-01T10:00:00Z</time></trkpt>
      <trkpt lat="10.1" lon="10.1"><time>2024-01-01T10:10:00Z</time></trkpt>
    </trkseg>
    <trkseg>
      <trkpt lat="20.0" lon="20.0"><time>2024-01-01T10:05:00Z</time></trkpt>
      <trkpt lat="20.1" lon="20.1"><time>2024-01-01T10:15:00Z</time></trkpt>
    </trkseg>
  </trk>
</gpx>''';
        final parsed = ParserRouter.parse(gpx, ActivityFileFormat.gpx);
        final reencoded = ActivityEncoder.encode(
          parsed.activity,
          ActivityFileFormat.gpx,
        );
        final doc = XmlDocument.parse(reencoded);
        final segments = doc.findAllElements('trkseg').toList();

        expect(segments, hasLength(2));
        final firstSegLats = segments[0]
            .findElements('trkpt')
            .map((e) => double.parse(e.getAttribute('lat')!))
            .toList();
        final secondSegLats = segments[1]
            .findElements('trkpt')
            .map((e) => double.parse(e.getAttribute('lat')!))
            .toList();
        expect(firstSegLats, everyElement(closeTo(10.0, 0.2)));
        expect(secondSegLats, everyElement(closeTo(20.0, 0.2)));
      });
    });

    group('Route metadata', () {
      test('a route link keeps its href and text through a parse -> encode '
          'round trip', () {
        const gpx = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="test" xmlns="http://www.topografix.com/GPX/1/1">
  <rte>
    <name>Planned Loop</name>
    <cmt>scenic</cmt>
    <link href="https://example.com"><text>More info</text></link>
    <rtept lat="47.0" lon="11.0"></rtept>
  </rte>
</gpx>''';
        final parsed = ParserRouter.parse(gpx, ActivityFileFormat.gpx);
        expect(parsed.activity.gpxRoutes.single.links, [
          const Link(href: 'https://example.com', text: 'More info'),
        ]);

        final reencoded = ActivityEncoder.encode(
          parsed.activity,
          ActivityFileFormat.gpx,
        );
        final doc = XmlDocument.parse(reencoded);
        final route = doc.findAllElements('rte').single;

        expect(route.findElements('cmt').single.innerText, equals('scenic'));
        final link = route.findElements('link').single;
        expect(link.getAttribute('href'), 'https://example.com');
        expect(link.findElements('text').single.innerText, 'More info');
      });
    });
  });

  group('GPX 1.1 metadata element order', () {
    RawActivity activity() => RawActivity(
      points: [
        GeoPoint(
          latitude: 40.0,
          longitude: -105.0,
          time: DateTime.utc(2024, 1, 1, 10),
        ),
      ],
      creator: 'Device',
      gpxMetadataName: 'Morning run',
      gpxMetadataDescription: 'Easy pace',
      device: const ActivityDeviceMetadata(manufacturer: 'Garmin'),
    );

    test('children follow the schema: name, desc, time, extensions', () {
      final document = XmlDocument.parse(
        ActivityEncoder.encode(activity(), ActivityFileFormat.gpx),
      );
      final metadata = document.rootElement.childElements.firstWhere(
        (element) => element.name.local == 'metadata',
      );

      expect(metadata.childElements.map((element) => element.name.local), [
        'name',
        'desc',
        'time',
        'extensions',
      ]);
    });

    test('the reordered metadata reads back unchanged', () {
      final parsed = ParserRouter.parse(
        ActivityEncoder.encode(activity(), ActivityFileFormat.gpx),
        ActivityFileFormat.gpx,
      );

      expect(parsed.activity.gpxMetadataName, 'Morning run');
      expect(parsed.activity.gpxMetadataDescription, 'Easy pace');
      expect(
        parsed.diagnostics.where((d) => d.severity != ParseSeverity.info),
        isEmpty,
      );
    });
  });
}

const _libraryNamespace = 'https://schemas.eikedreier.com/activity_files/v1';

RawActivity _roundTrip(RawActivity activity) => GpxParser()
    .parse(ActivityEncoder.encode(activity, ActivityFileFormat.gpx))
    .activity;
