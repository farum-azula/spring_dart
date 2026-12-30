// The validator that checks `@Valid()` arguments: which bean it is, and an
// application that has none.
import 'package:spring_boot_starter_test/spring_boot_starter_test.dart';
import 'package:spring_boot_starter_web/spring_auto_configuration.dart';
import 'package:spring_boot_starter_web/spring_boot_starter_web.dart';
import 'package:test/test.dart';

import 'validated_app/validated_app.dart';

ApplicationContextRunner _runnerWith(BeanModule springBoot) =>
    const ApplicationContextRunner()
        .withUserConfiguration(validatedTestBeans)
        .withAutoConfiguration(springBoot)
        .withAutoConfiguration(springBootStarterLoggingAutoConfiguration)
        .withAutoConfiguration(springBootStarterWebAutoConfiguration)
        .withPropertyValues(['logging.level.root=warn']);

final ApplicationContextRunner _runner = _runnerWith(
  springBootAutoConfiguration,
);

final ApplicationContextRunner _runnerWithoutValidation = _runnerWith(
  selectAutoConfigurations(
    [springBootAutoConfiguration],
    excludeNames: ['ValidationAutoConfiguration'],
  ).single,
);

final BeanModule _primaryNoTea = BeanModule('primaryNoTea', [
  BeanDefinition<Validator>(
    name: 'noTea',
    primary: true,
    types: const [Validator],
    source: 'argument_validator_test',
    create: (_) => _noTea(),
  ),
]);

Validator _noTea() => Validator.forInstanceOf<NewOrder>((order, errors) {
  if (order.item == 'tea') {
    errors.rejectValue('item', 'tea');
  }
});

Validator _numbers() => Validator.forInstanceOf<int>(
  (number, errors) => errors.reject('never'),
);

Future<int> _statusOf(
  AssertableApplicationContext context,
  String item,
) => _statusOfPost(context, '/orders', {'item': item});

Future<int> _statusOfPost(
  AssertableApplicationContext context,
  String path,
  Object body,
) async {
  final result = await MockMvc.of(context.context).perform(
    MockRequestBuilder(HttpMethod.post, path)..json(body),
  );
  return result.response.statusCode;
}

void main() {
  test('the validator of the framework checks the constraints', () async {
    await _runner.runAsync((context) async {
      expect(await _statusOf(context, ''), 400);
      expect(await _statusOf(context, 'tea'), 200);
    });
  });

  test('every element of a list is checked', () async {
    await _runner.runAsync((context) async {
      final orders = [
        {'item': 'tea'},
        {'item': ''},
      ];
      expect(await _statusOfPost(context, '/orders/all', orders), 400);
      expect(
        await _statusOfPost(context, '/orders/all', orders.sublist(0, 1)),
        200,
      );
    });
  });

  test("an application's own plain validator does not switch the checks "
      'off', () async {
    await _runner.withBean<Validator>(_noTea).runAsync((context) async {
      expect(await _statusOf(context, ''), 400);
      expect(await _statusOf(context, 'tea'), 200);
    });
  });

  test('a primary validator checks the arguments it supports', () async {
    await _runner.withUserConfiguration(_primaryNoTea).runAsync((
      context,
    ) async {
      expect(await _statusOf(context, 'tea'), 400);
      expect(await _statusOf(context, ''), 200);
    });
  });

  test('an application with a validated argument and no validator does not '
      'start', () async {
    await _runnerWithoutValidation.runAsync((context) async {
      expect(
        '${context.startupFailure}',
        contains('parameter order is to be validated'),
      );
    });
  });

  test('without the validator of the framework the only one of the '
      'application checks the arguments', () async {
    await _runnerWithoutValidation.withBean<Validator>(_noTea).runAsync((
      context,
    ) async {
      expect(await _statusOf(context, 'tea'), 400);
      expect(await _statusOf(context, ''), 200);
    });
  });

  test('an argument the validator has no rules for is an error, not a '
      'pass', () async {
    await _runnerWithoutValidation.withBean<Validator>(_numbers).runAsync((
      context,
    ) async {
      expect(await _statusOf(context, 'tea'), 500);
    });
  });
}
