import 'package:spring_boot_dart/spring_boot_dart.dart';

/// Why a driver cannot open a database, with what to do about it: the
/// `cause` of the `SqlError` of the connection, when the driver knows more
/// than the database said. The starter's failure analyzer shows it when it
/// stops the start.
final class DriverFailure implements Exception {
  /// A failure described by [message], ended by [action].
  const DriverFailure(this.message, {required this.action});

  /// What is wrong.
  final String message;

  /// What to do.
  final String action;

  @override
  String toString() => 'DriverFailure: $message';
}

/// A [DriverFailure] the person using the application can end, with the
/// words for them: [message] and [action] are the developer's, in the log,
/// and [defaultMessage] is what the screen of a failed start shows. An
/// application says it its own way, or in other languages, under the code
/// in its `messages.properties`.
final class SiteStorageFailure extends DriverFailure
    implements MessageSourceResolvable {
  /// Another tab or window of the site has the database.
  const SiteStorageFailure.inUse(super.message, {required super.action})
    : _code = 'sqlite.web.in-use',
      defaultMessage =
          'This application is already open in another tab or window. Close '
          'it there, then reload this page.';

  /// The browser keeps no data for the site.
  const SiteStorageFailure.refused(super.message, {required super.action})
    : _code = 'sqlite.web.storage-refused',
      defaultMessage =
          'The browser does not keep data for this site, and the application '
          'needs it to. Allow it in the settings of the browser, or leave the '
          'private window, then reload this page.';

  final String _code;

  @override
  List<String> get codes => [_code];

  @override
  List<Object?> get arguments => const [];

  @override
  final String defaultMessage;
}
