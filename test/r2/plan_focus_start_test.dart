import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/features/timer/domain/timer_session_result.dart';
import 'package:focus_flow/shared/models/plan_focus_link.dart';
import 'package:focus_flow/shared/models/task_timer_config.dart';

import '../support/fake_clock.dart';

void main() {
  test(
    'plan-linked timer cannot overlap and settles only effective seconds',
    () {
      final clock = FakeClock();
      final results = <TimerSessionResult>[];
      final timer = TimerController(
        clock: clock,
        onSessionFinished: results.add,
      );
      addTearDown(timer.dispose);
      const plan = PlanFocusLink(planId: 'plan-A', titleSnapshot: '历史名称');
      const other = PlanFocusLink(planId: 'plan-B', titleSnapshot: '另一个任务');
      expect(timer.startForPlan(plan, TaskTimerConfig.stopwatch), isTrue);
      expect(timer.startForPlan(other, TaskTimerConfig.stopwatch), isFalse);
      clock.advance(const Duration(seconds: 40));
      timer.pause();
      clock.advance(const Duration(minutes: 10));
      timer.resume();
      clock.advance(const Duration(seconds: 26));
      timer.finish();
      expect(results.single.seconds, 66);
      expect(results.single.planLink, plan);
      timer.start(retainPlan: true);
      expect(timer.state.planLink, plan);
      clock.advance(const Duration(seconds: 61));
      timer.finish();
      timer.start();
      expect(timer.state.planLink, isNull);
      expect(results.length, 2);
    },
  );
}
