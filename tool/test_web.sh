#!/usr/bin/env bash
# Runs the package tests compiled to JavaScript, in Chrome: the same engine and the same tests, with JavaScript
# numbers (every number a double, 32-bit bitwise operations). This is what proves the web build of the engine,
# Matter.js parity included, instead of assuming it.
#
#   tool/test_web.sh                      every test that can run in a browser
#   tool/test_web.sh --name parity        extra arguments go to `flutter test`
#
# A test that needs the Dart VM (it reads files, for example) must say so with `@TestOn('vm')` on its first lines.
# Such files are left out here by name, not only skipped: `flutter test --platform chrome` compiles every file it
# is given, and a file that imports dart:io or something outside test/ does not compile for the web.
set -euo pipefail
cd "$(dirname "$0")/.."

files=()
while IFS= read -r file; do
  if grep -q "^@TestOn('vm')" "$file"; then
    continue
  fi
  files+=("$file")
done < <(find test -name '*_test.dart' | LC_ALL=C sort)

if [ "${#files[@]}" -eq 0 ]; then
  echo "tool/test_web.sh: no test files found" >&2
  exit 1
fi

echo "Running ${#files[@]} test files in Chrome"
flutter test --platform chrome "${files[@]}" "$@"
