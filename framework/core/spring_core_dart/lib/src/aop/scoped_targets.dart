// What stands behind each scoped proxy the container made: a proxy that
// implements only the bean's interfaces cannot take the call of a method of
// its class, and has no accessor for the instance.
final _targets = Expando<Object Function()>('the target of a scoped proxy');

/// Notes that the scoped proxy [proxy] calls the instance [target] gives.
///
/// Used by the bean factory, which makes the proxy; not exported.
void rememberScopedTarget(Object proxy, Object Function() target) =>
    _targets[proxy] = target;

/// What gives the current instance behind [object], or `null` when [object]
/// is no scoped proxy.
///
/// Used by `AopUtils`; not exported.
Object Function()? scopedTargetOf(Object object) => switch (object) {
  String() || num() || bool() || Record() => null,
  _ => _targets[object],
};
