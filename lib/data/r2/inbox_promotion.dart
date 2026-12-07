import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../shared/models/inbox_note.dart';
import '../../features/plans/r2/recurrence/recurrence_engine.dart';
import '../../shared/models/plan_entry.dart';
import '../sync/sync_change_log.dart';
import '../repositories/sqlite_focus_session_repository.dart';

enum R2InboxPromotionCode {
  applied,
  replayed,
  undone,
  alreadyUndone,
  missingReceipt,
  requestMismatch,
  noteChanged,
  planAlreadyExists,
  planChanged,
}

class R2InboxPromotionResult {
  const R2InboxPromotionResult(
    this.code,
    this.requestId, {
    this.planId,
    this.restoredNote,
  });
  final R2InboxPromotionCode code;
  final String requestId;
  final String? planId;
  final InboxNote? restoredNote;
}

/// Local plans/inbox transaction. Stores sync changes beside entities, but
/// never makes a network request. The owning repositories publish committed rows.
class R2InboxPromotion {
  R2InboxPromotion(this._db);
  final Database _db;
  static const _receipts = 'r2_inbox_promotion_receipts';

  Future<R2InboxPromotionResult> promote({
    required String requestId,
    required InboxNote expectedNote,
    required PlanEntry candidate,
    bool removeOriginal = true,
    PlanEntry? firstOccurrence,
  }) {
    _validateRequest(requestId);
    _validateCandidate(expectedNote, candidate, firstOccurrence);
    final note = _noteRow(expectedNote);
    final plan = _planRow(candidate);
    final expected = _fingerprint(note);
    final first = firstOccurrence == null ? null : _planRow(firstOccurrence);
    final written = _fingerprint(plan);
    final receiptPlan = first == null
        ? written
        : jsonEncode({
            'version': 2,
            'plan': written,
            'first': _fingerprint(first),
          });
    R2InboxPromotionResult result(R2InboxPromotionCode code) =>
        R2InboxPromotionResult(code, requestId, planId: candidate.id);

    return _db.transaction((tx) async {
      await _ensureReceipts(tx);
      final receipt = await _find(tx, _receipts, 'request_id', requestId);
      if (receipt != null) {
        if (receipt['note_row'] != expected ||
            receipt['plan_row'] != receiptPlan ||
            receipt['remove_original'] != (removeOriginal ? 1 : 0)) {
          return result(R2InboxPromotionCode.requestMismatch);
        }
        return result(
          receipt['undone'] == 1
              ? R2InboxPromotionCode.alreadyUndone
              : R2InboxPromotionCode.replayed,
        );
      }

      final captured = await _find(tx, 'inbox_notes', 'id', expectedNote.id);
      if (captured == null || _fingerprint(captured) != expected) {
        return result(R2InboxPromotionCode.noteChanged);
      }
      if (await _find(tx, 'plans', 'id', candidate.id) != null) {
        return result(R2InboxPromotionCode.planAlreadyExists);
      }

      await tx.insert(
        'plans',
        plan,
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
      await SyncChangeLog.upsert(
        tx,
        entity: 'plans',
        id: candidate.id,
        payload: candidate.toJson(),
      );
      if (firstOccurrence != null && first != null) {
        await tx.insert(
          'plans',
          first,
          conflictAlgorithm: ConflictAlgorithm.abort,
        );
        await SyncChangeLog.upsert(
          tx,
          entity: 'plans',
          id: firstOccurrence.id,
          payload: firstOccurrence.toJson(),
        );
      }
      if (removeOriginal) {
        final removed = await tx.delete(
          'inbox_notes',
          where: 'id = ?',
          whereArgs: [expectedNote.id],
        );
        if (removed != 1)
          throw StateError('Captured inbox note was not removed.');
        await SyncChangeLog.delete(tx, entity: 'notes', id: expectedNote.id);
      }
      final stored = await _find(tx, 'plans', 'id', candidate.id);
      if (stored == null ||
          _fingerprint(stored) != written ||
          (removeOriginal &&
              await _find(tx, 'inbox_notes', 'id', expectedNote.id) != null)) {
        throw StateError('Promotion did not persist the requested changes.');
      }
      await tx.insert(_receipts, {
        'request_id': requestId,
        'note_id': expectedNote.id,
        'plan_id': candidate.id,
        'note_row': expected,
        'plan_row': receiptPlan,
        'remove_original': removeOriginal ? 1 : 0,
      });
      return result(R2InboxPromotionCode.applied);
    });
  }

  Future<R2InboxPromotionResult> undo(String requestId) {
    _validateRequest(requestId);
    return _db.transaction((tx) async {
      await _ensureReceipts(tx);
      final receipt = await _find(tx, _receipts, 'request_id', requestId);
      if (receipt == null) {
        return R2InboxPromotionResult(
          R2InboxPromotionCode.missingReceipt,
          requestId,
        );
      }
      final planId = receipt['plan_id'] as String;
      final noteId = receipt['note_id'] as String;
      R2InboxPromotionResult result(R2InboxPromotionCode code) =>
          R2InboxPromotionResult(code, requestId, planId: planId);
      if (receipt['undone'] == 1)
        return result(R2InboxPromotionCode.alreadyUndone);

      final raw = receipt['plan_row'] as String;
      final snapshot = jsonDecode(raw) as Map<String, dynamic>;
      final expectedPlan = snapshot['version'] == 2
          ? snapshot['plan'] as String
          : raw;
      final expectedFirst = snapshot['version'] == 2
          ? snapshot['first'] as String
          : null;
      final plan = await _find(tx, 'plans', 'id', planId);
      if (plan == null || _fingerprint(plan) != expectedPlan) {
        return result(R2InboxPromotionCode.planChanged);
      }
      final escaped = Uri.encodeComponent(planId);
      final children = await tx.rawQuery(
        'SELECT * FROM plans WHERE instr(id, ?) = 1 OR instr(id, ?) = 1 LIMIT 2',
        [
          '${PlanEntry.occurrencePrefix}$escaped/',
          '${PlanEntry.chainPrefix}$escaped/',
        ],
      );
      if (expectedFirst == null && children.isNotEmpty ||
          expectedFirst != null &&
              (children.length != 1 ||
                  _fingerprint(children.single) != expectedFirst)) {
        return result(R2InboxPromotionCode.planChanged);
      }
      if (await SqliteFocusSessionRepository.hasPlanHistory(tx, planId) ||
          (expectedFirst != null &&
              await SqliteFocusSessionRepository.hasPlanHistory(
                tx,
                children.single['id'] as String,
              ))) {
        return result(R2InboxPromotionCode.planChanged);
      }
      final removed = receipt['remove_original'] == 1;
      if (removed && await _find(tx, 'inbox_notes', 'id', noteId) != null) {
        return result(R2InboxPromotionCode.noteChanged);
      }
      InboxNote? noteToPublish;
      if (removed) {
        final note = (jsonDecode(receipt['note_row'] as String) as Map)
            .cast<String, Object?>();
        await tx.insert(
          'inbox_notes',
          note,
          conflictAlgorithm: ConflictAlgorithm.abort,
        );
        noteToPublish = InboxNote(
          id: noteId,
          content: note['content'] as String,
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            note['created_at'] as int,
          ),
          category: note['category'] as String,
        );
        await SyncChangeLog.upsert(
          tx,
          entity: 'notes',
          id: noteId,
          payload: noteToPublish.toJson(),
        );
        final restored = await _find(tx, 'inbox_notes', 'id', noteId);
        if (restored == null || _fingerprint(restored) != receipt['note_row']) {
          throw StateError('Undo could not restore the captured note.');
        }
      }
      if (expectedFirst != null) {
        final childId = children.single['id'] as String;
        final childRemoved = await tx.delete(
          'plans',
          where: 'id = ?',
          whereArgs: [childId],
        );
        if (childRemoved != 1)
          throw StateError(
            'Undo did not remove the original unmodified first occurrence.',
          );
        await SyncChangeLog.delete(tx, entity: 'plans', id: childId);
      }
      final deleted = await tx.delete(
        'plans',
        where: 'id = ?',
        whereArgs: [planId],
      );
      if (deleted != 1 || await _find(tx, 'plans', 'id', planId) != null) {
        throw StateError('Undo could not retract the created plan.');
      }
      await SyncChangeLog.delete(tx, entity: 'plans', id: planId);
      await tx.update(
        _receipts,
        {'undone': 1},
        where: 'request_id = ?',
        whereArgs: [requestId],
      );
      return R2InboxPromotionResult(
        R2InboxPromotionCode.undone,
        requestId,
        planId: planId,
        restoredNote: noteToPublish,
      );
    });
  }

  static Future<void> _ensureReceipts(Transaction tx) => tx.execute('''
    CREATE TABLE IF NOT EXISTS $_receipts (
      request_id TEXT PRIMARY KEY,
      note_id TEXT NOT NULL,
      plan_id TEXT NOT NULL,
      note_row TEXT NOT NULL,
      plan_row TEXT NOT NULL,
      remove_original INTEGER NOT NULL,
      undone INTEGER NOT NULL DEFAULT 0
    )
  ''');

  static Future<Map<String, Object?>?> _find(
    Transaction tx,
    String table,
    String key,
    String id,
  ) async {
    final rows = await tx.query(
      table,
      where: '$key = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single;
  }

  static void _validateRequest(String id) {
    if (!RegExp(r'^[A-Za-z0-9_-]{1,80}$').hasMatch(id)) {
      throw ArgumentError('Invalid inbox-promotion request ID.');
    }
  }

  static void _validateCandidate(
    InboxNote note,
    PlanEntry plan,
    PlanEntry? first,
  ) {
    final title = plan.title.trim();
    final deadline = plan.effectiveDeadline;
    final rule = plan.recurrenceSpec == null
        ? null
        : RecurrenceRule.decode(plan.recurrenceSpec!);
    if (note.id.trim().isEmpty ||
        plan.id.trim().isEmpty ||
        plan.id != plan.id.trim() ||
        plan.title != title ||
        title.isEmpty ||
        title.length > 200 ||
        plan.status != PlanStatus.pending ||
        plan.seriesId != null ||
        plan.occurrenceDay != null ||
        plan.isExcluded ||
        PlanEntry.isReservedOccurrenceId(plan.id) ||
        (rule != null &&
            (plan.schedule != PlanSchedule.daily ||
                RecurrenceEngine.validate(rule, plan.at) != null)) ||
        ((rule?.frequency == RecurrenceFrequency.afterCompletion) !=
            (first != null)) ||
        (first != null &&
            (first.id != PlanEntry.chainOccurrenceId(plan.id, 1) ||
                first.seriesId != plan.id ||
                first.chainOrdinal != 1 ||
                first.status != PlanStatus.pending ||
                first.chainTouched ||
                first.at != plan.at ||
                first.occurrenceDay != plan.day ||
                first.isExcluded ||
                first.recurrenceSpec != null)) ||
        (plan.schedule == PlanSchedule.deadline && deadline == null) ||
        (plan.schedule == PlanSchedule.single && deadline != null) ||
        (deadline == null && plan.deadlineHasTime) ||
        (deadline != null && deadline.isBefore(plan.at))) {
      throw ArgumentError(
        'Inbox promotion requires a valid new planner entry.',
      );
    }
  }

  static Map<String, Object?> _noteRow(InboxNote note) => {
    'id': note.id,
    'content': note.content,
    'created_at': note.createdAt.millisecondsSinceEpoch,
    'category': note.category,
  };

  static Map<String, Object?> _planRow(PlanEntry plan) {
    final metadata = plan.plannerMetadata();
    return {
      'id': plan.id,
      'title': plan.title,
      'at': plan.at.millisecondsSinceEpoch,
      'note': plan.note,
      'quadrant': plan.quadrant.name,
      'is_done': 0,
      'created_at': plan.createdAt.millisecondsSinceEpoch,
      'planner_metadata': metadata.isEmpty ? null : jsonEncode(metadata),
    };
  }

  static String _fingerprint(Map<String, Object?> row) =>
      jsonEncode({for (final key in row.keys.toList()..sort()) key: row[key]});
}
