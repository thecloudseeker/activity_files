// SPDX-License-Identifier: BSD-3-Clause
part of '../activity_files_facade.dart';

ActivityExportResult _exportFromActivity({
  required RawActivity activity,
  required ActivityFileFormat to,
  required EncoderOptions options,
  required bool normalize,
  required Iterable<ParseDiagnostic> diagnostics,
  required bool runValidation,
  ValidationResult? validation,
  ActivityAutoFixOptions autoFix = const ActivityAutoFixOptions.disabled(),
}) {
  var working = activity;
  // See convert()'s matching comment: flatten before normalizing/ordering
  // so additionalTracks' points/laps/sets go through the same repairs as
  // the primary track, not just the encoder's own last-minute flatten.
  final additionalTrackCount = working.additionalTracks.length;
  if (to != ActivityFileFormat.gpx) {
    working = working.flattened();
  }
  NormalizationStats? normalizationStats;
  var repairDiagnostics = const <ValidationDiagnostic>[];
  var autoFixDiagnostics = const <ParseDiagnostic>[];
  if (!normalize) {
    // As in convert(): auto-fix sees the data before ordering nudges shared
    // timestamps apart.
    (working, autoFixDiagnostics) = _applyAutoFix(
      working,
      autoFix,
      autoFixDiagnostics,
    );
    final ordered = _ensureOrderedForExport(working);
    working = ordered.activity;
    repairDiagnostics = ordered.diagnostics;
  }
  if (normalize) {
    final normalized = _normalize(
      working,
      sortAndDedup: true,
      trimInvalid: true,
      captureStats: true,
    );
    working = normalized.activity;
    normalizationStats = normalized.stats;
    repairDiagnostics = normalized.repairDiagnostics;
  }
  if (to == ActivityFileFormat.gpx) {
    final trackResult = _normalizeAdditionalTracksForExport(
      working,
      normalize: normalize,
    );
    working = trackResult.activity;
    repairDiagnostics = [...repairDiagnostics, ...trackResult.diagnostics];
  }
  // Auto-fix runs where convert() runs it: after flattening and
  // normalizing, so every track is repaired and the output is the same.
  if (normalize) {
    (working, autoFixDiagnostics) = _applyAutoFix(
      working,
      autoFix,
      autoFixDiagnostics,
    );
  }
  final List<ParseDiagnostic> nonFinite;
  (working, nonFinite) = _dropNonFiniteForExport(working);
  final encoded = ActivityEncoder.encode(working, to, options: options);
  final binary = to == ActivityFileFormat.fit
      ? Uint8List.fromList(base64Decode(encoded))
      : null;
  Duration? validationDuration;
  final validationResult =
      validation ??
      (runValidation
          ? (() {
              final stopwatch = Stopwatch()..start();
              final result = validateRawActivity(working);
              stopwatch.stop();
              validationDuration = stopwatch.elapsed;
              return result;
            })()
          : null);
  if (validation != null && runValidation) {
    validationDuration ??= Duration.zero;
  }
  final mergedDiagnostics = <ParseDiagnostic>[
    ...diagnostics,
    ...repairDiagnostics.map((d) => d.toParseDiagnostic()),
    ...autoFixDiagnostics,
    ...nonFinite,
    ..._lossyDiagnostics(
      working,
      to,
      additionalTrackCount: additionalTrackCount,
      options: options,
    ),
    if (validationResult != null)
      ..._diagnosticsFromValidation(validationResult),
  ];
  return ActivityExportResult._(
    activity: working,
    targetFormat: to,
    encoderOptions: options,
    encoded: encoded,
    binary: binary,
    diagnostics: mergedDiagnostics,
    validation: validationResult,
    processingStats: ActivityProcessingStats(
      normalization: normalizationStats,
      validationDuration: validationDuration,
    ),
  );
}

/// Removes `NaN` and infinite values before encoding, and reports them,
/// so an activity built in code never makes an encoder throw or write a
/// literal `NaN`.
(RawActivity, List<ParseDiagnostic>) _dropNonFiniteForExport(
  RawActivity activity,
) {
  final report = NonFiniteReport();
  final cleaned = dropNonFinite(activity, report);
  if (report.isEmpty) return (activity, const []);
  return (
    cleaned,
    [
      ParseDiagnostic(
        severity: ParseSeverity.warning,
        code: '${DiagnosticCategory.repaired}.non_finite_dropped',
        message:
            'Left out values that are not finite numbers (NaN or '
            'infinity): ${report.describe()}.',
        suggestedFix:
            'Check how these values were computed; a division by zero is '
            'the usual cause.',
        priority: 3,
      ),
    ],
  );
}

Map<String, Object?> _runExportIsolate(Map<String, Object?> request) {
  final activity = ExportSerialization.activityFromJson(
    (request['activity'] as Map).cast<String, Object?>(),
  );
  final format = ActivityFileFormat.values[request['targetFormat'] as int];
  final options = ExportSerialization.encoderOptionsFromJson(
    (request['options'] as Map).cast<String, Object?>(),
  );
  final diagnostics = (request['diagnostics'] as List<dynamic>)
      .map<ParseDiagnostic>(
        (entry) => ExportSerialization.diagnosticFromJson(
          (entry as Map).cast<String, Object?>(),
        ),
      )
      .toList(growable: false);
  final validation = request['validation'] is Map
      ? ExportSerialization.validationFromJson(
          (request['validation'] as Map).cast<String, Object?>(),
        )
      : null;
  final result = ActivityFiles.export(
    activity: activity,
    to: format,
    options: options,
    normalize: request['normalize'] as bool,
    diagnostics: diagnostics,
    runValidation: request['runValidation'] as bool,
    validation: validation,
  );
  return _encodeExportResult(result);
}

/// Whether calories is the only field [summary] carries. GeoJSON writes it
/// as `total_calories`, so such a summary survives that export whole.
bool _holdsOnlyCalories(ActivitySummary summary) =>
    summary.calories != null &&
    ActivitySummary(
      elapsedTime: summary.elapsedTime,
      timerTime: summary.timerTime,
      totalDistanceMeters: summary.totalDistanceMeters,
      avgSpeed: summary.avgSpeed,
      maxSpeed: summary.maxSpeed,
      avgHeartRate: summary.avgHeartRate,
      maxHeartRate: summary.maxHeartRate,
      avgCadence: summary.avgCadence,
      maxCadence: summary.maxCadence,
      avgPower: summary.avgPower,
      maxPower: summary.maxPower,
      poolLengthMeters: summary.poolLengthMeters,
      numActiveLengths: summary.numActiveLengths,
      swimStroke: summary.swimStroke,
      avgStrokeCount: summary.avgStrokeCount,
      subSport: summary.subSport,
      totalCycles: summary.totalCycles,
      sport: summary.sport,
      extraFitFields: summary.extraFitFields,
      extraFitArrays: summary.extraFitArrays,
    ).isEmpty;

/// Diagnostics for data an [activity] carries that the [to] format cannot
/// represent, so target-format loss is reported rather than silent.
///
/// Only *full* drops are reported: features the target encoder writes in some
/// form (e.g. GPX channel extensions, GeoJSON lap aggregates) are not flagged.
List<ParseDiagnostic> _lossyDiagnostics(
  RawActivity activity,
  ActivityFileFormat to, {
  required int additionalTrackCount,
  required EncoderOptions options,
}) {
  final diagnostics = <ParseDiagnostic>[];
  final format = to.name;
  void add(String code, String message, {String? fix}) {
    diagnostics.add(
      ParseDiagnostic(
        severity: ParseSeverity.info,
        code: '${DiagnosticCategory.lossy}.$code',
        message: message,
        suggestedFix: fix,
        priority: 4,
      ),
    );
  }

  const toFit = 'Export to FIT to preserve it.';
  if (to != ActivityFileFormat.gpx && additionalTrackCount > 0) {
    add(
      'multi_track_flattened',
      'Source contains $additionalTrackCount additional '
          'track(s); the $format format cannot represent multiple tracks, so '
          'all tracks are merged into one during encoding.',
      fix: 'Export to GPX to preserve the multi-track structure.',
    );
  }
  // Sets, timer events, swim lengths, additional sessions, and the session
  // summary are only representable in FIT.
  if (to != ActivityFileFormat.fit) {
    if (activity.sets.isNotEmpty) {
      add(
        'sets_dropped',
        '${activity.sets.length} strength-training set(s) cannot be '
            'represented in $format and are dropped.',
        fix: toFit,
      );
    }
    if (activity.events.isNotEmpty) {
      add(
        'events_dropped',
        '${activity.events.length} timer event(s) cannot be represented in '
            '$format and are dropped.',
        fix: toFit,
      );
    }
    if (activity.lengths.isNotEmpty) {
      add(
        'lengths_dropped',
        '${activity.lengths.length} pool-swim length(s) cannot be '
            'represented in $format and are dropped.',
        fix: toFit,
      );
    }
    if (activity.additionalSessions.isNotEmpty) {
      add(
        'sessions_dropped',
        '${activity.additionalSessions.length} additional session(s) cannot '
            'be represented in $format and are dropped.',
        fix: toFit,
      );
    }
    final summary = activity.summary;
    if (summary != null &&
        summary.isNotEmpty &&
        !(to == ActivityFileFormat.geojson && _holdsOnlyCalories(summary))) {
      add(
        'summary_dropped',
        'The session summary statistics are not written to $format.',
        fix: toFit,
      );
    }
  }
  // Laps survive in TCX (native) and GeoJSON (aggregate properties); GPX and
  // CSV keep no lap information.
  const noLapFormats = {ActivityFileFormat.gpx, ActivityFileFormat.csv};
  if (noLapFormats.contains(to) && activity.laps.isNotEmpty) {
    add(
      'laps_dropped',
      '${activity.laps.length} lap(s) cannot be represented in $format and '
          'are dropped.',
      fix: 'Export to TCX or FIT to preserve laps.',
    );
  }
  // gpxWaypoints only has a writer in gpx_encoder.dart; every other format
  // silently drops it. Ordinarily a supplementary field alongside real
  // track points, but a GeoJSON source with only untimed marker features
  // (no track-ordering signal) parses to an activity whose *entire*
  // payload lives in gpxWaypoints -- exporting that to anything but GPX
  // would otherwise produce a near-empty file with no diagnostic at all.
  if (to != ActivityFileFormat.gpx && activity.gpxWaypoints.isNotEmpty) {
    add(
      'waypoints_dropped',
      '${activity.gpxWaypoints.length} waypoint(s) cannot be represented '
          'in $format and are dropped.',
      fix: 'Export to GPX to preserve waypoints.',
    );
  }
  if (to != ActivityFileFormat.gpx && activity.gpxRoutes.isNotEmpty) {
    add(
      'routes_dropped',
      '${activity.gpxRoutes.length} route(s) cannot be represented in '
          '$format and are dropped.',
      fix: 'Export to GPX to preserve routes.',
    );
  }
  // Links and what a file says about itself and its tracks: GPX holds all
  // of it, GPX 1.0 one link per element without a type, no author link and
  // no copyright; the other formats none of it.
  final gpx10 =
      to == ActivityFileFormat.gpx && options.gpxVersion == GpxVersion.v1_0;
  final tracks = [activity, ...activity.additionalTracks];
  final linkLists = [
    activity.links,
    for (final track in tracks) ...[
      track.trackLinks,
      for (final point in track.points) ?point.links,
    ],
    for (final waypoint in activity.gpxWaypoints) ?waypoint.links,
    for (final route in activity.gpxRoutes) ...[
      route.links,
      for (final point in route.points) ?point.links,
    ],
  ];
  final authorLink = activity.author?.link;
  final droppedLinks = to != ActivityFileFormat.gpx
      ? linkLists.fold<int>(0, (n, links) => n + links.length) +
            (authorLink == null ? 0 : 1)
      : gpx10
      ? linkLists.fold<int>(
              0,
              (n, links) =>
                  n +
                  (links.isEmpty ? 0 : links.length - 1) +
                  (links.isNotEmpty && links.first.type != null ? 1 : 0),
            ) +
            (authorLink == null ? 0 : 1)
      : 0;
  if (droppedLinks > 0) {
    add(
      'links_dropped',
      gpx10
          ? 'GPX 1.0 holds one link per element, without a type and not on '
                'the author: $droppedLinks link(s) or link type(s) are '
                'dropped.'
          : '$droppedLinks link(s) cannot be represented in $format and are '
                'dropped.',
      fix: 'Export to GPX 1.1 to preserve links.',
    );
  }
  if (to != ActivityFileFormat.gpx || gpx10) {
    final dropped = [
      if (to != ActivityFileFormat.gpx) ...[
        if (activity.author != null) 'author',
        if (activity.keywords != null) 'keywords',
        if (activity.bounds != null) 'bounds',
        if (activity.creationTime != null) 'file creation time',
        if (tracks.any((t) => t.trackComment != null)) 'track comment',
        if (tracks.any((t) => t.trackSource != null)) 'track source',
        if (tracks.any((t) => t.trackNumber != null)) 'track number',
      ],
      if (activity.copyright != null) 'copyright',
      if (gpx10 &&
          activity.author?.email != null &&
          !gpx10HoldsEmail(activity.author!.email!.trim()))
        'author email',
    ];
    if (dropped.isNotEmpty) {
      add(
        'file_metadata_dropped',
        '${gpx10 ? 'GPX 1.0' : format} cannot hold the file\'s '
            '${dropped.join(', ')}; dropped.',
        fix: 'Export to GPX 1.1 to preserve them.',
      );
    }
  }
  // TCX's TPX extension only carries these five channels; there's no
  // fallback slot for arbitrary custom channels (unlike GPX's
  // TrackPointExtension, which round-trips unknown tags), so anything
  // else is dropped rather than invented as a non-standard tag.
  if (to == ActivityFileFormat.tcx) {
    final tcxChannels = {
      Channel.heartRate,
      Channel.cadence,
      Channel.speed,
      Channel.power,
      Channel.distance,
    };
    final droppedChannels =
        activity.channels.keys
            .where((channel) => !tcxChannels.contains(channel))
            .map((channel) => channel.id)
            .toList()
          ..sort();
    if (droppedChannels.isNotEmpty) {
      add(
        'channels_dropped',
        'Channel(s) ${droppedChannels.join(', ')} cannot be represented '
            'in TCX and are dropped.',
        fix: 'Export to FIT, GPX, GeoJSON, or CSV to preserve them.',
      );
    }
  }
  if (to == ActivityFileFormat.tcx) {
    // TCX names only running and biking; every other sport is Other.
    const tcxSports = {
      Sport.running,
      Sport.cycling,
      Sport.other,
      Sport.unknown,
    };
    final generalized =
        {activity.sport, for (final lap in activity.laps) ?lap.sport}
            .where((sport) => !tcxSports.contains(sport))
            .map((s) => s.name)
            .toList()
          ..sort();
    if (generalized.isNotEmpty) {
      add(
        'sport_generalized',
        'TCX names only running and biking, so ${generalized.join(', ')} '
            'is written as Other.',
        fix: 'Export to FIT, GPX, GeoJSON, or CSV to keep the sport.',
      );
    }
  }
  // The TCX and the Garmin TrackPointExtension schemas start heart rate at
  // 1 bpm; GPX writes every other value somewhere it validates.
  if (to == ActivityFileFormat.tcx || to == ActivityFileFormat.gpx) {
    final heartRates = [
      ...activity.channel(Channel.heartRate),
      if (to == ActivityFileFormat.gpx)
        for (final track in activity.additionalTracks)
          ...track.channel(Channel.heartRate),
    ];
    final zeroHeartRates =
        heartRates.where((s) => s.value.round() < 1).length +
        (to == ActivityFileFormat.tcx
            ? [
                for (final lap in activity.laps) ...[
                  lap.avgHeartRate,
                  lap.maxHeartRate,
                ],
              ].where((v) => v != null && v.round() < 1).length
            : 0);
    if (zeroHeartRates > 0) {
      add(
        'heart_rate_zero_dropped',
        '$zeroHeartRates heart rate value(s) below 1 bpm cannot be '
            'represented in ${to == ActivityFileFormat.tcx ? 'TCX' : 'GPX'} '
            'and are dropped.',
      );
    }
  }
  if (to == ActivityFileFormat.geojson) {
    final unwritable = activity.metadata.values
        .where((value) => !GeojsonEncoder.isJsonValue(value))
        .length;
    if (unwritable > 0) {
      add(
        'metadata_values_dropped',
        '$unwritable metadata value(s) are not JSON values and are dropped.',
        fix: 'Store metadata as strings, numbers, booleans, lists or maps.',
      );
    }
  }
  // FIT has no value for "a sport the model has no name for"; it is written
  // as generic, which reads back as unknown.
  if (to == ActivityFileFormat.fit &&
      (activity.sport == Sport.other ||
          activity.laps.any((lap) => lap.sport == Sport.other))) {
    add(
      'sport_generalized',
      'FIT has no sport for "other"; it is written as generic, which reads '
          'back as unknown.',
    );
  }
  // FIT timestamps are seconds (unsigned) since the FIT epoch
  // (1989-12-31); anything earlier has no valid representation and is
  // clamped to the epoch by the encoder.
  if (to == ActivityFileFormat.fit && _hasPreFitEpochTimestamp(activity)) {
    add(
      'pre_fit_epoch_timestamps_clamped',
      'Some timestamp(s) predate the FIT epoch (1989-12-31) and were '
          'clamped to it; FIT cannot represent earlier dates.',
    );
  }
  // FIT keeps no file without records as an activity; the encoder writes a
  // valid file that holds only what is left, and this says so.
  if (to == ActivityFileFormat.fit &&
      activity.points.isEmpty &&
      activity.channels.values.every((samples) => samples.isEmpty)) {
    diagnostics.add(
      const ParseDiagnostic(
        severity: ParseSeverity.error,
        code: 'fit.export.no_records',
        message:
            'The activity has no points or channel samples, so the FIT file '
            'holds no records.',
        suggestedFix:
            'Check the source: an empty or unreadable file parses to an '
            'empty activity.',
        priority: 0,
      ),
    );
  }
  return diagnostics;
}

bool _hasPreFitEpochTimestamp(RawActivity activity) =>
    activity.points.any((p) => p.time.isBefore(fitEpoch)) ||
    activity.channels.values.any(
      (samples) => samples.any((s) => s.time.isBefore(fitEpoch)),
    ) ||
    activity.laps.any(
      (l) => l.startTime.isBefore(fitEpoch) || l.endTime.isBefore(fitEpoch),
    ) ||
    activity.events.any((e) => e.time.isBefore(fitEpoch)) ||
    activity.lengths.any(
      (l) => l.startTime.isBefore(fitEpoch) || l.endTime.isBefore(fitEpoch),
    ) ||
    activity.sets.any(
      (s) => s.startTime.isBefore(fitEpoch) || s.endTime.isBefore(fitEpoch),
    );
