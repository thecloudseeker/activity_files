// SPDX-License-Identifier: BSD-3-Clause
/// GPX and TCX output follows the official schemas without losing data: what
/// a schema cannot hold goes into the extension areas under the library's
/// namespace, and a value written only to satisfy the schema reads back as
/// absent.
///
/// Every element in the library namespace is declared in its schema (a
/// copy in `test/fixtures/schemas/`). When `dev/fixtures/schemas/` holds
/// `gpx10.xsd`, `gpx11.xsd` and `tcx2.xsd` and `xmllint` is installed, the
/// written files are also validated against them together with ours;
/// otherwise that part is skipped.
@TestOn('vm')
library;

import 'dart:io';

import 'package:activity_files/activity_files.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';

final _t0 = DateTime.utc(2024, 1, 1, 10);

final _trackTag = GpxExtensionNode(
  name: 'trackTag',
  namespacePrefix: 'ex',
  namespaceUri: 'https://example.com/ext',
  value: 'v',
);

const _device = ActivityDeviceMetadata(
  manufacturer: 'Garmin',
  model: 'Fenix 7',
  product: '3906',
  serialNumber: '3412345678',
  softwareVersion: '12.3',
  fitManufacturerId: 1,
  fitProductId: 3906,
);

RawActivity _activity({
  Sport sport = Sport.running,
  ActivityDeviceMetadata? device = _device,
  String? creator = 'My App',
  List<Lap>? laps,
  double zeroHeartRateAt = -1,
}) => RawActivity(
  sport: sport,
  creator: creator,
  device: device,
  points: [
    for (var i = 0; i < 4; i++)
      GeoPoint(
        latitude: 46 + i / 1e3,
        longitude: 13,
        elevation: 500,
        time: _t0.add(Duration(seconds: i * 10)),
      ),
  ],
  channels: {
    Channel.heartRate: [
      for (var i = 0; i < 4; i++)
        Sample(
          time: _t0.add(Duration(seconds: i * 10)),
          value: i == zeroHeartRateAt ? 0 : 140,
        ),
    ],
  },
  laps: laps,
);

Future<RawActivity> _roundTrip(
  RawActivity activity,
  ActivityFileFormat format, {
  EncoderOptions options = const EncoderOptions(),
}) async {
  final encoded = ActivityFiles.export(
    activity: activity,
    to: format,
    options: options,
  ).encoded;
  return (await ActivityFiles.import(encoded, format: format)).activity;
}

void main() {
  group('device and creator', () {
    for (final (label, format, options) in [
      ('GPX 1.1', ActivityFileFormat.gpx, const EncoderOptions()),
      (
        'GPX 1.0',
        ActivityFileFormat.gpx,
        const EncoderOptions(gpxVersion: GpxVersion.v1_0),
      ),
      ('TCX', ActivityFileFormat.tcx, const EncoderOptions()),
    ]) {
      test('every device field survives $label', () async {
        final back = await _roundTrip(_activity(), format, options: options);
        final device = back.device!;
        expect(device.manufacturer, _device.manufacturer);
        expect(device.model, _device.model);
        expect(device.product, _device.product);
        expect(device.serialNumber, _device.serialNumber);
        expect(device.softwareVersion, _device.softwareVersion);
        expect(device.fitManufacturerId, _device.fitManufacturerId);
        expect(device.fitProductId, _device.fitProductId);
      });
    }

    test('a TCX creator label without a device survives', () async {
      final back = await _roundTrip(
        _activity(device: null),
        ActivityFileFormat.tcx,
      );
      expect(back.creator, 'My App');
      expect(back.device, isNull);
    });

    test(
      'TCX writes a Device_t creator only when all its fields are known',
      () {
        String tcx(ActivityDeviceMetadata device) => ActivityFiles.export(
          activity: _activity(device: device),
          to: ActivityFileFormat.tcx,
        ).encoded;
        expect(tcx(_device), contains('<Creator xsi:type="Device_t">'));
        expect(
          tcx(const ActivityDeviceMetadata(manufacturer: 'Garmin')),
          isNot(contains('<Creator')),
        );
      },
    );

    test(
      'a GPX device in the earlier form, without a namespace, is read',
      () async {
        const gpx = '''<?xml version="1.0"?>
<gpx version="1.1" creator="old" xmlns="http://www.topografix.com/GPX/1/1">
  <metadata><extensions><device><manufacturer>Garmin</manufacturer>
    <model>Edge</model></device></extensions></metadata>
  <trk><trkseg><trkpt lat="46" lon="13"><time>2024-01-01T10:00:00Z</time></trkpt></trkseg></trk>
</gpx>''';
        final back = await ActivityFiles.import(
          gpx,
          format: ActivityFileFormat.gpx,
        );
        expect(back.activity.device?.manufacturer, 'Garmin');
        expect(back.activity.device?.model, 'Edge');
        expect(back.activity.gpxMetadataExtensions, isEmpty);
      },
    );

    test('a deviceNode() among the metadata extensions is written once', () {
      final activity = _activity().copyWith(
        gpxMetadataExtensions: [RawActivityBuilder.deviceNode(_device)],
      );
      final gpx = ActivityFiles.export(
        activity: activity,
        to: ActivityFileFormat.gpx,
      ).encoded;
      expect(RegExp('<manufacturer>').allMatches(gpx), hasLength(1));
    });
  });

  test('TCX keeps track extensions outside <Track>', () async {
    final activity = _activity().copyWith(gpxTrackExtensions: [_trackTag]);
    final encoded = ActivityFiles.export(
      activity: activity,
      to: ActivityFileFormat.tcx,
    ).encoded;
    expect(encoded, isNot(contains(RegExp(r'<Track>\s*<Extensions>'))));
    final back = (await ActivityFiles.import(
      encoded,
      format: ActivityFileFormat.tcx,
    )).activity;
    expect(back.gpxTrackExtensions.single.value, 'v');
  });

  test('a TCX lap without points gets no empty <Track>', () {
    final activity = _activity(
      laps: [
        Lap(startTime: _t0, endTime: _t0.add(const Duration(seconds: 30))),
        Lap(
          startTime: _t0.add(const Duration(hours: 1)),
          endTime: _t0.add(const Duration(hours: 2)),
        ),
      ],
    );
    final encoded = ActivityFiles.export(
      activity: activity,
      to: ActivityFileFormat.tcx,
      normalize: false,
    ).encoded;
    expect(encoded, isNot(contains(RegExp(r'<Track>\s*</Track>|<Track/>'))));
    expect(RegExp('<Lap ').allMatches(encoded), hasLength(2));
  });

  group('TCX laps', () {
    test('defaults written for the schema read back as absent', () async {
      final back = await _roundTrip(
        _activity(
          laps: [
            Lap(startTime: _t0, endTime: _t0.add(const Duration(seconds: 30))),
          ],
        ),
        ActivityFileFormat.tcx,
      );
      final lap = back.laps.single;
      expect(lap.calories, isNull);
      expect(lap.tcxIntensity, isNull);
      expect(lap.tcxTriggerMethod, isNull);
    });

    test('real values, including 0 calories, read back', () async {
      final back = await _roundTrip(
        _activity(
          laps: [
            Lap(
              startTime: _t0,
              endTime: _t0.add(const Duration(seconds: 30)),
              calories: 0,
              tcxIntensity: 'Resting',
              tcxTriggerMethod: 'Distance',
            ),
          ],
        ),
        ActivityFileFormat.tcx,
      );
      final lap = back.laps.single;
      expect(lap.calories, 0);
      expect(lap.tcxIntensity, 'Resting');
      expect(lap.tcxTriggerMethod, 'Distance');
    });
  });

  group('TCX sport and heart rate', () {
    test('a sport TCX cannot name is written as Other and reported', () {
      final result = ActivityFiles.export(
        activity: _activity(sport: Sport.walking),
        to: ActivityFileFormat.tcx,
      );
      expect(result.encoded, contains('Sport="Other"'));
      expect(
        result.diagnostics.map((d) => d.code),
        contains('lossy.sport_generalized'),
      );
    });

    test('FIT reports that it cannot hold Sport.other', () {
      final result = ActivityFiles.export(
        activity: _activity(sport: Sport.other),
        to: ActivityFileFormat.fit,
      );
      expect(
        result.diagnostics.map((d) => d.code),
        contains('lossy.sport_generalized'),
      );
    });

    test('a heart rate of 0 is left out and reported', () {
      final result = ActivityFiles.export(
        activity: _activity(zeroHeartRateAt: 1),
        to: ActivityFileFormat.tcx,
        normalize: false,
      );
      expect(result.encoded, isNot(contains('<Value>0</Value>')));
      expect(
        result.diagnostics.map((d) => d.code),
        contains('lossy.heart_rate_zero_dropped'),
      );
    });
  });

  test('GPX 1.0 extension content reads back without an <extensions> '
      'element', () async {
    final activity = _activity().copyWith(gpxTrackType: 'Trail');
    final encoded = ActivityFiles.export(
      activity: activity,
      to: ActivityFileFormat.gpx,
      options: const EncoderOptions(gpxVersion: GpxVersion.v1_0),
    ).encoded;
    expect(encoded, isNot(contains('<extensions>')));
    final back = (await ActivityFiles.import(
      encoded,
      format: ActivityFileFormat.gpx,
    )).activity;
    expect(back.channel(Channel.heartRate), hasLength(4));
    expect(back.gpxTrackType, 'Trail');
    expect(back.gpxTrackExtensions, isEmpty);
  });

  group('the library schema', () {
    final schema = XmlDocument.parse(
      File(_librarySchemaCopy).readAsStringSync(),
    );
    Iterable<XmlElement> declared(XmlNode parent) =>
        parent.descendantElements.where(
          (e) => e.localName == 'element' && e.getAttribute('name') != null,
        );
    final topLevel = {
      for (final e in schema.rootElement.childElements)
        if (e.localName == 'element') e.getAttribute('name')!,
    };
    final all = {for (final e in declared(schema)) e.getAttribute('name')!};

    for (final (label, format, options) in _xmlExports) {
      test('$label output names the schema in xsi:schemaLocation', () {
        final root = XmlDocument.parse(_export(format, options)).rootElement;
        final pairs = root
            .getAttribute('xsi:schemaLocation')!
            .split(RegExp(r'\s+'));
        final index = pairs.indexOf(_libraryNamespace);
        expect(index, isNonNegative);
        expect(index.isEven, isTrue, reason: 'a namespace, not a location');
        expect(pairs[index + 1], '$_libraryNamespace.xsd');
      });

      test('every element $label writes in the library namespace is '
          'declared', () {
        final document = XmlDocument.parse(_export(format, options));
        final written = document.descendantElements
            .where((e) => e.namespaceUri == _libraryNamespace)
            .toList();
        expect(written, isNotEmpty);
        for (final element in written) {
          final parent = element.parentElement;
          final outermost =
              parent == null || parent.namespaceUri != _libraryNamespace;
          expect(
            outermost ? topLevel : all,
            contains(element.localName),
            reason: '<${element.localName}> under <${parent?.localName}>',
          );
        }
      });
    }
  });

  group('official schemas', () {
    final schemas = Directory('dev/fixtures/schemas');
    final hasXmllint = Process.runSync('which', ['xmllint']).exitCode == 0;
    final skip = !schemas.existsSync() || !hasXmllint
        ? 'needs dev/fixtures/schemas and xmllint'
        : false;

    for (final (label, format, options) in _xmlExports) {
      test('a fully populated $label export validates with ours', () {
        final dir = Directory.systemTemp.createTempSync('schema');
        addTearDown(() => dir.deleteSync(recursive: true));
        final official = switch (label) {
          'GPX 1.0' => ('http://www.topografix.com/GPX/1/0', 'gpx10.xsd'),
          'GPX 1.1' => ('http://www.topografix.com/GPX/1/1', 'gpx11.xsd'),
          _ => (
            'http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2',
            'tcx2.xsd',
          ),
        };
        final imports = [
          (official.$1, File('${schemas.path}/${official.$2}').absolute.path),
          (_libraryNamespace, File(_librarySchemaCopy).absolute.path),
          for (final (ns, name) in _garminSchemas)
            if (File('${schemas.path}/$name').existsSync())
              (ns, File('${schemas.path}/$name').absolute.path),
        ];
        final wrapper = File('${dir.path}/all.xsd')
          ..writeAsStringSync(
            '<xs:schema xmlns:xs="http://www.w3.org/2001/XMLSchema">'
            '${[for (final (ns, path) in imports) '<xs:import namespace="$ns" schemaLocation="${Uri.file(path)}"/>'].join()}'
            '</xs:schema>',
          );
        // GPX 1.0 checks foreign elements strictly, and example.com
        // publishes no schema for the track extension the other exports
        // carry.
        final file = File('${dir.path}/out.${format.name}')
          ..writeAsStringSync(
            _export(format, options, foreign: label != 'GPX 1.0'),
          );
        final result = Process.runSync('xmllint', [
          '--noout',
          '--schema',
          wrapper.path,
          file.path,
        ]);
        expect(result.exitCode, 0, reason: '${result.stderr}');
      }, skip: skip);
    }
  });
}

/// A copy of https://schemas.eikedreier.com/activity_files/v1.xsd, so the
/// tests run offline.
const _librarySchemaCopy = 'test/fixtures/schemas/activity_files_v1.xsd';
const _libraryNamespace = 'https://schemas.eikedreier.com/activity_files/v1';
const _garminSchemas = [
  (
    'http://www.garmin.com/xmlschemas/TrackPointExtension/v2',
    'TrackPointExtensionv2.xsd',
  ),
  (
    'http://www.garmin.com/xmlschemas/PowerExtension/v1',
    'PowerExtensionv1.xsd',
  ),
];

final _xmlExports = [
  (
    'GPX 1.0',
    ActivityFileFormat.gpx,
    const EncoderOptions(gpxVersion: GpxVersion.v1_0),
  ),
  ('GPX 1.1', ActivityFileFormat.gpx, const EncoderOptions()),
  ('TCX v2', ActivityFileFormat.tcx, const EncoderOptions()),
];

/// A fully populated activity: a device, a creator, a track type, a lap
/// with defaulted fields, every TrackPointExtension channel, power,
/// distance, a custom channel, a waypoint, a route and, with [foreign], a
/// track extension from a namespace without a schema.
String _export(
  ActivityFileFormat format,
  EncoderOptions options, {
  bool foreign = true,
}) {
  final activity =
      _activity(
        laps: [
          Lap(startTime: _t0, endTime: _t0.add(const Duration(seconds: 30))),
        ],
      ).copyWith(
        channels: {
          for (final (channel, value) in [
            (Channel.heartRate, 140.0),
            (Channel.cadence, 85.0),
            (Channel.power, 250.0),
            (Channel.temperature, 18.5),
            (Channel.waterTemperature, 12.0),
            (Channel.depth, 2.0),
            (Channel.speed, 3.1),
            (Channel.course, 10.0),
            (Channel.bearing, 12.0),
            (Channel.distance, 100.0),
            (Channel.custom('left leg power'), 120.0),
          ])
            channel: [
              for (var i = 0; i < 4; i++)
                Sample(
                  time: _t0.add(Duration(seconds: i * 10)),
                  value: value,
                ),
            ],
        },
        tcxNotes: 'note',
        links: const [
          Link(href: 'https://example.com/a', text: 'A', type: 'text/html'),
          Link(href: 'https://example.com/b'),
        ],
        author: const Person(
          name: 'Jane',
          email: 'jane@example.com',
          link: Link(href: 'https://jane.example.com'),
        ),
        copyright: const Copyright(holder: 'Jane', year: '2024'),
        keywords: 'run',
        bounds: const Bounds(
          minLatitude: 46,
          minLongitude: 13,
          maxLatitude: 46.5,
          maxLongitude: 13.5,
        ),
        creationTime: _t0,
        trackComment: 'easy',
        trackSource: 'watch',
        trackNumber: 1,
        trackLinks: const [Link(href: 'https://example.com/trk')],
        gpxTrackType: 'running',
        gpxTrackExtensions: [if (foreign) _trackTag],
        gpxWaypoints: [
          GeoPoint(
            latitude: 46.5,
            longitude: 13.5,
            elevation: 600,
            time: _t0,
            gpxAttributes: {'name': 'Hut', 'src': 'map', 'sym': 'Flag'},
            links: const [Link(href: 'https://example.com/hut')],
          ),
        ],
        gpxRoutes: [
          GpxRoute(
            name: 'r',
            metadata: const {'cmt': 'c', 'number': '2', 'type': 'loop'},
            links: const [Link(href: 'https://example.com/rte')],
            extensions: [if (foreign) _trackTag],
            points: [
              GeoPoint(
                latitude: 46.6,
                longitude: 13.6,
                time: _t0,
                links: const [Link(href: 'https://example.com/rtept')],
              ),
            ],
          ),
        ],
      );
  return ActivityFiles.export(
    activity: activity,
    to: format,
    options: options,
  ).encoded;
}
