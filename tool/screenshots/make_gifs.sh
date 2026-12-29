#!/usr/bin/env bash
# Turns the frames written by render_test.dart into the GIFs and still PNGs
# under screenshots/, and copies the social card to the demo site.
# Requires ffmpeg.
set -euo pipefail

cd "$(dirname "$0")/../.."
out=screenshots
mkdir -p "$out"

# name width colours: the hero is larger, the gallery tiles are compact.
gif() {
  local name=$1 width=$2 colours=$3
  local dir=build/screenshots/$name
  # Frames are every second 60 Hz step, so 30 fps plays back in real time.
  ffmpeg -y -loglevel error -framerate 30 -i "$dir/frame_%04d.png" \
    -vf "scale=$width:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=$colours:stats_mode=diff[p];[b][p]paletteuse=dither=none:diff_mode=rectangle" \
    "$out/$name.gif"
  # A still from two thirds of the way through.
  local count
  count=$(ls "$dir" | wc -l | tr -d ' ')
  cp "$(printf '%s/frame_%04d.png' "$dir" $((count * 2 / 3)))" "$out/$name.png"
  echo "$name: $(du -h "$out/$name.gif" | cut -f1 | tr -d ' ') gif"
}

gif wrecking_ball 640 48
gif bridge 400 32
gif plinko 400 32
gif cloth 400 16
gif car 400 32
gif newtons_cradle 400 32
gif mixed_shapes 400 32

# The games of the gallery, from clips recorded with
#   (cd example && flutter test tool/render_games_test.dart --dart-define=RECORD=8 --dart-define=RECORD_FROM=240)
# Skipped when no clips have been recorded. Clips are 30 frames a second; the GIFs keep every other frame.
game_gif() {
  local name=$1 colours=$2
  local dir=example/build/game_clips/$name
  [ -d "$dir" ] || return 0
  ffmpeg -y -loglevel error -framerate 30 -i "$dir/frame_%04d.png" \
    -vf "fps=15,scale=400:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=$colours:stats_mode=diff[p];[b][p]paletteuse=dither=none:diff_mode=rectangle" \
    "$out/game_$name.gif"
  # A still from two thirds of the way through, for pub.dev.
  local count
  count=$(ls "$dir" | wc -l | tr -d ' ')
  cp "$(printf '%s/frame_%04d.png' "$dir" $((count * 2 / 3)))" "$out/game_$name.png"
  echo "game_$name: $(du -h "$out/game_$name.gif" | cut -f1 | tr -d ' ') gif"
}

game_gif tower 48
game_gif siege 32
game_gif puck 48
game_gif rover 48
game_gif putt 32
game_gif bricks 32

cp build/screenshots/social_card.png "$out/social_card.png"
cp build/screenshots/social_card.png example/web/og.png
echo "social card copied to $out/social_card.png and example/web/og.png"
