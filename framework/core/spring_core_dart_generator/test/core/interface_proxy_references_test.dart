// What the generated code does with a bean that is only its interfaces
// outside the container (its class is final, or `aop_proxies: interfaces`):
// a rule and a `@Bean` method reach the bean through them, and a call that
// needs the class says so instead of failing on a cast.
@Tags(['integration'])
library;

import 'package:build/build.dart';
import 'package:spring_core_dart_generator/src/core/beans/bean_scanner.dart';
import 'package:test/test.dart';

import '../support/generated_app.dart';
import '../support/spring_builder.dart';

const _configuration = 'spring:\n  main:\n    banner-mode: off\n';

const _bookings = r'''
import 'package:spring_boot_dart/spring_boot_dart.dart';

class Audited {
  const Audited();
}

@Component()
class Journal {
  final List<String> entries = [];
}

@Aspect()
@Component()
class AuditAspect {
  AuditAspect(this.journal);

  final Journal journal;

  @Before('@annotation(Audited)')
  void audit(JoinPoint call) =>
      journal.entries.add('audited ${call.signature.name}');
}

abstract interface class SeatRules {
  bool allows(int seats);
}

@Component()
final class HouseRules implements SeatRules {
  @override
  @Audited()
  bool allows(int seats) => seats <= 4;
}

@Introspected()
@ValidWhen('@houseRules.allows(#this.seats)', message: 'too many seats')
class Booking {
  Booking(this.seats);

  final int seats;
}

class Ticket {
  Ticket(this.issuer);

  final String issuer;
}

abstract interface class SessionApi {
  String open();
}

@Component()
final class Session implements SessionApi {
  String _state = 'closed';

  @override
  @Audited()
  String open() => _state = 'open';

  @Bean()
  @Lazy()
  Ticket ticket() => Ticket('a session that is $_state');
}

abstract interface class Clock {
  int now();
}

final class HallClock implements Clock {
  @override
  @Audited()
  int now() => 12;
}

class Office {
  Office(this.clock);

  final HallClock clock;
}

@Configuration()
class OfficeConfiguration {
  @Bean()
  HallClock hallClock() => HallClock();

  @Bean()
  @Lazy()
  Office office() => Office(hallClock());
}

@Component()
@Lazy()
abstract class FrontDesk {
  @Lookup('session')
  Session session();
}
''';

const _runner = r'''
import 'dart:convert';

import 'package:pkg/bookings.dart';
import 'package:spring_boot_dart/spring_boot_dart.dart';

import 'spring_gen/main.spring.dart';

String _failureOf(Object? Function() call) {
  try {
    return 'none: ${call()}';
  } on Object catch (error) {
    return '$error';
  }
}

@SpringBootApplication()
void main(List<String> args) {
  final context = runApplication(args);
  final validator = context.getBean<BeanValidator>();
  final session = context.getBean<SessionApi>()..open();
  print('RESULT ${jsonEncode({
    'proxied': AopUtils.isAopProxy(session) && session is! Session,
    'refused': [
      for (final violation in validator.validateObject(Booking(5))) violation.message,
    ],
    'accepted': validator.validateObject(Booking(4)).length,
    'issuer': context.getBean<Ticket>().issuer,
    'office': _failureOf(() => context.getBean<Office>()),
    'desk': _failureOf(() => context.getBean<FrontDesk>().session()),
    'journal': context.getBean<Journal>().entries,
  })}');
  context.close();
}
''';

// `Cart` behind the scoped proxy [mode], with advice.
String _scopedCart(String mode) =>
    '''
class Audited {
  const Audited();
}

abstract interface class CartApi {
  int size();
}

@Component()
@Scope('session', proxyMode: ScopedProxyMode.$mode)
class Cart implements CartApi {
  @override
  @Audited()
  int size() => 0;
}

@Aspect()
@Component()
class Audit {
  @Before('@annotation(Audited)')
  void before() {}
}
''';

// The types the generated proxy of that `Cart` implements.
Future<List<String>> _cartProxy(String mode) async {
  final result = await buildPackage({
    'lib/src/beans.dart': scanRoot,
    'lib/src/service.dart': '$coreImport${_scopedCart(mode)}',
  }, proxyMode: ProxyMode.interfaces);
  expect(result.errors, isEmpty);
  final proxies = moduleText(
    result,
    AssetId('pkg', 'lib/spring_gen/src/beans.spring.proxies.dart'),
  );
  final declaration = RegExp(
    r'class _\$CartProxy[^{]*implements([^{]*)',
  ).firstMatch(proxies);
  return [
    for (final type in declaration![1]!.split(',')) type.split('.').last.trim(),
  ];
}

void main() {
  test('a class behind ScopedProxyMode.targetClass keeps being the class '
      'under aop_proxies: interfaces', () async {
    final [asClass, asInterfaces] = await Future.wait([
      for (final mode in ['targetClass', 'interfaces']) _cartProxy(mode),
    ]);
    expect(asClass, contains('Cart'));
    expect(asInterfaces, isNot(contains('Cart')));
    expect(asInterfaces, contains('CartApi'));
  });

  group('in a running application,', _running);
}

void _running() {
  late final Map<String, Object?> result;

  setUpAll(() async {
    result =
        (await runGeneratedApp({
              'lib/resources/application.yml': _configuration,
              'lib/bookings.dart': _bookings,
              'bin/main.dart': _runner,
            }))!
            as Map<String, Object?>;
  });

  test('a @ValidWhen rule calls the bean through its interface, advice '
      'included', () {
    expect(result['proxied'], isTrue);
    expect(result['refused'], ['too many seats']);
    expect(result['accepted'], 0);
    expect(
      result['journal'],
      ['audited open', 'audited allows', 'audited allows'],
    );
  });

  test('its @Bean method is called on the bean behind the proxy, with the '
      'state of that bean', () {
    expect(result['issuer'], 'a session that is open');
  });

  test('a call between @Bean methods that returns the class says what the '
      'bean is and what to change', () {
    expect(
      result['office'],
      allOf(
        contains(
          "Bean 'hallClock' is expected to be of type HallClock but was "
          'actually of type',
        ),
        contains('a proxy of the interfaces of HallClock only'),
      ),
    );
  });

  test('so does a @Lookup method by name', () {
    expect(
      result['desk'],
      allOf(
        contains("Bean 'session' is expected to be of type Session"),
        contains('a proxy of the interfaces of Session only'),
      ),
    );
  });
}
