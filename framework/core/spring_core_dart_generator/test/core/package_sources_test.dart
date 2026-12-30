// The sources and the analysis the builds of a test file share
// (test/support/package_sources.dart): what one build has changed must be
// neither missing in the next nor left over from it.
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:build/build.dart';
import 'package:build_test/build_test.dart';
import 'package:test/test.dart';

import '../support/package_sources.dart';

Future<List<String>> _errorsOf(Map<String, String> sources) =>
    resolvePackageSources<List<String>>(
      {for (final MapEntry(:key, :value) in sources.entries) 'pkg|$key': value},
      (resolver) async {
        final library = await resolver.libraryFor(
          AssetId('pkg', 'lib/main.dart'),
        );
        final result = await library.session.getErrors('/pkg/lib/main.dart');
        return [
          if (result case ErrorsResult(:final diagnostics))
            for (final diagnostic in diagnostics)
              if (diagnostic.severity == Severity.error) diagnostic.message,
        ];
      },
      resolverFor: 'pkg|lib/main.dart',
    );

/// Copies the initializer of `value` in `lib/main.dart`, resolved.
class _CopyValue implements Builder {
  @override
  final buildExtensions = const {
    '.dart': ['.copy'],
  };

  @override
  Future<void> build(BuildStep buildStep) async {
    final library = await buildStep.resolver.libraryFor(buildStep.inputId);
    final value = library.getTopLevelVariable('value');
    if (value == null) {
      return;
    }
    final node = await buildStep.resolver.astNodeFor(
      value.firstFragment,
      resolve: true,
    );
    await buildStep.writeAsString(
      buildStep.inputId.changeExtension('.copy'),
      '$node: ${value.type}',
    );
  }
}

Future<String> _copyOf(Map<String, String> sources) async {
  final readerWriter = await packageSources();
  await testBuilder(
    _CopyValue(),
    {for (final MapEntry(:key, :value) in sources.entries) 'pkg|$key': value},
    rootPackage: 'pkg',
    readerWriter: readerWriter,
    resolvers: packageResolvers(),
    flattenOutput: true,
  );
  return readerWriter.testing.readString(AssetId('pkg', 'lib/main.copy'));
}

void main() {
  test('a file that changes is analysed again, and so are those that import '
      'it', () async {
    const main = "import 'names.dart';\nfinal int length = name.length;\n";
    expect(
      await _errorsOf({
        'lib/main.dart': main,
        'lib/names.dart': "const name = 'a';\n",
      }),
      isEmpty,
    );
    expect(
      await _errorsOf({
        'lib/main.dart': main,
        'lib/names.dart': 'const name = 1;\n',
      }),
      [contains("'length'")],
    );
  });

  test('a file of the build before is not there in the next', () async {
    const main = "import 'names.dart';\nfinal Object first = name;\n";
    expect(
      await _errorsOf({
        'lib/main.dart': main,
        'lib/names.dart': "const name = 'a';\n",
      }),
      isEmpty,
    );
    expect(
      await _errorsOf({'lib/main.dart': main}),
      contains(contains('names.dart')),
    );
  });

  test('a file that imports another package than before gets it', () async {
    expect(
      await _errorsOf({
        'lib/main.dart':
            "import 'package:spring_core_dart/spring_core_dart.dart';\n"
            'final Object first = Component;\n',
      }),
      isEmpty,
    );
    expect(
      await _errorsOf({
        'lib/main.dart':
            "import 'package:spring_web_dart/spring_web_dart.dart';\n"
            'final Object first = HttpStatus;\n',
      }),
      isEmpty,
    );
  });

  test('a declaration is resolved again when a file it depends on '
      'changes', () async {
    const main = "import 'names.dart';\nfinal value = name;\n";
    expect(
      await _copyOf({
        'lib/main.dart': main,
        'lib/names.dart': "const name = 'a';\n",
      }),
      'value = name: String',
    );
    expect(
      await _copyOf({
        'lib/main.dart': main,
        'lib/names.dart': 'const name = 1;\n',
      }),
      'value = name: int',
    );
  });

  test('a build writes over the files of a package for itself '
      'alone', () async {
    final id = AssetId('spring_core_dart', 'lib/spring_core_dart.dart');
    final changed = await packageSources();
    final original = changed.testing.readString(id);
    changed.testing.writeString(id, '// changed');
    expect(changed.testing.readString(id), '// changed');
    expect(changed.testing.assets.where((asset) => asset == id), hasLength(1));

    final deleted = await packageSources();
    expect(deleted.testing.readString(id), original);
    deleted.testing.delete(id);
    expect(deleted.testing.exists(id), isFalse);
    expect(deleted.testing.assets, isNot(contains(id)));

    expect((await packageSources()).testing.readString(id), original);
  });
}
