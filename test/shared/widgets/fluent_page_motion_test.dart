import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/shared/widgets/fluent_page_motion.dart';

void main() {
  test(
    'Entrance ends the exit at 150 ms and translates 140 px over 300 ms',
    () {
      const motion = FluentPageMotion.entrance;
      expect(motion.milliseconds, 450);
      expect(motion.at(0, entering: false).opacity, 1);
      expect(motion.at(50, entering: false).opacity, closeTo(.957, .01));
      expect(motion.at(100, entering: true).opacity, 0);
      expect(motion.at(150, entering: false).opacity, 0);
      expect(motion.at(150, entering: true).opacity, 1);
      expect(motion.at(150, entering: true).translateY, 140);
      expect(
        motion.at(300, entering: true).translateY,
        inExclusiveRange(0, 140),
      );
      expect(motion.at(450, entering: true).translateY, 0);
    },
  );

  test('Drill In finishes the exit at 100 ms and enters at two rates', () {
    const motion = FluentPageMotion.drillIn;
    expect(motion.milliseconds, 783);
    expect(motion.at(0, entering: true).opacity, 0);
    expect(motion.at(0, entering: true).scale, .94);
    expect(motion.at(100, entering: false).opacity, 0);
    expect(motion.at(100, entering: false).scale, 1.04);
    expect(motion.at(333, entering: true).opacity, 1);
    expect(motion.at(333, entering: true).scale, inExclusiveRange(.94, 1));
    expect(motion.at(783, entering: true).scale, 1);
  });

  test('Drill Out starts the returning page at 1.06 and settles at 333 ms', () {
    const motion = FluentPageMotion.drillOut;
    expect(motion.milliseconds, 333);
    expect(motion.at(0, entering: true).opacity, 0);
    expect(motion.at(0, entering: true).scale, 1.06);
    expect(motion.at(50, entering: false).scale, inExclusiveRange(.96, 1));
    expect(motion.at(100, entering: false).opacity, 0);
    expect(motion.at(100, entering: false).scale, .96);
    expect(motion.at(333, entering: true).opacity, 1);
    expect(motion.at(333, entering: true).scale, 1);
  });

  test('Reduced motion uses an 83 ms linear fade in both directions', () {
    for (final motion in FluentPageMotion.values) {
      expect(motion.duration(reduced: true).inMilliseconds, 83);
      for (final entering in [true, false]) {
        final middle = motion.at(41.5, entering: entering, reduced: true);
        expect(middle.opacity, .5);
        expect(middle.translateY, 0);
        expect(middle.scale, 1);
        expect(
          motion.at(83, entering: entering, reduced: true).opacity,
          entering ? 1 : 0,
        );
      }
    }
  });
}
