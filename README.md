# activity_files
[![Pub Package](https://img.shields.io/pub/v/activity_files.svg)](https://pub.dev/packages/activity_files)
[![License](https://img.shields.io/badge/license-BSD%203--Clause-blue.svg)](LICENSE)
[![codecov](https://codecov.io/gh/thecloudseeker/activity_files/branch/main/graph/badge.svg)](https://codecov.io/gh/thecloudseeker/activity_files)
[![Pub Points](https://img.shields.io/pub/points/activity_files)](https://pub.dev/packages/activity_files/score)
[![GitHub Issues](https://img.shields.io/github/issues/thecloudseeker/activity_files.svg)](https://github.com/thecloudseeker/activity_files/issues)
[![Pub Likes](https://img.shields.io/pub/likes/activity_files)](https://pub.dev/packages/activity_files/score)
[![GitHub Stars](https://img.shields.io/github/stars/thecloudseeker/activity_files.svg)](https://github.com/thecloudseeker/activity_files/stargazers)

A pure Dart toolkit for parsing, editing, validating, and converting workout activity files: GPX, TCX and Garmin FIT files, plus GeoJSON and CSV.

## Highlights

- Format-agnostic `RawActivity` model covering GPS points, laps, sensor
  channels, and device metadata.
- `ActivityFiles` facade and an `activity_files` command line, kept on par:
  load, normalize, validate, edit, and convert between all five formats.
- Stream-aware builders (`builderFromStreams`, `buildAndExport`) accept raw
  timestamp/value tuples, so servers can skip manual model assembly.
- Parsers never throw on malformed files; every issue is reported as a
  diagnostic with a stable `code`, a `suggestedFix`, and a `priority`.
- FIT session and lap statistics on `ActivitySummary` and `Lap`, mapped per the
  official FIT profile and verified against real device files, including swim
  metrics (pool length, stroke, lengths) and strength sets (`WorkoutSet`).
- Point-level editing on `RawEditor`: `insertPoint`, `deletePointAt`,
  `updatePoint`, `deleteRange`, `insertPause`, `removePause`.
- `RawTransforms.resample` puts points and channels on a fixed time grid by
  interpolation, for charts, fixed-cadence models, or comparing two recordings
  sample by sample.
- Multi-sport workflows: `RawEditor.merge(preserveSportPerLap: true)`
  combines swim/bike/run files into one triathlon; `RawEditor.splitBySport()`
  breaks a multi-sport file back into single-sport activities.
- Batch import (`ActivityFiles.importBatch`) with per-file error capture and
  progress reporting.
- Multi-track GPX round-trips: extra `<trk>` elements survive GPX export;
  single-track targets (TCX/FIT/CSV/GeoJSON) merge them so no points are lost.
- Encoder options for GPX 1.0/1.1 and TCX v1/v2 output, channel tolerances,
  and coordinate precision.

## Found a bug, or have real-world files to share?

[Open an issue](https://github.com/thecloudseeker/activity_files/issues/new/choose) with a sample file and what you expected vs. got. A file that crashes, hangs or exhausts memory goes through a private report instead, see [SECURITY.md](SECURITY.md).

Real-world GPX, TCX, FIT, GeoJSON, and CSV files are also highly appreciated. The library is validated against a private testbed of 692 real-world GPX, TCX, FIT and GeoJSON files from 4 device makers (e.g. Garmin, Coros, Wahoo) and 23 tools (e.g. Strava, Garmin Connect, MapMyRun), and every new file widens it. Used for local testing only, never published or committed.
Send to: `packages@eikedreier.com`

## Quick links

- [Usage guide](doc/usage_guide.md) – Flutter, CLI, streaming, and
  error-handling walkthroughs.
- [Example app](example/main.dart) – runnable end-to-end demo: load, edit,
  validate, export.
- [CHANGELOG](CHANGELOG.md) – migration notes and release history.

## Getting started

Add the package to `pubspec.yaml`:

```yaml
dependencies:
  activity_files: ^0.9.0
```

Then install dependencies:

```shell
dart pub get
```

Then jump straight into the facade:

```dart
import 'package:activity_files/activity_files.dart';

Future<void> convertGpxToFit(Uint8List bytes) async {
  // 1) Import + auto-detect format.
  final imported = await ActivityFiles.import(
    bytes,
    useIsolate: true,
  );
  if (imported.hasErrors) {
    throw StateError('Import failed:\n${imported.diagnosticsSummary()}');
  }

  // 2) Normalize (sort/dedup + trim invalid points) before exporting.
  final normalized = ActivityFiles.edit(
    imported.activity,
  ).sortAndDedup().trimInvalid().activity;

  // 3) Export with validation so warnings/errors surface alongside the payload.
  final export = ActivityFiles.export(
    activity: normalized,
    to: ActivityFileFormat.fit,
    runValidation: true,
  );
  if (export.hasErrors) {
    throw StateError('Export failed:\n${export.diagnosticsSummary()}');
  }

  // 4) Use the payload. FIT is binary; GPX/TCX use `asString()`.
  final fitBytes = export.asBytes();
  // upload(fitBytes);
}
```

For the detailed Flutter, streaming, CLI, and isolate walkthroughs, see the
[usage guide](doc/usage_guide.md); for a complete runnable program
(load → normalize → validate → export), see `example/main.dart`.

## Command line

Everything the library does with a file, the bundled `activity_files` tool
does too. Install it once:

```shell
dart pub global activate activity_files
```

Then convert, edit, or check files without writing code:

```shell
# Convert a ride to GPX.
activity_files convert --to gpx -i ride.fit -o ride.gpx

# Cut the warm-up and the café stop, then recompute distance.
activity_files edit -i ride.fit -o ride.gpx --to gpx \
  --crop 5m..end-20m --recompute-distance-and-speed

# Check a whole folder of exports; exit code 65 if any file fails.
activity_files validate -i exports/ --recursive
```

Every task in the [usage guide](doc/usage_guide.md) shows the Dart code and
the command side by side, and its
[command line reference](doc/usage_guide.md#command-line-reference) lists every
option, the exit codes, and the JSON output for scripts.

## Working with large or malformed files

- Import, conversion and export never throw because of their input: a
  missing file, an unknown format or a malformed value comes back as a
  diagnostic. Check `hasErrors` and `diagnosticsSummary()` on the result (see
  [error handling](doc/usage_guide.md#error-handling)). A call with impossible
  arguments stops at an `assert` during development and changes nothing in a
  release build (see
  [impossible arguments](doc/usage_guide.md#impossible-arguments)).
- Sources over 64 MB are read with a warning; pass `maxPayloadBytes` for a
  hard cap (see [payload limits](doc/usage_guide.md#payload-limits)).
- GPX multi-track inputs are flattened when exported to single-track formats
  (no points lost); TCX multi-activity inputs are merged on parse instead,
  with per-lap sport preserved. See
  [format handling](doc/usage_guide.md#format-handling) for details.

## Contributing

Issues and pull requests are welcome, especially for additional format fixtures. The package is released under the BSD 3-Clause license.
