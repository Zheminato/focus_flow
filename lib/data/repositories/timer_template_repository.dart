import '../../shared/models/timer_template.dart';

/// 计时模板数据访问接口。
abstract interface class TimerTemplateRepository {
  /// 全部模板：内置在前，个人模板按创建顺序
  List<TimerTemplate> readAll();

  TimerTemplate? findById(String id);

  void insert(TimerTemplate template);

  void update(TimerTemplate template);

  /// 删除模板。内置模板不允许删除，返回 false
  bool delete(String id);
}

/// 内存实现（测试与演示用）。
class InMemoryTimerTemplateRepository implements TimerTemplateRepository {
  InMemoryTimerTemplateRepository([List<TimerTemplate>? templates])
    : _templates = List<TimerTemplate>.of(templates ?? TimerTemplate.builtins());

  final List<TimerTemplate> _templates;

  @override
  List<TimerTemplate> readAll() {
    final List<TimerTemplate> sorted = List<TimerTemplate>.of(_templates)
      ..sort((TimerTemplate a, TimerTemplate b) {
        // 内置永远排前面：用户的模板再多，内置三个也要一眼能找到
        if (a.builtin != b.builtin) {
          return a.builtin ? -1 : 1;
        }
        return a.sortOrder.compareTo(b.sortOrder);
      });
    return List<TimerTemplate>.unmodifiable(sorted);
  }

  @override
  TimerTemplate? findById(String id) {
    for (final TimerTemplate template in _templates) {
      if (template.id == id) {
        return template;
      }
    }
    return null;
  }

  @override
  void insert(TimerTemplate template) {
    _templates.add(template);
  }

  @override
  void update(TimerTemplate template) {
    final int index = _templates.indexWhere(
      (TimerTemplate item) => item.id == template.id,
    );
    if (index != -1) {
      _templates[index] = template;
    }
  }

  @override
  bool delete(String id) {
    final int index = _templates.indexWhere((TimerTemplate item) => item.id == id);
    if (index == -1 || _templates[index].builtin) {
      return false;
    }
    _templates.removeAt(index);
    return true;
  }
}
