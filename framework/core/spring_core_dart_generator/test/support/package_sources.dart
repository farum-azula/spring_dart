// The sources a build in memory can import, read from disk once for all the
// builds of a test file.
//
// `TestReaderWriter.testing.loadIsolateSources` reads every package of the
// workspace again for each build, and build_test looks for the files of one
// package by going through those of all: most of the time of a small build.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:build/build.dart';
import 'package:build_runner/src/internal.dart';
import 'package:build_test/build_test.dart';
import 'package:build_test/src/internal_test_reader_writer.dart';
import 'package:glob/glob.dart';

export 'package_analysis.dart';

/// The reader and writer of one build of [rootPackage], which finds the
/// sources of every package of the workspace, as after `loadIsolateSources`.
/// What the build or its test writes, changes or deletes is its own.
Future<TestReaderWriter> packageSources({
  String rootPackage = 'pkg',
  bool flattenOutput = true,
}) async {
  final filesystem = _SourcesFilesystem(await _loadedSources);
  return InternalTestReaderWriter.using(
    assetsRead: {},
    assetsWritten: {},
    assetFinder: _SourcesFinder(filesystem),
    assetPathProvider: InMemoryAssetPathProvider(rootPackage),
    outputRootPackage: rootPackage,
    filesystem: filesystem,
    onCanReadController: StreamController(),
    forceToPackagePathsForTesting: flattenOutput,
  );
}

final Future<_Sources> _loadedSources = _Sources.load();

/// The files of lib/ of every package, by path (`package|lib/file.dart`)
/// and by package. Nothing changes them after they are read.
class _Sources {
  _Sources._(this.contents, this.idsByPackage);

  static Future<_Sources> load() async {
    final reader = await PackageAssetReader.currentIsolate();
    final contents = <String, Uint8List>{};
    final idsByPackage = <String, List<AssetId>>{};
    for (final package in reader.packageConfig.packages) {
      final ids = await reader
          .findAssets(Glob('**'), package: package.name)
          .toList();
      idsByPackage[package.name] = ids;
      for (final id in ids) {
        contents['$id'] = Uint8List.fromList(await reader.readAsBytes(id));
      }
    }
    return _Sources._(contents, idsByPackage);
  }

  final Map<String, Uint8List> contents;
  final Map<String, List<AssetId>> idsByPackage;
}

/// The files of one build: its own over those of [_Sources].
class _SourcesFilesystem extends InMemoryFilesystem {
  _SourcesFilesystem(this._sources);

  final _Sources _sources;
  final Set<String> _deletedSources = {};

  bool _isSource(String path) =>
      _sources.contents.containsKey(path) &&
      !_deletedSources.contains(path) &&
      !super.existsSync(path);

  Iterable<AssetId> idsOf(String package) sync* {
    for (final id in _sources.idsByPackage[package] ?? const <AssetId>[]) {
      if (_isSource('$id')) {
        yield id;
      }
    }
    for (final path in super.filePaths) {
      if (path.startsWith('$package|')) {
        yield AssetId.parse(path);
      }
    }
  }

  @override
  Iterable<String> get filePaths =>
      _sources.contents.keys.where(_isSource).followedBy(super.filePaths);

  @override
  bool existsSync(String path) => super.existsSync(path) || _isSource(path);

  @override
  Uint8List readAsBytesSync(String path) =>
      _isSource(path) ? _sources.contents[path]! : super.readAsBytesSync(path);

  @override
  String readAsStringSync(String path, {Encoding encoding = utf8}) =>
      encoding.decode(readAsBytesSync(path));

  @override
  void deleteSync(String path) {
    super.deleteSync(path);
    _deletedSources.add(path);
  }

  @override
  void deleteDirectorySync(String path) {
    super.deleteDirectorySync(path);
    _deletedSources.addAll(
      _sources.contents.keys.where((source) => source.startsWith('$path/')),
    );
  }
}

/// Finds the files of a package without going through those of the others.
class _SourcesFinder implements AssetFinder {
  _SourcesFinder(this._filesystem);

  final _SourcesFilesystem _filesystem;

  @override
  Stream<AssetId> find(Glob glob, {required String package}) =>
      Stream.fromIterable(
        _filesystem.idsOf(package).where((id) => glob.matches(id.path)),
      );
}
