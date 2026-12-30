import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

class _Emitter with Eventful {}

/// A box dropped onto a static floor: it lands on step 13 or so and stays.
({Engine engine, Body floor, Body box}) _scene() {
  final engine = Engine.create();
  final floor = Bodies.rectangle(200, 310, 600, 20, BodyOptions(isStatic: true, label: 'floor'));
  final box = Bodies.rectangle(200, 250, 40, 40, BodyOptions(label: 'box'));
  engine.world.add([floor, box]);
  return (engine: engine, floor: floor, box: box);
}

void _step(Engine engine, int steps) {
  for (int i = 0; i < steps; i++) {
    engine.update();
  }
}

void main() {
  group('Eventful.on / trigger', () {
    test('a listener receives the payload plus the event name and the source object', () {
      final emitter = _Emitter();
      final received = <Map<String, dynamic>>[];
      emitter.on('ping', received.add);

      emitter.trigger('ping', {'value': 42});

      expect(received, hasLength(1));
      expect(received.single['value'], 42);
      expect(received.single['name'], 'ping');
      expect(received.single['source'], same(emitter));
    });

    test('trigger without a payload still delivers name and source', () {
      final emitter = _Emitter();
      Map<String, dynamic>? received;
      emitter.on('ping', (event) => received = event);

      emitter.trigger('ping');

      expect(received, {'name': 'ping', 'source': emitter});
    });

    test('the caller\'s payload map is not modified', () {
      final emitter = _Emitter();
      emitter.on('ping', (event) => event['added by listener'] = true);
      final payload = <String, dynamic>{'value': 1};

      emitter.trigger('ping', payload);

      expect(payload, {'value': 1});
    });

    test('listeners are called in the order they were added', () {
      final emitter = _Emitter();
      final order = <String>[];
      emitter.on('ping', (_) => order.add('first'));
      emitter.on('ping', (_) => order.add('second'));
      emitter.on('ping', (_) => order.add('third'));

      emitter.trigger('ping');

      expect(order, ['first', 'second', 'third']);
    });

    test('only listeners of the triggered event are called', () {
      final emitter = _Emitter();
      int pings = 0, pongs = 0;
      emitter.on('ping', (_) => pings++);
      emitter.on('pong', (_) => pongs++);

      emitter.trigger('ping');
      emitter.trigger('ping');
      emitter.trigger('other');

      expect(pings, 2);
      expect(pongs, 0);
    });

    test('on() accepts several space-separated names and reports which one fired', () {
      final emitter = _Emitter();
      final names = <String>[];
      emitter.on('start  end', (event) => names.add(event['name'] as String)); // two spaces on purpose

      emitter.trigger('start');
      emitter.trigger('end');
      emitter.trigger('middle');

      expect(names, ['start', 'end']);
    });

    test('trigger() accepts several space-separated names', () {
      final emitter = _Emitter();
      final names = <String>[];
      emitter.on('a', (event) => names.add(event['name'] as String));
      emitter.on('b', (event) => names.add(event['name'] as String));

      emitter.trigger('a b', {'x': 1});

      expect(names, ['a', 'b']);
    });

    test('triggering an event nobody listens to does nothing', () {
      final emitter = _Emitter();
      expect(() => emitter.trigger('nobody', {'x': 1}), returnsNormally);
      emitter.on('somebody', (_) {});
      expect(() => emitter.trigger('nobody'), returnsNormally);
    });

    test('hasListeners reflects subscriptions', () {
      final emitter = _Emitter();
      void listener(Map<String, dynamic> event) {}

      expect(emitter.hasListeners('ping'), isFalse);
      emitter.on('ping', listener);
      expect(emitter.hasListeners('ping'), isTrue);
      expect(emitter.hasListeners('pong'), isFalse);
      emitter.off('ping', listener);
      expect(emitter.hasListeners('ping'), isFalse);
    });

    test('a listener may unsubscribe itself while the event is being delivered', () {
      final emitter = _Emitter();
      final calls = <String>[];
      late EventCallback once;
      once = (event) {
        calls.add('once');
        emitter.off('ping', once);
      };
      emitter.on('ping', once);
      emitter.on('ping', (_) => calls.add('always'));

      emitter.trigger('ping');
      emitter.trigger('ping');

      expect(calls, ['once', 'always', 'always']);
    });

    test('a listener added during delivery is first called on the next trigger', () {
      final emitter = _Emitter();
      int late = 0;
      bool added = false;
      emitter.on('ping', (_) {
        if (!added) {
          added = true;
          emitter.on('ping', (_) => late++);
        }
      });

      emitter.trigger('ping');
      expect(late, 0);
      emitter.trigger('ping');
      expect(late, 1);
    });
  });

  group('Eventful.off', () {
    test('off(name, callback) removes just that listener', () {
      final emitter = _Emitter();
      int kept = 0, removed = 0;
      void keep(Map<String, dynamic> event) => kept++;
      void remove(Map<String, dynamic> event) => removed++;
      emitter.on('ping', keep);
      emitter.on('ping', remove);

      emitter.off('ping', remove);
      emitter.trigger('ping');

      expect(kept, 1);
      expect(removed, 0);
    });

    test('off(name, callback) leaves the same callback subscribed to other events', () {
      final emitter = _Emitter();
      final names = <String>[];
      void listener(Map<String, dynamic> event) => names.add(event['name'] as String);
      emitter.on('a b', listener);

      emitter.off('a', listener);
      emitter.trigger('a b');

      expect(names, ['b']);
    });

    test('off(name) removes every listener of that event only', () {
      final emitter = _Emitter();
      int pings = 0, pongs = 0;
      emitter.on('ping', (_) => pings++);
      emitter.on('ping', (_) => pings++);
      emitter.on('pong', (_) => pongs++);

      emitter.off('ping');
      emitter.trigger('ping pong');

      expect(pings, 0);
      expect(pongs, 1);
    });

    test('off("a b") handles several names at once', () {
      final emitter = _Emitter();
      int calls = 0;
      emitter.on('a b c', (_) => calls++);

      emitter.off('a b');
      emitter.trigger('a b c');

      expect(calls, 1);
    });

    test('off() with no arguments removes everything', () {
      final emitter = _Emitter();
      int calls = 0;
      emitter.on('ping pong', (_) => calls++);

      emitter.off();
      emitter.trigger('ping pong');

      expect(calls, 0);
      expect(emitter.hasListeners('ping'), isFalse);
    });

    test('off for an unknown name or callback is harmless', () {
      final emitter = _Emitter();
      int calls = 0;
      emitter.on('ping', (_) => calls++);

      emitter.off('nothing');
      emitter.off('ping', (_) {});
      emitter.trigger('ping');

      expect(calls, 1);
    });

    test('off(name, callback) removes a callback that was subscribed twice, as Matter.js Events.off does', () {
      final emitter = _Emitter();
      int calls = 0;
      void listener(Map<String, dynamic> event) => calls++;
      emitter.on('ping', listener);
      emitter.on('ping', listener);
      emitter.trigger('ping');
      expect(calls, 2);

      emitter.off('ping', listener);
      emitter.trigger('ping');

      expect(calls, 2);
    });
  });

  group('engine collision events', () {
    test('on("collisionStart") delivers the pairs, the event name and the engine as source', () {
      final scene = _scene();
      int events = 0;
      scene.engine.on('collisionStart', (event) {
        events++;
        expect(event['name'], 'collisionStart');
        expect(event['source'], same(scene.engine));
        final pairs = event['pairs'] as List<Pair>;
        expect(pairs, hasLength(1));
        expect({pairs.single.bodyA, pairs.single.bodyB}, {scene.floor, scene.box});
      });

      _step(scene.engine, 60);

      expect(events, 1);
    });

    test('the pair list handed to a listener is still intact after the update has finished', () {
      // Matter.js hands out its live pairs.collisionStart array, which is emptied on the next step;
      // a listener that keeps the list to process it later must not find it empty.
      final scene = _scene();
      List<Pair>? keptTyped;
      List<Pair>? keptFromEvent;
      scene.engine.onCollisionStart((pairs) => keptTyped = pairs);
      scene.engine.on('collisionStart', (event) => keptFromEvent = event['pairs'] as List<Pair>);

      _step(scene.engine, 60);

      expect(keptTyped, hasLength(1));
      expect(keptTyped!.single.involves(scene.box), isTrue);
      expect(keptFromEvent, hasLength(1));
    });

    test('a pair list kept from one sub-step survives the following sub-steps of the same update', () {
      final engine = Engine.create(EngineOptions(subSteps: 4));
      final floor = Bodies.rectangle(200, 310, 600, 20, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(200, 250, 40, 40);
      engine.world.add([floor, box]);
      List<Pair> pending = const [];
      final handled = <Pair>[];
      // The usual "collect now, act after the update" pattern.
      engine.onCollisionStart((pairs) => pending = pairs);
      engine.onAfterUpdate(() {
        handled.addAll(pending);
        pending = const [];
      });

      _step(engine, 60);

      expect(handled, hasLength(1));
      expect(handled.single.involves(box), isTrue);
    });

    test('one listener on "collisionStart collisionActive collisionEnd" sees the whole life of a contact', () {
      final scene = _scene();
      final names = <String>[];
      scene.engine.on('collisionStart collisionActive collisionEnd', (event) => names.add(event['name'] as String));

      _step(scene.engine, 60);
      scene.engine.world.remove(scene.box);
      _step(scene.engine, 5);

      expect(names.first, 'collisionStart');
      expect(names.last, 'collisionEnd');
      expect(names.where((name) => name == 'collisionStart'), hasLength(1));
      expect(names.where((name) => name == 'collisionEnd'), hasLength(1));
      expect(names.sublist(1, names.length - 1).toSet(), {'collisionActive'});
    });

    test('onCollisionStart / onCollisionActive / onCollisionEnd deliver typed pair lists', () {
      final scene = _scene();
      final started = <Pair>[], ended = <Pair>[];
      int activeCalls = 0;
      scene.engine.onCollisionStart(started.addAll);
      scene.engine.onCollisionActive((pairs) {
        activeCalls++;
        expect(pairs, hasLength(1));
        expect(pairs.single.involves(scene.box), isTrue);
      });
      scene.engine.onCollisionEnd(ended.addAll);

      _step(scene.engine, 60);
      expect(started, hasLength(1));
      expect(started.single.other(scene.box), same(scene.floor));
      expect(activeCalls, greaterThan(40));
      expect(ended, isEmpty);

      scene.engine.world.remove(scene.box);
      _step(scene.engine, 5);
      expect(ended, [started.single]);
    });

    test('the function returned by a typed helper cancels that listener and only that one', () {
      final scene = _scene();
      int cancelled = 0, kept = 0;
      final cancel = scene.engine.onCollisionActive((pairs) => cancelled++);
      scene.engine.onCollisionActive((pairs) => kept++);

      _step(scene.engine, 60);
      expect(cancelled, greaterThan(0));
      expect(cancelled, kept);
      final int atCancel = cancelled;

      cancel();
      _step(scene.engine, 30);

      expect(cancelled, atCancel);
      expect(kept, atCancel + 30);
      expect(cancel, returnsNormally, reason: 'cancelling twice is harmless');
    });

    test('the same callback registered twice with a typed helper is called twice and cancelled independently', () {
      final scene = _scene();
      int calls = 0;
      void listener(List<Pair> pairs) => calls++;
      final cancelFirst = scene.engine.onCollisionStart(listener);
      scene.engine.onCollisionStart(listener);

      _step(scene.engine, 60);
      expect(calls, 2);

      cancelFirst();
      scene.engine.world.remove(scene.box);
      _step(scene.engine, 5);
      scene.engine.world.add(scene.box);
      _step(scene.engine, 5);
      expect(calls, 3, reason: 'only the second registration is still active');
    });

    test('off("collisionStart") silences listeners added with the typed helper too', () {
      final scene = _scene();
      int calls = 0;
      scene.engine.onCollisionStart((pairs) => calls++);

      scene.engine.off('collisionStart');
      _step(scene.engine, 60);

      expect(calls, 0);
    });

    test('no collision event fires for a step in which nothing starts, continues or ends', () {
      final engine = Engine.create();
      engine.world.add(Bodies.rectangle(0, 0, 20, 20));
      int events = 0;
      engine.on('collisionStart collisionActive collisionEnd', (_) => events++);

      _step(engine, 30);

      expect(events, 0);
    });
  });

  group('engine update events', () {
    test('beforeUpdate and afterUpdate fire exactly once per update, in that order', () {
      final engine = Engine.create();
      final order = <String>[];
      engine.onBeforeUpdate(() => order.add('before'));
      engine.onAfterUpdate(() => order.add('after'));

      _step(engine, 3);

      expect(order, ['before', 'after', 'before', 'after', 'before', 'after']);
    });

    test('collision events arrive between beforeUpdate and afterUpdate, start before active before end', () {
      // The box passes through a thin sensor: on some step one pair starts while another is active, etc.
      final engine = Engine.create();
      engine.gravity.y = 0;
      final box = Bodies.rectangle(0, 100, 20, 20, BodyOptions(frictionAir: 0, velocity: Vector(2, 0)));
      // Two sensors side by side so that leaving the first overlaps with being inside the second.
      final first = Bodies.rectangle(100, 100, 20, 200, BodyOptions(isStatic: true, isSensor: true));
      final second = Bodies.rectangle(130, 100, 20, 200, BodyOptions(isStatic: true, isSensor: true));
      engine.world.add([first, second, box]);

      final perUpdate = <List<String>>[];
      engine.onBeforeUpdate(() => perUpdate.add(['before']));
      engine.onCollisionStart((_) => perUpdate.last.add('start'));
      engine.onCollisionActive((_) => perUpdate.last.add('active'));
      engine.onCollisionEnd((_) => perUpdate.last.add('end'));
      engine.onAfterUpdate(() => perUpdate.last.add('after'));

      _step(engine, 100);

      for (final events in perUpdate) {
        expect(events.first, 'before');
        expect(events.last, 'after');
        final inner = events.sublist(1, events.length - 1);
        const rank = {'start': 0, 'active': 1, 'end': 2};
        for (int i = 1; i < inner.length; i++) {
          expect(rank[inner[i]]!, greaterThan(rank[inner[i - 1]]!), reason: 'order within an update: $events');
        }
      }
      // The scene really did produce an update with a start and an active, and one with an active and an end.
      expect(perUpdate.any((e) => e.contains('start') && e.contains('active')), isTrue);
      expect(perUpdate.any((e) => e.contains('active') && e.contains('end')), isTrue);
    });

    test('the event payload carries the (already advanced) timestamp and the delta', () {
      final engine = Engine.create();
      final before = <Map<String, dynamic>>[], after = <Map<String, dynamic>>[];
      engine.on('beforeUpdate', before.add);
      engine.on('afterUpdate', after.add);

      engine.update();
      engine.update(8);

      expect(before[0]['timestamp'], closeTo(1000 / 60, 1e-9));
      expect(before[0]['delta'], closeTo(1000 / 60, 1e-9));
      expect(before[0]['name'], 'beforeUpdate');
      expect(before[0]['source'], same(engine));
      expect(before[1]['timestamp'], closeTo(1000 / 60 + 8, 1e-9));
      expect(before[1]['delta'], 8);
      expect(after[1]['timestamp'], closeTo(1000 / 60 + 8, 1e-9));
      expect(after[1]['name'], 'afterUpdate');
    });

    test('beforeUpdate sees the world before the step and afterUpdate sees it after', () {
      final engine = Engine.create();
      final box = Bodies.rectangle(0, 0, 20, 20, BodyOptions(frictionAir: 0));
      engine.world.add(box);
      final seenBefore = <double>[], seenAfter = <double>[];
      engine.onBeforeUpdate(() => seenBefore.add(box.position.y));
      engine.onAfterUpdate(() => seenAfter.add(box.position.y));

      _step(engine, 3);

      const double g = 0.001 * (1000 / 60) * (1000 / 60);
      expect(seenBefore[0], 0);
      expect(seenAfter[0], closeTo(g, 1e-12));
      expect(seenBefore[1], closeTo(g, 1e-12));
      expect(seenAfter[1], closeTo(3 * g, 1e-12));
      expect(seenBefore[2], seenAfter[1]);
    });

    test('a force applied in onBeforeUpdate acts during that same update', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final box = Bodies.rectangle(0, 0, 40, 40, BodyOptions(frictionAir: 0));
      engine.world.add(box);
      int updates = 0;
      engine.onBeforeUpdate(() {
        if (updates++ == 0) box.applyForce(box.position, Vector(0.016, 0));
      });

      engine.update();

      const double dt2 = (1000 / 60) * (1000 / 60);
      expect(box.velocity.x, closeTo(0.016 / box.mass * dt2, 1e-9));
      expect(box.position.x, closeTo(0.016 / box.mass * dt2, 1e-9), reason: 'already moved in this update');

      engine.update();
      expect(box.velocity.x, closeTo(0.016 / box.mass * dt2, 1e-9), reason: 'no further force on later updates');
    });

    test('a continuous thrust applied every beforeUpdate balances gravity exactly', () {
      final engine = Engine.create();
      final rocket = Bodies.rectangle(0, 0, 20, 40);
      engine.world.add(rocket);
      engine.onBeforeUpdate(() => rocket.applyForce(rocket.position, Vector(0, -rocket.mass * 0.001)));

      _step(engine, 200);

      expect(rocket.position.y, closeTo(0, 1e-9));
    });

    test('a force applied in onAfterUpdate is carried into the next update', () {
      final engine = Engine.create();
      engine.gravity.y = 0;
      final box = Bodies.rectangle(0, 0, 40, 40, BodyOptions(frictionAir: 0));
      engine.world.add(box);
      int updates = 0;
      engine.onAfterUpdate(() {
        if (updates++ == 0) box.applyForce(box.position, Vector(0.016, 0));
      });

      engine.update();
      expect(box.position.x, 0, reason: 'applied after the step, so nothing moved yet');

      engine.update();
      const double dt2 = (1000 / 60) * (1000 / 60);
      expect(box.velocity.x, closeTo(0.016 / box.mass * dt2, 1e-9));
    });

    test('the cancel functions of onBeforeUpdate and onAfterUpdate stop the callbacks', () {
      final engine = Engine.create();
      int before = 0, after = 0;
      final cancelBefore = engine.onBeforeUpdate(() => before++);
      final cancelAfter = engine.onAfterUpdate(() => after++);

      _step(engine, 2);
      cancelBefore();
      _step(engine, 2);
      cancelAfter();
      _step(engine, 2);

      expect(before, 2);
      expect(after, 4);
    });

    test('with sub-steps the update events still fire once per update', () {
      final engine = Engine.create(EngineOptions(subSteps: 4));
      engine.world.add(Bodies.rectangle(0, 0, 20, 20));
      int before = 0, after = 0;
      engine.onBeforeUpdate(() => before++);
      engine.onAfterUpdate(() => after++);

      _step(engine, 5);

      expect(before, 5);
      expect(after, 5);
    });

    test('update events still fire while the engine is frozen with timeScale 0', () {
      final engine = Engine.create();
      engine.timing.timeScale = 0;
      int before = 0, after = 0;
      engine.onBeforeUpdate(() => before++);
      engine.onAfterUpdate(() => after++);

      _step(engine, 3);

      expect(before, 3);
      expect(after, 3);
    });

    test('an engine with no listeners at all runs normally', () {
      final scene = _scene();
      _step(scene.engine, 200);
      expect(scene.box.position.y, closeTo(280.05, 0.01));
    });
  });

  group('sub-steps and collision events', () {
    test('a contact that starts inside a sub-stepped update is reported once', () {
      final engine = Engine.create(EngineOptions(subSteps: 4));
      final floor = Bodies.rectangle(200, 310, 600, 20, BodyOptions(isStatic: true));
      final box = Bodies.rectangle(200, 250, 40, 40);
      engine.world.add([floor, box]);
      int starts = 0, ends = 0;
      engine.onCollisionStart((pairs) => starts += pairs.length);
      engine.onCollisionEnd((pairs) => ends += pairs.length);

      _step(engine, 200);

      expect(starts, 1);
      expect(ends, 0);
      expect(box.position.y, closeTo(280.05, 0.05));
    });
  });
}
