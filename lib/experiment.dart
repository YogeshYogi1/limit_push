import 'package:flutter/material.dart';

import 'experiments/bike_bot.dart';
import 'experiments/dragon.dart';
import 'experiments/eternal_dragon.dart';
import 'experiments/highway/highway.dart';
import 'experiments/particles.dart';
import 'experiments/race/street_race.dart';
import 'experiments/street_bike/street_bike.dart';

class Experiment {
  const Experiment({
    required this.title,
    required this.description,
    required this.icon,
    required this.builder,
  });

  final String title;
  final String description;
  final IconData icon;
  final WidgetBuilder builder;
}

/// Add new experiments here; the home page lists them automatically.
final List<Experiment> experiments = [
  Experiment(
    title: 'Particle storm',
    description: 'Up to 200k sprites in one drawRawAtlas call',
    icon: Icons.grain,
    builder: (_) => const ParticlesExperiment(),
  ),
  Experiment(
    title: 'Red dragon',
    description: '3D mesh, lighting and fire, rebuilt in Dart every frame',
    icon: Icons.local_fire_department,
    builder: (_) => const DragonExperiment(),
  ),
  Experiment(
    title: 'Eternal dragon',
    description: 'Anime-style serpent dragon that swims and watches you',
    icon: Icons.auto_awesome,
    builder: (_) => const EternalDragonExperiment(),
  ),
  Experiment(
    title: 'Bike bot',
    description: 'A street bike whose parts transform into a robot',
    icon: Icons.two_wheeler,
    builder: (_) => const BikeBotExperiment(),
  ),
  Experiment(
    title: 'Street bike',
    description: 'A detailed 3D bike that transforms into a robot',
    icon: Icons.sports_motorsports,
    builder: (_) => const StreetBikeExperiment(),
  ),
  Experiment(
    title: 'Highway rush',
    description: 'A game: weave the bike through traffic, transform and smash',
    icon: Icons.sports_esports,
    builder: (_) => const HighwayExperiment(),
  ),
  Experiment(
    title: 'Street race',
    description: 'A game: race five AI riders through a wet city at night',
    icon: Icons.sports_score,
    builder: (_) => const StreetRaceExperiment(),
  ),
];
