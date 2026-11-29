// SPDX-License-Identifier: BSD-3-Clause
part of '../activity_files_facade.dart';

Future<_ResolvedSource> _resolveSource(
  Object source, {
  required bool allowFilePaths,
  // Governs how much of a stream may be buffered for replay. Null means no
  // hard cap: the caller disabled it, or left the limit soft.
  int? maxPayloadBytes = _defaultStreamBufferLimitBytes,
  // With a soft limit, a file over 64 MB whose format is neither given nor
  // known from its extension is checked from its start, and refused without
  // being loaded when it is not an activity file.
  bool softLimit = false,
  ActivityFileFormat? format,
  Encoding encoding = utf8,
}) async {
  if (source is _ResolvedSource) {
    return source;
  }
  if (source is Stream<List<int>>) {
    const sniffLimit = 64 * 1024;
    final iterator = StreamIterator(_markSourceErrors(source));
    final consumedChunks = <List<int>>[];
    final sniffBuffer = BytesBuilder(copy: false);
    var sniffedBytes = 0;
    while (sniffedBytes < sniffLimit && await iterator.moveNext()) {
      final chunk = iterator.current;
      consumedChunks.add(chunk);
      if (chunk.isEmpty) {
        continue;
      }
      final remaining = sniffLimit - sniffedBytes;
      if (remaining <= 0) {
        continue;
      }
      if (chunk.length <= remaining) {
        sniffBuffer.add(chunk);
        sniffedBytes += chunk.length;
      } else {
        sniffBuffer.add(chunk.sublist(0, remaining));
        sniffedBytes += remaining;
      }
    }
    Stream<List<int>> replay() async* {
      try {
        for (final chunk in consumedChunks) {
          if (chunk.isNotEmpty) {
            yield chunk;
          }
        }
        while (await iterator.moveNext()) {
          yield iterator.current;
        }
      } finally {
        // Cancelling the replay must cancel the source as well.
        await iterator.cancel();
      }
    }

    final sniffBytes = sniffedBytes == 0 ? null : sniffBuffer.takeBytes();
    return _ResolvedSource(
      payload: _ReplayableStreamPayload(replay(), bufferLimit: maxPayloadBytes),
      description: 'stream',
      detectionBytes: sniffBytes,
      release: iterator.cancel,
    );
  }
  if (source is List<int>) {
    return _ResolvedSource(
      payload: Uint8List.fromList(source),
      description: 'bytes',
    );
  }
  final filePath = file_system.platformFilePath(source);
  if (filePath != null) {
    // A file is measured before it is read, so an oversized one is refused
    // without loading it.
    final extension = _extensionForPath(filePath);
    try {
      await file_system.requireRegularFile(filePath);
      final fileLength = await file_system.platformFileLength(source);
      if (maxPayloadBytes != null &&
          fileLength != null &&
          fileLength > maxPayloadBytes) {
        throw _payloadTooLarge(maxPayloadBytes);
      }
      if (softLimit &&
          fileLength != null &&
          fileLength > _defaultStreamBufferLimitBytes &&
          format == null &&
          _detectFromExtension(extension) == null) {
        final head = await file_system.readPlatformFileHead(
          source,
          _maxFormatDetectBytes,
        );
        if (head == null ||
            _detectFromPayload(head, encoding: encoding) == null) {
          throw _ImportFailure.undetected(filePath);
        }
      }
      final fileRead = await file_system.readPlatformFile(source);
      if (fileRead != null) {
        return _ResolvedSource(
          payload: fileRead.bytes,
          description: fileRead.path,
          fileExtension: extension,
        );
      }
    } on _ImportFailure {
      rethrow;
    } on _PayloadLimitException {
      rethrow;
    } on Exception catch (error) {
      throw _ImportFailure.unreadable(
        filePath,
        error,
        format: format ?? _detectFromExtension(extension),
      );
    }
  }
  if (source is String) {
    if (allowFilePaths && file_system.platformPathExists(source)) {
      final extension = _extensionForPath(source);
      try {
        await file_system.requireRegularFile(source);
        if (maxPayloadBytes != null &&
            await file_system.platformPathLength(source) > maxPayloadBytes) {
          throw _payloadTooLarge(maxPayloadBytes);
        }
        final bytes = await file_system.readPlatformPath(source);
        return _ResolvedSource(
          payload: bytes,
          description: source,
          fileExtension: extension,
        );
      } on _PayloadLimitException {
        rethrow;
      } on Exception catch (error) {
        throw _ImportFailure.unreadable(
          source,
          error,
          format: format ?? _detectFromExtension(extension),
        );
      }
    }
    return _ResolvedSource(payload: source, description: 'inline');
  }
  throw _ImportFailure(
    code: 'import.source.unsupported',
    format: format,
    description: source.runtimeType.toString(),
    message:
        'Unsupported source type: ${source.runtimeType}.\n'
        '\n'
        'Supported input types:\n'
        '  • String: inline text content or filesystem path (with allowFilePaths: true)\n'
        '  • File: dart:io File instance\n'
        '  • List<int> or Uint8List: raw binary data\n'
        '  • Stream<List<int>>: chunked/streaming data\n'
        '\n'
        'For filesystem paths passed as String, enable: import(source, allowFilePaths: true)\n'
        '\n'
        'Received: ${source.runtimeType}',
  );
}

/// Detection reads only the start of a payload, so no size limit applies.
ActivityFileFormat? _detectFormat(
  _ResolvedSource resolved, {
  required Encoding encoding,
}) {
  final detectedFromExt = _detectFromExtension(resolved.fileExtension);
  if (detectedFromExt != null) {
    return detectedFromExt;
  }
  final candidate = resolved.detectionBytes ?? resolved.payload;
  if (candidate is Stream<List<int>>) {
    // Cannot inspect an unbuffered stream without consuming it.
    return null;
  }
  return _detectFromPayload(candidate, encoding: encoding);
}

ActivityParseResult _parseSync(
  Object payload,
  ActivityFileFormat format,
  Encoding encoding,
) {
  return switch (payload) {
    String text => ParserRouter.parse(text, format),
    Uint8List bytes => _parseBytesWithBom(bytes, format, encoding),
    List<int> bytes => ParserRouter.parseBytes(
      bytes,
      format,
      encoding: encoding,
    ),
    _ => throw ArgumentError(
      'Unsupported payload type in parser: ${payload.runtimeType}.\n'
      '\n'
      'Expected: String or List<int> (bytes)\n'
      '\n'
      'If using a Stream, parse with parseStream() instead:\n'
      '  ParserRouter.parseStream(stream, format)\n'
      '\n'
      'Received type: ${payload.runtimeType}',
    ),
  };
}

Future<ActivityParseResult> _parseResolved(
  Object payload,
  ActivityFileFormat format, {
  bool useIsolate = true,
  Encoding encoding = utf8,
  int? maxPayloadBytes = _defaultStreamBufferLimitBytes,
}) async {
  if (payload is _ReplayableStreamPayload) {
    final bytes = await payload.materialize(maxBytes: maxPayloadBytes);
    return await _parseBytesIsolated(bytes, format, encoding, useIsolate);
  }
  if (payload is Stream<List<int>>) {
    return await ParserRouter.parseStream(
      payload,
      format,
      useIsolate: useIsolate,
      encoding: encoding,
      maxBytes: maxPayloadBytes,
    );
  }
  if (maxPayloadBytes != null) {
    _enforcePayloadLimit(payload, encoding: encoding, limit: maxPayloadBytes);
  }
  return await isolate_runner.runWithIsolation(
    () => _parseSync(payload, format, encoding),
    useIsolate: useIsolate,
  );
}

/// Runs [_parseBytesWithBom] with optional isolate offloading.
///
/// Kept as a standalone function, not inlined at the call site:
/// `Isolate.run` rejects a closure whose enclosing scope holds any
/// non-sendable value, even one the closure body never references, so
/// inlining this would put the non-sendable `_ReplayableStreamPayload`
/// local in scope and crash.
Future<ActivityParseResult> _parseBytesIsolated(
  Uint8List bytes,
  ActivityFileFormat format,
  Encoding encoding,
  bool useIsolate,
) {
  return isolate_runner.runWithIsolation(
    () => _parseBytesWithBom(bytes, format, encoding),
    useIsolate: useIsolate,
  );
}

ActivityParseResult _failedParseResult({
  required ActivityFileFormat format,
  required FormatException error,
}) => formatExceptionResult(format, error);

Future<({Object payload, bool unavailable})> _materializePayload(
  Object payload, {
  int? maxBytes,
}) async {
  if (payload is _ReplayableStreamPayload) {
    try {
      return (
        payload: await payload.materialize(maxBytes: maxBytes),
        unavailable: false,
      );
    } catch (_) {
      return (payload: Uint8List(0), unavailable: true);
    }
  }
  return (payload: payload, unavailable: false);
}

ActivityFileFormat? _detectFormatSync(
  Object source, {
  required Encoding encoding,
  required bool allowFilePaths,
}) {
  if (source is _ResolvedSource) {
    return _detectFormat(source, encoding: encoding);
  }
  final filePath = file_system.platformFilePath(source);
  if (filePath != null) {
    return _detectFromExtension(_extensionForPath(filePath));
  }
  if (source is String) {
    if (allowFilePaths && file_system.platformPathExists(source)) {
      return _detectFromExtension(_extensionForPath(source));
    }
    return _detectFromPayload(source, encoding: encoding);
  }
  if (source is List<int> || source is Uint8List) {
    return _detectFromPayload(source, encoding: encoding);
  }
  if (source is Stream<List<int>>) {
    // Cannot inspect streams without consuming; return null.
    return null;
  }
  return null;
}

const Map<String, ActivityFileFormat> _formatByExtension = {
  '.gpx': ActivityFileFormat.gpx,
  '.tcx': ActivityFileFormat.tcx,
  '.fit': ActivityFileFormat.fit,
  '.csv': ActivityFileFormat.csv,
  '.geojson': ActivityFileFormat.geojson,
  '.json': ActivityFileFormat.geojson,
};

ActivityFileFormat? _detectFromExtension(String? ext) =>
    _formatByExtension[ext];

ActivityFileFormat? _detectFromPayload(
  Object payload, {
  required Encoding encoding,
}) {
  if (payload is String) {
    final sniffed = _sniffTextForDetection(payload);
    return _detectFromText(sniffed.text, allowPartial: sniffed.truncated);
  }
  final sniffed = _sniffBytesForDetection(payload);
  final bytes = sniffed.bytes;
  final bomDecoder = _decoderForBom(bytes);
  if (bomDecoder != null) {
    // A text byte-order mark rules out FIT, whose first byte is its header
    // size (12 or 14): what the text does not reveal stays undetected.
    return _detectFromText(bomDecoder(bytes), allowPartial: sniffed.truncated);
  }
  if (_looksBinary(bytes)) {
    return ActivityFileFormat.fit;
  }
  try {
    return _detectFromText(
      encoding.decode(bytes),
      allowPartial: sniffed.truncated,
    );
  } on FormatException {
    final fallback = utf8.decode(bytes, allowMalformed: true);
    return _detectFromText(fallback, allowPartial: sniffed.truncated);
  }
}

String? _extensionForPath(String path) {
  final normalized = path.trim();
  final dot = normalized.lastIndexOf('.');
  if (dot < 0 || dot == normalized.length - 1) {
    return null;
  }
  return normalized.substring(dot).toLowerCase();
}

bool _looksBinary(Uint8List bytes) {
  var controlCount = 0;
  for (final byte in bytes) {
    if (byte == 0) {
      return true;
    }
    if (byte < 9 && byte != 0) {
      controlCount++;
    }
    if (controlCount > 4) {
      return true;
    }
  }
  return false;
}

bool _looksBase64(String text, {bool allowPartial = false}) {
  final trimmed = text.replaceAll(RegExp(r'\s+'), '');
  if (trimmed.isEmpty) {
    return false;
  }
  if (!allowPartial && trimmed.length % 4 != 0) {
    return false;
  }
  final matchesAlphabet = RegExp(r'^[A-Za-z0-9+/=]+$').hasMatch(trimmed);
  if (!matchesAlphabet) {
    return false;
  }
  if (allowPartial) {
    return trimmed.length >= 8;
  }
  return true;
}

ActivityFileFormat? _detectFromText(String text, {bool allowPartial = false}) {
  final trimmed = text.trimLeft();
  if (trimmed.isEmpty) {
    return null;
  }
  if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
    final lower = trimmed.toLowerCase();
    if (lower.contains('"type"') &&
        (lower.contains('"featurecollection"') ||
            lower.contains('"feature"') ||
            lower.contains('"linestring"') ||
            lower.contains('"point"') ||
            lower.contains('"multilinestring"'))) {
      return ActivityFileFormat.geojson;
    }
  }
  if (trimmed.startsWith('<')) {
    final lower = trimmed.toLowerCase();
    if (lower.contains('<gpx')) {
      return ActivityFileFormat.gpx;
    }
    if (lower.contains('trainingcenterdatabase') || lower.contains('<tcx')) {
      return ActivityFileFormat.tcx;
    }
  }
  if (_looksCsv(trimmed, allowPartial: allowPartial)) {
    return ActivityFileFormat.csv;
  }
  if (_looksBase64(trimmed, allowPartial: allowPartial)) {
    return ActivityFileFormat.fit;
  }
  return null;
}

bool _looksCsv(String text, {bool allowPartial = false}) {
  final lines = text
      .split(RegExp(r'\r?\n'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .take(3)
      .toList(growable: false);
  if (lines.isEmpty) {
    return false;
  }
  final header = lines.first.toLowerCase();
  if (!(header.contains('timestamp') &&
      header.contains('latitude') &&
      header.contains('longitude'))) {
    return false;
  }
  if (allowPartial) {
    return header.contains(',');
  }
  if (lines.length < 2) {
    return false;
  }
  return lines.first.contains(',') && lines[1].contains(',');
}

({String text, bool truncated}) _sniffTextForDetection(
  String text, {
  int maxChars = _maxFormatDetectBytes,
}) {
  if (text.length <= maxChars) {
    return (text: text, truncated: false);
  }
  return (text: text.substring(0, maxChars), truncated: true);
}

({Uint8List bytes, bool truncated}) _sniffBytesForDetection(
  Object payload, {
  int maxBytes = _maxFormatDetectBytes,
}) {
  if (payload is Uint8List) {
    if (payload.length <= maxBytes) {
      return (bytes: payload, truncated: false);
    }
    return (
      bytes: Uint8List.sublistView(payload, 0, maxBytes),
      truncated: true,
    );
  }
  final list = payload as List<int>;
  if (list.length <= maxBytes) {
    return (bytes: Uint8List.fromList(list), truncated: false);
  }
  return (
    bytes: Uint8List.fromList(list.take(maxBytes).toList()),
    truncated: true,
  );
}

String Function(Uint8List bytes)? _decoderForBom(Uint8List bytes) {
  // The four-byte BOMs come first: UTF-32LE starts FF FE 00 00, whose first
  // two bytes are also the UTF-16LE BOM, so a two-byte test would claim it.
  if (bytes.length >= 4) {
    final b0 = bytes[0];
    final b1 = bytes[1];
    final b2 = bytes[2];
    final b3 = bytes[3];
    if (b0 == 0x00 && b1 == 0x00 && b2 == 0xFE && b3 == 0xFF) {
      return (data) => _decodeUtf32(data, Endian.big);
    }
    if (b0 == 0xFF && b1 == 0xFE && b2 == 0x00 && b3 == 0x00) {
      return (data) => _decodeUtf32(data, Endian.little);
    }
  }
  if (bytes.length >= 2) {
    final first = bytes[0];
    final second = bytes[1];
    if (first == 0xFF && second == 0xFE) {
      return (data) => _decodeUtf16(data, Endian.little);
    }
    if (first == 0xFE && second == 0xFF) {
      return (data) => _decodeUtf16(data, Endian.big);
    }
  }
  return null;
}

String _decodeUtf32(Uint8List bytes, Endian endian) {
  if (bytes.length < 4) {
    return '';
  }
  final buffer = StringBuffer();
  final view = ByteData.sublistView(bytes);
  final usableLength = bytes.length - (bytes.length % 4);
  for (var offset = 4; offset < usableLength; offset += 4) {
    final codePoint = view.getUint32(offset, endian);
    if (codePoint == 0) {
      continue;
    }
    // A value past the last Unicode code point is not text; the replacement
    // character keeps decoding total and leaves the parser to report it.
    buffer.writeCharCode(codePoint > 0x10FFFF ? 0xFFFD : codePoint);
  }
  return buffer.toString();
}

String _decodeUtf16(Uint8List bytes, Endian endian) {
  if (bytes.length < 2) {
    return '';
  }
  final view = ByteData.sublistView(bytes);
  final usableLength = bytes.length - (bytes.length % 2);
  final codeUnits = <int>[];
  for (var offset = 2; offset < usableLength; offset += 2) {
    final value = view.getUint16(offset, endian);
    if (value == 0) {
      continue;
    }
    codeUnits.add(value);
  }
  final buffer = StringBuffer();
  for (var i = 0; i < codeUnits.length; i++) {
    final unit = codeUnits[i];
    if (_isHighSurrogate(unit) && i + 1 < codeUnits.length) {
      final next = codeUnits[i + 1];
      if (_isLowSurrogate(next)) {
        final composed = 0x10000 + ((unit - 0xD800) << 10) + (next - 0xDC00);
        buffer.writeCharCode(composed);
        i++;
        continue;
      }
    }
    buffer.writeCharCode(unit);
  }
  return buffer.toString();
}

bool _isHighSurrogate(int value) => value >= 0xD800 && value <= 0xDBFF;
bool _isLowSurrogate(int value) => value >= 0xDC00 && value <= 0xDFFF;

ActivityParseResult _parseBytesWithBom(
  Uint8List bytes,
  ActivityFileFormat format,
  Encoding encoding,
) {
  if (format != ActivityFileFormat.fit) {
    final bomDecoder = _decoderForBom(bytes);
    if (bomDecoder != null) {
      final decoded = bomDecoder(bytes);
      return ParserRouter.parse(decoded, format);
    }
  }
  return ParserRouter.parseBytes(bytes, format, encoding: encoding);
}

bool _shouldFailFitIntegrity(
  ActivityFileFormat format,
  Iterable<ParseDiagnostic> diagnostics,
  bool strict,
) =>
    strict &&
    format == ActivityFileFormat.fit &&
    diagnostics.any(
      (d) =>
          d.severity == ParseSeverity.error &&
          (d.code.startsWith('fit.header') || d.code.startsWith('fit.trailer')),
    );

bool _resolveStrictFitHandling({
  required bool strictFitIntegrity,
  // ignore: deprecated_member_use_from_same_package
  required FitCorruptionHandling fitCorruptionHandling,
}) =>
    // ignore: deprecated_member_use_from_same_package
    strictFitIntegrity || fitCorruptionHandling == FitCorruptionHandling.strict;

_FitIntegrityException _fitIntegrityFailure(
  Iterable<ParseDiagnostic> diagnostics,
) {
  final diagnosticInfo = diagnostics.isEmpty
      ? ''
      : '\nDiagnostics: ${diagnostics.map((d) => "${d.code} (${d.severity.name})").join(", ")}\n';
  return _FitIntegrityException(
    'FIT integrity check failed. The file may be corrupted or incomplete.$diagnosticInfo'
    '\n'
    'Troubleshooting steps:\n'
    '  1. Verify the file is complete (not truncated during transfer)\n'
    '  2. Check that header/trailer CRCs are valid using FIT tools\n'
    '  3. Try loading with strictFitIntegrity: false to recover partial data\n'
    '  4. If the file was downloaded/transferred, retry the transfer\n'
    '\n'
    'If you need to proceed despite errors, use strictFitIntegrity: false.',
  );
}

class _ResolvedSource {
  _ResolvedSource({
    required this.payload,
    required this.description,
    this.fileExtension,
    this.detectionBytes,
    this.release,
  });

  final Object payload;
  final String description;
  final String? fileExtension;
  final Uint8List? detectionBytes;

  /// Cancels a stream source that will not be read further.
  final Future<void> Function()? release;
}

/// A payload larger than the caller's limit. A subtype so the import path can
/// tell it from a parser's [FormatException], which becomes a diagnostic.
class _PayloadLimitException extends FormatException {
  const _PayloadLimitException(super.message);
}

/// The one failure [ActivityFiles.import] still throws: the caller asked
/// for it with `strictFitIntegrity`.
class _FitIntegrityException extends FormatException {
  const _FitIntegrityException(super.message);
}

/// A source `import` cannot read, turned into an error diagnostic at the
/// import boundary instead of an exception.
class _ImportFailure implements Exception {
  const _ImportFailure({
    required this.code,
    required this.message,
    required this.description,
    this.format,
  });

  _ImportFailure.undetected(String description, {bool inline = false})
    : this(
        code: 'parser.format_undetected',
        description: description,
        message:
            'The format of $description could not be detected: it has no '
            'known extension (.gpx, .tcx, .fit, .csv, .geojson) and its '
            'content is not GPX, TCX, FIT, CSV or GeoJSON. Pass `format` if '
            'you know it.'
            '${inline ? ' A String is read as content; pass a File for a path.' : ''}',
      );

  _ImportFailure.unreadable(
    String path,
    Object error, {
    ActivityFileFormat? format,
  }) : this(
         code: 'import.source.unreadable',
         description: path,
         format: format,
         message: 'Could not read $path: $error',
       );

  final String code;
  final String message;
  final String description;
  final ActivityFileFormat? format;
}

/// A short description of [source] for a failure result.
String _describeSource(Object source) =>
    file_system.platformFilePath(source) ??
    switch (source) {
      Stream<List<int>>() => 'stream',
      List<int>() => 'bytes',
      String() => 'inline',
      _ => source.runtimeType.toString(),
    };

/// The format a file's extension names, when [source] is a file.
ActivityFileFormat? _formatFromSourcePath(Object source) {
  final path = file_system.platformFilePath(source);
  return path == null ? null : _detectFromExtension(_extensionForPath(path));
}

/// A lower bound of [payload]'s size in bytes; a string counts one byte per
/// code unit, which no encoding undercuts.
int _payloadSizeAtLeast(Object payload) => switch (payload) {
  List<int> bytes => bytes.length,
  String text => text.length,
  _ => 0,
};

/// The result `import` returns for a source it could not read: an empty
/// activity and one error.
ActivityImportResult _failedImport({
  required String code,
  required String message,
  required String description,
  required ActivityFileFormat? format,
  String? suggestedFix,
}) => ActivityImportResult._(
  activity: RawActivity(),
  diagnostics: [
    ParseDiagnostic(
      severity: ParseSeverity.error,
      code: code,
      message: message,
      suggestedFix: suggestedFix,
      priority: 0,
    ),
  ],
  format: format,
  sourceDescription: description,
  payload: Uint8List(0),
);

/// An error the caller's stream reported. Wrapped so that `import` tells it
/// apart from an [Error] raised inside the library.
class _SourceStreamError implements Exception {
  _SourceStreamError(this.error);

  final Object error;

  @override
  String toString() => '$error';
}

Stream<List<int>> _markSourceErrors(Stream<List<int>> source) =>
    source.handleError(
      (Object error, StackTrace stackTrace) => Error.throwWithStackTrace(
        error is _SourceStreamError ? error : _SourceStreamError(error),
        stackTrace,
      ),
    );

class _ReplayableStreamPayload extends Stream<List<int>> {
  _ReplayableStreamPayload(Stream<List<int>> source, {this.bufferLimit})
    : _source = source {
    // Failures reach callers through materialize() or the listener's
    // onError; without this an error that nobody awaits here would also
    // surface as an unhandled async error.
    _completed.future.ignore();
  }

  final Stream<List<int>> _source;
  final BytesBuilder _buffer = BytesBuilder(copy: false);
  final Completer<void> _completed = Completer<void>();
  final int? bufferLimit;
  Uint8List? _bytes;
  int _bufferedBytes = 0;
  bool _listened = false;
  Object? _error;
  StackTrace? _errorStack;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    if (_listened) {
      throw StateError('Stream payloads can only be listened to once.');
    }
    _listened = true;
    return _source.listen(
      (chunk) {
        if (_completed.isCompleted) {
          return;
        }
        try {
          if (chunk.isNotEmpty) {
            _addChunk(chunk, limit: bufferLimit);
          }
          onData?.call(chunk);
        } catch (error, stackTrace) {
          _finalize(error: error, stackTrace: stackTrace);
          if (onError == null) {
            Zone.current.handleUncaughtError(error, stackTrace);
          } else if (onError is void Function(Object, StackTrace)) {
            onError(error, stackTrace);
          } else {
            (onError as void Function(Object))(error);
          }
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        _finalize(error: error, stackTrace: stackTrace);
        if (onError == null) {
          Zone.current.handleUncaughtError(error, stackTrace);
        } else if (onError is void Function(Object, StackTrace)) {
          onError(error, stackTrace);
        } else {
          (onError as void Function(Object))(error);
        }
      },
      onDone: () {
        _finalize();
        onDone?.call();
      },
      cancelOnError: cancelOnError,
    );
  }

  Future<Uint8List> materialize({int? maxBytes}) async {
    if (!_listened) {
      _listened = true;
      try {
        await for (final chunk in _source) {
          _addChunk(chunk, limit: maxBytes);
        }
        _finalize();
      } catch (error, stackTrace) {
        _finalize(error: error, stackTrace: stackTrace);
        Error.throwWithStackTrace(error, stackTrace);
      }
    } else if (!_completed.isCompleted) {
      await _completed.future;
    }
    if (_error != null) {
      Error.throwWithStackTrace(_error!, _errorStack ?? StackTrace.current);
    }
    final bytes = _bytes ?? _buffer.takeBytes();
    if (maxBytes != null && bytes.length > maxBytes) {
      throw _PayloadLimitException(
        'Stream payload exceeds $maxBytes bytes. Hint: raise `maxPayloadBytes` on `import`/`convert`, or pass `null` to disable the limit.',
      );
    }
    return bytes;
  }

  void _addChunk(List<int> chunk, {int? limit}) {
    final threshold = limit ?? bufferLimit;
    if (threshold != null && _bufferedBytes + chunk.length > threshold) {
      throw _PayloadLimitException(
        'Stream payload exceeds $threshold bytes. Hint: raise `maxPayloadBytes` on `import`/`convert`, or pass `null` to disable the limit.',
      );
    }
    _buffer.add(chunk);
    _bufferedBytes += chunk.length;
  }

  void _finalize({Object? error, StackTrace? stackTrace}) {
    if (_completed.isCompleted) {
      return;
    }
    _bytes ??= _buffer.takeBytes();
    if (error != null) {
      _error = error;
      _errorStack = stackTrace;
      _completed.completeError(error, stackTrace);
    } else {
      _completed.complete();
    }
  }
}

void _enforcePayloadLimit(
  Object payload, {
  required Encoding encoding,
  required int limit,
}) {
  int sizeBytes;
  if (payload is Uint8List) {
    sizeBytes = payload.length;
  } else if (payload is List<int>) {
    sizeBytes = payload.length;
  } else if (payload is String) {
    sizeBytes = encoding.encode(payload).length;
  } else {
    return;
  }
  if (sizeBytes > limit) throw _payloadTooLarge(limit);
}

_PayloadLimitException _payloadTooLarge(int limit) => _PayloadLimitException(
  'Payload exceeds $limit bytes. Hint: raise `maxPayloadBytes` on `import`/`convert`, or pass `null` to disable the limit if you fully trust the input size.',
);
