# Changelog
## 0.9.3
### Fixed
- Builds without deprecation warnings against xml 7.4.0, which deprecates `XmlBuilder`.

## 0.9.2
### Changed
- GPX and TCX name the library's schema, `https://schemas.eikedreier.com/activity_files/v1.xsd`, in `xsi:schemaLocation`.
- GPX writes power as Garmin's `gpxpx:PowerInWatts` instead of `gpxtpx:power`.
- GPX writes distance, custom channels and values a TrackPointExtension field cannot hold under the library's namespace (`<channels>`), with the channel id unchanged.
- GPX leaves out heart rates below 1 bpm (`lossy.heart_rate_zero_dropped`).
- GPX writes the file's own `<time>` when it has one, and no `<time>` instead of the current time for a file without points.
- Exports report links, routes and file metadata a format cannot hold (`lossy.links_dropped`, `lossy.routes_dropped`, `lossy.file_metadata_dropped`); GPX 1.0 holds one link per element, without a type, and no copyright.

### Fixed
- GPX output validates against Garmin's TrackPointExtension schema, fields in its order.
- GPX 1.0 output with a device, a creator or a track type validates.
- GPX files with power, distance or custom channels in `gpxtpx:`, as earlier versions wrote them, still read.
- GPX keeps links (`<link>`, GPX 1.0 `<url>`/`<urlname>`) on the file, tracks, routes and points; a route's link was written as plain text and lost its address.
- GPX keeps the file's author, copyright, keywords, bounds and time, a track's `cmt`, `src` and `number`, and a route's extensions.
- GPX reads sensor values written without a namespace in a point's extensions (`<speed>`, `<heartrate>`, `<hAcc>`, as OsmAnd, Strava or Apple write them) or in cluetrust's GPXDATA (Movescount) and GPX 1.0's `<course>` and `<speed>` as channels.
- GPX 1.0 leaves out an author email its pattern does not accept, and reports it.

### Added
- `Link`, `Person`, `Copyright` and `Bounds`.
- `RawActivity.links`, `author`, `copyright`, `keywords`, `bounds`, `creationTime`, `trackComment`, `trackSource`, `trackNumber` and `trackLinks`; `GeoPoint.links`; `GpxRoute.links` and `extensions`.

## 0.9.1
### Changed
- Requires Dart 3.8 or newer (Flutter 3.32), down from 3.10.1.
- Package description and topics updated.
- GPX and TCX write extension content without indentation.
- A failure inside the library is reported as `import.internal_error` or `parser.internal_error`, not as a read failure; the command line exits with 70 for it.
- `import` refuses a file that is not a regular file, such as a device or a named pipe, with `import.source.unreadable`.

### Fixed
- More robust reading and writing of unusual GPX, TCX and FIT files.
- `FitParser.parseBytes` reads a `Uint8List` view into a larger buffer correctly.
- Extension namespaces resolve the same with every supported `xml` version: `xml:` is the XML namespace, and `xmlns=""` means none.

### Added
- `SECURITY.md`: how to report a problem privately.

## 0.9.0
### Breaking
- `ActivityImportResult.format` and `ActivityConversionResult.sourceFormat` are nullable; they're null when no format was given and none could be detected.
  - Migration: read `result.format?.name`, or check `hasErrors` first.

### Changed
- `import()`/`convert()` no longer throw because of their source; a missing file, an unsupported source type, an unknown format or a payload over `maxPayloadBytes` comes back as an empty activity with an error. `strictFitIntegrity` still throws.
- Leaving out `maxPayloadBytes` reads a source over 64 MB with a warning instead of refusing it; a number, 64 MB included, is a hard cap.
- `ActivityParser` and `FitParser` no longer throw on invalid UTF-8 or a damaged FIT header; they return a `parser.format_exception` error.
- Exporting an activity without points or samples to FIT writes a valid file plus a `fit.export.no_records` error instead of throwing.
- Editing calls with impossible arguments (`crop` ending before it starts, a step or distance of zero or less) stop at an `assert` during development and change nothing in a release build, reporting `call.invalid_argument`, instead of throwing `ArgumentError`. `RawEditor.merge([])` returns an empty activity.
- GPX and TCX write the device under the library's namespace (`<device xmlns="https://schemas.eikedreier.com/activity_files/v1">`) and read it back; the earlier bare `<device>` is still read.
- TCX writes `<Creator xsi:type="Device_t">` only when name, serial number, product and version are all known; the device and creator always go into the activity's `<Extensions>` too.
- TCX laps without calories, intensity or trigger method get the schema's neutral values, marked so they read back as absent.
- TCX writes sports other than running and biking as `Other` (`lossy.sport_generalized`) and leaves out heart rates below 1 bpm (`lossy.heart_rate_zero_dropped`).
- TCX keeps track extensions in the activity's `<Extensions>`; `<Track>` holds only trackpoints, and a lap without points has no `<Track>`.
- GeoJSON writes a `Point` for an activity with one point and a `null` geometry for none, in both the line and the point-feature form, and reads both back.
- GPX 1.0 writes extension content directly where 1.0 allows foreign elements, since it has no `<extensions>`, and reads it back from there.

- No longer depends on `csv` or `collection`; CSV is read by the library's own reader, and the only runtime dependencies are `args` and `xml`.

### Deprecated
- Deprecated members, those from 0.8.x included, are removed in 0.11.0 instead of 0.10.0.
- `ActivityParser` is replaced by `ActivityFiles.import`; removed in 0.11.0.
- `inferSport`, `registerSportMapper`, `unregisterSportMapper`, `clearSportMappers`, `SportMapper` and `buildAndExport(sportSource:, label:)`: the sport is no longer guessed, pass `sport` (and `gpxTrackName`); removed in 0.11.0.
- `allowFilePaths` on `import`/`convert`/`detectFormat`: pass a path as a `File`; removed in 0.11.0.
- `detectFormat(maxPayloadBytes:)` has no effect; removed in 0.11.0.

### Fixed
- `NaN`, `Infinity` or `1e999` in a file no longer reaches the activity; the value is left out with a warning.
- Exporting an activity holding `NaN` or infinity no longer throws or writes `NaN`; the value is left out with `repaired.non_finite_dropped`.
- A huge value such as `1e308` no longer makes FIT or GeoJSON export throw.
- Unreadable numbers in GPX waypoints, TCX lap totals and TPX extensions, and CSV value columns are reported instead of dropped silently.
- `convertStream`/`buildAndExport` with auto-fix give the same output as `convert`; they repaired only the first track before.
- `fixInvalidGps` and `fixChannelDrift` each do only their own repair; either one used to apply both.
- Auto-fix fills every gap longer than `gapThreshold`; gaps under twice the threshold were left alone.
- Points added by auto-fix gap filling get distance and speed.
- `convert(normalize: false)` applies auto-fix again; nudging shared timestamps apart first left it nothing to remove.
- `autofix.invalid_gps.trimmed`/`autofix.channel_drift.trimmed` no longer go missing when gap filling adds points.
- `markLapsByDistance()` skips a distance step faster than 100 m/s instead of splitting it into thousands of laps (`repaired.distance_jumps_skipped`).
- Text with a byte-order mark is no longer detected as FIT.
- A comma-separated CSV whose quoted values hold semicolons no longer comes back with no points; the delimiter is taken from the header line, and one other than a comma is reported (`csv.header.delimiter`).
- GPX and TCX export no longer reorder points that share a timestamp, and TCX no longer drops all but the first of them.
- GPX 1.1 and TCX output validates against the official schemas.
- FIT export reports `lossy.sport_generalized` for `Sport.other`, which FIT writes as generic.
- A CSV column without a header is reported (`csv.header.empty`) instead of becoming a channel without a name.
- GeoJSON export leaves out metadata values JSON cannot hold (`lossy.metadata_values_dropped`) instead of throwing.
- TCX export of an activity with an out-of-range coordinate no longer writes a `NaN` lap distance.

## 0.8.5
### Added
- The `activity_files` command line now covers every library task: `edit`, `merge`, `split` and `inspect` join `convert` and `validate`, and a test fails whenever a library feature has no command.
- The command line now takes several inputs or whole folders per run (`--recursive`), reads stdin and writes stdout with `-`, prints JSON lines with `--json`, and detects the format without `--from`.

### Changed
- The command line now writes its messages to stderr; stdout carries only the result, so it can be piped.

### Deprecated
- `validate --format` is replaced by `--from`, and `--hr-max-delta`/`--cadence-max-delta`/`--power-max-delta`/`--temp-max-delta` by `--channel-max-delta <channel>=<seconds>`. The old options still work, print a warning, and are removed in 0.10.0.
- `FitParser.parseBytesWithIntegrity` and the `Integrity*` types are replaced by `ActivityFiles.import(..., strictFitIntegrity: true)`; removed in 0.10.0.

### Fixed
- A GPX file read as TCX, or the reverse, no longer comes back empty without an error; it reports `gpx.document.unexpected_root`/`tcx.document.unexpected_root` now.
- The command line no longer refuses a FIT file with a bad checksum but readable data; it keeps the data like the library does, and `--strict-fit` refuses such files.
- `ActivityFiles.import` no longer reads a whole file into memory before checking `maxPayloadBytes`; it checks the file's size first now.
- `ActivityFiles.import` no longer leaves a stream over `maxPayloadBytes` open; reading stdin no longer hangs.

## 0.8.4
### Changed
- Requires Dart 3.10.1, which `csv` 8 already needed; the previous `^3.9.0` could never resolve.
- No longer depends on `async`.

### Fixed
- The command-line `convert` no longer fails with `Unknown encoding "utf8"` unless `--encoding` is given; it defaults to `utf-8` and accepts `utf8` too.
- The command-line `validate` no longer passes a file the parser rejects; it exits with 65.
- The command-line `validate` takes `--encoding` like `convert`.
- `activity_files <command> --help` lists the command's options.
- The command line rejects invalid option values with exit code 64 instead of using the default or crashing.
- An unknown command exits with 64 instead of 0.
- The package declares its `activity_files` executable, so `dart pub global activate activity_files` installs the command.
- The usage guide's `dart run activity_files:activity_files.dart` examples, which could not run, are now `dart run activity_files`.
- `example/assets/sample.gpx` no longer writes `<metadata>`'s `<time>` before `<name>`/`<desc>`.

## 0.8.3
### Fixed
- `RawEditor.markLapsByDistance()` no longer runs out of memory on a non-finite or corrupt distance sample; it stops at 100,000 laps now.
- `detectFormat()`/`import()` no longer throw `RangeError` on UTF-32 text with an invalid code point.
- A stream source over `maxPayloadBytes` no longer returns a result while raising an unhandled error; it throws `FormatException` now.
- FIT no longer ignores `hr` messages (strap heart rate, e.g. on a swim); they're merged into the record heart rate like Garmin's SDK does.
- GPX 1.1 export no longer writes `<metadata>`'s `<time>` before `<name>`/`<desc>`, which the schema rejects.
- `RawActivity.flattened()` no longer drops `additionalSessions` carried on `additionalTracks`.
- `splitBySport()` no longer skips `normalize: true` for an activity with no laps or only one sport.
- `autofix.invalid_gps.trimmed` no longer counts valid points removed as duplicate timestamps.
- `lossy.summary_dropped` no longer fires for a GeoJSON export whose summary holds only calories.

## 0.8.2
### Fixed
- FIT files carrying only the `enhanced_*` speed fields no longer come back without a speed channel or session/lap `avgSpeed`/`maxSpeed`.
- Chained FIT files are no longer cut off after their first segment; `fit.file.chained_segments` reports them.
- A truncated or corrupt later segment of a chained FIT file now raises the same `fit.header.*`/`fit.trailer.*` errors as the first.
- Bytes after the FIT data that aren't a chained file are no longer ignored silently; `fit.file.trailing_bytes` reports them.

## 0.8.1
### Changed
- The default GPX extension namespace is now `https://schemas.eikedreier.com/activity_files/v1`; code matching the old value needs updating.
- Extension nodes carrying the previous default namespace are written under the new one on export, so every exported file uses the new namespace; other namespaces are left as they are.
- FIT and GeoJSON parsing no longer re-normalize the same channel identifier for every point that uses it.
- `RawEditor.updatePoint()` no longer re-sorts the points list when a time update doesn't change point order.
- FIT record parsing no longer allocates a throwaway one-element list for every scalar field.

### Fixed
- UTF-16/UTF-32 text arriving as a single stream chunk that is a view into a larger buffer now decodes from the view's offset.

## 0.8.0

### Summary
Facade cleanup: clearer, consistent names across `ActivityFiles`, `RawEditor`,
and `RawActivityBuilder`. Old names still work (see Deprecated), so the upgrade
is a drop-in unless you implemented one of the two interfaces under Breaking.

### Breaking
- `ActivityFormatParser` and `ActivityFormatEncoder` are no longer exported; neither was ever an extension point, since parser and encoder selection switches on the `ActivityFileFormat` enum with no way to register an implementation.
  - Migration: call `ActivityParser.parse`/`ActivityEncoder.encode` with the format you want; support for a new format ships in a release.

### Added
- `ActivityFiles.import()`/`.importBatch()` replace `load`/`loadBatch`.
- `RawEditor.merge()`/`.splitBySport()` and `RawActivityBuilder.activityLabelNode()`/`.deviceNode()`/`.deviceSummaryNode()` replace their `ActivityFiles` equivalents.
- `RawEditor.autoFix()` makes the auto-fix pipeline (sort/dedup, trim invalid points, recompute distance/speed, fill timestamp gaps, auto-lap-by-distance) a public chainable method, not just an option on `convert()`.
- `ActivityFiles.buildAndExport()` builds and exports a `RawActivity` from raw location/channel streams in one call, the streaming counterpart to `convert()`.
- GeoJSON Point export: `EncoderOptions(geojsonGeometry: GeojsonGeometry.points)` emits a Point FeatureCollection; add `geojsonIncludeChannels: true` to attach channel values per point.
- `ActivityImportResult` replaces `ActivityLoadResult`, matching the `import()` verb that returns it; the old name stays as a deprecated alias.
- `ActivityFiles.convert()` accepts `diagnostics`, merging caller-supplied entries into the result the way `export()` already did; this closes the last gap to the deprecated `runPipeline`.

### Fixed
- Passing `maxPayloadBytes: null` now disables the buffer cap for stream sources instead of falling back to the 64MB default.

### Deprecated
Everything below still works as before; removal is planned for 0.10.0 with a migration entry then.
- `ActivityFiles.load`/`.loadBatch` → `.import`/`.importBatch`.
- `ActivityFiles.convertStream`/`.convertAndExportStream` → `convert`, which accepts a `Stream<List<int>>` source and produces identical output; neither path parses incrementally, so the memory profile is unchanged.
- `ActivityLoadResult` → `ActivityImportResult`, via a type alias, so existing declarations and signatures keep compiling.
- `ActivityFiles.merge`/`.splitBySport` → `RawEditor.merge`/`.splitBySport`.
- `ActivityFiles.gpxActivityLabelNode`/`.gpxDeviceNode`/`.gpxDeviceSummaryNode` → `RawActivityBuilder.activityLabelNode`/`.deviceNode`/`.deviceSummaryNode`.
- `ActivityFiles.normalizeActivity`/`.sortAndDedup`/`.trimInvalid`/`.crop`/`.smoothHeartRate`/`.recomputeDistanceAndSpeed` → the equivalent `ActivityFiles.edit(activity)` chain.
- `ActivityFiles.exportToCsv`/`.exportToGeojson`/`.exportToGeojsonPoints`/`.importFromCsv`/`.importFromGeojson` → `ActivityFiles.export`/`.import` with an explicit format; the `importFrom*` methods are synchronous while `import()` is not, so use `ActivityParser.parse(input, format)` for a sync parse.
- `ActivityFiles.exportToCsvMultiple` → no exact replacement; it concatenates each activity's rows under one header in input order, while `RawEditor.merge()` plus `export()` sorts by time and drops points whose timestamps collide across activities, so encode each activity separately if you need every row.
- `ActivityFiles.convertAndExport` → `convert` for source-based calls, `buildAndExport` for location/channels-based calls.
- `ActivityFiles.runPipeline` and `ActivityExportRequest` → `convert` for the `fromSource`/`fromStream` factories, `export` for `fromActivity`.
- `ActivityConverter` → `ActivityFiles.convert`, or `ActivityParser.parse` plus `ActivityEncoder.encode` for a synchronous conversion; it had no capability of its own.
- `RawTransforms.computeCumulativeDistance` → `RawEditor.recomputeDistanceAndSpeed()`, reading the total from the last `Channel.distance` sample; `RawTransforms.resample` is unaffected.
- `ParseFidelityMode` → `normalize: false` on `convert`/`export`/`exportAsync`; the enum was never wired into the pipeline and has no effect.
- `FitCorruptionHandling` and the `fitCorruptionHandling` parameter → `strictFitIntegrity`, which has the same effect.
- `IntegrityStats.invalidMessages`/`.recoveryAttempts`/`.formatSpecificIssues` → no replacement; no parser ever populated them.

## 0.7.8
### Fixed
- GeoJSON features with no timestamp data no longer get an unmarked synthetic epoch fallback time; a diagnostic reports it now.
- GeoJSON no longer reports a moot missing-timestamp warning for a feature that has no valid coordinates at all.
- TCX export no longer drops a point sitting outside every lap's time range, including across a sport-to-sport transition.
- Exporting an activity whose only data is `gpxWaypoints` to a non-GPX format now reports `lossy.waypoints_dropped` instead of silently producing a near-empty file.

## 0.7.7
### Fixed
- FIT no longer nulls out a legitimate max-range value (e.g. a calories/power reading of 255) that collides with a narrower type's sentinel.
- FIT array fields one byte wide no longer truncate to their first element and misalign every field after them.
- FIT array fields no longer surface an unused element's invalid-sentinel padding as a real sample value.
- FIT's compressed-timestamp header no longer applies a spurious rollover on zero elapsed time, or misreads a local type's first compressed timestamp as an absolute one.
- FIT encoding no longer collides a legitimate maximum field value with the format's own "absent" sentinel.
- FIT encoding a point timestamped after the 2106 uint32 rollover no longer throws; it's clamped instead.
- GPX export no longer scrambles which points end up in which `<trkseg>` when two source segments overlap in time.
- GPX route (`<rte>`) encoding no longer drops non-standard child elements like a route's `<link>`.
- TCX no longer silently drops a later `<Activity>`'s distinct notes/creator/device info in a multi-activity file.
- TCX export no longer rebinds a source file's own `ns3` foreign extension namespace to Garmin's schema.
- TCX export no longer overwrites a genuine `creator` with `device.model` on round-trip.
- CSV/GeoJSON no longer accept the literal strings `NaN`/`Infinity`/`-Infinity` as valid numeric values.
- GeoJSON point-features export no longer lets a custom channel named `altitude` overwrite the real point elevation.
- `RawActivity.flattened()` no longer drops summary/device/notes/waypoints/routes/metadata carried on `additionalTracks`.
- `RawActivity.approximateDistance` no longer assumes an unsorted distance channel is already in time order.
- `validateDeviceMetadata` no longer fires a redundant second diagnostic for an already-reported blank manufacturer.
- `FitTypedActivityView.developerChannels` now exposes every non-native FIT channel, not just `running_power`/`fit_dev_`-prefixed ids.
- `RawEditor.ensureStrictTimeOrder()` no longer leaves a lap's `startTime` after its own `endTime` when a tie-break nudge pushes it past.
- FIT parsing no longer drops a real point at the start/end of the track just because it's spatially far from its one neighbor.

## 0.7.6
### Fixed
- GPX trackpoints missing `<time>` no longer drag the segment's lap bounds to the epoch fallback.
- TCX no longer drops a lap's first trackpoint when `StartTime` postdates it.
- `validateLapBoundaries()` no longer skips corruption checks on activities with no GPS points.
- GeoJSON multi-Point `activity_type` is no longer locked to whichever feature parses first.
- GeoJSON no longer strands real data in `additionalTracks` when the first track feature is empty.
- `IntegrityMode.silent` no longer discards every diagnostic, only integrity ones.
- Raising `maxPayloadBytes` above 64MB no longer silently empties `ActivityLoadResult.payload`.
- `merge()` no longer skips `normalize: true` for a single-activity list.
- `EncoderOptions` is no longer a silent no-op for CSV/GeoJSON export; CSV lat/lon/elevation now default to fixed precision instead of raw `toString()` output.
- CSV no longer lets a custom channel named after a fixed column (`elevation`, `latitude`, etc.) corrupt the real field on round-trip.
- CSV now recognizes header variants like `lat`/`lng`/`ele`/`hr`, not just exact spellings.
- CSV now reports a duplicate header instead of letting the rightmost column win.
- `splitBySport()` no longer drops points in a gap between two laps of the same sport.
- Validation diagnostics no longer point callers at the nonexistent `trimToPoints()`; they suggest `RawEditor.crop()` instead.

## 0.7.5
### Fixed
- FIT parsing no longer mistakes vendor-specific messages for GPS records, producing garbage coordinates/altitude/heart rate on real files; messages it still can't decode are now reported via diagnostic instead of silently skipped.
- GPX trackpoints missing `<time>` are no longer dropped; they keep an epoch timestamp instead, now reported via a diagnostic like an invalid timestamp already was.
- TCX laps with more than one `<Track>` (pause/resume) no longer read only the first one.
- GeoJSON/CSV timestamps without a UTC offset are now treated as UTC instead of local time, matching GPX/TCX.
- FIT fields 78/120 (altitude, grade, balance, ebike assist) no longer map to the wrong field numbers.
- `load()`/`convert()`/`convertAndExport()` no longer crash on a `Stream<List<int>>` source with isolates on (the default).
- `ActivityConverter.convert()` no longer drops repair diagnostics.
- `trimInvalid()` no longer drops laps on activities with no surviving GPS points (indoor/trainer).
- `crop()`/`deleteRange()`/`insertPause()`/`removePause()` now carry `events`/`lengths`/`sets` forward, like `shiftTime()` already did.
- `sortAndDedup()`/`updatePoint()` no longer pick a random winner among duplicate timestamps; sorting is stable now.
- `splitBySport()` no longer bleeds points between sports on brick workouts (run/bike/run); splitting is per-lap now.
- `flattened()` no longer gives every lap the primary track's sport; each lap keeps its own now.
- GeoJSON no longer drops channel data (HR, power, etc.): export writes it as `coordinateProperties.channels`, and MultiLineString parsing now collects it per line too.
- GeoJSON no longer smears one feature property across every point; it's kept as metadata now.
- GPX export no longer drops anything outside the usual 9 channels; they're written as extra `gpxtpx:` tags now.
- TCX export now reports `lossy.channels_dropped` instead of dropping a channel with no warning.
- GeoJSON multi-track FeatureCollections no longer keep only the first track; the rest are kept in `additionalTracks` now.
- GeoJSON parsing now also reads `coordTimes` (togeojson/Mapbox), not just our own `coordinateProperties.times`.
- Duplicate, out-of-order, or pre-1990 timestamps no longer silently drop points, misplace lap boundaries, wrap FIT timestamps to a garbage future date, or reorder records; adjustments are reported via diagnostics now.
- FIT's outlier filter no longer drops an entire legitimate track, only a stray bad point, when multiple tracks get merged into one FIT file; it only drops small (≤10-point) clusters now.
- FIT laps with missing `start_time`/`total_elapsed_time` or a corrupted/reordered timestamp no longer get dropped or produce a negative duration; a start is inferred, or the duration is clamped to zero, with a diagnostic either way.
- `convert()`/`export()` no longer only normalizes/orders the primary track: multi-track sources are flattened first for single-track formats now, and GPX normalizes `additionalTracks` directly instead of leaving them untouched.
- One bad feature in a GeoJSON FeatureCollection no longer wipes the whole thing; only that feature is skipped now.
- TCX multi-sport export no longer drops the point sitting on a sport boundary.
- GeoJSON `total_calories`/`total_steps`/`device_manufacturer` are no longer dropped on parse.

## 0.7.4
### Fixed
- `exportAsync(useIsolate: true)` no longer drops most of `RawActivity` crossing the isolate boundary.
- `normalize: true` no longer skips sentinel repairs on already-sorted input.
- `splitBySport()` no longer duplicates a point sitting exactly on a shared lap boundary.
- TCX export no longer duplicates a trackpoint across overlapping lap boundaries.
- `trimInvalid()` no longer drops GPX extensions/attributes when clearing a sentinel elevation.
- GeoJSON export no longer fabricates `avg_heart_rate: 0` for laps with no heart rate data.
- GeoJSON metadata no longer goes stale after an edit.
- `convert()`'s isolate branch no longer exports the pre-autoFix activity.
- GPX/TCX timestamps without a UTC offset are now treated as UTC instead of local time.

## 0.7.3
### Fixed
- GeoJSON LineString export no longer fabricates `total_calories`/`total_steps` as `0`.
- GeoJSON/CSV parsers now warn (`geojson.point.*`, `csv.row.*`) instead of silently dropping malformed points/rows, with correct per-feature diagnostics and CSV row numbers.

## 0.7.2
### Fixed
- `ActivityFiles.channelSamplesFrom()` emitted second-resolution timestamps instead of milliseconds, which didn't match what `builderFromStreams()`/`convertAndExport()` expect — round-tripping through it silently produced dates near 1970 instead of the correct time. If you built on this in 0.7.0/0.7.1, re-check any stored output.
- `convertAndExport(location: ..., autoFix: ...)` silently ignored `autoFix` when building from raw streams instead of a source file.

## 0.7.1
### Fixed
- No changes to the package itself
- GitHub workflow fix (fixes automated publishing to pub.dev)

## 0.7.0
### Breaking
- FIT parsing is now remapped to the official FIT profile. Since 0.6.0, session/lap stats and the sport value were parsed incorrectly 
  - Migration: re-parse any FIT summaries stored with ≤ 0.6.x.
- FIT encoding fixed accordingly: lap distance and sport values are now written correctly. FIT files exported with ≤ 0.6.x carry these defects; re-export them from source.
- Multi-track GPX is now preserved instead of merged: the first `<trk>` becomes the primary `RawActivity`; the rest are stored in `RawActivity.additionalTracks`. Single-track encoders (TCX/FIT/CSV/GeoJSON) merge them automatically via the new `RawActivity.flattened()`, so conversions keep every point. But `activity.points` after loading a multi-track GPX now contains only the first track.
- Default normalization now repairs sentinel values: `RawEditor.trimInvalid()` (run by `convert`/`export` when `normalize: true`, the default) removes Null Island points (lat/lon ≈ 0) and clears elevations ≤ −499 m while keeping the point. Repairs are reported via `RawEditor.repairDiagnostics` and in conversion/export diagnostics (`repaired.sentinel_coords_removed`, `repaired.sentinel_elevation_cleared`). Pass `normalize: false` to opt out.
- `ValidationResult.isValid` / `LapValidationResult.isValid` now derive from the structured `diagnostics` list as well as the legacy `errors` list.

### Added

Parsers and encoders now round-trip everything a format can hold; anything the target format can't represent is reported via a `lossy.*` diagnostic (`lossy.sets_dropped`, `lossy.events_dropped`, `lossy.lengths_dropped`, `lossy.sessions_dropped`, `lossy.summary_dropped`, `lossy.laps_dropped`, `lossy.multi_track_flattened`) instead of being dropped silently. Per format:

- FIT import: multi-session files (e.g. triathlons), timer events, per-length swim data, and unknown record/session/lap fields (`extraFitFields`/`extraFitArrays`) are all preserved; developer fields decode using their declared name, type, scale, and offset.
- FIT export: lossless FIT→FIT round-trips: session/lap stats, sets, events, swim lengths, device metadata, and custom channels (including unmapped ones as named developer fields) all write back.
- GPX: waypoints and routes are preserved as structured data (`gpxWaypoints`, `gpxRoutes`) instead of being folded into the track; multi-segment tracks and unknown extensions round-trip.
- TCX: power (`ns3:TPX` Watts/Speed/RunCadence) now parses as channels instead of being dropped; notes, author, and lap intensity/trigger fields round-trip.
- GeoJSON: elevation, per-point timestamps, and feature properties all round-trip; polygons parse as tracks.
- CSV: unknown numeric columns round-trip as custom channels.

New data model and API:

- Swim metrics: `ActivitySummary.poolLengthMeters`/`.numActiveLengths`/`.swimStroke`/`.avgStrokeCount`, `Lap.numActiveLengths`/`.swimStroke`, the `SwimStroke` enum, plus `ActivitySummary.subSport` and `.totalCycles`.
- Strength-training sets: FIT set messages parse into `RawActivity.sets` as `WorkoutSet` (type, repetitions, weight, exercise category; raw id kept for round-trips).
- Point-level editing on `RawEditor`: `insertPoint`, `deletePointAt`, `updatePoint`, `deleteRange`, `insertPause`, `removePause`, all with lap/set boundary clipping; `shiftTime` now also shifts sets.
- Batch import: `ActivityFiles.loadBatch(sources)` with per-file error capture, `onProgress`, and `stopOnError`.
- Structured validation diagnostics: `ValidationDiagnostic` (stable `code`, `suggestedFix`, `priority`) on every validation result; `ParseDiagnostic` gains `suggestedFix`/`priority`; new `validateDeviceMetadata()` and `validateChannels()` validators; `DiagnosticCategory` documents the code prefixes.
- Smaller additions: `ActivityFiles.channelSamplesFrom()` (channels → export-ready stream samples), `Lap.copyWithoutSport()`, `ValidationResult.fromDiagnostics()`/`LapValidationResult.fromDiagnostics()`, and the `ParseFidelityMode` enum (declared for 0.8.0; this release always uses `pragmaticNormalize`).

### Changed
- GPX diagnostics `gpx.wpt.invalid_timestamp`/`gpx.rtept.invalid_timestamp` now say the point is kept with an epoch fallback time (the previous "ignored" wording contradicted the behaviour; codes unchanged).

### Fixed
- FIT device metadata was read from the wrong fields: device_info was shifted by one (the serial number as the manufacturer, the hardware revision as the software version), and metadata from paired sensors overwrote the recording device's (a connected speed sensor could replace the head unit's name). `product_name` is now captured as `ActivityDeviceMetadata.model`.
- Modern Garmin files no longer collapse to a handful of points: message definitions with more than 96 fields (routine on current devices) were rejected, and multi-byte array fields misaligned every following field in the message. Together, these could reduce a multi-hour ride to a few points and zero laps.
- Real-device laps were silently dropped: the fallback record heuristic (0.6.0) misclassified normal lap messages as GPS records.
- Valid legacy FIT files were flagged as corrupt: the trailer CRC must be computed over header + data, not data alone, and a header CRC of 0x0000 means "not computed" and is no longer compared. 12-byte-header files (including the official FIT SDK sample) and Edge 810-era files now validate cleanly, while genuinely corrupt files are still detected.
- GPX temperatures are now written as decimals: `atemp`/`wtemp` were rounded to whole numbers although the schema types them as decimal (18.5 °C came back as 19).

## 0.6.0
### Breaking
- `ActivityFileFormat` now includes `csv` and `geojson`; exhaustive `switch` statements must handle the new enum values.
- Facade conversion/export helpers now validate by default (`runValidation: true`). Set `runValidation: false` to keep previous behavior.

### Added
- FIT regression suite for problematic real-world files.
- Additional integration coverage for CSV/GeoJSON conversion and format detection.
- New pipeline option models: `FitCorruptionHandling` and `ActivityAutoFixOptions`.
- FIT Developer-Fields Support: decodes developer fields and exposes them as channels. (lib/src/parse/fit_parser.dart)
- Extended FIT Message Coverage: handlers for messages 23, 34, 49. (lib/src/parse/fit_parser.dart)
- Typed FIT Views: `asFitView()` typed accessors for session/lap/record data. (lib/src/fit/typed_views.dart)
- Auto-Lap Heuristics: `autoLapByDistance` option generates laps by distance with sport defaults. (lib/src/api/pipeline_options.dart, lib/src/api/activity_files_facade.dart)


### Changed
- CI workflows were consolidated and hardened
- CSV/GeoJSON are now first-class in the unified `ActivityFileFormat` path (`detectFormat`, `load`, `convert`, `export`, parser/encoder routing, CLI options).
- Shared lap-boundary validation logic is reused between `validateRawActivity()` and `RawEditor.validateLapBoundaries()`.
- GPX parser: more robust TrackPoint parsing and TrackPointExtension handling

### Fixed
- Auto-Lap: regenerate placeholder laps and recompute distance before marking. (lib/src/api/activity_files_facade.dart)
- Autofix diagnostic `autofix.laps.auto_generated` is emitted when laps are generated. (lib/src/api/activity_files_facade.dart)
- FIT parser now performs best-effort extraction for problematic FIT variants by applying in-stream local-definition updates and bounded timestamp recovery (`fit.record.recovered_timestamp`) instead of returning empty output.
- GeoJSON parser now uses a deterministic UTC-epoch fallback timestamp for points without `timestamp` instead of runtime-dependent `DateTime.now()`.
- TCX parser cache lifecycle is now scoped with weak-key caching to avoid retaining parsed XML documents.
- `ActivityFiles.splitBySport()` now preserves lap metadata fields (e.g. avg/max metrics, calories, FIT event fields) while removing per-lap sport in split outputs.
- `strictFitIntegrity` now throws the same detailed troubleshooting `FormatException` across direct load and stream pipeline paths.

## 0.5.1
### Changed
- Upgraded dependencies 
- Minor Fixes

## 0.5.0

### Migration
- **Upgrading?** This version mitigates the 0.4.0 breaking changes: the 64MB payload limit is now configurable per-call via `maxPayloadBytes` and file paths work with `allowFilePaths: true` or by passing `File` objects.

### Added
- **CSV & GeoJSON Support**: Full import/export for CSV and GeoJSON formats with roundtrip testing.
- **Public API Methods**: Facade methods for CSV/GeoJSON: `exportToCsv()`, `importFromCsv()`, `exportToGeojson()`, `exportToGeojsonPoints()`, `importFromGeojson()`.
- **Better Error Messages**: All exceptions now include actionable recovery hints and troubleshooting steps.
- **Parser Performance**: XML element caching and batch lookups reduce parsing time by 2-5x for large files (5000+ points).
- Full Garmin TrackPointExtension v2 schema support: GPX parser and encoder now handle all v2 fields (`wtemp`, `depth`, `speed`, `course`, `bearing`) plus existing v1 fields (`hr`, `cad`, `power`, `atemp`) with corresponding channel types and `ChannelSnapshot` accessors.
- Expanded FIT manufacturer database from 28 to 179 entries for comprehensive device identification.
- Multi-sport activity support: TCX and FIT parsers handle triathlon files with multiple sport segments. New `Lap.sport` field enables per-lap sport tracking, and `ActivityFiles.merge()`/`splitBySport()` combine or divide multi-sport activities.
- FIT session + lap stats are now parsed into `ActivitySummary` and additional `Lap` fields; extra record fields are surfaced as custom channels.
- Added an artificial fixture generator (`scripts/generate_artificial_fixtures.dart`) that refreshes sample fixtures for tests and examples.
- Lap boundary validation via `RawEditor.validateLapBoundaries()` for detecting timing mismatches.
- Performance improvements in normalization and hot paths.
- Parser optimization: through eliminating redundant XML traversals, removing case-insensitive string comparisons and caching child element lookups during trackpoint parsing. Large files (>5000 points) see the most benefit.

### Changed
- CSV parser normalizes line endings (`\r\n` → `\n`).
- Optimized sport string conversion with caching.
- GPX/TCX parsing now uses batch element lookups instead of repeated traversals.
- `Lap` class includes optional `sport` field; null values inherit from activity-level sport.
- TCX parser sport mapping extended to include swimming.
- Test suite reorganized into focused categories with shared fixtures. See `doc/testing.md` for details.
- Payload limit now configurable per-call via optional `maxPayloadBytes` parameter (default: 64MB).

### Fixed
- FIT parser now fails gracefully (with diagnostics) instead of crashing when a data message references an unknown local definition (e.g. issue #2 user fixture). New diagnostics: `fit.data.unknown_definition`, `fit.no_usable_data`.

## 0.4.4
### Added
- New Unit tests
- New Integration tests
- Synthetic test data generator with clean fixtures

## 0.4.3
### Fixed
- Fix FIT parser to remove corrupted data points with invalid timestamps or coordinates, ensuring FIT→GPX and FIT→TCX output matches reference files

## 0.4.2
### Fixed
- Fix FIT parser for non-standard message ordering. Thanks [@hallr-boulder](https://github.com/hallr-boulder) for reporting (fixes #2)
- Improved support for swimming activity files with non-standard message ordering
- Parser now gracefully handles unknown message types instead of crashing

## 0.4.1
### Fixed
- Fix formatting and prevent it from happening again with a local git hook

## 0.4.0
### Breaking
- Plain string sources are always treated as inline payloads; pass a `File` or
  set `allowFilePaths: true` on `load`/`convert`/`convertAndExport`/
  `ActivityExportRequest.fromSource` to read from disk.
- A 64MB cap (`ActivityFiles.defaultMaxPayloadBytes`) applies to
  load/convert/detect and streamed pipelines; oversized inputs throw or emit
  error diagnostics. Stream from disk/network or split files to go larger; only
  `ActivityParser.parseStream(maxBytes: ...)` lets you override the limit.

### Added
- Stream-backed loads are replayable; `ActivityLoadResult.bytesPayload` exposes
  buffered bytes even when the source was a `Stream<List<int>>`.
- FIT integrity: header/trailer CRCs and truncation are reported as error
  diagnostics (or throw when `strictFitIntegrity: true`); the encoder now emits
  invalid coordinate sentinels for sensor-only activities.
- Structural validation enforces lap ordering/overlap and warns when sensor
  channels extend past the point timeline during load/convert/export flows.
- GPX/TCX version selection: `EncoderOptions` and CLI flags can emit GPX 1.0/1.1
  and TCX v1/v2; defaults remain GPX 1.1/TCX v2. FIT remains core-workout only.
- GPX 1.0 round-trips root metadata, track extensions, and labels when
  `gpxVersion` is `GpxVersion.v1_0`.

### Changed
- `RawTransforms` and `RawEditor` live in dedicated modules
  (`transforms/raw_transforms.dart`, `transforms/raw_editor.dart`); `transforms.dart`
  still exports both for existing imports.
- `ChannelMapper.cursor` exposes reusable per-channel cursors; `mapAt` now wraps
  it so overlays reuse cached lookups.
- GPX/TCX/FIT encoders reuse the cursor (TCX/FIT also use distance readings) to
  avoid repeated binary searches.
- Resampling pre-sizes timetables and reuses sliding cursors to keep
  `RawTransforms.resample`/`_resampleNearest` fast on long recordings.
- `RawEditor` skips work on sorted/valid inputs and reuses its timestamp cursor
  during `downsampleTime`.
- FIT exports defer base64 decoding until `asBytes()` when FIT sources arrive as
  base64 strings.
- `RawEditor.smoothHR` now uses a sliding window to stay O(n).

### Fixed
- `RawEditor.downsampleDistance` keeps the final point even on short hops or
  duplicate timestamps, preserving distance/duration and channel alignment.
- `RawEditor.markLapsByDistance` recovers from non-monotonic distance channels
  (e.g. pause resets) to keep splits accurate.
- `RawEditor.smoothHR` respects even-numbered windows instead of averaging an
  extra sample.
- Format detection inspects only a small prefix and honors payload caps.
- Exports with `normalize: false` auto-sort/dedup when needed; `recomputeDistanceAndSpeed`
  also self-sorts to avoid invalid speed/distance.
- `RawEditor.sortAndDedup` clones lists before sorting to keep prior
  `RawActivity` instances immutable.
- Malformed GPX/TCX and invalid FIT binaries now return structured
  `ParseDiagnostic` errors instead of raw exceptions.
- Stream parsing (`parseStream`, `convertAndExportStream`, `runPipeline` with
  streams) returns diagnostics for malformed/oversized payloads instead of
  throwing.
- CLI `convert` honors explicit `--encoding`, reads GPX/TCX as bytes to avoid
  Latin-1 corruption, and exits non-zero on parser errors.
- `ActivityFiles.runPipeline` no longer runs validation twice when
  `runValidation` is enabled.
- `RawActivity.copyWith` keeps collections immutable, recognizes canonical
  inputs to avoid clones, and reuses cached distances.
- `RawTransforms.resample` sorts points before resampling to avoid RangeErrors
  and keep start/end ordering.
- `ActivityFiles.convert` enforces the export ordering guard when
  `normalize` is `false`; `detectFormat` no longer probes filesystem paths
  unless allowed.


## 0.3.2
### Fixed
- wrong version in pubspec.yaml

## 0.3.1

### Fixed
- `ActivityFiles.load`/`convert` now honor the `encoding` parameter for GPX/TCX
  byte payloads (without BOMs), so Latin-1 and other single-byte exports no
  longer throw `FormatException`.
- `ActivityParser.parseBytes` exposes an `encoding` argument for callers that
  read non-UTF-8 text files directly into byte buffers.

## 0.3.0

### Added
- `ActivityFiles.export` produces encoded payloads with optional validation, normalization, and aggregated diagnostics in a single helper.
- `ActivityFiles.convertAndExport` exposes the same workflow directly from raw sources, including optional validation.
- `ActivityFiles.exportAsync` and `convertAndExportStream` mirror the export workflow off the UI thread and for streamed payloads.
- `ActivityExportRequest` and `ActivityFiles.runPipeline` let callers describe parse → normalize → export pipelines with consistent isolate controls.
- Diagnostic summary getters (`warningCount`, `hasErrors`,
  `diagnosticsSummary`, etc.) are now available on load, conversion, and export results to simplify UI surfacing.
- `ActivityProcessingStats` and `NormalizationStats` capture normalization and validation metrics alongside export diagnostics.
- Facade convenience wrappers expose common transforms (`sortAndDedup`,
  `trimInvalid`, `smoothHeartRate`, `crop`), structural validation, and channel snapshots.
- `RawActivity` and `RawActivityBuilder` gained device metadata and namespace aware GPX extension support, enabling richer encoder output without custom glue.
- `DiagnosticsFormatter` provides reusable helpers for summarising `ParseDiagnostic` collections across logs and UI surfaces.
- Stream-aware builder/export helpers (`builderFromStreams`,
  `convertAndExport` with `location`/`channels`) accept timestamp/value tuples
  so backends can export without manual model translation.
- `ActivityFiles.registerSportMapper` supplies pluggable sport inference and
  ships string/ID heuristics for common wearable categories.
- GPX encoders honour builder-supplied metadata/track names and expose helper
  factories (`gpxActivityLabelNode`, `gpxDeviceSummaryNode`) for custom
  extensions with automatic namespace registration.

### Changed
- GPX encoder now emits device metadata and custom extensions, automatically declaring any additional namespaces used.
- TCX encoder/parser preserve device metadata and custom extensions, and FIT files now round-trip device metadata, including explicit manufacturer/product identifiers supplied via `ActivityDeviceMetadata`.
- `ActivityFiles.convert` and `convertAndExport` now accept `exportInIsolate`, bringing isolate offloading parity while ensuring FIT byte caches refresh when the encoded payload changes.

### Fixed
- `RawEditor.markLapsByDistance` now reports per-split distances correctly and
  always emits a trailing partial lap when applicable, ensuring summary totals
  stay accurate.
- `RawEditor.downsampleTime` keeps the final point in the activity and performs
  sample matching without quadratic scans, avoiding data loss on closely spaced
  tracks.
- Channel deduplication retains the most recent sample when multiple readings
  share the same timestamp instead of discarding later values.
- `ActivityFiles.channelSnapshot` now uses binary search when resolving channel
  samples, reducing lookup cost from O(n) to O(log n) for large time-series
  streams.

## 0.2.0

### Added
- Asynchronous parsing surface: `ActivityParser.parseAsync`,
  `parseBytesAsync`, and `parseStream` optionally offload work to isolates for
  smoother UIs and streaming IO.
- `ActivityFiles` facade providing ergonomic `load`, `convert`, and `edit`
  helpers tailored for app integrations.
- `RawActivityBuilder` for incremental creation of activities.
- Asset-backed integration tests cover `ActivityFiles.load`, `detectFormat`,
  and conversion flows with real GPX/TCX/FIT fixtures.

### Changed
- GPX, TCX, and FIT parsers emit structured diagnostics instead of raw strings.
- Converter, CLI, documentation, examples, and tests now surface diagnostics in
  output flows.
- README/example now highlight the high-level facade and builder workflows.
- Added facade-focused regression tests covering format detection and builder
  seeding.

### Deprecated
- `ActivityParseResult.warnings` remains available but now forwards to the new
  structured diagnostics; it is marked deprecated to encourage migration.
- `ActivityConverter.convert` still accepts the `warnings` parameter, which is
  deprecated in favor of the richer `diagnostics` sink.

## 0.1.2

### Fixed
- pub.dev score fix.

## 0.1.1

### Fixed
- Fix README.

## 0.1.0

### Added
- Handle FIT compressed timestamp headers and ensure unknown message types
  advance the reader instead of hanging.
- Add `ActivityParser.parseBytes`, broaden `ActivityConverter.convert` input
  support, and let the CLI operate on raw FIT binaries without manual base64.
- Document the new FIT workflow and add regression coverage for compressed
  headers.

## 0.0.2

### Added
- Add `example/main.dart` illustrating a minimal GPX round-trip.

### Changed
- Upgrade dependencies and SDK.

## 0.0.1

### Added
- Initial release of `activity_files` with GPX/TCX parsing, editing, validation,
  and encoding utilities plus a conversion/validation CLI scaffold.
