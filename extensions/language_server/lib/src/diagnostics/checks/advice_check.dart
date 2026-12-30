import 'package:analyzer/dart/ast/ast.dart';
import 'package:dart_spring_language_server/src/dart_index.dart';
import 'package:dart_spring_language_server/src/diagnostics/problem.dart';
import 'package:dart_spring_language_server/src/diagnostics/problem_check.dart';
import 'package:dart_spring_language_server/src/index/class_fields.dart';
import 'package:dart_spring_language_server/src/index/file_facts.dart';
import 'package:dart_spring_language_server/src/project_model.dart';

/// The framework's annotations that are advice: the proxy of the bean runs
/// it around the annotated method (the generator's `AdvicePlacement`s; a
/// test compares the two).
const Set<String> adviceAnnotations = {
  'CacheEvict',
  'CachePut',
  'Cacheable',
  'Caching',
  'ConcurrencyLimit',
  'DenyAll',
  'NotifyListeners',
  'Observed',
  'PermitAll',
  'PostAuthorize',
  'PostFilter',
  'PreAuthorize',
  'PreFilter',
  'Retryable',
  'RolesAllowed',
  'Secured',
  'Transactional',
};

/// The annotations whose advice an `@Aspect` writes with a pointcut.
const _aspectAdvice = {
  'After',
  'AfterReturning',
  'AfterThrowing',
  'Around',
  'Before',
};

/// Advice that would never run, which the build or the start of the
/// application refuses: on a member of a `@Configuration` or an `@Aspect`
/// class, on a static or a private member, on a `final` class without an
/// interface, and on a member of a `final` class none of its interfaces
/// declares. In the build's words.
///
/// The advice is one of [adviceAnnotations], or an annotation of the
/// project that an aspect of the same package names with
/// `@annotation(...)`. What the source alone does not tell stays unreported:
/// a class with a supertype outside the project, a pointcut of another form.
///
/// ```dart
/// @Service()
/// final class Orders implements OrdersApi {
///   @Transactional() // OrdersApi does not declare save: reported.
///   void save() {}
/// }
/// ```
final class AdviceCheck implements ProblemCheck {
  /// The check over [model].
  AdviceCheck(this.model);

  /// What the workspace knows.
  final ProjectModel model;

  ({int generation, Map<String, Set<String>> byPackage}) _advised = (
    generation: -1,
    byPackage: const {},
  );

  @override
  void check(DartFileFacts facts, List<Problem> problems) {
    for (final info in facts.file.classes) {
      if (!model.classes.isBeanClass(info.declaration)) {
        continue;
      }
      final own = _frameworkAdvice;
      final unproxied = _unproxiedKind(info);
      final closed = _isClosed(info.declaration);
      final advice = unproxied == null
          ? {...own, ..._projectAdvice(info.path)}
          : own;
      void report(Annotation annotation, String message) => problems.add(
        Problem(
          model.locations.rangeOf(
            facts.file,
            annotation.offset,
            annotation.end,
          ),
          message,
          error: true,
        ),
      );
      if (unproxied != null || closed && info.supertypes.isEmpty) {
        for (final annotation in _adviceIn(info.annotations, advice)) {
          report(
            annotation,
            unproxied == null
                ? _noProxy(annotation, info.name)
                : '@${annotationName(annotation)} on ${info.name}$unproxied',
          );
        }
      }
      for (final member in info.declaration.body.members) {
        if (_AdvisedMember.of(member) case final advised?) {
          for (final annotation in _adviceIn(member.metadata, advice)) {
            if (_problemOf(annotation, advised, info, unproxied, closed: closed)
                case final message?) {
              report(annotation, message);
            }
          }
        }
      }
    }
  }

  String? _problemOf(
    Annotation annotation,
    _AdvisedMember member,
    ClassInfo info,
    String? unproxied, {
    required bool closed,
  }) {
    final name = '@${annotationName(annotation)}';
    final site = '${info.name}.${member.name}';
    if (unproxied != null) {
      return '$name on $site$unproxied';
    }
    if (member.isStatic || member.name.startsWith('_')) {
      return '$name on $site: a ${member.isStatic ? 'static' : 'private'} '
          "member is not called through the bean's proxy, so the advice would "
          'not run. Make it a public instance method.';
    }
    if (!closed) {
      return null;
    }
    if (info.supertypes.isEmpty) {
      return _noProxy(annotation, site);
    }
    if (_mayDeclare(info, member)) {
      return null;
    }
    return '$name advises ${member.article}$site, but the advice would never '
        'run: the proxy of ${info.name} is only its interfaces, and none of '
        'them declares ${member.name}. Let the proxy be the class (declare '
        '${info.name} without final or sealed, and build without '
        'aop_proxies: interfaces), declare ${member.name} in an interface of '
        '${info.name}, or move the advised work to a bean this one calls.';
  }

  static String _noProxy(Annotation annotation, String site) =>
      '@${annotationName(annotation)} on $site: the bean cannot have a proxy '
      'to run the advice, since its class is final or sealed and implements '
      'no interface. Add an interface with the advised methods and inject '
      'the bean by it, or declare the class without final or sealed.';

  // Whether a supertype of [info] declares [member], or may: one outside the
  // workspace is not read.
  bool _mayDeclare(ClassInfo info, _AdvisedMember member) {
    for (final name in model.classes.supertypesOf(info.name)) {
      if (name == info.name) {
        continue;
      }
      final declarations = model.classes.classesNamed(name);
      if (declarations.isEmpty ||
          declarations.any((type) => member.isDeclaredBy(type.declaration))) {
        return true;
      }
    }
    return false;
  }

  // Why the container does not proxy the bean [info], after the place of the
  // advice; null when it does.
  String? _unproxiedKind(ClassInfo info) {
    bool has(String annotation) => info.annotationNames.any(
      (name) => model.classes.supertypesOf(name).contains(annotation),
    );
    if (has('Configuration')) {
      return ', a @Configuration class: the container does not proxy a '
          'configuration class, so the advice would not run. Move the method '
          'into a @Service and inject that.';
    }
    if (has('Aspect')) {
      return ', a bean the container does not proxy (an @Aspect): the advice '
          'would not run, as in Spring ("not eligible for auto-proxying"). '
          'Move the method into a component of its own.';
    }
    return null;
  }

  static bool _isClosed(ClassDeclaration declaration) =>
      declaration.finalKeyword != null || declaration.sealedKeyword != null;

  static Iterable<Annotation> _adviceIn(
    List<Annotation> annotations,
    Set<String> advice,
  ) => annotations.where(
    (annotation) => advice.contains(annotationName(annotation)),
  );

  // [adviceAnnotations], without those a class of the workspace is called:
  // that one is not the framework's.
  Set<String> get _frameworkAdvice => {
    for (final name in adviceAnnotations)
      if (!model.classes.contains(name)) name,
  };

  // The annotations the aspects of the package of [path] advise.
  Set<String> _projectAdvice(String path) {
    final generation = model.classes.generation;
    if (_advised.generation != generation) {
      _advised = (generation: generation, byPackage: _readAspects());
    }
    return _advised.byPackage[model.packages.packageRootOf(path)] ?? const {};
  }

  Map<String, Set<String>> _readAspects() {
    final named = model.pointcuts.namedPointcuts;
    final advised = <String, Set<String>>{};
    for (final info in model.classes.allClasses) {
      if (!info.annotationNames.contains('Aspect')) {
        continue;
      }
      for (final member in info.declaration.body.members) {
        for (final annotation in member.metadata) {
          if (!_aspectAdvice.contains(annotationName(annotation))) {
            continue;
          }
          final written = stringValue(positionalArgument(annotation))?.trim();
          final expression =
              named[written?.replaceFirst(_call, '')]?.trim() ?? written;
          if (_byAnnotation.firstMatch(expression ?? '')?[1] case final name?
              when model.classes.contains(name)) {
            (advised[model.packages.packageRootOf(info.path)] ??= {}).add(name);
          }
        }
      }
    }
    return advised;
  }

  // `pricing()`: a named pointcut.
  static final _call = RegExp(r'\(\)$');

  // `@annotation(Audited)`; a lower-case name binds an argument.
  static final _byAnnotation = RegExp(r'^@annotation\(\s*([A-Z]\w*)\s*\)$');
}

enum _MemberKind { method, getter, setter }

// A method or an accessor advice can stand on.
final class _AdvisedMember {
  const _AdvisedMember(this.name, this.kind, {required this.isStatic});

  static _AdvisedMember? of(ClassMember member) => switch (member) {
    // A `@Bean` method is no call of the bean.
    MethodDeclaration()
        when !member.isOperator &&
            !member.metadata.any((a) => annotationName(a) == 'Bean') =>
      _AdvisedMember(
        member.name.lexeme,
        member.isGetter
            ? _MemberKind.getter
            : member.isSetter
            ? _MemberKind.setter
            : _MemberKind.method,
        isStatic: member.isStatic,
      ),
    _ => null,
  };

  final String name;

  final _MemberKind kind;

  final bool isStatic;

  // The kind, in a sentence: "the getter "; nothing for a method.
  String get article => switch (kind) {
    _MemberKind.method => '',
    _MemberKind.getter => 'the getter ',
    _MemberKind.setter => 'the setter ',
  };

  // Whether [type] itself has the member. A field is both accessors, `final`
  // or not: a report must be certain.
  bool isDeclaredBy(ClassDeclaration type) =>
      type.body.members.any(
        (member) => switch (of(member)) {
          final own? => own.name == name && own.kind == kind,
          null => false,
        },
      ) ||
      kind != _MemberKind.method &&
          fieldsOfClass(type).any((field) => field.name.lexeme == name);
}
