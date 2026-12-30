// A generated subclass proxy is the bean itself: calls the bean makes on
// itself skip the advice, as `this.` calls on Spring's target do.
import 'dart:async';

import 'package:spring_core_dart/spring_core_dart.dart';
import 'package:test/test.dart';

class Nested implements GenericApplicationListener {
  String outer() => 'outer(${inner()})';

  String inner() => 'inner';

  String viaProxy() => 'via(${(AopContext.currentProxy() as Nested).inner()})';

  Future<String> outerLater() async {
    await Future<void>.delayed(Duration.zero);
    return 'later(${inner()}, ${await innerLater()})';
  }

  Future<String> innerLater() async => 'innerLater';

  // Causes a call of this bean that the framework makes, not `this`.
  String causing(Object? Function() call) {
    final result = call();
    return 'causing($result, ${inner()})';
  }

  Future<String> causingLater(Object? Function() call) async {
    await Future<void>.delayed(Duration.zero);
    return causing(call);
  }

  // No member of the proxy: the build found no advice for it.
  String unadvised() => 'unadvised(${inner()})';

  @override
  bool supportsEvent(Object event) => event is int;

  @override
  void onApplicationEvent(Object event) {}
}

const _signatures = [
  MethodSignature(name: 'outer', declaringType: 'Nested', targetType: 'N'),
  MethodSignature(name: 'inner', declaringType: 'Nested', targetType: 'N'),
  MethodSignature(name: 'viaProxy', declaringType: 'Nested', targetType: 'N'),
  MethodSignature(name: 'outerLater', declaringType: 'Nested', targetType: 'N'),
  MethodSignature(name: 'innerLater', declaringType: 'Nested', targetType: 'N'),
  MethodSignature(name: 'causing', declaringType: 'Nested', targetType: 'N'),
  MethodSignature(
    name: 'onApplicationEvent',
    declaringType: 'Nested',
    targetType: 'N',
  ),
  MethodSignature(
    name: 'causingLater',
    declaringType: 'Nested',
    targetType: 'N',
  ),
];

// What the generator writes for a subclass proxy (trimmed).
class _$NestedProxy extends Nested {
  ProxyInvoker? _$invoker;

  @override
  String outer() {
    final i = _$invoker;
    return i == null
        ? super.outer()
        : i.invoke(
                proxy: this,
                target: this,
                methodIndex: 0,
                arguments: const [],
                original: (args) => super.outer(),
              )!
              as String;
  }

  @override
  String inner() {
    final i = _$invoker;
    return i == null
        ? super.inner()
        : i.invoke(
                proxy: this,
                target: this,
                methodIndex: 1,
                arguments: const [],
                original: (args) => super.inner(),
              )!
              as String;
  }

  @override
  String viaProxy() {
    final i = _$invoker;
    return i == null
        ? super.viaProxy()
        : i.invoke(
                proxy: this,
                target: this,
                methodIndex: 2,
                arguments: const [],
                original: (args) => super.viaProxy(),
              )!
              as String;
  }

  @override
  Future<String> outerLater() {
    final i = _$invoker;
    return i == null
        ? super.outerLater()
        : i.invokeAsync<String>(
            proxy: this,
            target: this,
            methodIndex: 3,
            arguments: const [],
            original: (args) => super.outerLater(),
          );
  }

  @override
  Future<String> innerLater() {
    final i = _$invoker;
    return i == null
        ? super.innerLater()
        : i.invokeAsync<String>(
            proxy: this,
            target: this,
            methodIndex: 4,
            arguments: const [],
            original: (args) => super.innerLater(),
          );
  }

  @override
  String causing(Object? Function() call) =>
      _$invoker!.invoke(
            proxy: this,
            target: this,
            methodIndex: 5,
            arguments: [call],
            original: (args) => super.causing(args[0]! as Object? Function()),
          )!
          as String;

  @override
  void onApplicationEvent(Object event) => _$invoker!.invoke(
    proxy: this,
    target: this,
    methodIndex: 6,
    arguments: [event],
    original: (args) => super.onApplicationEvent(args[0]!),
  );

  @override
  Future<String> causingLater(Object? Function() call) =>
      _$invoker!.invokeAsync<String>(
        proxy: this,
        target: this,
        methodIndex: 7,
        arguments: [call],
        original: (args) => super.causingLater(args[0]! as Object? Function()),
      );
}

class _Record implements MethodInterceptor {
  final calls = <String>[];

  @override
  Object? invoke(MethodInvocation invocation) {
    calls.add(invocation.signature.name);
    return invocation.proceed();
  }
}

class _CallInner implements MethodInterceptor {
  _CallInner(this.bean, this.calls);

  final Nested bean;
  final List<String> calls;

  @override
  Object? invoke(MethodInvocation invocation) {
    calls.add(bean.inner());
    return invocation.proceed();
  }
}

void main() {
  late _$NestedProxy bean;
  late _Record record;

  setUp(() {
    record = _Record();
    bean = _$NestedProxy()
      .._$invoker = ProxyInvoker(_signatures, [
        DefaultPointcutAdvisor(const TruePointcut(), record),
      ], 'nested');
  });

  test('a self-call skips the advice (Spring: [outer])', () {
    expect(bean.outer(), 'outer(inner)');
    expect(record.calls, ['outer']);
    expect(bean.inner(), 'inner');
    expect(record.calls, ['outer', 'inner']);
  });

  test('a self-call through AopContext.currentProxy() is advised', () {
    expect(bean.viaProxy(), 'via(inner)');
    expect(record.calls, ['viaProxy', 'inner']);
    // The pass is used up: a later self-call is not advised.
    expect(bean.outer(), 'outer(inner)');
    expect(record.calls, ['viaProxy', 'inner', 'outer']);
  });

  test('self-calls after an await skip the advice too', () async {
    expect(await bean.outerLater(), 'later(inner, innerLater)');
    expect(record.calls, ['outerLater']);
  });

  test('calls from outside while a Future member waits are advised', () async {
    final pending = bean.outerLater();
    expect(bean.inner(), 'inner');
    await pending;
    expect(record.calls, ['outerLater', 'inner']);
  });

  test('advice code calling the bean is advised', () {
    final calls = <String>[];
    bean._$invoker!.addAdvisor(
      DefaultPointcutAdvisor(
        const NameMatchMethodPointcut(['outer']),
        _CallInner(bean, calls),
      ),
    );
    bean.outer();
    expect(record.calls, ['outer', 'inner']);
    expect(calls, ['inner']);
  });

  group("a call by the member's description that the bean itself causes", () {
    final inner = IntrospectedMethod<Nested>(
      'inner',
      invoke: (nested, _) => nested.inner(),
    );
    final unadvised = IntrospectedMethod<Nested>(
      'unadvised',
      invoke: (nested, _) => nested.unadvised(),
    );
    final listener = EventListenerMethod.of<Nested, String>(
      'nested.inner',
      (nested, event) => nested.inner(),
      methodName: 'inner',
    );

    test('is advised, and the calls on this after it are not', () {
      expect(
        bean.causing(() => inner.invoke(bean, const [])),
        'causing(inner, inner)',
      );
      expect(record.calls, ['causing', 'inner']);
    });

    test('is advised after an await', () async {
      await bean.causingLater(() => inner.invoke(bean, const []));
      expect(record.calls, ['causingLater', 'inner']);
    });

    test('is advised for an event listener method', () {
      bean.causing(() => listener.invoke(bean, 'event'));
      expect(record.calls, ['causing', 'inner']);
    });

    test('is advised for a GenericApplicationListener', () {
      final events = SimpleApplicationEventMulticaster()
        ..addApplicationListener(bean);
      bean.causing(() {
        events.multicastEvent(1);
        return null;
      });
      expect(record.calls, ['causing', 'onApplicationEvent']);
    });

    test('of a member without advice leaves the calls it makes on this as '
        'they are', () {
      expect(
        bean.causing(() => unadvised.invoke(bean, const [])),
        'causing(unadvised(inner), inner)',
      );
      expect(record.calls, ['causing']);
    });
  });
}
