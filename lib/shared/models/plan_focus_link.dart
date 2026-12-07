/// Immutable reference and display snapshot for a concrete planned occurrence.
/// It deliberately has no foreign-key dependency on the plan's continued existence.
class PlanFocusLink {
  const PlanFocusLink({required this.planId, required this.titleSnapshot});

  final String planId;
  final String titleSnapshot;

  Map<String, Object?> toJson() => {
    'planId': planId,
    'titleSnapshot': titleSnapshot,
  };

  static PlanFocusLink? fromJson(Object? data) {
    if (data is! Map) return null;
    final id = data['planId'];
    final title = data['titleSnapshot'];
    if (id is! String ||
        id.trim().isEmpty ||
        title is! String ||
        title.trim().isEmpty) {
      return null;
    }
    return PlanFocusLink(planId: id, titleSnapshot: title);
  }

  @override
  bool operator ==(Object other) =>
      other is PlanFocusLink &&
      other.planId == planId &&
      other.titleSnapshot == titleSnapshot;

  @override
  int get hashCode => Object.hash(planId, titleSnapshot);
}
