#!/usr/bin/env bash
# Runs every check that CI runs, plus the ones worth running before a release.
#
#   tool/check.sh            format, analyze, tests, docs
#   tool/check.sh --release  the above, then the tests in a browser, skill lint, pana and a publish dry run
set -euo pipefail
cd "$(dirname "$0")/.."

step() { printf '\n\033[1m== %s ==\033[0m\n' "$1"; }

# benchmark/compare holds packages of their own, which `dart format` styles by their language versions: those are
# only known where `pub get` has been run in each, so they are left out (as in CI).
step "Format"
dart format --output=none --set-exit-if-changed lib test tool example/lib example/test \
  benchmark/engine_benchmark.dart benchmark/profile_benchmark.dart benchmark/tool

step "Analyze package"
flutter analyze --fatal-infos lib test benchmark tool

step "Analyze example"
(cd example && flutter analyze --fatal-infos)

step "Docs are generated from the example apps"
dart run tool/sync_docs.dart --check

step "Every code block in the docs compiles"
dart run tool/check_doc_snippets.dart

step "Package tests"
flutter test

step "Example tests"
(cd example && flutter test)

if [[ "${1:-}" == "--release" ]]; then
  step "Package tests in a browser (JavaScript numbers)"
  tool/test_web.sh

  step "Agent skill lint"
  dart run skills_lint --skills-directory skills/ --published-skill-name --check-relative-paths

  step "pana (pub.dev score)"
  dart pub global activate pana >/dev/null
  dart pub global run pana --no-warning .

  step "Publish dry run"
  flutter pub publish --dry-run
fi

printf '\n\033[1;32mAll checks passed.\033[0m\n'
