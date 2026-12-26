// SPDX-License-Identifier: BSD-3-Clause
import '../channel_mapper.dart';
import '../library_namespace.dart';
import '../models.dart';
import '../stable_sort.dart';
import 'activity_encoder.dart';
import 'document_builder.dart';
import 'encoder_options.dart';
import 'encoder_utils.dart';
import 'extension_xml.dart';

/// Encoder for the GPX file format.
class GpxEncoder implements ActivityFormatEncoder {
  const GpxEncoder();
  @override
  String encode(RawActivity activity, EncoderOptions options) {
    final emitGpx10 = options.gpxVersion == GpxVersion.v1_0;
    final points = [...activity.points];
    stableSort(points, (a, b) => a.time.compareTo(b.time));

    final metadataExtensions = activity.gpxMetadataExtensions;
    final tracks = [activity, ...activity.additionalTracks];
    final namespaceRegistry = <String, String>{};
    for (final extension in [
      ...metadataExtensions,
      for (final track in tracks) ...track.gpxTrackExtensions,
      for (final track in tracks)
        for (final point in track.points) ...?point.gpxExtensions,
      for (final waypoint in activity.gpxWaypoints) ...?waypoint.gpxExtensions,
      for (final route in activity.gpxRoutes) ...[
        ...route.extensions,
        for (final point in route.points) ...?point.gpxExtensions,
      ],
    ]) {
      forEachExtensionNode(
        extension,
        (node) => _registerNamespace(node, namespaceRegistry),
      );
    }
    final builder = DocumentBuilder();
    builder.processing('xml', 'version="1.0" encoding="UTF-8"');
    final gpxNamespace = emitGpx10
        ? 'http://www.topografix.com/GPX/1/0'
        : 'http://www.topografix.com/GPX/1/1';
    final gpxSchemaLocation =
        '$gpxNamespace '
        '$gpxNamespace/gpx.xsd '
        'http://www.garmin.com/xmlschemas/TrackPointExtension/v2 '
        'http://www8.garmin.com/xmlschemas/TrackPointExtensionv2.xsd '
        '$_powerNamespace '
        'http://www.garmin.com/xmlschemas/PowerExtensionv1.xsd '
        '$librarySchemaLocationPair';
    final rootAttributes = <String, String>{
      'creator': activity.creator ?? 'activity_files',
      'version': emitGpx10 ? '1.0' : '1.1',
      'xmlns': gpxNamespace,
      'xmlns:xsi': 'http://www.w3.org/2001/XMLSchema-instance',
      'xmlns:gpxtpx': 'http://www.garmin.com/xmlschemas/TrackPointExtension/v2',
      'xmlns:gpxpx': _powerNamespace,
      'xsi:schemaLocation': gpxSchemaLocation,
    };
    namespaceRegistry.forEach(
      (prefix, uri) => rootAttributes.putIfAbsent('xmlns:$prefix', () => uri),
    );
    final libraryChannels = _libraryChannels(tracks);
    final deltas = <Channel, Duration>{
      for (final field in _tpxFields)
        field.channel: options.maxDeltaFor(field.channel),
      Channel.power: options.maxDeltaFor(Channel.power),
      for (final channel in libraryChannels)
        channel: options.maxDeltaFor(channel),
    };
    final searchDelta = deltas.values.fold<Duration>(
      options.defaultMaxDelta,
      (previous, current) => current > previous ? current : previous,
    );
    builder.element(
      'gpx',
      attributes: rootAttributes,
      nest: () {
        final includeMetadata =
            points.isNotEmpty ||
            activity.creator != null ||
            _normalizeText(activity.gpxMetadataName) != null ||
            _normalizeText(activity.gpxMetadataDescription) != null ||
            (activity.device?.isNotEmpty ?? false) ||
            metadataExtensions.isNotEmpty ||
            activity.links.isNotEmpty ||
            activity.author != null ||
            activity.copyright != null ||
            activity.keywords != null ||
            activity.bounds != null ||
            activity.creationTime != null;
        if (includeMetadata) {
          // Channel mapping validated at parse time by channel_mapper.dart
          // The file's own time; without one, the first point's, as a reader
          // takes it for the start.
          final fileTime =
              activity.creationTime ??
              (points.isNotEmpty ? points.first.time.toUtc() : null);
          final metadataName = _normalizeText(activity.gpxMetadataName);
          final metadataDescription = _normalizeText(
            activity.gpxMetadataDescription ??
                (activity.gpxIncludeCreatorMetadataDescription
                    ? activity.creator
                    : null),
          );
          final device = activity.device;
          final hasDevice = device?.isNotEmpty ?? false;
          void writeNameAndDescription() {
            if (metadataName != null) {
              builder.element('name', nest: metadataName);
            }
            if (metadataDescription != null) {
              builder.element('desc', nest: metadataDescription);
            }
          }

          void writeExtensionsBlock() {
            if (!hasDevice && metadataExtensions.isEmpty) {
              return;
            }
            builder.element(
              'extensions',
              nest: () => _writeFileExtensions(
                builder,
                hasDevice ? device : null,
                metadataExtensions,
              ),
            );
          }

          void writeTimeKeywordsBounds() {
            if (fileTime != null) {
              builder.element('time', nest: fileTime.toIso8601String());
            }
            final keywords = _normalizeText(activity.keywords);
            if (keywords != null) builder.element('keywords', nest: keywords);
            final bounds = activity.bounds;
            if (bounds != null) {
              builder.element(
                'bounds',
                attributes: {
                  'minlat': _coordinate(bounds.minLatitude),
                  'minlon': _coordinate(bounds.minLongitude),
                  'maxlat': _coordinate(bounds.maxLatitude),
                  'maxlon': _coordinate(bounds.maxLongitude),
                },
              );
            }
          }

          final author = activity.author;
          if (emitGpx10) {
            // GPX 1.0 places metadata fields directly under the root element,
            // in this order; its extension content comes after the tracks.
            writeNameAndDescription();
            final authorName = _normalizeText(author?.name);
            if (authorName != null) {
              builder.element('author', nest: authorName);
            }
            final email = _normalizeText(author?.email);
            if (email != null && gpx10HoldsEmail(email)) {
              builder.element('email', nest: email);
            }
            _writeLinks(builder, activity.links, options);
            writeTimeKeywordsBounds();
          } else {
            builder.element(
              'metadata',
              nest: () {
                // The GPX 1.1 schema fixes this order: name, desc, author,
                // copyright, link, time, keywords, bounds, extensions.
                writeNameAndDescription();
                if (author != null) _writeAuthor(builder, author);
                final copyright = activity.copyright;
                if (copyright != null) {
                  builder.element(
                    'copyright',
                    attributes: {'author': copyright.holder},
                    nest: () {
                      final year = _normalizeText(copyright.year);
                      if (year != null) builder.element('year', nest: year);
                      final license = _normalizeText(copyright.license);
                      if (license != null) {
                        builder.element('license', nest: license);
                      }
                    },
                  );
                }
                _writeLinks(builder, activity.links, options);
                writeTimeKeywordsBounds();
                writeExtensionsBlock();
              },
            );
          }
        }
        // Standalone waypoints and routes precede tracks in the GPX schema.
        for (final waypoint in activity.gpxWaypoints) {
          _writeWaypointElement(builder, 'wpt', waypoint, options);
        }
        for (final route in activity.gpxRoutes) {
          _writeRoute(builder, route, options);
        }
        for (final (index, track) in tracks.indexed) {
          _writeTrack(
            builder: builder,
            // Original (unsorted) order: gpxTrackSegments' boundary indices
            // were computed against this order at parse time, so segment
            // membership has to be decided before any re-sort, not after --
            // see _writeTrack's own per-segment sort below.
            points: track.points,
            channelCursor: ChannelMapper.cursor(
              track.channels,
              maxDelta: searchDelta,
            ),
            segmentStarts: track.gpxTrackSegments,
            trackName:
                _normalizeText(track.gpxTrackName) ??
                _normalizeText(track.gpxMetadataName) ??
                _normalizeText(track.creator) ??
                (index == 0 ? 'Workout' : 'Track'),
            trackDescription: _normalizeText(track.gpxTrackDescription),
            trackType:
                _normalizeText(track.gpxTrackType) ?? _sportLabel(track.sport),
            trackExtensions: track.gpxTrackExtensions,
            trackComment: _normalizeText(track.trackComment),
            trackSource: _normalizeText(track.trackSource),
            trackNumber: track.trackNumber,
            trackLinks: track.trackLinks,
            options: options,
            deltas: deltas,
            libraryChannels: libraryChannels,
          );
        }
        // GPX 1.0 has no <extensions>: foreign elements follow the tracks.
        if (emitGpx10) {
          final device = activity.device;
          _writeFileExtensions(
            builder,
            (device?.isNotEmpty ?? false) ? device : null,
            metadataExtensions,
          );
        }
      },
    );
    return serializeDocument(builder);
  }

  void _writeTrack({
    required DocumentBuilder builder,
    required List<GeoPoint> points,
    required ChannelCursor channelCursor,
    required String trackName,
    required String? trackDescription,
    required String trackType,
    required List<GpxExtensionNode> trackExtensions,
    required String? trackComment,
    required String? trackSource,
    required int? trackNumber,
    required List<Link> trackLinks,
    required List<int> segmentStarts,
    required EncoderOptions options,
    required Map<Channel, Duration> deltas,
    required List<Channel> libraryChannels,
  }) {
    builder.element(
      'trk',
      nest: () {
        // Both versions: name, cmt, desc, src, link (1.0: url, urlname),
        // number, then type and extensions.
        builder.element('name', nest: trackName);
        if (trackComment != null) builder.element('cmt', nest: trackComment);
        if (trackDescription != null) {
          builder.element('desc', nest: trackDescription);
        }
        if (trackSource != null) builder.element('src', nest: trackSource);
        _writeLinks(builder, trackLinks, options);
        if (trackNumber != null) {
          builder.element('number', nest: '$trackNumber');
        }
        if (_isGpx10(options)) {
          // GPX 1.0 has no <trk><type>; the library's own element keeps it,
          // and the track's extension elements stand on their own.
          builder.element(
            'type',
            attributes: const {'xmlns': libraryNamespace},
            nest: trackType,
          );
          for (final extension in trackExtensions) {
            writeExtensionNode(builder, extension);
          }
        } else {
          builder.element('type', nest: trackType);
          if (trackExtensions.isNotEmpty) {
            builder.element(
              'extensions',
              nest: () {
                for (final extension in trackExtensions) {
                  writeExtensionNode(builder, extension);
                }
              },
            );
          }
        }
        for (final (segStart, segEnd) in _segmentRanges(
          points.length,
          segmentStarts,
        )) {
          // Sort within this segment only: segment membership (segStart/
          // segEnd) was computed against the original per-point order, so
          // sorting the full point list first -- before splitting into
          // segments -- would scramble which points end up in which
          // <trkseg> whenever two segments overlap in time. Sorting inside
          // each already-determined segment is always safe since it can't
          // move a point across a segment boundary.
          final segmentPoints = points.sublist(segStart, segEnd);
          stableSort(segmentPoints, (a, b) => a.time.compareTo(b.time));
          builder.element(
            'trkseg',
            nest: () {
              for (final point in segmentPoints) {
                final snapshot = channelCursor.snapshot(point.time);
                double? within(Channel channel) => _valueWithin(
                  snapshot.valueFor(channel),
                  snapshot.deltaFor(channel),
                  deltas[channel]!,
                );
                // Each value goes where a schema defines it: Garmin's
                // TrackPointExtension and PowerExtension when their type
                // holds it, the library namespace otherwise. A heart rate
                // below 1 bpm is no reading and is left out.
                final tpxValues = <({String tag, String text})>[];
                final channelValues = <(Channel, double)>[];
                for (final field in _tpxFields) {
                  final value = within(field.channel);
                  if (value == null) continue;
                  if (field.holds(value)) {
                    tpxValues.add((
                      tag: field.tag,
                      text: field.format(value, options),
                    ));
                  } else if (field.channel != Channel.heartRate ||
                      value.round() >= 1) {
                    channelValues.add((field.channel, value));
                  }
                }
                String? powerText;
                if (within(Channel.power) case final double power) {
                  if (_holdsPower(power)) {
                    powerText = power.round().toString();
                  } else {
                    channelValues.add((Channel.power, power));
                  }
                }
                for (final channel in libraryChannels) {
                  if (within(channel) case final double value) {
                    channelValues.add((channel, value));
                  }
                }
                builder.element(
                  'trkpt',
                  attributes: {
                    'lat': _round(point.latitude, options.precisionLatLon),
                    'lon': _round(point.longitude, options.precisionLatLon),
                  },
                  nest: () {
                    if (point.elevation != null) {
                      builder.element(
                        'ele',
                        nest: _round(point.elevation!, options.precisionEle),
                      );
                    }
                    builder.element(
                      'time',
                      nest: point.time.toUtc().toIso8601String(),
                    );
                    _writeGpxAttributes(
                      builder,
                      point.gpxAttributes,
                      point.links,
                      options,
                    );
                    final pointExtensions = point.gpxExtensions;
                    final hasPointExtensions =
                        pointExtensions != null && pointExtensions.isNotEmpty;
                    if (tpxValues.isNotEmpty ||
                        powerText != null ||
                        channelValues.isNotEmpty ||
                        hasPointExtensions) {
                      _writeExtensions(builder, options, () {
                        if (tpxValues.isNotEmpty) {
                          builder.element(
                            'gpxtpx:TrackPointExtension',
                            nest: () {
                              for (final entry in tpxValues) {
                                builder.element(entry.tag, nest: entry.text);
                              }
                            },
                          );
                        }
                        if (powerText != null) {
                          builder.element(
                            'gpxpx:PowerInWatts',
                            nest: powerText,
                          );
                        }
                        if (channelValues.isNotEmpty) {
                          _writeLibraryChannels(builder, channelValues);
                        }
                        // Preserved point-level extension elements from the
                        // source file (lossless round-trip).
                        if (hasPointExtensions) {
                          for (final extension in pointExtensions) {
                            writeExtensionNode(builder, extension);
                          }
                        }
                      });
                    }
                  },
                );
              }
            },
          );
        }
      },
    );
  }

  /// Writes a `<wpt>` or `<rtept>` element from a [GeoPoint], re-emitting its
  /// standard child elements (from [GeoPoint.gpxAttributes]) and foreign
  /// extensions. Time is only written when the point carries a real one.
  void _writeWaypointElement(
    DocumentBuilder builder,
    String tag,
    GeoPoint point,
    EncoderOptions options,
  ) {
    builder.element(
      tag,
      attributes: {
        'lat': _round(point.latitude, options.precisionLatLon),
        'lon': _round(point.longitude, options.precisionLatLon),
      },
      nest: () {
        if (point.elevation != null) {
          builder.element(
            'ele',
            nest: _round(point.elevation!, options.precisionEle),
          );
        }
        if (point.time.millisecondsSinceEpoch != 0) {
          builder.element('time', nest: point.time.toUtc().toIso8601String());
        }
        _writeGpxAttributes(builder, point.gpxAttributes, point.links, options);
        final extensions = point.gpxExtensions;
        if (extensions != null && extensions.isNotEmpty) {
          _writeExtensions(builder, options, () {
            for (final extension in extensions) {
              writeExtensionNode(builder, extension);
            }
          });
        }
      },
    );
  }

  void _writeRoute(
    DocumentBuilder builder,
    GpxRoute route,
    EncoderOptions options,
  ) {
    final gpx10 = _isGpx10(options);
    builder.element(
      'rte',
      nest: () {
        // name, cmt, desc, src, link (1.0: url, urlname), number, type,
        // extensions, rtept; GPX 1.0 has no type and keeps the library's.
        final name = _normalizeText(route.name);
        if (name != null) {
          builder.element('name', nest: name);
        }
        void text(String key) {
          final value = route.metadata[key];
          if (value != null) builder.element(key, nest: value);
        }

        text('cmt');
        text('desc');
        text('src');
        _writeLinks(builder, route.links, options);
        text('number');
        final type = route.metadata['type'];
        if (type != null) {
          builder.element(
            'type',
            attributes: gpx10 ? const {'xmlns': libraryNamespace} : const {},
            nest: type,
          );
        }
        // route.metadata holds every other <rte>-level child element the
        // parser saw; re-emit it instead of silently dropping it.
        for (final entry in route.metadata.entries) {
          if (_routeElementOrder.contains(entry.key)) continue;
          builder.element(entry.key, nest: entry.value);
        }
        if (route.extensions.isNotEmpty) {
          _writeExtensions(builder, options, () {
            for (final extension in route.extensions) {
              writeExtensionNode(builder, extension);
            }
          });
        }
        for (final point in route.points) {
          _writeWaypointElement(builder, 'rtept', point, options);
        }
      },
    );
  }

  String _sportLabel(Sport sport) => switch (sport) {
    Sport.running => 'Running',
    Sport.cycling => 'Cycling',
    Sport.swimming => 'Swimming',
    Sport.hiking => 'Hiking',
    Sport.walking => 'Walking',
    Sport.other => 'Other',
    Sport.unknown => 'Unknown',
  };
}

/// Standard GPX point child elements in schema order (excluding ele/time/
/// extensions, which are written separately).
const List<String> _gpxPointElementOrder = [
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
];

/// Standard `<rte>` child elements (excluding name/rtept/extensions) in order.
const List<String> _routeElementOrder = [
  'cmt',
  'desc',
  'src',
  'number',
  'type',
];

/// Writes preserved standard GPX point child elements and the point's
/// links in schema order: links (1.0: url, urlname) follow `src`.
void _writeGpxAttributes(
  DocumentBuilder builder,
  Map<String, String>? attributes,
  List<Link>? links,
  EncoderOptions options,
) {
  for (final name in _gpxPointElementOrder) {
    final value = attributes?[name];
    if (value != null) builder.element(name, nest: value);
    if (name == 'src' && links != null) _writeLinks(builder, links, options);
  }
}

/// Writes [links]: every one as `<link>` in GPX 1.1, the first as `<url>`
/// and `<urlname>` in GPX 1.0, which holds one per element.
void _writeLinks(
  DocumentBuilder builder,
  List<Link> links,
  EncoderOptions options,
) {
  if (links.isEmpty) return;
  if (_isGpx10(options)) {
    final link = links.first;
    builder.element('url', nest: link.href);
    final text = _normalizeText(link.text);
    if (text != null) builder.element('urlname', nest: text);
    return;
  }
  for (final link in links) {
    _writeLink(builder, link);
  }
}

void _writeLink(DocumentBuilder builder, Link link) {
  builder.element(
    'link',
    attributes: {'href': link.href},
    nest: () {
      final text = _normalizeText(link.text);
      if (text != null) builder.element('text', nest: text);
      final type = _normalizeText(link.type);
      if (type != null) builder.element('type', nest: type);
    },
  );
}

/// A GPX 1.1 `<author>`. An email without an `@` has no place in its
/// `id`/`domain` form and is left out.
void _writeAuthor(DocumentBuilder builder, Person author) {
  final name = _normalizeText(author.name);
  final email = _normalizeText(author.email);
  final at = email?.lastIndexOf('@') ?? -1;
  final link = author.link;
  builder.element(
    'author',
    nest: () {
      if (name != null) builder.element('name', nest: name);
      if (email != null && at > 0 && at < email.length - 1) {
        builder.element(
          'email',
          attributes: {
            'id': email.substring(0, at),
            'domain': email.substring(at + 1),
          },
        );
      }
      if (link != null) _writeLink(builder, link);
    },
  );
}

/// A coordinate as written, without trailing precision loss.
String _coordinate(double value) => value.toString();

/// Returns `[start, end)` point index ranges for each track segment. Fewer
/// than two boundaries means a single segment spanning all points.
List<(int, int)> _segmentRanges(int count, List<int> starts) {
  if (count == 0) return const [];
  if (starts.length < 2) return [(0, count)];
  final ranges = <(int, int)>[];
  for (var i = 0; i < starts.length; i++) {
    final begin = starts[i].clamp(0, count);
    final end = i + 1 < starts.length ? starts[i + 1].clamp(0, count) : count;
    if (end > begin) ranges.add((begin, end));
  }
  return ranges.isEmpty ? [(0, count)] : ranges;
}

const String _powerNamespace =
    'http://www.garmin.com/xmlschemas/PowerExtension/v1';

/// TrackPointExtension v2 fields in schema order, each with the range of
/// its schema type.
const List<_TpxField> _tpxFields = [
  // DegreesCelsius_t is a double: fractional readings like 18.5 °C keep
  // their decimal.
  _TpxField(Channel.temperature, 'gpxtpx:atemp', _formatTemperature),
  _TpxField(Channel.waterTemperature, 'gpxtpx:wtemp', _formatTemperature),
  _TpxField(Channel.depth, 'gpxtpx:depth', _formatElevation),
  _TpxField(
    Channel.heartRate,
    'gpxtpx:hr',
    _formatWhole,
    holds: _holdsHeartRate,
  ),
  _TpxField(Channel.cadence, 'gpxtpx:cad', _formatWhole, holds: _holdsCadence),
  _TpxField(Channel.speed, 'gpxtpx:speed', _formatSpeed),
  _TpxField(
    Channel.course,
    'gpxtpx:course',
    _formatHeading,
    holds: _holdsHeading,
  ),
  _TpxField(
    Channel.bearing,
    'gpxtpx:bearing',
    _formatHeading,
    holds: _holdsHeading,
  ),
];

class _TpxField {
  const _TpxField(this.channel, this.tag, this.format, {this.holds = _any});
  final Channel channel;
  final String tag;
  final String Function(double value, EncoderOptions options) format;

  /// Whether the schema type holds [value] as [format] writes it.
  final bool Function(double value) holds;
}

bool _any(double _) => true;

/// BeatsPerMinute_t: an unsigned byte from 1.
bool _holdsHeartRate(double value) =>
    value.round() >= 1 && value.round() <= 255;

/// RevolutionsPerMinute_t: an unsigned byte up to 254.
bool _holdsCadence(double value) => value.round() >= 0 && value.round() <= 254;

/// DegreesTrue_t: 0 to 360, written with one decimal.
bool _holdsHeading(double value) {
  final written = double.parse(_round(value, 1));
  return written >= 0 && written <= 360;
}

/// PowerInWatts: an unsigned short.
bool _holdsPower(double value) => value.round() >= 0 && value.round() <= 65535;

/// Channels no Garmin extension defines, written in the library namespace.
/// Sorted by id for deterministic output.
List<Channel> _libraryChannels(List<RawActivity> tracks) => {
  for (final track in tracks)
    for (final channel in track.channels.keys)
      if (channel != Channel.power &&
          !_tpxFields.any((field) => field.channel == channel))
        channel,
}.toList()..sort((a, b) => a.id.compareTo(b.id));

/// Writes a point's [values] as `channels` in the library namespace,
/// declared on the element itself so it cannot clash with a prefix the
/// file already uses.
void _writeLibraryChannels(
  DocumentBuilder builder,
  List<(Channel, double)> values,
) {
  builder.element(
    libraryChannelsElement,
    attributes: const {'xmlns': libraryNamespace},
    nest: () {
      for (final (channel, value) in values) {
        builder.element(
          libraryChannelElement,
          attributes: {'id': channel.id},
          nest: value.toString(),
        );
      }
    },
  );
}

String _formatWhole(double value, EncoderOptions _) => value.round().toString();
String _formatTemperature(double value, EncoderOptions _) => _round(value, 1);
String _formatElevation(double value, EncoderOptions options) =>
    _round(value, options.precisionEle);
String _formatSpeed(double value, EncoderOptions _) => _round(value, 2);
String _formatHeading(double value, EncoderOptions _) => _round(value, 1);

String? _normalizeText(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

String _round(double value, int precision) => value.toStringAsFixed(precision);
double? _valueWithin(double? value, Duration? delta, Duration tolerance) {
  if (value == null || delta == null) {
    return null;
  }
  return delta <= tolerance ? value : null;
}

bool _isGpx10(EncoderOptions options) => options.gpxVersion == GpxVersion.v1_0;

/// Writes extension content: inside `<extensions>` in GPX 1.1, and directly
/// in GPX 1.0, which has no such element but allows foreign elements where
/// 1.1 puts it.
void _writeExtensions(
  DocumentBuilder builder,
  EncoderOptions options,
  void Function() content,
) {
  if (_isGpx10(options)) {
    content();
  } else {
    builder.element('extensions', nest: content);
  }
}

/// The file-level extension content: the device, then the caller's nodes.
void _writeFileExtensions(
  DocumentBuilder builder,
  ActivityDeviceMetadata? device,
  List<GpxExtensionNode> extensions,
) {
  if (device != null) writeLibraryDevice(builder, device);
  for (final extension in extensions) {
    // A deviceNode() the caller added is the same device; it is written
    // once, from activity.device.
    if (device != null && _isLibraryDeviceNode(extension)) continue;
    writeExtensionNode(builder, extension);
  }
}

bool _isLibraryDeviceNode(GpxExtensionNode node) =>
    node.name == 'device' &&
    (node.namespaceUri == defaultExtensionNamespace ||
        node.namespaceUri == legacyExtensionNamespace);

void _registerNamespace(GpxExtensionNode node, Map<String, String> registry) {
  final prefix = node.namespacePrefix;
  final uri = node.namespaceUri;
  if (prefix != null && uri != null && !registry.containsKey(prefix)) {
    registry[prefix] = extensionNamespaceForExport(uri);
  }
}
