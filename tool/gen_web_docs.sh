#!/usr/bin/env bash
#
# Generates what the demo site (https://matter-dart.vercel.app) serves to crawlers, AI agents and anything else
# that cannot run the Flutter app, from the files in this repository:
#
#   index.md        the README as clean Markdown: no HTML wrappers, no badges, repository links made absolute.
#                   Served at /index.md; index.html points to it with <link rel="alternate" type="text/markdown">.
#   llms-full.txt   everything in one file: the README, every doc/*.md, example/example.md, the source of each
#                   example/lib/examples/*.dart, the list of demo scenes and the newest CHANGELOG.md entry.
#   index.html      (existing, hand-written) only the parts between <!-- sync:...--> markers are refreshed: the
#                   quick-start code from the README and the list of demo scenes.
#
# index.md and llms-full.txt are build artefacts (ignored by example/web/.gitignore). build.sh runs this before
# `flutter build web`, so a deploy always ships fresh copies. Only README.md is required; every other input is
# skipped when it is missing.
#
# Usage:  tool/gen_web_docs.sh [web-dir]        default web-dir: example/web
#
# Needs bash 3.2+, awk, sed, grep, find and coreutils. Can be run from any directory.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${1:-$ROOT/example/web}"

SITE="https://matter-dart.vercel.app"
REPO="https://github.com/rajajain08/matter-dart"
BRANCH="main"
BLOB="$REPO/blob/$BRANCH"
TREE="$REPO/tree/$BRANCH"
RAW="https://raw.githubusercontent.com/rajajain08/matter-dart/$BRANCH"

README="$ROOT/README.md"
if [ ! -f "$README" ]; then
  echo "gen_web_docs: $README not found" >&2
  exit 1
fi

mkdir -p "$OUT_DIR"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/gen_web_docs.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# ---------------------------------------------------------------------------------------------------------------
# Markdown cleaner. Variables: BASE is the file's directory inside the repository ("" or ending in "/").
#   - drops lines that hold nothing but HTML (wrappers such as <div align="center">, <img>, <a>...</a>) and comments
#   - strips the few inline HTML tags that READMEs use from prose (never from code)
#   - drops badge images
#   - turns repository-relative links into absolute GitHub URLs (files: blob, folders: tree, images: raw)
#   - squeezes runs of blank lines and trims blank lines at both ends
# Fenced code blocks pass through untouched.
# ---------------------------------------------------------------------------------------------------------------
cat > "$WORK/clean.awk" <<'AWK'
function is_dir(path) {
  return system("test -d '" ROOT "/" path "'") == 0
}

# Resolves a repository-relative link target to an absolute URL.
function absolute(target,    hash, frag, path, trailing, n, parts, i, m, stack, out) {
  frag = ""
  hash = index(target, "#")
  if (hash > 0) {
    frag = substr(target, hash)
    target = substr(target, 1, hash - 1)
  }
  path = (substr(target, 1, 1) == "/") ? target : BASE target
  trailing = (path ~ /\/$/)
  n = split(path, parts, "/")
  m = 0
  for (i = 1; i <= n; i++) {
    if (parts[i] == "" || parts[i] == ".") continue
    if (parts[i] == "..") {
      if (m > 0) m--
      continue
    }
    stack[++m] = parts[i]
  }
  out = ""
  for (i = 1; i <= m; i++) out = out (i > 1 ? "/" : "") stack[i]
  if (out == "") return REPO frag
  if (tolower(out) ~ /\.(png|gif|jpg|jpeg|webp|svg)$/) return RAW "/" out
  if (trailing || is_dir(out)) return TREE "/" out frag
  return BLOB "/" out frag
}

function is_relative(target) {
  return target ~ /^[A-Za-z0-9_.\/-]+(#[A-Za-z0-9_.-]*)?$/
}

# Rewrites every "](relative/path)" and "](relative/path "title")" in a piece of prose.
function fix_links(text,    out, target, rest, sp) {
  out = ""
  while (match(text, /\]\([^)]*\)/)) {
    target = substr(text, RSTART + 2, RLENGTH - 3)
    out = out substr(text, 1, RSTART + 1)
    rest = ""
    sp = index(target, " ")
    if (sp > 0) {
      rest = substr(target, sp)
      target = substr(target, 1, sp - 1)
    }
    if (is_relative(target)) target = absolute(target)
    out = out target rest ")"
    text = substr(text, RSTART + RLENGTH)
  }
  return out text
}

function is_badge(text) {
  return text ~ /shields\.io|badge|contrib\.rocks/
}

# Removes badge images, linked ("[![..](..)](..)") or bare ("![..](..)").
function strip_badges(line,    out, hit) {
  out = ""
  while (match(line, /\[!\[[^]]*\]\([^)]*\)\]\([^)]*\)/)) {
    hit = substr(line, RSTART, RLENGTH)
    out = out substr(line, 1, RSTART - 1)
    if (!is_badge(hit)) out = out hit
    line = substr(line, RSTART + RLENGTH)
  }
  line = out line
  out = ""
  while (match(line, /!\[[^]]*\]\([^)]*\)/)) {
    hit = substr(line, RSTART, RLENGTH)
    out = out substr(line, 1, RSTART - 1)
    if (!is_badge(hit)) out = out hit
    line = substr(line, RSTART + RLENGTH)
  }
  return out line
}

# Strips simple inline tags and fixes links, leaving `code spans` alone.
function fix_prose(line,    n, seg, i, out) {
  n = split(line, seg, "`")
  out = ""
  for (i = 1; i <= n; i++) {
    if (i % 2 == 1) {
      if (index(seg[i], "<") > 0) {
        gsub(/<\/?(div|p|img|a|br|span|picture|source|center|sub|sup|kbd|b|i|u|strong|em|details|summary|font)([ \t\/][^>]*)?>/, "", seg[i])
      }
      seg[i] = fix_links(seg[i])
    }
    out = out (i > 1 ? "`" : "") seg[i]
  }
  return out
}

# Returns the fence marker a line opens or closes ("`3", "~4", ...) or "" when the line is not a fence.
function fence_of(line,    s, c, n) {
  s = line
  sub(/^[ \t]*/, "", s)
  c = substr(s, 1, 1)
  if (c != "`" && c != "~") return ""
  n = 0
  while (substr(s, n + 1, 1) == c) n++
  if (n < 3) return ""
  fence_rest = substr(s, n + 1)
  return c n
}

function emit(s) {
  if (pending && started) print ""
  pending = 0
  started = 1
  print s
}

BEGIN { in_fence = 0; in_comment = 0; in_table = 0; in_tag = 0; pending = 0; started = 0 }

{ sub(/\r$/, "") }

{
  mark = fence_of($0)
  if (in_fence) {
    if (mark != "" && substr(mark, 1, 1) == fence_char && substr(mark, 2) + 0 >= fence_len && fence_rest ~ /^[ \t]*$/) {
      in_fence = 0
    }
    emit($0)
    next
  }
  if (mark != "") {
    in_fence = 1
    fence_char = substr(mark, 1, 1)
    fence_len = substr(mark, 2) + 0
    emit($0)
    next
  }
}

in_comment { if (index($0, "-->") > 0) in_comment = 0; next }
/^[ \t]*<!--/ { if (index($0, "-->") == 0) in_comment = 1; next }

# An HTML table (the README uses one as an image strip with captions) has no Markdown equivalent here: drop it whole.
in_table { if ($0 ~ /<\/table>/) in_table = 0; next }
/^[ \t]*<table[ \t>]/ { if ($0 !~ /<\/table>/) in_table = 1; next }

in_tag { if (index($0, ">") > 0) in_tag = 0; next }
/^[ \t]*<[A-Za-z\/][^>]*$/ { in_tag = 1; next }

/^[ \t]*(<[^>]*>[ \t]*)+$/ && $0 !~ /^[ \t]*<https?:/ { next }

{
  line = strip_badges($0)
  if (line != $0) {
    sub(/^[ \t]+/, "", line)
    sub(/[ \t]+$/, "", line)
  }
  line = fix_prose(line)
  # Reference-style definitions: "[id]: relative/path"
  if (line ~ /^[ \t]*\[[^]^][^]]*\]:[ \t]*[A-Za-z0-9_.\/-]+(#[A-Za-z0-9_.-]*)?[ \t]*$/) {
    sub(/[ \t]*$/, "", line)
    target = line
    sub(/^[ \t]*\[[^]]+\]:[ \t]*/, "", target)
    line = substr(line, 1, length(line) - length(target)) absolute(target)
  }
  if (line ~ /^[ \t]*$/) {
    pending = 1
    next
  }
  emit(line)
}
AWK

# clean_md <file> <dir-of-file-inside-repo, "" or with trailing slash>
clean_md() {
  awk -v ROOT="$ROOT" -v BASE="$2" -v REPO="$REPO" -v BLOB="$BLOB" -v TREE="$TREE" -v RAW="$RAW" \
    -f "$WORK/clean.awk" "$1"
}

rule() {
  printf '\n---\n\n'
}

# ---------------------------------------------------------------------------------------------------------------
# Demo list. The scenes of the gallery are Dart data (`Demo(slug:, name:, description:, category:, ...)` in
# example/lib/demos/*_demo.dart, categories in the DemoCategory enum of example/lib/core/demo.dart). These two awk
# programs read those literals; fields are separated by the unit separator (\037).
#   categories.tsv   key, label, blurb                              in the order of the enum
#   demos.tsv        category key, name, description, run path, path of the source in the repository
# ---------------------------------------------------------------------------------------------------------------
cat > "$WORK/dart.awk" <<'AWK'
# Reads the Dart string literal whose opening quote is at s[pos]. Sets LIT to its value and LIT_END to the index
# after the closing quote (0 when the literal does not end on this line).
function read_literal(s, pos,    q, i, c, out) {
  q = substr(s, pos, 1)
  out = ""
  for (i = pos + 1; i <= length(s); i++) {
    c = substr(s, i, 1)
    if (c == "\\") {
      i++
      c = substr(s, i, 1)
      if (c == "n" || c == "t") c = " "
      out = out c
      continue
    }
    if (c == q) {
      LIT = out
      LIT_END = i + 1
      return 1
    }
    out = out c
  }
  LIT = out
  LIT_END = 0
  return 0
}

function is_quote(c) {
  return c == "'" || c == "\""
}

function trim(s) {
  sub(/^[ \t]+/, "", s)
  sub(/[ \t]+$/, "", s)
  return s
}

function clean(s) {
  gsub(/[\t\037]/, " ", s)
  return trim(s)
}
AWK

cat > "$WORK/categories.awk" <<'AWK'
# enum DemoCategory { basics('Basics', 'Bodies, gravity, friction and bounce'), ... ; }
/^[ \t]*enum[ \t]+DemoCategory/ { on = 1; next }
on && /^[ \t]*[a-z][A-Za-z0-9_]*\(/ {
  line = trim($0)
  paren = index(line, "(")
  key = substr(line, 1, paren - 1)
  rest = trim(substr(line, paren + 1))
  label = ""
  blurb = ""
  if (is_quote(substr(rest, 1, 1)) && read_literal(rest, 1)) {
    label = LIT
    rest = trim(substr(rest, LIT_END))
    sub(/^,[ \t]*/, "", rest)
    if (is_quote(substr(rest, 1, 1)) && read_literal(rest, 1)) blurb = LIT
  }
  if (label != "") printf "%s\037%s\037%s\n", key, clean(label), clean(blurb)
  if (line ~ /;[ \t]*$/) exit
  next
}
on && /^[ \t]*(const|final|}|;)/ { exit }
AWK

cat > "$WORK/demos.awk" <<'AWK'
function flush() {
  if (in_demo && name != "") {
    run = (slug != "" && DEMO_ROUTE != "") ? DEMO_ROUTE slug : ""
    printf "%s\037%s\037%s\037%s\037%s\n", category, clean(name), clean(description), run, rel
  }
  in_demo = 0
  name = ""
  description = ""
  slug = ""
  category = ""
  key = ""
}

function store() {
  if (key == "name" && name == "") name = value
  else if (key == "description" && description == "") description = value
  else if (key == "slug" && slug == "") slug = value
  key = ""
}

# Reads the string literal(s) at the start of text into `value`. A value can sit on the line after its key and can
# be several adjacent literals; `key` stays set while more may follow on the next line.
function take(text) {
  text = trim(text)
  while (is_quote(substr(text, 1, 1))) {
    if (!read_literal(text, 1)) {
      value = value LIT
      store()
      return
    }
    value = value LIT
    text = trim(substr(text, LIT_END))
  }
  if (text != "") store()
}

FNR == 1 {
  flush()
  rel = FILENAME
  if (index(rel, ROOT "/") == 1) rel = substr(rel, length(ROOT) + 2)
}

/^[ \t]*\/\// { next }

/(^|[^A-Za-z0-9_.])Demo\(/ && !/class |typedef |const Demo\(\{/ {
  flush()
  in_demo = 1
  next
}

!in_demo { next }

key != "" {
  if (is_quote(substr(trim($0), 1, 1))) {
    take($0)
    next
  }
  store()
}

/^[ \t]*(slug|name|description):/ {
  line = trim($0)
  colon = index(line, ":")
  key = substr(line, 1, colon - 1)
  value = ""
  take(substr(line, colon + 1))
  next
}

/^[ \t]*category:[ \t]*DemoCategory\./ {
  if (category == "") {
    category = $0
    sub(/^[ \t]*category:[ \t]*DemoCategory\./, "", category)
    sub(/[^A-Za-z0-9_].*$/, "", category)
  }
  next
}

END { flush() }
AWK

cat > "$WORK/render.awk" <<'AWK'
# Renders categories.tsv + demos.tsv as HTML (MODE=html, lines start with a tab that the caller turns into the
# indentation of the page) or Markdown (MODE=md).
function esc(s) {
  gsub(/&/, "\\&amp;", s)
  gsub(/</, "\\&lt;", s)
  gsub(/>/, "\\&gt;", s)
  return s
}

function source_url(path) {
  if (path ~ /\.dart$/) return (MODE == "html" ? BLOB : RAW) "/" path
  return TREE "/" path
}

function heading(label, blurb) {
  if (MODE == "html") {
    printf "\t<h3>%s%s</h3>\n", esc(label), (blurb != "" ? ": <small>" esc(blurb) "</small>" : "")
    printf "\t<ul>\n"
  } else {
    printf "\n## %s%s\n\n", label, (blurb != "" ? ": " blurb : "")
  }
}

function footer() {
  if (MODE == "html") printf "\t</ul>\n"
}

function item(i,    links) {
  if (MODE == "html") {
    links = ""
    if (drun[i] != "") links = "<a href=\"" esc(SITE drun[i]) "\">run it</a>, "
    links = links "<a href=\"" esc(source_url(drel[i])) "\">source</a>"
    printf "\t  <li><strong>%s</strong>%s (%s)</li>\n", esc(dname[i]), (ddesc[i] != "" ? ": " esc(ddesc[i]) : ""), links
  } else {
    links = (drun[i] != "" ? " Live: " SITE drun[i] : "") " Source: " source_url(drel[i])
    printf "- %s%s.%s\n", dname[i], (ddesc[i] != "" ? ": " ddesc[i] : ""), links
  }
}

BEGIN { FS = "\037" }

FILENAME == CATS {
  nc++
  ckey[nc] = $1
  clabel[nc] = $2
  cblurb[nc] = $3
  known[$1] = 1
  next
}

{
  nd++
  dcat[nd] = $1
  dname[nd] = $2
  ddesc[nd] = $3
  drun[nd] = $4
  drel[nd] = $5
}

END {
  for (c = 1; c <= nc; c++) {
    shown = 0
    for (i = 1; i <= nd; i++) {
      if (dcat[i] != ckey[c]) continue
      if (!shown) heading(clabel[c], cblurb[c])
      shown = 1
      item(i)
    }
    if (shown) footer()
  }
  shown = 0
  for (i = 1; i <= nd; i++) {
    if (dcat[i] in known) continue
    if (!shown) heading(nc > 0 ? "More" : "Scenes", "")
    shown = 1
    item(i)
  }
  if (shown) footer()
}
AWK

DEMOS_DIR="$ROOT/example/lib/demos"
: > "$WORK/categories.tsv"
: > "$WORK/demos.tsv"
if [ -d "$DEMOS_DIR" ]; then
  if [ -f "$ROOT/example/lib/core/demo.dart" ]; then
    awk -f "$WORK/dart.awk" -f "$WORK/categories.awk" "$ROOT/example/lib/core/demo.dart" > "$WORK/categories.tsv" || true
  fi

  # How the app addresses a scene: "/demo/<slug>" behind a hash unless it opts in to path URLs.
  RUN_PREFIX="/#"
  if grep -rq "usePathUrlStrategy" "$ROOT/example/lib" 2>/dev/null; then
    RUN_PREFIX=""
  fi
  DEMO_ROUTE=""
  if grep -rqF "'/demo/\$slug'" "$ROOT/example/lib" 2>/dev/null; then
    DEMO_ROUTE="$RUN_PREFIX/demo/"
  fi

  find "$DEMOS_DIR" -type f -name '*_demo.dart' | LC_ALL=C sort > "$WORK/demo-files.txt"
  if [ -s "$WORK/demo-files.txt" ]; then
    tr '\n' '\0' < "$WORK/demo-files.txt" \
      | xargs -0 awk -v ROOT="$ROOT" -v DEMO_ROUTE="$DEMO_ROUTE" -f "$WORK/dart.awk" -f "$WORK/demos.awk" \
        > "$WORK/demos.tsv" || : > "$WORK/demos.tsv"
  fi

  # The games are pages of their own, not Demos: one `GameInfo <name>Game = GameInfo(slug:, name:, tagline:, ...)`
  # per folder of example/lib/games, listed in the order of `gamesRegistry`.
  GAMES_DIR="$ROOT/example/lib/games"
  if [ -f "$GAMES_DIR/games_registry.dart" ]; then
    # The names between "gamesRegistry = <GameInfo>[" and "];".
    sed -n '/gamesRegistry = <GameInfo>\[/,/\];/p' "$GAMES_DIR/games_registry.dart" \
      | tr ',[]' '\n\n\n' | sed -n 's/^[[:space:]]*\([A-Za-z0-9_]*Game\)[[:space:]]*$/\1/p' > "$WORK/game-names.txt"
    while IFS= read -r game_var; do
      # The merge game is declared in the registry itself, not in a *_game.dart file: grep then finds nothing and
      # exits 1, which must not stop the script. It is listed by the block below.
      game_file="$(grep -rlE "GameInfo ${game_var} = GameInfo\(" "$GAMES_DIR" --include='*_game.dart' 2>/dev/null | head -n 1 || true)"
      [ -n "$game_file" ] || continue
      # The first slug, name and tagline after the declaration, written as single-quoted strings.
      game_field() {
        awk -v var="$game_var" -v key="$1" '
          index($0, "GameInfo " var " = GameInfo(") { on = 1 }
          on && match($0, "^[ \t]*" key ":[ \t]*\047") {
            value = substr($0, RSTART + RLENGTH)
            sub(/\047,?[ \t]*$/, "", value)
            print value
            exit
          }' "$game_file"
      }
      game_slug="$(game_field slug)"
      game_name="$(game_field name)"
      game_tagline="$(game_field tagline)"
      game_tagline="${game_tagline%.}" # the list adds its own full stop
      [ -n "$game_slug" ] && [ -n "$game_name" ] && [ -n "$game_tagline" ] || continue
      printf 'games\037%s\037A game built on matter_dart: %s\037%s\037%s\n' \
        "$game_name" "$game_tagline" "$RUN_PREFIX/game/$game_slug" "example/lib/games/$game_slug" >> "$WORK/demos.tsv"
    done < "$WORK/game-names.txt"
    grep -q "^games$(printf '\037')" "$WORK/categories.tsv" || printf 'games\037Games\037\n' >> "$WORK/categories.tsv"
  fi

  # The merge game is older and has a page and a route of its own.
  if [ -f "$ROOT/example/lib/games/suika/suika_page.dart" ] && ! grep -q "/demo/suika" "$WORK/demos.tsv"; then
    SUIKA_RUN=""
    if grep -rqF "'/suika'" "$ROOT/example/lib" 2>/dev/null; then
      SUIKA_RUN="$RUN_PREFIX/suika"
    fi
    printf 'games\037Suika\037A merge game built on matter_dart: drop fruits, merge matching ones and chase the melon\037%s\037%s\n' \
      "$SUIKA_RUN" "example/lib/games/suika" >> "$WORK/demos.tsv"
    grep -q "^games$(printf '\037')" "$WORK/categories.tsv" || printf 'games\037Games\037\n' >> "$WORK/categories.tsv"
  fi
fi

# render_demos html|md
render_demos() {
  [ -s "$WORK/demos.tsv" ] || return 0
  awk -v MODE="$1" -v CATS="$WORK/categories.tsv" -v SITE="$SITE" -v BLOB="$BLOB" -v TREE="$TREE" -v RAW="$RAW" \
    -f "$WORK/render.awk" "$WORK/categories.tsv" "$WORK/demos.tsv"
}

# ---------------------------------------------------------------------------------------------------------------
# index.md
# ---------------------------------------------------------------------------------------------------------------
clean_md "$README" "" > "$WORK/index.md"
if [ ! -s "$WORK/index.md" ]; then
  echo "gen_web_docs: cleaning README.md produced an empty file" >&2
  exit 1
fi

# ---------------------------------------------------------------------------------------------------------------
# llms-full.txt
# ---------------------------------------------------------------------------------------------------------------
VERSION=""
if [ -f "$ROOT/pubspec.yaml" ]; then
  VERSION="$(awk '/^version:/ { print $2; exit }' "$ROOT/pubspec.yaml")"
fi
TODAY="$(date -u +%Y-%m-%d)"

{
  echo "# matter_dart: full documentation"
  echo
  echo "> matter_dart is a 2D rigid-body physics engine for Flutter, a Dart port of Matter.js. This file is the whole"
  echo "> documentation in one place, for language models and other readers that want a single plain-text source:"
  echo "> the README (install, quick start, guide, units, Matter.js mapping), the cookbook and other guides, the"
  echo "> source of the runnable examples, the list of demo scenes and the latest release notes."
  echo
  if [ -n "$VERSION" ]; then
    echo "- Version: $VERSION"
  fi
  echo "- Generated: $TODAY (UTC) from $REPO"
  echo "- Install: \`flutter pub add matter_dart\`"
  echo "- Import: \`import 'package:matter_dart/matter_dart.dart';\`"
  echo "- Package: https://pub.dev/packages/matter_dart"
  echo "- API reference: https://pub.dev/documentation/matter_dart/latest/"
  echo "- Live demo: $SITE/"
  echo "- Short index of these docs: $SITE/llms.txt"
  echo
  echo "Each part below starts with a line \"# FILE:\" followed by the path of its source in the repository."

  rule
  echo "# FILE: README.md"
  echo
  cat "$WORK/index.md"

  for f in "$ROOT"/doc/*.md; do
    [ -f "$f" ] || continue
    rule
    echo "# FILE: doc/$(basename "$f")"
    echo
    clean_md "$f" "doc/"
  done

  if [ -f "$ROOT/example/example.md" ]; then
    rule
    echo "# FILE: example/example.md"
    echo
    clean_md "$ROOT/example/example.md" "example/"
  fi

  for f in "$ROOT"/example/lib/examples/*.dart; do
    [ -f "$f" ] || continue
    rule
    echo "# FILE: example/lib/examples/$(basename "$f")"
    echo
    echo "A complete single-file app. Run it with \`cd example && flutter run -t lib/examples/$(basename "$f")\`."
    echo
    echo '````dart'
    cat "$f"
    # make sure the closing fence starts on its own line
    [ -z "$(tail -c 1 "$f")" ] || echo
    echo '````'
  done

  if [ -s "$WORK/demos.tsv" ]; then
    rule
    echo "# Demo scenes in the live demo"
    echo
    echo "The gallery at $SITE/ runs these scenes. Each one is a small, self-contained file that builds a world from"
    echo "bodies, constraints and composites, and can be copied as a starting point."
    render_demos md
  fi

  if [ -f "$ROOT/CHANGELOG.md" ]; then
    awk '/^## / { n++ } n == 1' "$ROOT/CHANGELOG.md" > "$WORK/changelog-latest.md"
    if [ -s "$WORK/changelog-latest.md" ]; then
      rule
      echo "# FILE: CHANGELOG.md (latest release only; full history: $RAW/CHANGELOG.md)"
      echo
      clean_md "$WORK/changelog-latest.md" ""
    fi
  fi
} > "$WORK/llms-full.txt"

cp "$WORK/index.md" "$OUT_DIR/index.md"
cp "$WORK/llms-full.txt" "$OUT_DIR/llms-full.txt"
chmod 644 "$OUT_DIR/index.md" "$OUT_DIR/llms-full.txt"

echo "gen_web_docs: wrote $OUT_DIR/index.md ($(wc -c < "$OUT_DIR/index.md" | tr -d ' ') bytes)"
echo "gen_web_docs: wrote $OUT_DIR/llms-full.txt ($(wc -c < "$OUT_DIR/llms-full.txt" | tr -d ' ') bytes)"

# ---------------------------------------------------------------------------------------------------------------
# index.html: the landing text that is readable without JavaScript is written by hand, except for three parts that
# must follow the repository. They sit between "<!-- sync:NAME:begin ... -->" and "<!-- sync:NAME:end -->":
#   quick-start   the complete app of the README's "Quick start" section (its first ```dart block)
#   headless      the headless snippet of that section (the next ```dart block that calls engine.update())
#   demos         the scenes of the gallery, by category
# A part whose source cannot be found keeps its current content. The file is only rewritten when something changed,
# and any problem leaves it exactly as it was.
# ---------------------------------------------------------------------------------------------------------------
INDEX_HTML="$OUT_DIR/index.html"

sync_index_html() {
  local parts="$WORK/parts"
  mkdir -p "$parts" || return 1

  awk -v DIR="$parts" '
    /^```/ {
      if (!in_fence) {
        in_fence = 1
        lang = substr($0, 4)
        gsub(/[ \t]/, "", lang)
        buf = ""
        next
      }
      in_fence = 0
      if (in_section && lang == "dart") {
        if (!have_app) {
          have_app = 1
          if (index(buf, "runApp(") > 0) printf "%s", buf > (DIR "/quick-start.code")
        } else if (!have_headless && index(buf, "engine.update(") > 0) {
          have_headless = 1
          printf "%s", buf > (DIR "/headless.code")
        }
      }
      next
    }
    in_fence { buf = buf $0 "\n"; next }
    /^## / { in_section = (tolower($0) ~ /^## quick start[ \t]*$/) }
  ' "$README" || return 1

  local name
  for name in quick-start headless; do
    [ -s "$parts/$name.code" ] || continue
    awk '
      {
        gsub(/&/, "\\&amp;")
        gsub(/</, "\\&lt;")
        gsub(/>/, "\\&gt;")
        sub(/^\t/, "  ")
      }
      NR == 1 { printf "\t<pre><code class=\"language-dart\">%s", $0; next }
      { printf "\n%s", $0 }
      END { if (NR > 0) printf "</code></pre>\n" }
    ' "$parts/$name.code" > "$parts/$name.html" || return 1
  done

  render_demos html > "$parts/demos.html" || return 1

  awk -v DIR="$parts" '
    function part_name(line,    s) {
      s = line
      sub(/^.*<!-- sync:/, "", s)
      sub(/:(begin|end).*$/, "", s)
      return s
    }
    /<!-- sync:[a-z-]+:begin/ {
      if (inside != "") exit 3
      inside = part_name($0)
      print
      indent = $0
      sub(/<!--.*$/, "", indent)
      file = DIR "/" inside ".html"
      replaced = 0
      while ((getline line < file) > 0) {
        replaced = 1
        if (substr(line, 1, 1) == "\t") line = indent substr(line, 2)
        print line
      }
      close(file)
      next
    }
    /<!-- sync:[a-z-]+:end -->/ {
      if (inside == "" || part_name($0) != inside) exit 3
      inside = ""
      print
      next
    }
    inside != "" && replaced { next }
    { print }
    END { if (inside != "") exit 3 }
  ' "$INDEX_HTML" > "$WORK/index.html" || return 1

  [ -s "$WORK/index.html" ] || return 1
  grep -q '</html>' "$WORK/index.html" || return 1
  [ "$(grep -c '<!-- sync:' "$WORK/index.html")" = "$(grep -c '<!-- sync:' "$INDEX_HTML")" ] || return 1

  if ! cmp -s "$WORK/index.html" "$INDEX_HTML"; then
    cat "$WORK/index.html" > "$INDEX_HTML" || return 1
    echo "gen_web_docs: updated the generated parts of $INDEX_HTML"
  fi
}

if [ -f "$INDEX_HTML" ]; then
  if ! grep -q '<!-- sync:' "$INDEX_HTML"; then
    echo "gen_web_docs: warning: $INDEX_HTML has no <!-- sync:...--> markers; nothing was refreshed" >&2
  elif ! sync_index_html; then
    echo "gen_web_docs: warning: could not refresh the generated parts of $INDEX_HTML; it was left unchanged" >&2
  fi
fi

# ---------------------------------------------------------------------------------------------------------------
# Drift checks (warnings only) for what is still written by hand in index.html and llms.txt.
# ---------------------------------------------------------------------------------------------------------------
LLMS_TXT="$OUT_DIR/llms.txt"

# The minimum SDK sentence of the README ("Requires Flutter 3.29 / Dart 3.7 or newer.").
REQUIRES="$(sed -n 's/^Requires \(Flutter [0-9.]* \/ Dart [0-9.]*\).*$/\1/p' "$README" | sed -n '1p')"
if [ -n "$REQUIRES" ]; then
  for f in "$INDEX_HTML" "$LLMS_TXT"; do
    [ -f "$f" ] || continue
    if ! grep -q -F "$REQUIRES" "$f"; then
      echo "gen_web_docs: warning: $f does not say \"$REQUIRES\" as README.md does" >&2
    fi
  done
fi

if [ -f "$LLMS_TXT" ]; then
  # Every link into this repository (raw, blob or tree URL on the main branch) must point at a path that exists.
  tr '(' '\n' < "$LLMS_TXT" | tr ')' '\n' | while IFS= read -r url; do
    case "$url" in
      "$RAW"/*) path="${url#"$RAW"/}" ;;
      "$BLOB"/*) path="${url#"$BLOB"/}" ;;
      "$TREE"/*) path="${url#"$TREE"/}" ;;
      *) continue ;;
    esac
    path="${path%%#*}"
    if [ ! -e "$ROOT/$path" ]; then
      echo "gen_web_docs: warning: $LLMS_TXT links to $path, which does not exist in the repository" >&2
    fi
  done
fi
