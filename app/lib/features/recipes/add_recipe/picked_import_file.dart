import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// The file a file-import screen (audio, PDF, spreadsheet, video) holds
/// between "chosen" and "sent".
///
/// Before file_picker 13 the screens kept the picker's own `PlatformFile`
/// and built one by hand for a file that arrived through the share sheet
/// (`PlatformFile(name:, path:, size:)`). 13.0 made `PlatformFile` an
/// abstract read-only handle: no public constructor, `size`/`bytes` gone,
/// `lengthSync()`/`length()`/`readAsBytes()` instead. This is the shape
/// the screens actually need, built from either source.
///
/// Bytes are never read before the caller has checked [size] against its
/// limit — the old `withData: true` loaded them at pick time, limit or not.
class PickedImportFile {
  const PickedImportFile({
    required this.name,
    required this.size,
    this.path,
    PlatformFile? source,
  }) : _source = source;

  /// File name with extension, as shown in the UI and sent as `fileName`.
  final String name;

  /// Size in bytes, from the picker (`lengthSync()`, else `length()`) or
  /// `File.stat()` for a shared path. 0 only when the platform reported
  /// nothing — the limit checks then pass, as they did before.
  final int size;

  /// Local path when the platform gave one (always on iOS/Android, where
  /// the picker copies into the app's cache; null on web). The video
  /// screen streams the upload from here.
  final String? path;

  final PlatformFile? _source;

  /// Lower-case extension without the dot, or null when the name has none.
  String? get extension {
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return null;
    return name.substring(dot + 1).toLowerCase();
  }

  /// From a picker result. Reads only metadata.
  static Future<PickedImportFile> fromPicker(PlatformFile file) async {
    final size = file.lengthSync() ?? await file.length() ?? 0;
    return PickedImportFile(
      name: file.name,
      size: size,
      path: file.path,
      source: file,
    );
  }

  /// From a path handed over by the share sheet / receiving flow.
  static Future<PickedImportFile> fromPath(String path) async {
    final stat = await File(path).stat();
    return PickedImportFile(
      name: path.split(Platform.pathSeparator).last,
      size: stat.size,
      path: path,
    );
  }

  /// The whole file. From the picker's handle when there is one (this is
  /// what works on web, where [path] is null), otherwise from [path].
  Future<Uint8List> readBytes() async {
    final source = _source;
    if (source != null) return source.readAsBytes();
    final p = path;
    if (p == null) {
      throw StateError('PickedImportFile "$name" has neither a source nor a path');
    }
    return File(p).readAsBytes();
  }
}
