// Advice the build refuses since it would never run: the editor says so
// where the annotation is written, and stays silent where only the build
// can tell.
import 'dart:io';

import 'package:dart_spring_language_server/src/diagnostics/checks/advice_check.dart';
import 'package:dart_spring_language_server/src/workspace.dart';
import 'package:spring_core_dart_generator/src/core/beans/annotation_placement.dart';
import 'package:spring_core_dart_generator/src/core/beans/core_placements.dart';
import 'package:spring_core_dart_generator/src/packages.dart';
import 'package:test/test.dart';

const _audit = '''
class Audited {
  const Audited();
}

@Aspect()
@Component()
class Audit {
  @Pointcut('@annotation(Audited)')
  void audited() {}

  @Before('audited()')
  void before() {}
}
''';

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('lsp_advice_'));
  tearDown(() => root.deleteSync(recursive: true));

  void write(String path, String source) => File('${root.path}/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(source);

  // The errors about advice in [source], each after the annotation that is
  // underlined: `@Observed(): message`.
  List<String> problemsOf(String source) {
    write('pubspec.yaml', 'name: shop\n');
    write('lib/orders.dart', source);
    final workspace = SpringWorkspace([root.path])..refresh(force: true);
    final lines = source.split('\n');
    String underlined(SourceRange range) => lines[range.startLine].substring(
      range.startColumn,
      range.endColumn,
    );
    return [
      for (final problem in workspace.problems('${root.path}/lib/orders.dart'))
        if (problem.error && problem.message.startsWith('@'))
          '${underlined(problem.range)}: ${problem.message}',
    ];
  }

  test('the annotations are the advice of the generator', () {
    final advice = {
      for (final placement in [
        ...corePlacements,
        for (final generation in packageGenerations) ...generation.placements,
      ])
        if (placement is AdvicePlacement)
          for (final checker in placement.checkers) '$checker'.split('#').last,
    };
    expect(adviceAnnotations, advice);
  });

  test('a member of a final class none of its interfaces declares', () {
    final problems = problemsOf('''
abstract interface class OrdersApi {
  String find();
}

@Service()
final class Orders implements OrdersApi {
  @override
  @Transactional()
  String find() => '';

  @Transactional()
  void save() {}

  @Observed()
  int get total => 0;

  @Observed()
  set limit(int value) {}
}
''');
    expect(problems, hasLength(3));
    expect(
      problems.first,
      '@Transactional(): @Transactional advises Orders.save, but the advice '
      'would never run: the proxy of Orders is only its interfaces, and none '
      'of them declares save. Let the proxy be the class (declare Orders '
      'without final or sealed, and build without aop_proxies: interfaces), '
      'declare save in an interface of Orders, or move the advised work to a '
      'bean this one calls.',
    );
    expect(problems[1], contains('advises the getter Orders.total, but'));
    expect(problems[2], contains('advises the setter Orders.limit, but'));
  });

  test('a final class without an interface: on the class and on a member', () {
    expect(
      problemsOf('''
@Service()
@Observed()
final class Orders {
  @Retryable()
  void save() {}
}
'''),
      [
        startsWith(
          '@Observed(): @Observed on Orders: the bean cannot have a proxy to '
          'run the advice, since its class is final or sealed and implements '
          'no interface.',
        ),
        startsWith('@Retryable(): @Retryable on Orders.save: the bean cannot'),
      ],
    );
  });

  test('a static and a private member of any bean', () {
    expect(
      problemsOf('''
@Service()
class Orders {
  @Observed()
  static void save() {}

  @Observed()
  void _purge() {}
}
'''),
      [
        contains(
          'Observed on Orders.save: a static member is not called through the '
          "bean's proxy, so the advice would not run. Make it a public "
          'instance method.',
        ),
        contains('Orders._purge: a private member is not called'),
      ],
    );
  });

  test('a @Configuration class (its @Bean methods aside) and an aspect', () {
    expect(
      problemsOf('''
@Configuration()
class Shop {
  @Observed()
  void open() {}

  @Bean()
  @Observed()
  Orders orders() => Orders();
}

class Orders {}

@Aspect()
@Component()
class Audit {
  @Observed()
  void report() {}
}
'''),
      [
        contains('@Observed on Shop.open, a @Configuration class: the'),
        contains('@Observed on Audit.report, a bean the container does not'),
      ],
    );
  });

  test("an annotation of the project its aspect's pointcut names", () {
    expect(
      problemsOf('''
$_audit
@Service()
final class Orders {
  @Audited()
  void save() {}
}
'''),
      [startsWith('@Audited(): @Audited on Orders.save: the bean cannot have')],
    );
  });

  test('nothing for a class the proxy can be, and for a class that is no '
      'bean', () {
    expect(
      problemsOf('''
$_audit
@Service()
class Orders {
  @Audited()
  @Transactional()
  void save() {}
}

final class Notes {
  @Transactional()
  void purge() {}
}
'''),
      isEmpty,
    );
  });

  test('nothing where a supertype outside the project may declare the '
      'member', () {
    expect(
      problemsOf('''
@Service()
final class Orders extends RemoteOrders {
  @Transactional()
  void save() {}
}
'''),
      isEmpty,
    );
  });

  test("nothing for a class of the project with advice's name", () {
    expect(
      problemsOf('''
class Secured {
  const Secured();
}

@Service()
final class Orders {
  @Secured()
  void save() {}
}
'''),
      isEmpty,
    );
  });
}
