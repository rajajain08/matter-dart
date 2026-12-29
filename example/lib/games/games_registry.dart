import 'package:flutter/material.dart';

import 'bricks/bricks_game.dart';
import 'core/game.dart';
import 'puck/puck_game.dart';
import 'putt/putt_game.dart';
import 'rover/rover_game.dart';
import 'siege/siege_game.dart';
import 'tower/tower_game.dart';

/// The merge game, which has its own page (`games/suika/`) at `/suika`.
const GameInfo suikaGame = GameInfo(
  slug: 'suika',
  name: 'Suika',
  tagline: 'Drop fruits, merge matching ones, chase the melon.',
  description: 'Drop fruits into the jar. Two of a kind merge into the next bigger one.',
  icon: Icons.bubble_chart_rounded,
  accent: Color(0xFFF472B6),
  howToPlay: <String>['Move to aim, release to drop.'],
  uses: <String>['Bodies.circle', 'Engine.onCollisionStart'],
  sourceDir: 'suika',
  routeOverride: '/suika',
);

/// Every game of the gallery, in the order the home page shows them.
///
/// To add a game: create `games/<name>/<name>_game.dart` with a [PhysicsGame] subclass and a [GameInfo] that
/// creates it, and add the info to this list. The page, the route (`/game/<slug>`) and the home page card come
/// from the info.
final List<GameInfo> gamesRegistry = <GameInfo>[
  towerGame,
  siegeGame,
  puckGame,
  roverGame,
  puttGame,
  bricksGame,
  suikaGame,
];

/// The game with [slug], or null if there is none.
GameInfo? gameBySlug(String slug) {
  for (final GameInfo game in gamesRegistry) {
    if (game.slug == slug) return game;
  }
  return null;
}
