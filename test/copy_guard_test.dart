import 'package:flutter_test/flutter_test.dart';

import 'package:focus_flow/shared/models/quadrant.dart';

import 'package:focus_flow/app/copy/lazy_copy.dart';
import 'package:focus_flow/app/copy/minimal_copy.dart';

import 'support/copy_snapshot.dart';

/// 统计某个词在整个文案集合里出现了多少次
int _count(List<String> texts, String word) {
  return texts.fold<int>(
    0,
    (int sum, String text) => sum + word.allMatches(text).length,
  );
}

void main() {
  final Map<String, String> lazy = copySnapshot(const LazyCopy());

  group('品牌表达', () {
    test('Slogan 与特色表达未被改写', () {
      const LazyCopy copy = LazyCopy();
      expect(copy.slogan, '专注不了一点——但待办还是得记');
      expect(copy.timerStatusFinished, '居然真的专注了？');
      expect(copy.timerFinishedMessage, contains('继续摆'));
      expect(copy.inboxTitle, '脑子漏水收集处');
    });

    test('四象限别名保留，且别名下方仍有真实分类', () {
      const LazyCopy copy = LazyCopy();
      expect(copy.quadrantName(Quadrant.urgentImportant), '天塌了');
      expect(copy.quadrantName(Quadrant.importantNotUrgent), '下次一定');
      expect(copy.quadrantName(Quadrant.urgentNotImportant), '别人让我干的');
      expect(copy.quadrantName(Quadrant.notUrgentNotImportant), '摸鱼区');

      for (final Quadrant quadrant in Quadrant.values) {
        // 玩笑不能盖掉象限原本含义：小字里必须出现真实分类名
        expect(copy.quadrantCaption(quadrant), contains(quadrant.label));
      }
    });
  });

  group('文案守则', () {
    test('除品牌 Slogan 外不使用破折号', () {
      lazy.forEach((String key, String value) {
        if (key == 'slogan') {
          return;
        }
        expect(
          value,
          isNot(contains('—')),
          reason: '$key 使用了破折号，请改成自然断句',
        );
      });
    });

    test('高频词出现次数在合理范围内', () {
      final List<String> corpus = lazy.values.toList();
      expect(_count(corpus, '坑'), lessThanOrEqualTo(1), reason: '「坑」的比喻已过度使用');
      expect(_count(corpus, '装'), lessThanOrEqualTo(1), reason: '「装」相关表达过多');
      expect(_count(corpus, '摆'), lessThanOrEqualTo(3), reason: '「摆烂」出现过于频繁');
      expect(_count(corpus, '摸鱼'), lessThanOrEqualTo(2), reason: '「摸鱼」出现过于频繁');
      expect(_count(corpus, '人类'), 0, reason: '不建议再使用「人类」这类自称');
      expect(_count(corpus, '努力'), 0, reason: '「努力」带有评价压力');
    });

    test('短操作文案控制在 18 个汉字以内', () {
      const List<String> buttonKeys = <String>[
        'cancel',
        'confirm',
        'undo',
        'delete',
        'timerStart',
        'timerPause',
        'timerRestart',
        'timerResetTooltip',
        'timerGiveUpConfirm',
        'timerGiveUpCancel',
        'inboxSubmit',
        'plansAddEntry',
        'planSheetSubmit',
        'homeViewAll',
        // V0.3.1 新增的按钮文案
        'timerResume',
        'timerFinishAction',
        'timerNextRound',
        'timerStartBreak',
        'timerStartLongBreak',
        'timerCustomDuration',
        'timerTaskPicker',
        'timerResetCurrentPhase',
        'timerResetAll',
        'taskEditSubmit',
        'taskDeleteTitle',
      ];
      for (final String key in buttonKeys) {
        final String text = lazy[key]!;
        final int cjk = RegExp(r'[\u4e00-\u9fa5]').allMatches(text).length;
        expect(cjk, lessThanOrEqualTo(18), reason: '$key 超过 18 个汉字：$text');
      }
    });

    test('两套风格覆盖同一组文案 Key，且都不为空', () {
      final Map<String, String> minimal = copySnapshot(const MinimalCopy());
      expect(lazy.keys, orderedEquals(minimal.keys));
      lazy.forEach((String key, String value) {
        expect(value.trim(), isNotEmpty, reason: '$key 不应为空');
      });
    });
  });

  group('状态语义', () {
    test('重置计时与结束本轮是两件不同的事', () {
      const LazyCopy copy = LazyCopy();
      // 重置只是归零，图标按钮的提示必须说清楚
      expect(copy.timerResetTooltip, '重置计时');
      expect(copy.timerResetTooltip, isNot(copy.timerGiveUpTitle));
      expect(copy.timerResetTooltip, isNot(copy.timerGiveUpConfirm));

      // 结束本轮会丢时间，必须说明后果
      expect(copy.timerGiveUpConfirm, '结束');
      expect(copy.timerGiveUpMessage, contains('清零'));
      expect(copy.timerGiveUpCancel, isNot(copy.timerGiveUpConfirm));
      // 暂停与继续是两种状态，不能共用一句话
      expect(copy.timerGiveUpCancel, isNot(copy.timerPause));
      expect(copy.timerPause, isNot(copy.timerStart));
    });

    test('空状态与进行中状态文案不重复', () {
      const LazyCopy copy = LazyCopy();
      expect(copy.statsAllocationEmpty, isNot(copy.statsInsightEmpty));
      expect(copy.inboxSubmit, isNot(copy.inboxComposerNote));
      expect(copy.inboxSubtitle, isNot(copy.inboxComposerNote));
      expect(copy.homeTaskEmptyTitle, isNot(contains('没干')));
    });

    test('完成数量与文案口径一致', () {
      const LazyCopy copy = LazyCopy();
      // 完成数大于零时不能写成「动了一件」
      expect(copy.homeEncouragement(0.2), isNot(contains('动了一件')));
      expect(copy.homeEncouragement(0.2), contains('几件'));
      expect(copy.homeEncouragement(1), isNot(contains('动了一件')));
      // 没有安排任务 ≠ 没有做任何事
      expect(copy.homeTaskEmptyTitle, contains('安排'));
    });

    test('结束、放弃、重置是三种不同的操作', () {
      const LazyCopy copy = LazyCopy();
      // 结束本次 = 记账；放弃本轮 = 清零；重置计时 = 归零重来
      expect(copy.timerFinishAction, isNot(copy.timerGiveUpConfirm));
      expect(copy.timerFinishMessage, contains('记'), reason: '结束要说明会记录时长');
      expect(copy.timerResetTooltip, isNot(copy.timerFinishAction));

      // 番茄钟的重置必须区分「本轮」和「整个循环」
      expect(copy.timerResetCurrentPhase, isNot(copy.timerResetAll));

      // 休息与下一轮是两个动作，不能共用一句话
      expect(copy.timerStartBreak, isNot(copy.timerNextRound));
      expect(copy.timerStartLongBreak, isNot(copy.timerStartBreak));
      expect(copy.timerBreakFinished, isNot(copy.timerStatusRunning));
    });

    test('三种计时模式和三种状态各有独立文案', () {
      const LazyCopy copy = LazyCopy();
      final Set<String> modes = <String>{
        copy.timerModeStopwatch,
        copy.timerModeCountdown,
        copy.timerModePomodoro,
      };
      expect(modes, hasLength(3), reason: '三种模式不能重名');

      final Set<String> states = <String>{
        copy.timerStatusIdle,
        copy.timerStatusRunning,
        copy.timerStatusPaused,
        copy.timerStatusFinished,
      };
      expect(states, hasLength(4), reason: '状态文案必须能区分');
    });
  });
}
