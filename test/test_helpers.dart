import 'package:flutter_test/flutter_test.dart';

/// Pumps frames until [condition] holds, instead of sleeping an arbitrary
/// duration and hoping async work (futures, streams) has landed.
///
/// Each iteration pumps one frame with no fake-time advance, which flushes
/// pending microtasks and stream deliveries deterministically. Fails the
/// test if the condition never becomes true, so a broken async flow is a
/// clear failure rather than a flaky timing race.
///
/// [frameInterval] is only for integration tests on a real device, where
/// frames run in real time and network responses need real waiting; the
/// loop still exits as soon as the condition holds.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  required String description,
  int maxFrames = 100,
  Duration frameInterval = Duration.zero,
}) async {
  for (var frame = 0; frame < maxFrames; frame++) {
    if (condition()) return;
    await tester.pump(frameInterval);
  }
  if (condition()) return;
  fail('Condition never became true after $maxFrames frames: $description');
}

Future<void> pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  int maxFrames = 100,
  Duration frameInterval = Duration.zero,
}) {
  return pumpUntil(
    tester,
    () => finder.evaluate().isNotEmpty,
    description: 'finder $finder',
    maxFrames: maxFrames,
    frameInterval: frameInterval,
  );
}
