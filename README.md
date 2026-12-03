# limit_push

https://yogeshyogi1.github.io/limit_push/

A lab for pushing Flutter to its limits.

Run it on the iOS simulator (`flutter devices` lists the id):

    flutter run -d <simulator-id>

The simulator only supports debug mode, so treat its timings as rough.

## Adding an experiment

1. Create a widget in `lib/experiments/`.
2. Register it in the `experiments` list in `lib/experiment.dart`.

It then appears on the home page, gets the frame-timing HUD, and is covered by
the smoke test.

## Street bike

Drawn with Flutter GPU, which `FLTEnableFlutterGPU` in `ios/Runner/Info.plist`
turns on. `hook/build.dart` compiles `shaders/`, so restart `flutter run` after
changing a shader. The model in `lib/experiments/street_bike/model.dart` uses
the pixel coordinates of a side-view photo.

The sharp body creases are real edges in the model (`sharp` in `patch`), plus
facets traced from the photo in `detail.dart`. `assets/bike_relief.png` is fine
relief taken from the reference photos. To rebuild it, run
`swift tool/bike_relief/main.swift <right-side.png> <left-close-up.png> assets/bike_relief.png`.
The positions in that script only fit the original photos.

### Transformation

`Modeler.part` names the piece that follows, and cuts it into a left and a right
half. `transformation.dart` says where each piece goes on the robot and when
(`_docks`), when the robot's own parts unfold (`_unfolds`), and how its joints
move (`_body`). `robot.dart` models those parts. The vertex shader moves each
piece, so the mesh never changes. The light is baked once for the bike and once
for the robot, and blended in between.

To include it in a headless test, run
`flutter test --enable-impeller --enable-flutter-gpu`. Without those flags, the
smoke test only covers its error message.

### Stunts and lights

`stunt.dart` gives the position, lean, steering and wheel turns of the bike at
any moment of a stunt: ride, drift, wheelie, flip or rev. `effects.dart` paints the
light beam, turn signals, flames, smoke, dust, skid marks and sparks around the
3D image.

### Street race

Three laps against five AI riders, through a wet city at night. In `race/`:

- `race.dart` has the rules and the AI, and no drawing. The AI brakes for the
  bends it sees coming, rides round whatever is in its way, saves its nitro for
  the straights, and is held a little to the pace of the player.
- `track.dart` is the circuit, and `city.dart` builds all that stands along it.
- `figures.dart` makes lighter bikes out of the detailed one, the riders and the
  cars.
- `scene.dart` has the camera and everything that moves, `picture.dart` the sky
  and the glow, and `street_race.dart` the controls and the display.

`stage/` draws it, with Flutter GPU or with WebGL 2 on the web. The shaders are
`shaders/world.*` for the city and `shaders/bike.*` for the bikes.

Drag to steer, hold Brake while steering to drift, and hold Nitro. On a keyboard:
arrows, down, and space.

### Highway rush

A game with the same bike. `highway/ride.dart` has the rules and no drawing,
`scene.dart` paints the road and the traffic on the canvas with the camera of
the 3D bike, and `highway.dart` has the controls. Each row of traffic leaves a
lane free next to that of the row before, so there is always a way through.

### On the web

Browsers have no Flutter GPU and no isolates. `renderer_web.dart` draws the bike
with WebGL 2 and the same shaders, and `tool/web/bike_worker.dart` builds it in
web workers. `flutter run -d chrome` does not compile that worker, so build the
site with:

    tool/web/build.sh /limit_push/

The argument is the path it is served from. The result is in `build/web`, and
the `gh-pages` branch holds a copy of it.

## Particle storm simulators

The same math exists in four places, which must stay in step:
`lib/simulation/step_dart.dart`, `src/particles.c`,
`darwin/ParticlesApiImpl.swift` and `ParticlesApiImpl.kt`.

- **FFI:** `hook/build.dart` compiles the C code on every build.
- **Pigeon:** native interop (ffigen for Swift, jnigen for Kotlin), defined in
  `pigeons/particles.dart`.

### Regenerating Pigeon

jnigen reads compiled Kotlin, so after an API change:

1. Run `dart run pigeon --input pigeons/particles.dart`. The JNI step fails.
2. Update the Swift and Kotlin implementations.
3. In `android/`, with `JAVA_HOME` set to a JDK 17-21, run
   `./gradlew :app:compileReleaseKotlin -x compileFlutterBuildRelease`.
4. Run the Pigeon command again.

### Tests and timings

    flutter test
    flutter test integration_test -d <simulator-id>
