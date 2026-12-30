import 'package:spring_core_dart/src/aop/aop_context.dart'
    show enterDescribedCall, leaveDescribedCall;
import 'package:spring_core_dart/src/context/event/application_listener.dart';

/// Hands [event] to [listener] and returns what it returns: a `Future` when
/// the listener is an `async` method.
///
/// The advice of a listener bean runs also when the bean itself published
/// the event. Not exported.
void callListener(GenericApplicationListener listener, Object event) {
  if (!enterDescribedCall(listener, 'onApplicationEvent')) {
    return listener.onApplicationEvent(event);
  }
  try {
    return listener.onApplicationEvent(event);
  } finally {
    leaveDescribedCall(listener);
  }
}
