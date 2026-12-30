// What the default screen of a failed start shows: the error while the
// application is developed; in a release build a short note, and the words
// the error has for the person at the screen (MessageSourceResolvable).
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spring_boot_starter_flutter/spring_auto_configuration.dart';
import 'package:spring_boot_starter_flutter/spring_boot_starter_flutter.dart';
import 'package:spring_boot_starter_flutter/src/start_failure_screen.dart';

class _StorageFull implements Exception, MessageSourceResolvable {
  const _StorageFull();

  @override
  List<String> get codes => const ['storage.full'];

  @override
  List<Object?> get arguments => const ['notes'];

  @override
  String? get defaultMessage => 'There is no space left for {0}.';

  @override
  String toString() => '_StorageFull: /var/lib/notes.db, 0 bytes';
}

class _Store {}

SpringApplicationWidget _failingWith(
  Object error, {
  Map<String, String> resources = const {},
}) => SpringApplicationWidget(
  application: () => SpringApplication(
    [
      springBootAutoConfiguration,
      springBootStarterFlutterAutoConfiguration,
      BeanModule(
        'test',
        [
          BeanDefinition<_Store>(
            name: 'store',
            types: const [_Store],
            create: (_) => throw error,
          ),
        ],
        resources: {
          for (final MapEntry(:key, :value) in resources.entries)
            key: EmbeddedResource.text(value),
        },
      ),
    ],
    bannerMode: BannerMode.off,
  ),
  child: const SizedBox(),
);

Future<StartFailureScreen> _screenOf(
  WidgetTester tester,
  SpringApplicationWidget widget,
) async {
  await tester.pumpWidget(widget);
  await tester.pumpAndSettle();
  return tester.widget(find.byType(StartFailureScreen));
}

Future<String> _textOf(WidgetTester tester, StartFailureScreen screen) async {
  await tester.pumpWidget(screen);
  return tester.widget<Text>(find.byType(Text)).data!;
}

void main() {
  testWidgets('a release build shows the words of the error behind the failed '
      'bean, and nothing else of it', (tester) async {
    final screen = await _screenOf(tester, _failingWith(const _StorageFull()));
    expect(screen.error, isA<BeanCreationException>());
    expect(
      await _textOf(
        tester,
        StartFailureScreen(
          screen.error,
          message: screen.message,
          release: true,
        ),
      ),
      'The application failed to start.\n\nThere is no space left for notes.',
    );
  });

  testWidgets('a release build says only that the start failed for an error '
      'without words for the person', (tester) async {
    final screen = await _screenOf(
      tester,
      _failingWith(StateError('no route to 10.0.0.7')),
    );
    expect(screen.message, isNull);
    expect(
      await _textOf(tester, StartFailureScreen(screen.error, release: true)),
      'The application failed to start.',
    );
  });

  testWidgets('messages.properties has the words in the language of the '
      'device', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('de', 'DE');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    final screen = await _screenOf(
      tester,
      _failingWith(
        const _StorageFull(),
        resources: {
          'messages.properties': 'storage.full=No space for {0}.',
          'messages_de.properties': 'storage.full=Kein Platz für {0}.',
        },
      ),
    );
    expect(screen.message, 'Kein Platz für notes.');
  });

  testWidgets('other builds show the error', (tester) async {
    final screen = await _screenOf(tester, _failingWith(const _StorageFull()));
    expect(kReleaseMode, isFalse);
    expect(
      await _textOf(tester, screen),
      allOf(
        startsWith('The application failed to start:'),
        contains('0 bytes'),
      ),
    );
  });
}
