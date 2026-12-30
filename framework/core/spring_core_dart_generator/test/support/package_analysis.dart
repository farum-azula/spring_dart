// The analysis of the packages of the workspace, kept from one build in memory
// to the next of a test file.
//
// The analyzer build_test shares between the builds of a file is told at the
// start of each that every file has changed, and parses all of them for
// their imports: three seconds of a build whose own files take a few
// milliseconds.
import 'dart:async';
import 'dart:isolate';

import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/src/clients/build_resolvers/build_resolvers.dart'
    show AnalysisDriverForPackageBuild, AnalysisOptionsBuilder;
import 'package:build/build.dart';
import 'package:build_runner/src/build/build_step_impl.dart';
import 'package:build_runner/src/build/builder_filesystem.dart';
import 'package:build_runner/src/build/library_cycle_graph/asset_deps.dart';
import 'package:build_runner/src/build/library_cycle_graph/asset_deps_loader.dart';
import 'package:build_runner/src/build/library_cycle_graph/library_cycle_graph_loader.dart';
import 'package:build_runner/src/build/library_cycle_graph/phased_asset_deps.dart';
import 'package:build_runner/src/build/library_cycle_graph/phased_value.dart';
import 'package:build_runner/src/build/resolver/analysis_driver.dart';
import 'package:build_runner/src/build/resolver/analysis_driver_filesystem.dart';
import 'package:build_runner/src/build/resolver/build_resolver.dart';
import 'package:build_runner/src/build/resolver/build_step_resolver.dart';
import 'package:build_runner/src/build/resolver/sdk_summary.dart';
import 'package:build_runner/src/build_plan/build_inputs.dart';
import 'package:build_runner/src/internal.dart';
import 'package:build_test/build_test.dart';
import 'package:crypto/crypto.dart';
import 'package:package_config/package_config.dart';
import 'package:pool/pool.dart';

import 'package_sources.dart';

final Map<String, Resolvers> _resolversByVersions = {};

/// The `resolvers:` of a build that reads its files from [packageSources].
/// It keeps what it knows of a file whose text is the same in the next build.
///
/// A build with a [packageConfig] of its own gives it here too: the analyzer
/// takes the language version of each package from it, and that of the SDK
/// for a package without one, so only the builds that agree on them share an
/// analyzer.
Resolvers packageResolvers([PackageConfig? packageConfig]) {
  final versions = [
    for (final package in packageConfig?.packages ?? const <Package>[])
      if (package.languageVersion case final version?)
        '${package.name} $version',
  ]..sort();
  final key = packageConfig == null ? 'isolate' : versions.join(',');
  return _resolversByVersions[key] ??= _KeptResolvers(
    packageConfig,
    _KeptAnalysis(),
  );
}

/// Runs [action] on [sources] (by `package|path`) resolved with the packages
/// of the workspace, from the library [resolverFor]: `resolveSources` with
/// `readAllSourcesFromFilesystem`, on what the builds before it know.
Future<T> resolvePackageSources<T>(
  Map<String, Object> sources,
  FutureOr<T> Function(Resolver resolver) action, {
  required String resolverFor,
  String rootPackage = 'pkg',
  PackageConfig? packageConfig,
}) async {
  final builder = _ActionBuilder(action, AssetId.parse(resolverFor));
  await testBuilder(
    builder,
    sources,
    readerWriter: await packageSources(
      rootPackage: rootPackage,
      flattenOutput: false,
    ),
    resolvers: packageResolvers(packageConfig),
    packageConfig: packageConfig,
  );
  return builder.result();
}

class _ActionBuilder<T> implements Builder {
  _ActionBuilder(this._action, this._input);

  final FutureOr<T> Function(Resolver resolver) _action;
  final AssetId _input;
  T Function() result = () => throw StateError('The library was not built.');

  @override
  final buildExtensions = const {
    '': ['.unused'],
  };

  @override
  Future<void> build(BuildStep buildStep) async {
    if (buildStep.inputId != _input) {
      return;
    }
    try {
      final value = await _action(buildStep.resolver);
      result = () => value;
    } catch (error, stackTrace) {
      result = () => Error.throwWithStackTrace(error, stackTrace);
    }
  }
}

class _KeptResolvers extends ResolversImpl {
  _KeptResolvers(this._packageConfig, this._analysis)
    : super(packageConfig: _packageConfig, analysisDriverModel: _analysis);

  final PackageConfig? _packageConfig;
  final _KeptAnalysis _analysis;
  late final Future<BuildResolver> _resolver = _create();

  // As ResolversImpl.get creates its own, with a resolver that keeps the
  // libraries it resolved.
  Future<BuildResolver> _create() async => _KeptResolver(
    analysisDriver(
      _analysis,
      (AnalysisOptionsBuilder()
            ..contextFeatures = FeatureSet.fromEnableFlags2(
              sdkLanguageVersion: sdkLanguageVersion,
              flags: const [],
            ))
          .build(),
      await defaultSdkSummaryGenerator(),
      _packageConfig ??
          await loadPackageConfigUri((await Isolate.packageConfig)!),
    ),
    Pool(1),
    _analysis,
  );

  @override
  Future<BuildStepResolver> get(BuildStep buildStep) async =>
      BuildStepResolver(await _resolver, buildStep as BuildStepImpl);
}

/// Resolves the bodies of a library once: the analyzer does it again for
/// each declaration asked for. The analyzer replaces the element of a library
/// when one of the files it depends on changes, and with it what is kept.
class _KeptResolver extends BuildResolver {
  _KeptResolver(this._driver, this._pool, AnalysisDriverModel analysis)
    : super(_driver, _pool, analysis);

  final AnalysisDriverForPackageBuild _driver;
  final Pool _pool;
  final Expando<Future<ResolvedLibraryResult>> _resolved = Expando();

  @override
  Future<AstNode?> astNodeFor(Fragment fragment, {bool resolve = false}) async {
    final library = fragment.libraryFragment?.element;
    if (!resolve || library == null) {
      return await super.astNodeFor(fragment, resolve: resolve);
    }
    final result = await (_resolved[library] ??= _pool.withResource(
      () async => await _driver.currentSession.getResolvedLibrary(
        library.firstFragment.source.fullName,
      ) as ResolvedLibraryResult,
    ));
    return fragment is LibraryFragment
        ? result.unitWithPath(fragment.source.fullName)?.unit
        : result.getFragmentDeclaration(fragment)?.node;
  }
}

class _KeptAnalysis extends AnalysisDriverModel {
  final _ChangedFilesystem _filesystem = _ChangedFilesystem();
  final LibraryCycleGraphLoader _graphs = LibraryCycleGraphLoader();
  final Map<Digest, Map<AssetId, PhasedValue<AssetDeps>>> _importsByText = {};

  @override
  AnalysisDriverFilesystem get filesystem => _filesystem;

  @override
  PhasedAssetDeps phasedAssetDeps() => _graphs.phasedAssetDeps();

  @override
  void endBuildAndUnlock() {
    _graphs.clear();
    super.endBuildAndUnlock();
  }

  // AnalysisDriverModel.updateDriver, except for the loader of the imports.
  @override
  Future<void> updateDriver({
    required Future<void> Function(
      Future<void> Function(AnalysisDriverForPackageBuild),
    )
    withDriver,
    required BuildStepImpl buildStep,
    required AssetId entrypoint,
    required bool transitive,
  }) async {
    if (transitive) {
      buildStep.inputTracker.addResolverEntrypoint(entrypoint);
      await _graphs.libraryCycleGraphOf(
        _KeptImportsLoader(
          buildStep.buildFilesystem,
          buildStep.phase,
          _importsByText,
        ),
        entrypoint,
      );
    } else {
      buildStep.inputTracker.add(entrypoint);
      await buildStep.canRead(entrypoint, track: false);
    }
    await withDriver((driver) async {
      _filesystem.phase = buildStep.phase;
      final changed = _filesystem.changedPaths.toList();
      if (changed.isEmpty) {
        return;
      }
      changed.forEach(driver.changeFile);
      _filesystem.clearChangedPaths();
      await driver.applyPendingFileChanges();
    });
  }
}

/// Loads the imports of a file, parsing the text of a source once.
class _KeptImportsLoader extends AssetDepsLoader {
  _KeptImportsLoader(this._filesystem, int phase, this._importsByText)
    : super(_filesystem, phase);

  final BuilderFilesystem _filesystem;
  final Map<Digest, Map<AssetId, PhasedValue<AssetDeps>>> _importsByText;

  @override
  Future<PhasedValue<AssetDeps>> load(AssetId id) async {
    if (!_filesystem.buildState.isSource(id)) {
      return await super.load(id);
    }
    final content = await _filesystem.contentOf(id);
    final ofText = _importsByText[content.digest] ??= {};
    return ofText[id] ??= await super.load(id);
  }
}

/// The analyzer's view of the files, which reports as changed only those
/// whose text differs from the one the analyzer has read.
class _ChangedFilesystem extends AnalysisDriverFilesystem {
  late BuilderFilesystem _build;
  final Map<String, String?> _reportedTexts = {};

  @override
  void startBuild({
    required BuilderFilesystem builderFilesystem,
    required BuildInputs buildInputs,
  }) {
    _build = builderFilesystem;
    super.startBuild(
      builderFilesystem: builderFilesystem,
      buildInputs: buildInputs,
    );
  }

  String? _textOf(String path) => exists(path) ? get(path).contentHash : null;

  bool _isChanged(String path) =>
      !_isUnread(path) &&
      (!_reportedTexts.containsKey(path) ||
          _reportedTexts[path] != _textOf(path));

  // A source this build has not read yet: it is reported when it is read.
  bool _isUnread(String path) =>
      !exists(path) && _build.buildState.isSource(_idOf(path));

  static AssetId _idOf(String path) {
    final slash = path.indexOf('/', 1);
    return AssetId(path.substring(1, slash), path.substring(slash + 1));
  }

  @override
  Iterable<String> get changedPaths => super.changedPaths.where(_isChanged);

  @override
  void clearChangedPaths() {
    for (final path in super.changedPaths) {
      if (!_isUnread(path)) {
        _reportedTexts[path] = _textOf(path);
      }
    }
    super.clearChangedPaths();
  }
}
