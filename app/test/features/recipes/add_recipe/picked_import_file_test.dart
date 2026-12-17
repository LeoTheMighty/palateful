import 'dart:io';
import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palateful/features/recipes/add_recipe/picked_import_file.dart';

/// deps1: file_picker 13 made `PlatformFile` an abstract read-only handle, so
/// the four file-import screens hold a [PickedImportFile] instead. These pin
/// the two ways one is built and the one way its bytes are read.
void main() {
  group('PickedImportFile.fromPath (share-sheet hand-off)', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('pif'));
    tearDown(() async => dir.delete(recursive: true));

    test('takes name and size from the file on disk, keeps the path', () async {
      final file = File('${dir.path}${Platform.pathSeparator}menu.PDF');
      await file.writeAsBytes(List.filled(1234, 7));

      final picked = await PickedImportFile.fromPath(file.path);

      expect(picked.name, 'menu.PDF');
      expect(picked.size, 1234);
      expect(picked.path, file.path);
      expect(picked.extension, 'pdf');
      expect((await picked.readBytes()).length, 1234);
    });
  });

  group('PickedImportFile.fromPicker', () {
    test('uses lengthSync when the platform reported a length and reads '
        'bytes through the picker handle, not the path', () async {
      final fake = _FakePlatformFile(
        name: 'notes.csv',
        syncLength: 42,
        bytes: Uint8List.fromList([1, 2, 3]),
      );

      final picked = await PickedImportFile.fromPicker(fake);

      expect(picked.name, 'notes.csv');
      expect(picked.size, 42);
      expect(picked.extension, 'csv');
      expect(fake.lengthCalls, 0, reason: 'no I/O when lengthSync answers');
      expect(await picked.readBytes(), [1, 2, 3]);
      expect(fake.readAsBytesCalls, 1);
    });

    test('falls back to length() and then to 0, and reads no bytes until asked',
        () async {
      final fake = _FakePlatformFile(name: 'clip.m4a', asyncLength: 99);
      final picked = await PickedImportFile.fromPicker(fake);
      expect(picked.size, 99);
      expect(fake.readAsBytesCalls, 0);

      final unknown = _FakePlatformFile(name: 'x.bin');
      expect((await PickedImportFile.fromPicker(unknown)).size, 0);
    });
  });

  test('extension is null without a dot and lower-cased with one', () {
    expect(const PickedImportFile(name: 'README', size: 1).extension, isNull);
    expect(const PickedImportFile(name: 'a.XLSX', size: 1).extension, 'xlsx');
    expect(const PickedImportFile(name: 'trailing.', size: 1).extension, isNull);
  });

  test('readBytes with neither a handle nor a path fails loudly', () {
    expect(
      const PickedImportFile(name: 'ghost', size: 0).readBytes(),
      throwsStateError,
    );
  });
}

/// `PlatformFile` is `abstract base`: it can be extended (here) but not
/// implemented, which is why this is a subclass and not a Mockito mock.
final class _FakePlatformFile extends PlatformFile {
  _FakePlatformFile({
    required this.name,
    this.syncLength,
    this.asyncLength,
    Uint8List? bytes,
  }) : _bytes = bytes ?? Uint8List(0);

  @override
  final String name;
  final int? syncLength;
  final int? asyncLength;
  final Uint8List _bytes;
  int lengthCalls = 0;
  int readAsBytesCalls = 0;

  @override
  Uri get uri => Uri.parse('content://fake/$name');

  @override
  XFile get xFile => XFile.fromData(_bytes, name: name);

  @override
  int? lengthSync() => syncLength;

  @override
  Future<int?> length() async {
    lengthCalls++;
    return asyncLength;
  }

  @override
  Future<Uint8List> readAsBytes() async {
    readAsBytesCalls++;
    return _bytes;
  }

  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(_bytes);
}
