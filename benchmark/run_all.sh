#!/usr/bin/env bash
# Runs every benchmark and regenerates benchmark/RESULTS.md.
#
#   benchmark/run_all.sh                everything this machine can run (about an hour and a half)
#   benchmark/run_all.sh --quick        2 runs per scene instead of 5, no capacity search (about 40 minutes)
#   benchmark/run_all.sh --only-report  rebuild RESULTS.md from the logs of the last run
#
# Parts can be left out; their logs from an earlier run are then kept and reported with their own date:
#
#   --skip-jit       matter_dart in the JIT test runner (flutter test), and the phase profile there
#   --skip-aot       release builds for macOS (the comparisons then run in the JIT test runner)
#   --skip-web       everything in headless Chrome: the web builds (dart2js, WebAssembly) and Matter.js there
#   --skip-matterjs  Matter.js, under Node and in headless Chrome
#   --skip-compare   the comparisons with forge2d and with the published matter_dart 1.0.0
#   --skip-capacity  the search for the largest scene that fits a frame
#   --runs N         timed runs per scene (default 5; the median is reported)
#
# What it needs:
#
#   - Flutter. Node 22 or newer for Matter.js and for driving Chrome.
#   - Matter.js: `npm install` in benchmark/matterjs, or point MATTER_JS_20 and MATTER_JS_17 at the two matter-js
#     package folders. Without either, that part is skipped.
#   - Release builds of native code need macOS with Xcode: the script creates throwaway runner projects under
#     benchmark/.cache/work (override with BENCH_WORK_DIR) because this repository has no macos folder. A window
#     opens while each of the four apps runs. On other systems the comparisons fall back to the JIT test
#     runner, and release numbers come from the web builds only; for a phone or another desktop run
#     `flutter run --release -t lib/benchmark_main.dart` in example/ and read the table off the screen.
#   - Chrome for the web builds (CHROME_EXECUTABLE to point at one).
#
# Close other programs first: every number is a wall-clock time. Nothing here runs in parallel.
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
CACHE="$ROOT/benchmark/.cache"
WORK="${BENCH_WORK_DIR:-$CACHE/work}"

RUNS=5
CAPACITY=true
DO_JIT=true
DO_AOT=true
DO_WEB=true
DO_MATTERJS=true
DO_COMPARE=true
ONLY_REPORT=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --quick) RUNS=2; CAPACITY=false ;;
    --runs) RUNS="$2"; shift ;;
    --skip-jit) DO_JIT=false ;;
    --skip-aot) DO_AOT=false ;;
    --skip-web) DO_WEB=false ;;
    --skip-matterjs) DO_MATTERJS=false ;;
    --skip-compare) DO_COMPARE=false ;;
    --skip-capacity) CAPACITY=false ;;
    --only-report) ONLY_REPORT=true ;;
    -h|--help) sed -n '2,31p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $1 (try --help)" >&2; exit 64 ;;
  esac
  shift
done

step() { printf '\n\033[1m== %s ==\033[0m\n' "$1"; }
note() { printf '   %s\n' "$1"; }

mkdir -p "$CACHE" "$WORK"

# Two runs at once would write to the same logs and take each other's CPU time.
if ! mkdir "$CACHE/lock" 2>/dev/null; then
  echo "Another benchmark/run_all.sh seems to be running (or was killed: then remove $CACHE/lock)." >&2
  exit 75
fi
trap 'rmdir "$CACHE/lock" 2>/dev/null || true' EXIT
DEFINES=(--dart-define=RUNS="$RUNS" --dart-define=CAPACITY="$CAPACITY")
# The package under test, as a dependency of a throwaway runner.
THIS_PACKAGE="  matter_dart:
    path: $ROOT"

# Writes a log atomically, so that a part that fails half way leaves the previous log in place.
capture() {
  local log="$1"; shift
  if "$@" > "$log.tmp" 2>&1; then
    # `flutter:` is what a macOS app prefixes every printed line with.
    sed 's/^flutter: //' "$log.tmp" > "$log"
    rm -f "$log.tmp"
  else
    echo "   FAILED: see $log.tmp" >&2
    return 1
  fi
}

machine_info() {
  local out="$CACHE/machine.txt"
  {
    echo "date=$(date '+%Y-%m-%d %H:%M %Z')"
    if [[ "$(uname)" == "Darwin" ]]; then
      echo "cpu=$(sysctl -n machdep.cpu.brand_string)"
      echo "cores=$(sysctl -n hw.physicalcpu) physical, $(sysctl -n hw.logicalcpu) logical"
      echo "memory=$(( $(sysctl -n hw.memsize) / 1073741824 )) GB"
      echo "os=$(sw_vers -productName) $(sw_vers -productVersion) ($(uname -m))"
    else
      echo "cpu=$(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2- | sed 's/^ //')"
      echo "cores=$(nproc 2>/dev/null || echo '?') logical"
      echo "memory=$(awk '/MemTotal/ {printf "%d GB", $2 / 1048576}' /proc/meminfo 2>/dev/null)"
      echo "os=$(uname -sr) ($(uname -m))"
    fi
    echo "flutter=$(flutter --version 2>/dev/null | head -1 | sed 's/ • /, /g')"
    echo "dart=$(flutter --version 2>/dev/null | grep -o 'Dart [0-9][^ ]*' | head -1)"
    echo "node=$(node --version 2>/dev/null || echo 'not installed')"
    echo "load=$(uptime | sed 's/.*load average[s]*: //')"
    echo "runs=$RUNS"
  } > "$out"
}

# --- Throwaway macOS runner projects ----------------------------------------------------------------------------

can_build_macos() { [[ "$(uname)" == "Darwin" ]] && command -v xcodebuild >/dev/null 2>&1; }

# make_runner <name> <pubspec dependency lines, besides Flutter>
make_runner() {
  local dir="$WORK/runner_$1"
  if [[ ! -d "$dir/macos" ]]; then
    rm -rf "$dir"
    flutter create --platforms=macos --project-name bench_runner --org dev.benchmark.throwaway --no-pub "$dir" >/dev/null
    rm -rf "$dir/test"
    # Flutter's template still asks for a macOS version that current Xcode releases refuse to build for.
    sed -i '' 's/MACOSX_DEPLOYMENT_TARGET = 10\.[0-9]*;/MACOSX_DEPLOYMENT_TARGET = 12.0;/g' \
      "$dir/macos/Runner.xcodeproj/project.pbxproj"
    # One architecture is all a local benchmark needs (and Flutter 3.44 cannot thin a universal build with the
    # `lipo` of Xcode 27).
    printf '\nONLY_ACTIVE_ARCH = YES\nARCHS = %s\n' "$(uname -m)" >> "$dir/macos/Runner/Configs/Release.xcconfig"
    # macOS slows an app down when its window is hidden or the display sleeps (App Nap: the process drops to
    # background priority and runs several times slower). The benchmark asks to be left alone.
    cat > "$dir/macos/Runner/AppDelegate.swift" <<'SWIFT'
import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private let activity = ProcessInfo.processInfo.beginActivity(
    options: [.userInitiated, .latencyCritical],
    reason: "Running a benchmark"
  )

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
SWIFT
  fi
  cat > "$dir/pubspec.yaml" <<EOF
name: bench_runner
description: Throwaway macOS runner for the matter_dart benchmarks. Created by benchmark/run_all.sh.
publish_to: "none"
version: 0.0.0

environment:
  sdk: ">=3.8.0 <4.0.0"

dependencies:
  flutter:
    sdk: flutter
$2

flutter:
  uses-material-design: true
EOF
  (cd "$dir" && flutter pub get >/dev/null)
}

# run_macos <runner name> <entry point> <log> [extra dart defines...]
run_macos() {
  local dir="$WORK/runner_$1" target="$2" log="$3"; shift 3
  note "building $(basename "$(dirname "$target")")/$(basename "$target")"
  (cd "$dir" && flutter build macos --release -t "$target" "${DEFINES[@]}" "$@" > "$CACHE/build_$(basename "$log")" 2>&1) || {
    echo "   BUILD FAILED: see $CACHE/build_$(basename "$log")" >&2
    return 1
  }
  note "running (a window opens; it closes by itself)"
  capture "$log" "$dir/build/macos/Build/Products/Release/bench_runner.app/Contents/MacOS/bench_runner"
}

# --- The parts --------------------------------------------------------------------------------------------------

if ! $ONLY_REPORT; then
  machine_info

  if $DO_JIT; then
    step "matter_dart, JIT test runner"
    capture "$CACHE/matter_dart_jit.log" flutter test benchmark/engine_benchmark.dart "${DEFINES[@]}" || true
    step "Phase profile, JIT test runner"
    capture "$CACHE/profile_jit.log" flutter test benchmark/profile_benchmark.dart || true
  fi

  if $DO_AOT; then
    step "matter_dart, macOS release build"
    if can_build_macos; then
      make_runner dart "$THIS_PACKAGE"$'\n'"  forge2d: 0.14.2+1"
      run_macos dart "$ROOT/example/lib/benchmark_main.dart" "$CACHE/matter_dart_aot.log" \
        --dart-define=PROFILE=true --dart-define=EXIT_WHEN_DONE=true --dart-define=YIELD=false || true
    else
      note "skipped: needs macOS with Xcode. On a device: cd example && flutter run --release -t lib/benchmark_main.dart"
    fi
  fi

  if $DO_WEB; then
    if command -v node >/dev/null 2>&1; then
      for flavour in js wasm; do
        step "matter_dart, web release build ($flavour) in headless Chrome"
        extra=()
        [[ "$flavour" == "wasm" ]] && extra=(--wasm)
        if (cd example && flutter build web --release --no-web-resources-cdn ${extra[@]+"${extra[@]}"} \
              -t lib/benchmark_main.dart -o "$WORK/web_$flavour" "${DEFINES[@]}" --dart-define=PROFILE=true \
              --dart-define=YIELD=false \
              > "$CACHE/build_web_$flavour.log" 2>&1); then
          capture "$CACHE/matter_dart_web_$flavour.log" node benchmark/tool/chrome_run.js --dir "$WORK/web_$flavour" || true
        else
          echo "   BUILD FAILED: see $CACHE/build_web_$flavour.log" >&2
        fi
      done
    else
      note "skipped: needs Node 22 or newer to drive Chrome"
    fi
  fi

  if $DO_MATTERJS; then
    step "Matter.js under Node"
    if command -v node >/dev/null 2>&1; then
      dart run benchmark/tool/export_scenes.dart "$CACHE/scenes.json" >/dev/null
      matter20="${MATTER_JS_20:-$ROOT/benchmark/matterjs/node_modules/matter-js}"
      matter17="${MATTER_JS_17:-$ROOT/benchmark/matterjs/node_modules/matter-js-0.17}"
      found=false
      capacity_flag=()
      $CAPACITY || capacity_flag=(--no-capacity)
      for pair in "0.20:$matter20" "0.17:$matter17"; do
        label="${pair%%:*}"; location="${pair#*:}"
        if [[ -d "$location" ]]; then
          found=true
          note "Matter.js $label from $location"
          capture "$CACHE/matterjs_$label.log" node benchmark/matterjs/bench.js --scenes "$CACHE/scenes.json" \
            --matter "$location" --runs "$RUNS" ${capacity_flag[@]+"${capacity_flag[@]}"} || true
        fi
      done
      # The same in Chrome, where the matter_dart web builds are measured: one page per version.
      if $DO_WEB; then
        for pair in "0.20:$matter20" "0.17:$matter17"; do
          label="${pair%%:*}"; location="${pair#*:}"
          if [[ -f "$location/build/matter.js" ]]; then
            note "Matter.js $label in headless Chrome"
            page="$WORK/matterjs_page_$label"
            rm -rf "$page" && mkdir -p "$page"
            cp "$location/build/matter.js" benchmark/matterjs/bench.js benchmark/matterjs/index.html "$page/"
            cp "$CACHE/scenes.json" "$page/scenes.json"
            capture "$CACHE/matterjs_${label}_chrome.log" node benchmark/tool/chrome_run.js --dir "$page" \
              --query "runs=$RUNS&capacity=$CAPACITY" || true
          fi
        done
      fi
      $found || note "skipped: run 'npm install' in benchmark/matterjs, or set MATTER_JS_20 and MATTER_JS_17"
    else
      note "skipped: Node is not installed"
    fi
  fi

  if $DO_COMPARE; then
    if $DO_AOT && can_build_macos; then
      step "matter_dart next to forge2d 0.14 (pure Dart), macOS release build"
      make_runner dart "$THIS_PACKAGE"$'\n'"  forge2d: 0.14.2+1"
      run_macos dart "$ROOT/benchmark/compare/forge2d_dart/main.dart" "$CACHE/forge2d_dart_aot.log" || true
      step "matter_dart next to forge2d 0.15 (native Box2D v3), macOS release build"
      make_runner native "$THIS_PACKAGE"$'\n'"  forge2d: 0.15.1"
      run_macos native "$ROOT/benchmark/compare/forge2d_native/main.dart" "$CACHE/forge2d_native_aot.log" || true
      step "The published matter_dart 1.0.0, macOS release build"
      make_runner v1 "  matter_dart: 1.0.0"
      run_macos v1 "$ROOT/benchmark/compare/matter_dart_1_0/main.dart" "$CACHE/matter_dart_1_0_aot.log" || true
    else
      for package in forge2d_dart forge2d_native matter_dart_1_0; do
        step "$package, JIT test runner"
        (cd "benchmark/compare/$package" && flutter pub get >/dev/null)
        capture "$CACHE/${package}_jit.log" \
          bash -c "cd benchmark/compare/$package && flutter test compare_benchmark.dart ${DEFINES[*]}" || true
      done
    fi
  fi
fi

step "Writing benchmark/RESULTS.md"
dart run benchmark/tool/make_results.dart "$CACHE" benchmark/RESULTS.md
