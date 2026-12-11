// SPDX-License-Identifier: BSD-3-Clause
import 'package:xml/xml.dart';

import '../geo_math.dart';
import '../library_namespace.dart';
import '../models.dart';
import 'activity_parser.dart';
import 'extension_nodes.dart';
import 'library_extensions.dart';
import 'number_utils.dart';
import 'parse_result.dart';
import 'timestamp_utils.dart';

/// Parser for the GPX file format.
class GpxParser implements ActivityFormatParser {
  const GpxParser();

  /// Standard GPX point child elements (per the GPX schema) that have no
  /// dedicated [GeoPoint] field and are preserved raw in
  /// [GeoPoint.gpxAttributes] — GPS quality/fix data and waypoint metadata.
  static const Set<String> _pointAttributeElements = {
    'magvar',
    'geoidheight',
    'name',
    'cmt',
    'desc',
    'src',
    'sym',
    'type',
    'fix',
    'sat',
    'hdop',
    'vdop',
    'pdop',
    'ageofdgpsdata',
    'dgpsid',
  };

  static const _gpxDataNamespace = 'http://www.cluetrust.com/XML/GPXDATA/1/0';

  static const _powerExtensionNamespace =
      'http://www.garmin.com/xmlschemas/PowerExtension/v1';

  /// TrackPointExtension tag names mapped to channels (Garmin schema).
  static const Map<String, Channel> _tpxTagToChannel = {
    'hr': Channel.heartRate,
    'cad': Channel.cadence,
    'cadence': Channel.cadence,
    'power': Channel.power,
    'atemp': Channel.temperature,
    'temp': Channel.temperature,
    'wtemp': Channel.waterTemperature,
    'depth': Channel.depth,
    'speed': Channel.speed,
    'course': Channel.course,
    'bearing': Channel.bearing,
  };

  /// Sensor values some writers put into a point's extensions without a
  /// namespace.
  static const Map<String, Channel> _unqualifiedChannels = {
    ..._tpxTagToChannel,
    'heartrate': Channel.heartRate,
  };

  static const _gpxSportMap = {
    'running': Sport.running,
    'cycling': Sport.cycling,
    'biking': Sport.cycling,
    'bike': Sport.cycling,
    'swimming': Sport.swimming,
    'hiking': Sport.hiking,
    'walking': Sport.walking,
    'other': Sport.other,
  };
  @override
  ActivityParseResult parse(String input) {
    // For large files, we could add event-based parsing here in the future
    // Current threshold: files > 1MB might benefit from streaming
    final diagnostics = <ParseDiagnostic>[];
    XmlDocument document;
    try {
      document = XmlDocument.parse(input);
    } on XmlParserException catch (error) {
      final reason = error.message.trim();
      diagnostics.add(
        ParseDiagnostic(
          severity: ParseSeverity.error,
          code: 'gpx.parse.xml_error',
          message: 'Malformed GPX XML: $reason',
          node: const ParseNodeReference(path: 'gpx.document'),
        ),
      );
      return ActivityParseResult(
        activity: RawActivity(),
        diagnostics: diagnostics,
      );
    } on FormatException catch (error) {
      final trimmed = error.message.trim();
      final reason = trimmed.isEmpty ? error.toString() : trimmed;
      diagnostics.add(
        ParseDiagnostic(
          severity: ParseSeverity.error,
          code: 'gpx.parse.format_error',
          message: 'Failed to parse GPX payload: $reason',
          node: const ParseNodeReference(path: 'gpx.document'),
        ),
      );
      return ActivityParseResult(
        activity: RawActivity(),
        diagnostics: diagnostics,
      );
    }
    final root = document.rootElement;
    if (root.name.local != 'gpx') {
      diagnostics.add(
        ParseDiagnostic(
          severity: ParseSeverity.error,
          code: 'gpx.document.unexpected_root',
          message:
              'The root element is <${root.name.local}>, not <gpx>; this is '
              'not a GPX file.',
          node: const ParseNodeReference(path: 'gpx.document'),
          suggestedFix:
              'Read the file as the format it is in, or leave the format out '
              'so it is detected.',
          priority: 0,
        ),
      );
      return ActivityParseResult(
        activity: RawActivity(),
        diagnostics: diagnostics,
      );
    }
    final creator = root.getAttribute('creator');
    var metadataName = _firstText(root, 'name');
    var metadataDescription = _firstText(root, 'desc');
    final metadataExtensions = <GpxExtensionNode>[];
    ActivityDeviceMetadata? device;
    // The library's own <device> becomes the activity's device rather than
    // a raw extension node; earlier releases wrote it without a namespace,
    // so it inherited the GPX one.
    void readExtension(XmlElement child) {
      if (isLibraryElement(child, 'device', formatNamespaces: _gpxNamespaces)) {
        device ??= readLibraryDevice(child);
        return;
      }
      metadataExtensions.add(extensionNodeFromXml(child));
    }

    void readExtensions(XmlElement extensions) =>
        extensions.childElements.forEach(readExtension);

    // GPX 1.1 wraps metadata; GPX 1.0 keeps name/desc/time at the root.
    final metadataElement = root.getElement('metadata');
    final fileLinks = _Links(diagnostics, 'gpx.metadata');
    Person? author;
    Copyright? copyright;
    String? keywords;
    Bounds? bounds;
    DateTime? creationTime;
    String? authorName;
    String? authorEmail;
    // GPX 1.1 keeps the file's own data in <metadata>; GPX 1.0 at the root,
    // with the author and email as plain text.
    void readFileChild(XmlElement child) {
      if (fileLinks.take(child)) return;
      switch (child.name.local) {
        case 'author':
          if (child.childElements.isEmpty) {
            authorName ??= _nonEmpty(child.innerText);
          } else {
            author ??= _readPerson(child, diagnostics, 'gpx.metadata.author');
          }
        case 'email':
          authorEmail ??= _nonEmpty(child.innerText);
        case 'copyright':
          copyright ??= _readCopyright(
            child,
            diagnostics,
            'gpx.metadata.copyright',
          );
        case 'keywords':
          keywords ??= _nonEmpty(child.innerText);
        case 'bounds':
          bounds ??= _readBounds(child, diagnostics, 'gpx.metadata.bounds');
        case 'time':
          creationTime ??= _readTime(
            _nonEmpty(child.innerText),
            diagnostics,
            'gpx.metadata.time',
          );
      }
    }

    if (metadataElement != null) {
      metadataName = _firstText(metadataElement, 'name') ?? metadataName;
      metadataDescription =
          _firstText(metadataElement, 'desc') ?? metadataDescription;
      for (final child in metadataElement.childElements) {
        if (child.name.local == 'extensions') {
          readExtensions(child);
        } else {
          readFileChild(child);
        }
      }
    }
    // GPX 1.0 has no <extensions>: its foreign elements stand directly in
    // the root, a track or a point.
    final gpxNamespace = root.name.namespaceUri;
    bool isForeign(XmlElement element) {
      final uri = element.name.namespaceUri;
      return uri != null && uri.isNotEmpty && uri != gpxNamespace;
    }

    for (final child in root.childElements) {
      if (child.name.local == 'extensions') {
        readExtensions(child);
      } else if (isForeign(child)) {
        readExtension(child);
      } else if (metadataElement == null) {
        readFileChild(child);
      }
    }
    if (authorName != null || authorEmail != null) {
      author ??= Person(name: authorName, email: authorEmail);
    }
    // Parse each <trk> element independently so that multi-track files can be
    // round-tripped without structural loss.
    final parsedTracks = <_GpxTrackData>[];
    var overallSport = Sport.unknown;

    for (final trk in root.childElements) {
      if (trk.name.local != 'trk') continue;

      final trackTexts = _batchTrackTexts(trk);
      final trkName = trackTexts['name'];
      final trkDesc = trackTexts['desc'];
      final trkType = trackTexts['type'];
      final trkComment = trackTexts['cmt'];
      final trkSource = trackTexts['src'];
      final trkNumber = _readNumber(
        trackTexts['number'],
        diagnostics,
        'gpx.trk.number',
      );
      var trkSport = Sport.unknown;
      if (trkType != null && trkType.trim().isNotEmpty) {
        trkSport = _sportFromString(trkType);
      }

      final trkExtensions = <GpxExtensionNode>[];
      final trkLinks = _Links(diagnostics, 'gpx.trk');
      for (final child in trk.childElements) {
        if (!isForeign(child) && trkLinks.take(child)) continue;
        if (child.name.local == 'extensions') {
          trkExtensions.addAll(extensionNodesFromChildren(child));
        } else if (isForeign(child) && !isLibraryElement(child, 'type')) {
          // The library's own <type> carries a GPX 1.0 track type, read
          // with the other track texts.
          trkExtensions.add(extensionNodeFromXml(child));
        }
      }

      final trkPoints = <GeoPoint>[];
      final trkChannels = <Channel, List<Sample>>{};
      final trkLaps = <Lap>[];
      final segmentStarts = <int>[];

      for (final trkseg in trk.childElements) {
        if (trkseg.name.local != 'trkseg') continue;
        final segmentStartIndex = trkPoints.length;

        DateTime? segmentStart;
        DateTime? segmentEnd;
        var segmentDistance = 0.0;
        GeoPoint? previous;
        var index = 0;

        for (final trkpt in trkseg.childElements) {
          if (trkpt.name.local != 'trkpt') continue;

          index++;
          final latText = trkpt.getAttribute('lat');
          final lonText = trkpt.getAttribute('lon');
          final lat = parseFiniteDouble(latText);
          final lon = parseFiniteDouble(lonText);
          if (lat == null || lon == null) {
            diagnostics.add(
              ParseDiagnostic(
                severity: ParseSeverity.warning,
                code: 'gpx.trackpoint.missing_coordinates',
                message:
                    'Skipping GPX trackpoint with missing or unreadable '
                    'coordinates (index $index).',
                node: ParseNodeReference(
                  path: 'gpx.trk.trkseg.trkpt',
                  index: index - 1,
                ),
              ),
            );
            continue;
          }

          String? timeText;
          String? eleText;
          // The point's extension elements: inside <extensions> in GPX 1.1,
          // directly in the point in GPX 1.0.
          final extensionNodes = <XmlElement>[];
          Map<String, String>? pointAttributes;
          _Links? pointLinks;
          // GPX 1.0's own <course> and <speed>.
          List<XmlElement>? pointValues;

          for (final child in trkpt.childElements) {
            final local = child.name.local;
            switch (local) {
              case 'time':
                timeText ??= child.innerText.trim();
                break;
              case 'ele':
                eleText ??= child.innerText.trim();
                break;
              case 'extensions':
                extensionNodes.addAll(child.childElements);
                break;
              default:
                if (isForeign(child)) {
                  extensionNodes.add(child);
                } else if (_linkElements.contains(local)) {
                  (pointLinks ??= _Links(
                    diagnostics,
                    'gpx.trk.trkseg.trkpt',
                  )).take(child);
                } else if (local == 'course' || local == 'speed') {
                  (pointValues ??= []).add(child);
                } else if (_pointAttributeElements.contains(local)) {
                  final value = child.innerText.trim();
                  if (value.isNotEmpty) {
                    (pointAttributes ??= {})[local] = value;
                  }
                }
            }
          }

          DateTime? time;
          if (timeText != null) {
            try {
              time = parseTimestampAssumeUtc(timeText);
            } catch (_) {
              diagnostics.add(
                ParseDiagnostic(
                  severity: ParseSeverity.warning,
                  code: 'gpx.trackpoint.invalid_timestamp',
                  message:
                      'Invalid timestamp "$timeText" at $lat,$lon; '
                      'point kept with epoch fallback time.',
                  node: ParseNodeReference(
                    path: 'gpx.trk.trkseg.trkpt',
                    index: index - 1,
                  ),
                ),
              );
            }
          } else {
            diagnostics.add(
              ParseDiagnostic(
                severity: ParseSeverity.warning,
                code: 'gpx.trackpoint.missing_timestamp',
                message:
                    'Trackpoint at $lat,$lon has no <time>; point kept '
                    'with epoch fallback time.',
                node: ParseNodeReference(
                  path: 'gpx.trk.trkseg.trkpt',
                  index: index - 1,
                ),
              ),
            );
          }
          final hasGenuineTime = time != null;
          time ??= DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

          final elevation = parseFiniteDouble(eleText);
          if (eleText != null && elevation == null) {
            diagnostics.add(
              ParseDiagnostic(
                severity: ParseSeverity.warning,
                code: 'gpx.trackpoint.invalid_elevation',
                message:
                    'Invalid elevation "$eleText" at $time; treating as null.',
                node: ParseNodeReference(
                  path: 'gpx.trk.trkseg.trkpt',
                  index: index - 1,
                  description: time.toIso8601String(),
                ),
              ),
            );
          }
          List<GpxExtensionNode>? pointExtensions;
          void addValue(Channel channel, String name, String valueText) {
            if (valueText.isEmpty) return;
            final parsed = parseFiniteDouble(valueText);
            if (parsed == null) {
              diagnostics.add(
                ParseDiagnostic(
                  severity: ParseSeverity.warning,
                  code: 'gpx.extension.invalid_number',
                  message:
                      'Unparsable extension value "$valueText" for $name at $time.',
                  node: ParseNodeReference(
                    path: 'gpx.trk.trkseg.trkpt.extensions.$name',
                    index: index - 1,
                  ),
                ),
              );
              return;
            }
            trkChannels
                .putIfAbsent(channel, () => [])
                .add(Sample(time: time!, value: parsed));
          }

          for (final value in pointValues ?? const <XmlElement>[]) {
            final name = value.name.local;
            addValue(_tpxTagToChannel[name]!, name, value.innerText.trim());
          }
          for (final tpext in extensionNodes) {
            final local = tpext.name.local;
            final text = tpext.innerText.trim();
            final valueNamespace =
                !isForeign(tpext) ||
                tpext.name.namespaceUri == _gpxDataNamespace;
            if (valueNamespace &&
                tpext.childElements.isEmpty &&
                (_unqualifiedChannels.containsKey(local) ||
                    parseFiniteDouble(text) != null)) {
              // A sensor value written without a namespace (OsmAnd, Strava,
              // Apple and others), in the GPX namespace where no extension
              // may stand, or in cluetrust's GPXDATA (Movescount): a known
              // channel, or a custom one as for unknown TrackPointExtension
              // tags.
              addValue(
                _unqualifiedChannels[local] ?? Channel.custom(local),
                local,
                text,
              );
            } else if (tpext.name.local == 'TrackPointExtension') {
              for (final child in tpext.childElements) {
                final name = child.name.local;
                // Known tags map to built-in channels; unknown numeric
                // tags (as written before the library namespace held
                // them) are preserved as custom channels.
                addValue(
                  _tpxTagToChannel[name] ?? Channel.custom(name),
                  name,
                  child.innerText.trim(),
                );
              }
            } else if (tpext.name.local == 'PowerInWatts' &&
                tpext.name.namespaceUri == _powerExtensionNamespace) {
              addValue(Channel.power, 'PowerInWatts', tpext.innerText.trim());
            } else if (isLibraryElement(tpext, libraryChannelsElement)) {
              for (final child in tpext.childElements) {
                final id = child.getAttribute('id')?.trim();
                if (child.name.local != libraryChannelElement ||
                    id == null ||
                    id.isEmpty) {
                  continue;
                }
                addValue(Channel.custom(id), id, child.innerText.trim());
              }
            } else {
              // Preserve unrecognized point-level extension elements for
              // lossless round-trips.
              (pointExtensions ??= []).add(extensionNodeFromXml(tpext));
            }
          }
          final point = GeoPoint(
            latitude: lat,
            longitude: lon,
            elevation: elevation,
            time: time,
            gpxExtensions: pointExtensions,
            gpxAttributes: pointAttributes,
            links: pointLinks?.links,
          );
          trkPoints.add(point);
          // A synthesized epoch fallback (no genuine <time>) must not pull
          // the segment's lap bounds back to 1970.
          if (hasGenuineTime) {
            if (segmentStart == null || time.isBefore(segmentStart)) {
              segmentStart = time;
            }
            if (segmentEnd == null || time.isAfter(segmentEnd)) {
              segmentEnd = time;
            }
          }
          final prev = previous;
          if (prev != null) {
            segmentDistance += haversineMeters(prev, point);
          }
          previous = point;
        } // end trkpt loop
        if (trkPoints.length > segmentStartIndex) {
          // A non-empty segment: remember where it begins so the encoder can
          // re-split the flat point list back into <trkseg> boundaries.
          segmentStarts.add(segmentStartIndex);
        }
        if (segmentStart != null && segmentEnd != null) {
          trkLaps.add(
            Lap(
              startTime: segmentStart,
              endTime: segmentEnd,
              distanceMeters: segmentDistance > 0 ? segmentDistance : null,
              name: 'Segment ${trkLaps.length + 1}',
            ),
          );
        }
      } // end trkseg loop

      parsedTracks.add(
        _GpxTrackData(
          points: trkPoints,
          channels: trkChannels,
          laps: trkLaps,
          name: trkName,
          description: trkDesc,
          type: trkType,
          sport: trkSport,
          extensions: trkExtensions,
          segmentStarts: segmentStarts.length > 1 ? segmentStarts : const [],
          comment: trkComment,
          source: trkSource,
          number: trkNumber,
          links: trkLinks.links,
        ),
      );

      if (trkSport != Sport.unknown && overallSport == Sport.unknown) {
        overallSport = trkSport;
      }
    } // end trk loop

    if (parsedTracks.length > 1) {
      diagnostics.add(
        ParseDiagnostic(
          severity: ParseSeverity.info,
          code: 'gpx.multi_track',
          message:
              'Multi-track GPX file (${parsedTracks.length} tracks); '
              'additional tracks preserved in RawActivity.additionalTracks.',
          node: const ParseNodeReference(path: 'gpx.trk'),
        ),
      );
    }

    // Root-level waypoints (<wpt>) and routes (<rte>) are preserved as
    // structured data (with their names, symbols, and other metadata) rather
    // than folded into the track, so their identity survives a round-trip.
    final waypoints = <GeoPoint>[];
    final routes = <GpxRoute>[];
    for (final child in root.childElements) {
      if (child.name.local == 'wpt') {
        final point = _parseGpxPoint(child, diagnostics, 'gpx.wpt', 'gpx.wpt');
        if (point != null) waypoints.add(point);
      } else if (child.name.local == 'rte') {
        final rtePoints = <GeoPoint>[];
        final routeMeta = <String, String>{};
        final routeLinks = _Links(diagnostics, 'gpx.rte');
        final routeExtensions = <GpxExtensionNode>[];
        String? routeName;
        for (final rteChild in child.childElements) {
          final local = rteChild.name.local;
          if (isLibraryElement(rteChild, 'type')) {
            // The library's own <type> carries a GPX 1.0 route type.
            final value = rteChild.innerText.trim();
            if (value.isNotEmpty) routeMeta['type'] = value;
          } else if (isForeign(rteChild)) {
            // GPX 1.0 has no <extensions>: foreign elements stand in the
            // route itself.
            routeExtensions.add(extensionNodeFromXml(rteChild));
          } else if (local == 'rtept') {
            final point = _parseGpxPoint(
              rteChild,
              diagnostics,
              'gpx.rtept',
              'gpx.rte.rtept',
            );
            if (point != null) rtePoints.add(point);
          } else if (local == 'name') {
            routeName = rteChild.innerText.trim();
          } else if (local == 'extensions') {
            routeExtensions.addAll(extensionNodesFromChildren(rteChild));
          } else if (!routeLinks.take(rteChild)) {
            final value = rteChild.innerText.trim();
            if (value.isNotEmpty) routeMeta[local] = value;
          }
        }
        routes.add(
          GpxRoute(
            name: routeName,
            points: rtePoints,
            metadata: routeMeta,
            links: routeLinks.links,
            extensions: routeExtensions,
          ),
        );
      }
    }

    // Build primary activity from first track (or empty if no tracks).
    final primary = parsedTracks.isNotEmpty ? parsedTracks.first : null;

    final additionalTracks = parsedTracks.length > 1
        ? parsedTracks
              .skip(1)
              .map(
                (t) => RawActivity(
                  points: t.points,
                  channels: t.channels,
                  laps: t.laps,
                  sport: t.sport,
                  creator: creator,
                  device: device,
                  gpxMetadataName: metadataName,
                  gpxMetadataDescription: metadataDescription,
                  gpxMetadataExtensions: metadataExtensions,
                  gpxTrackName: t.name,
                  gpxTrackDescription: t.description,
                  gpxTrackType: t.type,
                  gpxTrackExtensions: t.extensions,
                  gpxTrackSegments: t.segmentStarts,
                  trackComment: t.comment,
                  trackSource: t.source,
                  trackNumber: t.number,
                  trackLinks: t.links,
                ),
              )
              .toList()
        : <RawActivity>[];

    final activity = RawActivity(
      points: primary?.points ?? const [],
      channels: primary?.channels ?? const {},
      laps: primary?.laps ?? const [],
      sport: overallSport,
      creator: creator,
      device: device,
      gpxMetadataName: metadataName,
      gpxMetadataDescription: metadataDescription,
      gpxMetadataExtensions: metadataExtensions,
      gpxTrackName: primary?.name,
      gpxTrackDescription: primary?.description,
      gpxTrackType: primary?.type,
      gpxTrackExtensions: primary?.extensions ?? const [],
      additionalTracks: additionalTracks,
      gpxWaypoints: waypoints,
      gpxRoutes: routes,
      gpxTrackSegments: primary?.segmentStarts ?? const [],
      trackComment: primary?.comment,
      trackSource: primary?.source,
      trackNumber: primary?.number,
      trackLinks: primary?.links,
      links: fileLinks.links,
      author: author,
      copyright: copyright,
      keywords: keywords,
      bounds: bounds,
      creationTime: creationTime,
    );
    return ActivityParseResult(activity: activity, diagnostics: diagnostics);
  }

  Sport _sportFromString(String value) {
    if (value.isEmpty) {
      return Sport.unknown;
    }

    return GpxParser._gpxSportMap[value.trim().toLowerCase()] ?? Sport.unknown;
  }
}

/// The GPX namespaces, which an extension element written without one
/// inherits.
const Set<String> _gpxNamespaces = {
  'http://www.topografix.com/GPX/1/1',
  'http://www.topografix.com/GPX/1/0',
};

/// Parses a `<wpt>`/`<rtept>` element into a [GeoPoint], preserving its
/// standard child elements (name, sym, desc, …) in [GeoPoint.gpxAttributes]
/// and foreign `<extensions>` children in [GeoPoint.gpxExtensions]. Points
/// without a parsable timestamp keep a deterministic UTC-epoch fallback.
GeoPoint? _parseGpxPoint(
  XmlElement element,
  List<ParseDiagnostic> diagnostics,
  String codePrefix,
  String path,
) {
  final lat = parseFiniteDouble(element.getAttribute('lat'));
  final lon = parseFiniteDouble(element.getAttribute('lon'));
  if (lat == null || lon == null) {
    diagnostics.add(
      ParseDiagnostic(
        severity: ParseSeverity.warning,
        code: '$codePrefix.invalid_coordinates',
        message:
            'Skipping <${element.name.local}> with missing or unreadable '
            'coordinates.',
        node: ParseNodeReference(path: path),
      ),
    );
    return null;
  }
  String? timeText;
  String? eleText;
  Map<String, String>? attributes;
  List<GpxExtensionNode>? extensions;
  _Links? links;
  for (final child in element.childElements) {
    final local = child.name.local;
    switch (local) {
      case 'time':
        timeText ??= child.innerText.trim();
        break;
      case 'ele':
        eleText ??= child.innerText.trim();
        break;
      case 'extensions':
        for (final ext in child.childElements) {
          (extensions ??= []).add(extensionNodeFromXml(ext));
        }
        break;
      default:
        // GPX 1.0 puts foreign elements directly in the point.
        final uri = child.name.namespaceUri;
        if (uri != null && uri.isNotEmpty && uri != element.name.namespaceUri) {
          (extensions ??= []).add(extensionNodeFromXml(child));
        } else if (_linkElements.contains(local)) {
          (links ??= _Links(diagnostics, path)).take(child);
        } else if (GpxParser._pointAttributeElements.contains(local)) {
          final value = child.innerText.trim();
          if (value.isNotEmpty) (attributes ??= {})[local] = value;
        }
    }
  }
  DateTime? time;
  if (timeText != null && timeText.isNotEmpty) {
    try {
      time = parseTimestampAssumeUtc(timeText);
    } catch (_) {
      diagnostics.add(
        ParseDiagnostic(
          severity: ParseSeverity.warning,
          code: '$codePrefix.invalid_timestamp',
          message:
              'Invalid timestamp "$timeText" on <${element.name.local}>; '
              'point kept with epoch fallback time.',
          node: ParseNodeReference(path: path),
        ),
      );
    }
  }
  final elevation = parseFiniteDouble(eleText);
  if (eleText != null && elevation == null) {
    diagnostics.add(
      ParseDiagnostic(
        severity: ParseSeverity.warning,
        code: '$codePrefix.invalid_elevation',
        message:
            'Invalid elevation "$eleText" on <${element.name.local}>; '
            'treating as null.',
        node: ParseNodeReference(path: path),
      ),
    );
  }
  return GeoPoint(
    latitude: lat,
    longitude: lon,
    elevation: elevation,
    time: time ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    gpxAttributes: attributes,
    gpxExtensions: extensions,
    links: links?.links,
  );
}

/// The elements a GPX point, track or route holds its links in.
const Set<String> _linkElements = {'link', 'url', 'urlname'};

String? _firstText(XmlElement element, String localName) {
  // Direct case-sensitive lookup (XML is case-sensitive anyway)
  for (final child in element.childElements) {
    if (child.name.local == localName) {
      return child.innerText.isEmpty ? null : child.innerText.trim();
    }
  }
  return null;
}

/// Batch lookup for track metadata to avoid repeated element scans
Map<String, String?> _batchTrackTexts(XmlElement trackElement) {
  final texts = <String, String?>{};
  for (final child in trackElement.childElements) {
    final localName = child.name.local;
    if (const {
      'name',
      'desc',
      'type',
      'cmt',
      'src',
      'number',
    }.contains(localName)) {
      final trimmed = child.innerText.trim();
      texts[localName] = trimmed.isEmpty ? null : trimmed;
    }
  }
  return texts;
}

/// Internal data holder for one parsed GPX `<trk>` element.
class _GpxTrackData {
  _GpxTrackData({
    required this.points,
    required this.channels,
    required this.laps,
    required this.name,
    required this.description,
    required this.type,
    required this.sport,
    required this.extensions,
    required this.segmentStarts,
    required this.comment,
    required this.source,
    required this.number,
    required this.links,
  });

  final String? comment;
  final String? source;
  final int? number;
  final List<Link> links;

  final List<GeoPoint> points;
  final Map<Channel, Iterable<Sample>> channels;
  final List<Lap> laps;
  final String? name;
  final String? description;
  final String? type;
  final Sport sport;
  final List<GpxExtensionNode> extensions;
  final List<int> segmentStarts;
}

/// Collects the links of one GPX element: `<link>` children (GPX 1.1) and
/// the `<url>`/`<urlname>` pair (GPX 1.0).
class _Links {
  _Links(this.diagnostics, this.path);

  final List<ParseDiagnostic> diagnostics;
  final String path;
  final List<Link> _links = [];
  String? _url;
  String? _urlName;

  /// Takes [child] when it is a link element; false otherwise.
  bool take(XmlElement child) {
    switch (child.name.local) {
      case 'link':
        final link = _readLink(child, diagnostics, path);
        if (link != null) _links.add(link);
        return true;
      case 'url':
        _url ??= _nonEmpty(child.innerText);
        return true;
      case 'urlname':
        _urlName ??= _nonEmpty(child.innerText);
        return true;
    }
    return false;
  }

  List<Link> get links {
    if (_url != null) {
      return [Link(href: _url!, text: _urlName), ..._links];
    }
    if (_urlName != null) {
      diagnostics.add(
        ParseDiagnostic(
          severity: ParseSeverity.warning,
          code: 'gpx.link.missing_href',
          message: 'A <urlname> at $path has no <url> and is skipped.',
          node: ParseNodeReference(path: path),
        ),
      );
    }
    return _links;
  }
}

Link? _readLink(
  XmlElement element,
  List<ParseDiagnostic> diagnostics,
  String path,
) {
  String? text;
  String? type;
  for (final child in element.childElements) {
    switch (child.name.local) {
      case 'text':
        text ??= _nonEmpty(child.innerText);
      case 'type':
        type ??= _nonEmpty(child.innerText);
    }
  }
  final href = _nonEmpty(element.getAttribute('href'));
  if (href == null) {
    diagnostics.add(
      ParseDiagnostic(
        severity: ParseSeverity.warning,
        code: 'gpx.link.missing_href',
        message: 'A <link> at $path has no href and is skipped.',
        node: ParseNodeReference(path: '$path.link'),
      ),
    );
    return null;
  }
  return Link(href: href, text: text, type: type);
}

String? _nonEmpty(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// A GPX 1.1 `<author>`: name, email (`id` and `domain`) and link.
Person? _readPerson(
  XmlElement element,
  List<ParseDiagnostic> diagnostics,
  String path,
) {
  String? name;
  String? email;
  Link? link;
  for (final child in element.childElements) {
    switch (child.name.local) {
      case 'name':
        name ??= _nonEmpty(child.innerText);
      case 'email':
        final id = _nonEmpty(child.getAttribute('id'));
        final domain = _nonEmpty(child.getAttribute('domain'));
        if (id != null && domain != null) {
          email ??= '$id@$domain';
        } else {
          diagnostics.add(
            ParseDiagnostic(
              severity: ParseSeverity.warning,
              code: 'gpx.metadata.invalid_email',
              message:
                  'An <email> at $path lacks its id or domain and is '
                  'skipped.',
              node: ParseNodeReference(path: '$path.email'),
            ),
          );
        }
      case 'link':
        link ??= _readLink(child, diagnostics, path);
    }
  }
  final person = Person(name: name, email: email, link: link);
  return person.isEmpty ? null : person;
}

Copyright? _readCopyright(
  XmlElement element,
  List<ParseDiagnostic> diagnostics,
  String path,
) {
  final holder = _nonEmpty(element.getAttribute('author'));
  if (holder == null) {
    diagnostics.add(
      ParseDiagnostic(
        severity: ParseSeverity.warning,
        code: 'gpx.metadata.invalid_copyright',
        message: 'A <copyright> at $path has no author and is skipped.',
        node: ParseNodeReference(path: path),
      ),
    );
    return null;
  }
  return Copyright(
    holder: holder,
    year: _nonEmpty(_firstText(element, 'year')),
    license: _nonEmpty(_firstText(element, 'license')),
  );
}

Bounds? _readBounds(
  XmlElement element,
  List<ParseDiagnostic> diagnostics,
  String path,
) {
  double? value(String name) => parseFiniteDouble(element.getAttribute(name));
  final minLat = value('minlat');
  final minLon = value('minlon');
  final maxLat = value('maxlat');
  final maxLon = value('maxlon');
  if (minLat == null || minLon == null || maxLat == null || maxLon == null) {
    diagnostics.add(
      ParseDiagnostic(
        severity: ParseSeverity.warning,
        code: 'gpx.metadata.invalid_bounds',
        message:
            'A <bounds> at $path lacks a readable coordinate and is '
            'skipped.',
        node: ParseNodeReference(path: path),
      ),
    );
    return null;
  }
  return Bounds(
    minLatitude: minLat,
    minLongitude: minLon,
    maxLatitude: maxLat,
    maxLongitude: maxLon,
  );
}

DateTime? _readTime(
  String? text,
  List<ParseDiagnostic> diagnostics,
  String path,
) {
  if (text == null || text.isEmpty) return null;
  try {
    return parseTimestampAssumeUtc(text);
  } catch (_) {
    diagnostics.add(
      ParseDiagnostic(
        severity: ParseSeverity.warning,
        code: 'gpx.metadata.invalid_time',
        message: 'Invalid time "$text" at $path; treating as absent.',
        node: ParseNodeReference(path: path),
      ),
    );
    return null;
  }
}

int? _readNumber(String? text, List<ParseDiagnostic> diagnostics, String path) {
  if (text == null || text.isEmpty) return null;
  final number = int.tryParse(text);
  if (number == null || number < 0) {
    diagnostics.add(
      ParseDiagnostic(
        severity: ParseSeverity.warning,
        code: 'gpx.track.invalid_number',
        message: 'Invalid <number> "$text" at $path; treating as absent.',
        node: ParseNodeReference(path: path),
      ),
    );
    return null;
  }
  return number;
}
