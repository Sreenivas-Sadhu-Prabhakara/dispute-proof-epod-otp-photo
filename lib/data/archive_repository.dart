import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../domain/archive.dart';
import '../domain/delivery.dart';

/// Where the archive and its photos live.
///
/// There is no server and no sync. Nothing here opens a socket.
abstract class ArchiveRepository {
  /// Whether anything written survives the app closing.
  bool get isPersistent;

  /// Opens the stored archive. A note comes back with it when the stored file
  /// could not be read and was moved aside instead of overwritten.
  (Archive, String?) load();

  Future<bool> save(Archive archive);

  /// Keeps photo bytes under [fileName]. Returns false if it could not.
  Future<bool> storePhoto(String fileName, Uint8List bytes);

  Future<Uint8List?> readPhoto(String fileName);

  /// A path another app can be handed, or null if photos are not on disk.
  String? photoPath(String fileName);

  /// SHA-256 of each named photo as it is now; null for a missing file.
  Future<Map<String, String?>> hashPhotos(Iterable<String> fileNames);

  /// Writes a file to share (POD document, CSV) and returns its path, or
  /// null if there is nowhere to write it.
  Future<String?> writeShareFile(String fileName, String content);

  Future<void> clear();
}

/// The real one: `archive.json` and a `photos/` folder in the app's own
/// documents directory.
class FileArchiveRepository implements ArchiveRepository {
  FileArchiveRepository(this.root);

  final Directory root;

  File get _archiveFile => File('${root.path}/archive.json');
  Directory get _photos => Directory('${root.path}/photos');
  Directory get _outbox => Directory('${root.path}/outbox');

  @override
  bool get isPersistent => true;

  @override
  (Archive, String?) load() {
    final f = _archiveFile;
    if (!f.existsSync()) return (Archive.empty, null);
    try {
      return (Archive.fromJson(jsonDecode(f.readAsStringSync())), null);
    } on FormatException {
      // Never overwrite evidence we could not read: move it aside first.
      final aside =
          '${root.path}/archive.unreadable-${DateTime.now().millisecondsSinceEpoch}.json';
      f.renameSync(aside);
      return (
        Archive.empty,
        'The stored archive could not be read and was kept as $aside.',
      );
    }
  }

  @override
  Future<bool> save(Archive archive) async {
    try {
      await root.create(recursive: true);
      final tmp = File('${_archiveFile.path}.tmp');
      await tmp.writeAsString(jsonEncode(archive.toJson()), flush: true);
      await tmp.rename(_archiveFile.path);
      return true;
    } on FileSystemException {
      return false;
    }
  }

  @override
  Future<bool> storePhoto(String fileName, Uint8List bytes) async {
    try {
      await _photos.create(recursive: true);
      await File('${_photos.path}/$fileName').writeAsBytes(bytes, flush: true);
      return true;
    } on FileSystemException {
      return false;
    }
  }

  @override
  Future<Uint8List?> readPhoto(String fileName) async {
    final f = File('${_photos.path}/$fileName');
    try {
      return await f.readAsBytes();
    } on FileSystemException {
      return null;
    }
  }

  @override
  String? photoPath(String fileName) {
    final f = File('${_photos.path}/$fileName');
    return f.existsSync() ? f.path : null;
  }

  @override
  Future<Map<String, String?>> hashPhotos(Iterable<String> fileNames) async {
    final out = <String, String?>{};
    for (final n in fileNames) {
      final bytes = await readPhoto(n);
      out[n] = bytes == null ? null : sha256Hex(bytes);
    }
    return out;
  }

  @override
  Future<String?> writeShareFile(String fileName, String content) async {
    try {
      await _outbox.create(recursive: true);
      final f = File('${_outbox.path}/$fileName');
      await f.writeAsString(content, flush: true);
      return f.path;
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<void> clear() async {
    if (await root.exists()) await root.delete(recursive: true);
  }
}

/// Held in memory only: for a phone that would not give the app storage, and
/// for tests. The app still works, but says nothing will be kept.
class MemoryArchiveRepository implements ArchiveRepository {
  Archive _archive = Archive.empty;
  final Map<String, Uint8List> photos = {};
  final Map<String, String> shared = {};

  @override
  bool get isPersistent => false;

  @override
  (Archive, String?) load() => (_archive, null);

  @override
  Future<bool> save(Archive archive) async {
    _archive = archive;
    return false;
  }

  @override
  Future<bool> storePhoto(String fileName, Uint8List bytes) async {
    photos[fileName] = bytes;
    return true;
  }

  @override
  Future<Uint8List?> readPhoto(String fileName) async => photos[fileName];

  @override
  String? photoPath(String fileName) => null;

  @override
  Future<Map<String, String?>> hashPhotos(Iterable<String> fileNames) async => {
    for (final n in fileNames)
      n: photos[n] == null ? null : sha256Hex(photos[n]!),
  };

  @override
  Future<String?> writeShareFile(String fileName, String content) async {
    shared[fileName] = content;
    return null;
  }

  @override
  Future<void> clear() async {
    _archive = Archive.empty;
    photos.clear();
  }
}
