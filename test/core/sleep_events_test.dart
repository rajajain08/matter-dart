// The engine reports bodies falling asleep and waking up: `onSleepStart` / `onSleepEnd`, or the named events
// `sleepStart` / `sleepEnd` with the body under 'body'.
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_dart/matter_dart.dart';

void main() {
  ({Engine engine, Body floor, Body box}) scene({bool enableSleeping = true}) {
    final engine = Engine.create(EngineOptions(enableSleeping: enableSleeping));
    final floor = Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true, label: 'floor'));
    final box = Bodies.rectangle(200, 280, 40, 40, BodyOptions(label: 'box'));
    engine.world.add([floor, box]);
    return (engine: engine, floor: floor, box: box);
  }

  void run(Engine engine, int updates) {
    for (int i = 0; i < updates; i++) {
      engine.update();
    }
  }

  test('onSleepStart fires once when a body falls asleep, onSleepEnd once when it wakes', () {
    final s = scene();
    final List<String> events = [];
    s.engine
      ..onSleepStart((body) => events.add('start ${body.label}'))
      ..onSleepEnd((body) => events.add('end ${body.label}'));

    run(s.engine, 200);
    expect(s.box.isSleeping, isTrue);
    expect(events, ['start box']);

    s.box.applyImpulse(Vector(0, -5) * s.box.mass);
    s.engine.update();
    expect(events, ['start box', 'end box']);

    run(s.engine, 400);
    expect(events, ['start box', 'end box', 'start box']);
  });

  test('the named events carry the body', () {
    final s = scene();
    final List<Map<String, dynamic>> events = [];
    s.engine.on('sleepStart sleepEnd', events.add);

    run(s.engine, 200);

    expect(events, hasLength(1));
    expect(events.single['name'], 'sleepStart');
    expect(events.single['body'], same(s.box));
    expect(events.single['source'], same(s.engine));
  });

  test('a body put to sleep or woken by hand is reported at the end of the next update', () {
    final s = scene(enableSleeping: false);
    final List<String> events = [];
    s.engine
      ..onSleepStart((body) => events.add('start ${body.label}'))
      ..onSleepEnd((body) => events.add('end ${body.label}'));
    run(s.engine, 30);
    expect(events, isEmpty);

    Sleeping.set(s.box, true);
    expect(events, isEmpty, reason: 'not before the engine has run');
    s.engine.update();
    expect(events, ['start box']);

    Sleeping.set(s.box, false);
    s.engine.update();
    expect(events, ['start box', 'end box']);
  });

  test('a body that goes to sleep and is woken within the same update is not reported', () {
    final s = scene(enableSleeping: false);
    int events = 0;
    s.engine
      ..onSleepStart((body) => events++)
      ..onSleepEnd((body) => events++);
    run(s.engine, 30);

    Sleeping.set(s.box, true);
    Sleeping.set(s.box, false);
    s.engine.update();

    expect(events, 0);
  });

  test('bodies that were already asleep when the listener was added are not reported', () {
    final s = scene();
    run(s.engine, 200);
    expect(s.box.isSleeping, isTrue);

    final List<String> events = [];
    s.engine
      ..onSleepStart((body) => events.add('start'))
      ..onSleepEnd((body) => events.add('end'));
    run(s.engine, 10);
    expect(events, isEmpty);

    Sleeping.set(s.box, false);
    s.engine.update();
    expect(events, ['end']);
  });

  test('static bodies are never reported, and neither is anything once the listener is removed', () {
    final s = scene();
    final List<String> events = [];
    final cancel = s.engine.onSleepStart((body) => events.add(body.label));
    run(s.engine, 200);
    expect(events, ['box']);

    cancel();
    Sleeping.set(s.box, false);
    run(s.engine, 400);
    expect(events, ['box']);

    // Listening again starts from how things stand now.
    s.engine.onSleepStart((body) => events.add(body.label));
    run(s.engine, 10);
    expect(events, ['box']);
  });

  test('a pile reports every body exactly once as it settles', () {
    final engine = Engine.create(EngineOptions(enableSleeping: true));
    engine.world.add(Bodies.rectangle(200, 310, 800, 20, BodyOptions(isStatic: true)));
    final boxes = [for (int i = 0; i < 6; i++) Bodies.rectangle(100.0 + i * 50, 280, 40, 40)];
    engine.world.add(boxes);
    final Map<Body, int> starts = {};
    engine.onSleepStart((body) => starts[body] = (starts[body] ?? 0) + 1);

    run(engine, 300);

    expect(starts.keys.toSet(), boxes.toSet());
    expect(starts.values, everyElement(1));
  });

  test('a frozen engine still reports what was done by hand', () {
    final s = scene(enableSleeping: false);
    final List<String> events = [];
    s.engine.onSleepStart((body) => events.add(body.label));
    s.engine.timing.timeScale = 0;

    Sleeping.set(s.box, true);
    s.engine.update();

    expect(events, ['box']);
  });
}
