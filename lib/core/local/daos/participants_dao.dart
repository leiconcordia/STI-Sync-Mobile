import 'package:drift/drift.dart';
import '../app_database.dart';
import '../tables/cached_participants_table.dart';

part 'participants_dao.g.dart';

@DriftAccessor(tables: [CachedParticipants])
class ParticipantsDao extends DatabaseAccessor<AppDatabase> with _$ParticipantsDaoMixin {
  ParticipantsDao(AppDatabase db) : super(db);

  Future<void> upsertParticipants(List<CachedParticipantsCompanion> participants) async {
    await batch((batch) {
      batch.insertAllOnConflictUpdate(cachedParticipants, participants);
    });
  }

  Future<CachedParticipant?> getParticipantByStudentId(String studentId, String eventId) async {
    final list = await (select(cachedParticipants)
          ..where((t) => t.id.equals(studentId) & t.eventId.equals(eventId))
          ..limit(1))
        .get();
    return list.firstOrNull;
  }

  Future<CachedParticipant?> findParticipant({
    String? studentAuthUid,
    String? studentNumber,
    required String eventId,
  }) async {
    if (studentAuthUid != null && studentAuthUid.trim().isNotEmpty) {
      final byId = await (select(cachedParticipants)
            ..where((t) => t.id.equals(studentAuthUid.trim()) & t.eventId.equals(eventId))
            ..limit(1))
          .get();
      if (byId.isNotEmpty) return byId.first;
    }
    if (studentNumber != null && studentNumber.trim().isNotEmpty) {
      final cleanNum = studentNumber.trim();
      final byNum = await (select(cachedParticipants)
            ..where((t) => t.studentNumber.equals(cleanNum) & t.eventId.equals(eventId))
            ..limit(1))
          .get();
      if (byNum.isNotEmpty) return byNum.first;
    }
    return null;
  }

  Future<List<CachedParticipant>> getAllForEvent(String eventId) {
    return (select(cachedParticipants)..where((t) => t.eventId.equals(eventId))).get();
  }

  Future<int> getParticipantCount(String eventId) async {
    final list = await (select(cachedParticipants)..where((t) => t.eventId.equals(eventId))).get();
    return list.length;
  }

  Stream<List<CachedParticipant>> watchAllForEvent(String eventId) {
    return (select(cachedParticipants)..where((t) => t.eventId.equals(eventId))).watch();
  }


  Future<void> purgeEventParticipants(String eventId) {
    return (delete(cachedParticipants)..where((t) => t.eventId.equals(eventId))).go();
  }

  Future<bool> isQrUnlocked(String studentId, String eventId) async {
    final p = await getParticipantByStudentId(studentId, eventId);
    if (p == null) return false;
    return p.qrTicketUnlocked == 1;
  }
}
