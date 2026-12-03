import 'package:flutter/material.dart';

import 'experiment.dart';
import 'frame_hud.dart';

void main() => runApp(const LimitPushApp());

class LimitPushApp extends StatelessWidget {
  const LimitPushApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Limit Push',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.deepOrange,
          brightness: Brightness.dark,
        ),
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Limit Push')),
      body: ListView(
        children: [
          for (final experiment in experiments)
            ListTile(
              leading: Icon(experiment.icon),
              title: Text(experiment.title),
              subtitle: Text(experiment.description),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ExperimentPage(experiment: experiment),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Hosts an experiment with the frame-timing HUD on top.
class ExperimentPage extends StatelessWidget {
  const ExperimentPage({super.key, required this.experiment});

  final Experiment experiment;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(experiment.title)),
      body: Stack(
        children: [
          Positioned.fill(child: Builder(builder: experiment.builder)),
          const Positioned(top: 8, left: 8, child: FrameHud()),
        ],
      ),
    );
  }
}
