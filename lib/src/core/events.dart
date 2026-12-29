/// Signature of an event listener registered with [Eventful.on].
///
/// The event map always contains `name` (the event name) and `source` (the
/// object that fired it), plus event-specific entries such as `pairs`.
typedef EventCallback = void Function(Map<String, dynamic> event);

/// Mixin for objects that emit named events with arbitrary payloads.
///
/// Mirrors `Matter.Events`: `Events.on(engine, 'collisionStart', cb)` becomes
/// `engine.on('collisionStart', cb)`.
mixin Eventful {
  final Map<String, List<EventCallback>> _eventListeners = {};

  /// Subscribes [callback] to one or more space-separated event names.
  ///
  /// ```dart
  /// engine.on('collisionStart collisionEnd', (event) {
  ///   final pairs = event['pairs'] as List<Pair>;
  ///   print('${event['name']}: ${pairs.length} pairs');
  /// });
  /// ```
  void on(String eventNames, EventCallback callback) {
    for (final name in eventNames.split(' ')) {
      if (name.isEmpty) continue;
      _eventListeners.putIfAbsent(name, () => []).add(callback);
    }
  }

  /// Removes listener(s). If [callback] is null, removes all listeners for the
  /// given event names. If [eventNames] is null, removes all listeners.
  void off([String? eventNames, EventCallback? callback]) {
    if (eventNames == null) {
      _eventListeners.clear();
      return;
    }
    for (final name in eventNames.split(' ')) {
      if (name.isEmpty) continue;
      if (callback == null) {
        _eventListeners.remove(name);
      } else {
        // Remove every registration of the callback, as Matter.js does.
        _eventListeners[name]?.removeWhere((listener) => listener == callback);
      }
    }
  }

  /// Whether anything is listening for the event called [eventName].
  bool hasListeners(String eventName) => _eventListeners[eventName]?.isNotEmpty ?? false;

  /// Fires named events, passing [event] (defaults to an empty map) plus
  /// `name` and `source` entries to each listener.
  void trigger(String eventNames, [Map<String, dynamic>? event]) {
    if (_eventListeners.isEmpty) return;
    final payload = event ?? const <String, dynamic>{};
    for (final name in eventNames.split(' ')) {
      if (name.isEmpty) continue;
      final listeners = _eventListeners[name];
      if (listeners == null || listeners.isEmpty) continue;
      for (final cb in List.of(listeners)) {
        cb({...payload, 'name': name, 'source': this});
      }
    }
  }
}

/// Matter.js-style access to an object's events, for code ported from
/// JavaScript: `Events.on(engine, 'collisionStart', callback)`.
///
/// It forwards to the [Eventful] methods of the object; `engine.on(...)` and
/// the typed helpers such as `engine.onCollisionStart(...)` do the same job.
abstract final class Events {
  /// Subscribes [callback] to one or more space-separated event names of
  /// [object].
  static void on(Eventful object, String eventNames, EventCallback callback) => object.on(eventNames, callback);

  /// Removes listeners of [object]. See [Eventful.off].
  static void off(Eventful object, [String? eventNames, EventCallback? callback]) {
    object.off(eventNames, callback);
  }

  /// Fires the named events on [object]. See [Eventful.trigger].
  static void trigger(Eventful object, String eventNames, [Map<String, dynamic>? event]) {
    object.trigger(eventNames, event);
  }
}
