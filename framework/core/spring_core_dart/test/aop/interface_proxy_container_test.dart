// What the container does with a bean that is only its interfaces outside: an
// advised bean of a `final` class, or one behind the scoped proxy of
// `ScopedProxyMode.interfaces`.
import 'package:spring_core_dart/spring_core_dart.dart';
import 'package:test/test.dart';

abstract interface class SessionApi {
  String find();
}

final class Session implements SessionApi {
  final List<String> calls = [];

  @override
  String find() => 'found';

  String rename(String name) {
    calls.add('rename $name');
    return name;
  }

  void onText(String text) => calls.add('heard $text');

  void close() => calls.add('closed');
}

final class _SessionProxy with AdvisedWrapper implements SessionApi {
  _SessionProxy(this._target, this.aopInvoker);

  final Session _target;

  @override
  final ProxyInvoker aopInvoker;

  @override
  Session get aopTarget => _target;

  @override
  String find() =>
      aopInvoker.invoke(
            proxy: this,
            target: _target,
            methodIndex: 0,
            arguments: const [],
            original: (_) => _target.find(),
          )!
          as String;
}

class _ScopedSession implements SessionApi {
  _ScopedSession(this._resolve);

  final Object Function() _resolve;

  @override
  String find() => (_resolve() as SessionApi).find();
}

final _rename = IntrospectedMethod<Session>(
  'rename',
  invoke: (session, arguments) => session.rename(arguments[0]! as String),
);

final _find = IntrospectedMethod<Session>(
  'find',
  invoke: (session, _) => session.find(),
);

class _Pass implements MethodInterceptor {
  @override
  Object? invoke(MethodInvocation invocation) => invocation.proceed();
}

BeanDefinition<Session> _session({
  String scope = ScopeType.singleton,
  Object Function(Object Function() target)? scopedProxy,
}) => BeanDefinition<Session>(
  name: 'session',
  types: const [SessionApi],
  scope: scope,
  scopedProxy: scopedProxy,
  aopProxy: AopProxyFactory(
    signatures: const [
      MethodSignature(
        name: 'find',
        declaringType: 'SessionApi',
        targetType: 'Session',
      ),
    ],
    create: (target, invoker) => _SessionProxy(target as Session, invoker),
  ),
  preDestroy: (session) => session.close(),
  eventListeners: [
    EventListenerMethod.of<Session, String>(
      'session.onText',
      (session, text) => session.onText(text),
      methodName: 'onText',
    ),
  ],
  create: (_) => Session(),
);

final BeanDefinition<Advisor> _advisor = BeanDefinition<Advisor>(
  name: 'passing',
  create: (_) => DefaultPointcutAdvisor(
    const NameMatchMethodPointcut(['find']),
    _Pass(),
  ),
);

AnnotationConfigApplicationContext _contextOf(
  List<BeanDefinition<Object>> beans,
) {
  final context = AnnotationConfigApplicationContext([
    BeanModule('sessions', beans),
  ]);
  context.beanFactory.registerScope('desk', SimpleMapScope());
  context.refresh();
  addTearDown(context.close);
  return context;
}

void main() {
  group('behind a scoped proxy of the interfaces', () {
    late AnnotationConfigApplicationContext context;

    setUp(() {
      context = _contextOf([
        _session(scope: 'desk', scopedProxy: _ScopedSession.new),
      ]);
    });

    test('a described method is called on the current instance', () {
      final bean = context.getBeanByName('session');
      expect(bean, isA<_ScopedSession>());
      expect(_rename.invoke(bean, ['mine']), 'mine');
      expect(_find.invoke(bean, const []), 'found');
    });

    test('an event listener is called on the current instance', () {
      context.publishEvent('hello');
      final session = _rename.receiverOf(context.getBeanByName('session'));
      expect(session.calls, ['heard hello']);
    });
  });

  test('destroyBean runs the callbacks of an advised prototype', () {
    final context = _contextOf([
      _session(scope: ScopeType.prototype),
      _advisor,
    ]);
    final proxy = context.getBean<SessionApi>();
    expect(proxy, isA<_SessionProxy>());
    context.beanFactory.destroyBean(proxy, beanName: 'session');
    expect((proxy as _SessionProxy).aopTarget.calls, ['closed']);
  });

  group('BeanNotOfRequiredTypeException.cast', () {
    test('gives a bean of the type', () {
      final session = Session();
      expect(
        BeanNotOfRequiredTypeException.cast<Session>(session, 'session'),
        same(session),
      );
      expect(
        BeanNotOfRequiredTypeException.cast<Session?>(null, 'session'),
        isNull,
      );
    });

    test('says that the bean is a proxy of the interfaces', () {
      final context = _contextOf([_session(), _advisor]);
      expect(
        () => BeanNotOfRequiredTypeException.cast<Session>(
          context.getBeanByName('session'),
          'session',
        ),
        throwsA(
          isA<BeanNotOfRequiredTypeException>().having(
            (error) => error.message,
            'message',
            "Bean 'session' is expected to be of type Session but was "
                'actually of type _SessionProxy. That is a proxy of the '
                'interfaces of Session only: ask for one of them, or let the '
                'proxy be the class (declare Session without final or sealed, '
                'and build without aop_proxies: interfaces).',
          ),
        ),
      );
    });

    test('says nothing of a proxy for another class', () {
      expect(
        () => BeanNotOfRequiredTypeException.cast<int>(Session(), 'session'),
        throwsA(
          isA<BeanNotOfRequiredTypeException>().having(
            (error) => error.message,
            'message',
            "Bean 'session' is expected to be of type int but was actually "
                'of type Session.',
          ),
        ),
      );
    });
  });
}
