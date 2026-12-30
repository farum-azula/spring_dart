import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:spring_boot_dart/spring_boot_dart.dart';

/// The default screen of a failed start: the [error] while the application
/// is developed, a short note in a release build, whose details are in the
/// log, with the [message] the error has for the person at the screen.
class StartFailureScreen extends StatelessWidget {
  /// The screen of [error].
  const StartFailureScreen(
    this.error, {
    super.key,
    this.message,
    this.release = kReleaseMode,
  });

  /// What stopped the start.
  final Object error;

  /// What the person can do about it ([messageOf]); `null` for nothing.
  final String? message;

  /// Whether to keep [error] to the log.
  final bool release;

  /// The words [error] has for the person at the screen: those of the first
  /// [MessageSourceResolvable] among it and its causes, from the messages of
  /// the failed [context] in the language of the device, else its default
  /// message; `null` when there is none.
  static String? messageOf(
    Object error, [
    ConfigurableApplicationContext? context,
  ]) {
    final resolvable = NestedExceptionUtils.causeChain(
      error,
    ).whereType<MessageSourceResolvable>().firstOrNull;
    if (resolvable == null) {
      return null;
    }
    return _resolved(resolvable, () => _messagesOf(context)) ??
        _resolved(resolvable, StaticMessageSource.new);
  }

  static MessageSource? _messagesOf(ConfigurableApplicationContext? context) =>
      context?.beanFactory.getBeanByName('messageSource') as MessageSource?;

  // The context failed, so its messages may be out of reach as well.
  static String? _resolved(
    MessageSourceResolvable resolvable,
    MessageSource? Function() messages,
  ) {
    try {
      return messages()?.getMessageFromResolvable(
        resolvable,
        locale: WidgetsBinding.instance.platformDispatcher.locale.toString(),
      );
    } on Object catch (_) {
      return null;
    }
  }

  String get _text => switch (message) {
    _ when !release => 'The application failed to start:\n\n$error',
    final message? => 'The application failed to start.\n\n$message',
    null => 'The application failed to start.',
  };

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: ColoredBox(
      color: const Color(0xFFFFFFFF),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(
            child: Text(
              _text,
              style: const TextStyle(color: Color(0xFF000000), fontSize: 14),
            ),
          ),
        ),
      ),
    ),
  );
}
