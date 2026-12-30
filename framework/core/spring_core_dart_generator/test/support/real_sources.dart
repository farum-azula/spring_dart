import 'dart:io';
import 'dart:isolate';

import 'package:build/build.dart';
import 'package:build_test/build_test.dart';
import 'package:package_config/package_config.dart';

/// Writes the sources of [sources] that are not in [rootPackage] over those
/// of the real packages [readerWriter] has (`packageSources`), and returns the
/// sources of [rootPackage] only: the ones to build.
///
/// A package that has a source in the `testBuilder` call is built too, and
/// build_runner refuses to build over a generated file that is already there
/// (the real starters keep the binding of their typed properties in
/// `lib/spring_gen/`). Written to the reader/writer, the fake sources of a
/// starter replace the real ones for reading only.
Map<String, Object> replaceSources(
  TestReaderWriter readerWriter,
  Map<String, Object> sources, {
  String rootPackage = 'pkg',
}) {
  final own = <String, Object>{};
  sources.forEach((key, contents) {
    final id = AssetId.parse(key);
    if (id.package == rootPackage) {
      own[key] = contents;
    } else if (contents is String) {
      readerWriter.testing.writeString(id, contents);
    } else if (contents is List<int>) {
      readerWriter.testing.writeBytes(id, contents);
    }
  });
  return own;
}

/// Writes the `pubspec.yaml` of every real package (the isolate's) into
/// [readerWriter], as a build reads them: the generator then knows which
/// packages the application reaches, instead of taking every package of
/// the package config (what it does when a pubspec cannot be read).
///
/// Call it before [replaceSources], whose sources may replace one.
Future<void> loadRealPubspecs(TestReaderWriter readerWriter) async {
  final pubspecs = await _realPubspecs;
  pubspecs.forEach(readerWriter.testing.writeString);
}

final Future<Map<AssetId, String>> _realPubspecs = () async {
  final config = await loadPackageConfigUri((await Isolate.packageConfig)!);
  return {
    for (final package in config.packages)
      if (File.fromUri(package.root.resolve('pubspec.yaml')) case final file
          when file.existsSync())
        AssetId(package.name, 'pubspec.yaml'): file.readAsStringSync(),
  };
}();
