# Matter.js parity fixtures

`generate.js` runs three small scenes in real [Matter.js](https://brm.io/matter-js/) and records where every body
is after 1, 10, 30 and 60 steps. `test/matterjs_parity_test.dart` builds the same scenes with matter_dart and
checks that the two engines agree step for step.

Regenerate the fixture after changing a scene (keep the JavaScript and Dart versions of the scene identical):

```sh
cd tool/matterjs_parity
npm install matter-js@0.17.1
node generate.js --dart > ../../test/fixtures/matterjs_parity_fixture.dart
```

The fixture is a Dart file (a JSON string in a constant) so that the parity test also runs in a browser with
`flutter test --platform chrome`, which proves the engine gives the same numbers when compiled to JavaScript.

`node_modules/` is not committed.
