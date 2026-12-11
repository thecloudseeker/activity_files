// SPDX-License-Identifier: BSD-3-Clause
/// What a GPX file says about itself, its tracks, routes and points (links,
/// author, copyright, keywords, bounds, its own time, a track's comment,
/// source and number, a route's extensions) is read, written back in
/// schema order in GPX 1.0 and 1.1, and reported where a target cannot
/// hold it.
library;

import 'package:activity_files/activity_files.dart';
import 'package:activity_files/src/api/export_serialization.dart';
import 'package:test/test.dart';

const _gpx11 = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="test" xmlns="http://www.topografix.com/GPX/1/1"
  xmlns:ex="https://example.com/ext">
  <metadata>
    <name>File</name>
    <author>
      <name>Jane</name>
      <email id="jane" domain="example.com"/>
      <link href="https://jane.example.com"><text>Jane's page</text></link>
    </author>
    <copyright author="Jane"><year>2024</year><license>https://example.com/l</license></copyright>
    <link href="https://example.com/a"><text>A</text><type>text/html</type></link>
    <link href="https://example.com/b"/>
    <time>2024-01-01T09:00:00Z</time>
    <keywords>run, morning</keywords>
    <bounds minlat="46.0" minlon="13.0" maxlat="46.5" maxlon="13.5"/>
  </metadata>
  <wpt lat="46.1" lon="13.1">
    <name>Hut</name>
    <src>map</src>
    <link href="https://example.com/hut"/>
    <sym>Flag</sym>
  </wpt>
  <rte>
    <name>Loop</name>
    <link href="https://example.com/route"><text>Route</text></link>
    <number>3</number>
    <extensions><ex:tag>v</ex:tag></extensions>
    <rtept lat="46.2" lon="13.2"><link href="https://example.com/rtept"/></rtept>
  </rte>
  <trk>
    <name>Run</name>
    <cmt>easy</cmt>
    <desc>Morning</desc>
    <src>watch</src>
    <link href="https://example.com/trk"/>
    <number>1</number>
    <type>running</type>
    <trkseg>
      <trkpt lat="46.3" lon="13.3">
        <time>2024-01-01T10:00:00Z</time>
        <link href="https://example.com/trkpt"><text>Point</text></link>
      </trkpt>
    </trkseg>
  </trk>
</gpx>''';

const _gpx10 = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.0" creator="test" xmlns="http://www.topografix.com/GPX/1/0">
  <name>File</name>
  <author>Jane</author>
  <email>jane@example.com</email>
  <url>https://example.com/a</url>
  <urlname>A</urlname>
  <time>2024-01-01T09:00:00Z</time>
  <keywords>run, morning</keywords>
  <bounds minlat="46.0" minlon="13.0" maxlat="46.5" maxlon="13.5"/>
  <wpt lat="46.1" lon="13.1">
    <name>Hut</name>
    <url>https://example.com/hut</url>
  </wpt>
  <trk>
    <name>Run</name>
    <cmt>easy</cmt>
    <src>watch</src>
    <url>https://example.com/trk</url>
    <urlname>Track</urlname>
    <number>1</number>
    <trkseg>
      <trkpt lat="46.3" lon="13.3"><time>2024-01-01T10:00:00Z</time></trkpt>
    </trkseg>
  </trk>
</gpx>''';

Future<RawActivity> _read(String gpx) async =>
    (await ActivityFiles.import(gpx, format: ActivityFileFormat.gpx)).activity;

Future<RawActivity> _again(
  RawActivity activity, {
  GpxVersion version = GpxVersion.v1_1,
}) => _read(
  ActivityFiles.export(
    activity: activity,
    to: ActivityFileFormat.gpx,
    options: EncoderOptions(gpxVersion: version),
  ).encoded,
);

void _expectGpx11Content(RawActivity a) {
  expect(
    a.author,
    const Person(
      name: 'Jane',
      email: 'jane@example.com',
      link: Link(href: 'https://jane.example.com', text: "Jane's page"),
    ),
  );
  expect(
    a.copyright,
    const Copyright(
      holder: 'Jane',
      year: '2024',
      license: 'https://example.com/l',
    ),
  );
  expect(a.links, const [
    Link(href: 'https://example.com/a', text: 'A', type: 'text/html'),
    Link(href: 'https://example.com/b'),
  ]);
  expect(a.creationTime, DateTime.utc(2024, 1, 1, 9));
  expect(a.keywords, 'run, morning');
  expect(
    a.bounds,
    const Bounds(
      minLatitude: 46,
      minLongitude: 13,
      maxLatitude: 46.5,
      maxLongitude: 13.5,
    ),
  );
  expect(a.gpxWaypoints.single.links, const [
    Link(href: 'https://example.com/hut'),
  ]);
  expect(a.gpxWaypoints.single.gpxAttributes, {
    'name': 'Hut',
    'src': 'map',
    'sym': 'Flag',
  });
  final route = a.gpxRoutes.single;
  expect(route.links, const [
    Link(href: 'https://example.com/route', text: 'Route'),
  ]);
  expect(route.metadata, {'number': '3'});
  expect(route.extensions.single.name, 'tag');
  expect(route.points.single.links, const [
    Link(href: 'https://example.com/rtept'),
  ]);
  expect(a.trackComment, 'easy');
  expect(a.trackSource, 'watch');
  expect(a.trackNumber, 1);
  expect(a.trackLinks, const [Link(href: 'https://example.com/trk')]);
  expect(a.points.single.links, const [
    Link(href: 'https://example.com/trkpt', text: 'Point'),
  ]);
}

void main() {
  test('GPX 1.1 reads everything a file says about itself', () async {
    _expectGpx11Content(await _read(_gpx11));
  });

  test('GPX 1.1 writes it back unchanged', () async {
    _expectGpx11Content(await _again(await _read(_gpx11)));
  });

  test('JSON serialization keeps it', () async {
    final activity = await _read(_gpx11);
    _expectGpx11Content(
      ExportSerialization.activityFromJson(
        ExportSerialization.activityToJson(activity),
      ),
    );
  });

  group('GPX 1.0', () {
    void expectGpx10Content(RawActivity a) {
      expect(a.author, const Person(name: 'Jane', email: 'jane@example.com'));
      expect(a.links, const [Link(href: 'https://example.com/a', text: 'A')]);
      expect(a.creationTime, DateTime.utc(2024, 1, 1, 9));
      expect(a.keywords, 'run, morning');
      expect(a.bounds?.maxLatitude, 46.5);
      expect(a.gpxWaypoints.single.links, const [
        Link(href: 'https://example.com/hut'),
      ]);
      expect(a.trackComment, 'easy');
      expect(a.trackSource, 'watch');
      expect(a.trackNumber, 1);
      expect(a.trackLinks, const [
        Link(href: 'https://example.com/trk', text: 'Track'),
      ]);
    }

    test('reads url, urlname, author and email', () async {
      expectGpx10Content(await _read(_gpx10));
    });

    test('writes them back', () async {
      expectGpx10Content(
        await _again(await _read(_gpx10), version: GpxVersion.v1_0),
      );
    });

    test('GPX 1.1 output keeps them as links', () async {
      expectGpx10Content(await _again(await _read(_gpx10)));
    });

    test('reports what it cannot hold', () async {
      final result = ActivityFiles.export(
        activity: await _read(_gpx11),
        to: ActivityFileFormat.gpx,
        options: const EncoderOptions(gpxVersion: GpxVersion.v1_0),
      );
      final codes = result.diagnostics.map((d) => d.code);
      expect(codes, contains('lossy.links_dropped'));
      expect(codes, contains('lossy.file_metadata_dropped'));
      final back = await _read(result.encoded);
      expect(back.links, const [
        Link(href: 'https://example.com/a', text: 'A'),
      ]);
      expect(back.copyright, isNull);
      expect(back.gpxRoutes.single.extensions.single.name, 'tag');
    });
  });

  test('a format without these fields reports them', () async {
    final result = ActivityFiles.export(
      activity: await _read(_gpx11),
      to: ActivityFileFormat.tcx,
    );
    expect(
      result.diagnostics.map((d) => d.code),
      containsAll([
        'lossy.links_dropped',
        'lossy.file_metadata_dropped',
        'lossy.routes_dropped',
        'lossy.waypoints_dropped',
      ]),
    );
  });

  test('a link without an href is skipped with a warning', () async {
    final result = await ActivityFiles.import(
      '''<gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1">
  <metadata><link><text>no address</text></link></metadata>
</gpx>''',
      format: ActivityFileFormat.gpx,
    );
    expect(result.activity.links, isEmpty);
    expect(
      result.diagnostics.map((d) => d.code),
      contains('gpx.link.missing_href'),
    );
  });

  group('sensor values outside an extension namespace', () {
    test('an unqualified value in extensions becomes a channel', () async {
      final a = await _read(
        '''<gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1">
  <trk><trkseg><trkpt lat="1" lon="2"><time>2024-01-01T10:00:00Z</time>
    <extensions><speed>0.5</speed><heartrate>120</heartrate><hAcc>4.5</hAcc><aaa>x</aaa></extensions>
  </trkpt></trkseg></trk>
</gpx>''',
      );
      expect(a.channel(Channel.speed).single.value, 0.5);
      expect(a.channel(Channel.heartRate).single.value, 120);
      expect(a.channel(Channel.custom('hAcc')).single.value, 4.5);
      expect(a.points.single.gpxExtensions?.single.name, 'aaa');
    });

    test('cluetrust GPXDATA values become channels', () async {
      final a = await _read(
        '''<gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1"
  xmlns:gpxdata="http://www.cluetrust.com/XML/GPXDATA/1/0">
  <trk><trkseg><trkpt lat="1" lon="2"><time>2024-01-01T10:00:00Z</time>
    <extensions><gpxdata:cadence>88</gpxdata:cadence><gpxdata:temp>21.5</gpxdata:temp></extensions>
  </trkpt></trkseg></trk>
</gpx>''',
      );
      expect(a.channel(Channel.cadence).single.value, 88);
      expect(a.channel(Channel.temperature).single.value, 21.5);
      expect(a.points.single.gpxExtensions, isNull);
    });

    test('GPX 1.0 course and speed become channels', () async {
      final a = await _read(
        '''<gpx version="1.0" xmlns="http://www.topografix.com/GPX/1/0">
  <trk><trkseg><trkpt lat="1" lon="2">
    <time>2024-01-01T10:00:00Z</time><course>90.5</course><speed>3.2</speed>
  </trkpt></trkseg></trk>
</gpx>''',
      );
      expect(a.channel(Channel.course).single.value, 90.5);
      expect(a.channel(Channel.speed).single.value, 3.2);
    });
  });

  test('GPX 1.0 leaves out an email it cannot hold, and reports it', () async {
    final result = ActivityFiles.export(
      activity: RawActivity(
        author: const Person(name: 'Jane', email: 'jane@localhost'),
      ),
      to: ActivityFileFormat.gpx,
      options: const EncoderOptions(gpxVersion: GpxVersion.v1_0),
    );
    expect(result.encoded, isNot(contains('<email>')));
    final dropped = result.diagnostics.singleWhere(
      (d) => d.code == 'lossy.file_metadata_dropped',
    );
    expect(dropped.message, contains('author email'));
  });
}
