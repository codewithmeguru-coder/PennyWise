import 'package:cloud_firestore/cloud_firestore.dart';

import '../data/data_exception.dart';
import '../data/write_limit.dart';
import 'runway_plan.dart';

/// Read / write the user's one "Make it last" plan.
abstract class RunwayRepository {
  /// The plan, or null when there is none. Emits on every change.
  Stream<RunwayPlan?> watch();

  /// Creates or replaces the plan.
  Future<void> save(RunwayPlan plan);

  /// Stops the plan (removes it). Transactions are never touched.
  Future<void> delete();
}

/// [RunwayRepository] backed by `users/{uid}/plans/current` in Firestore.
class FirestoreRunwayRepository implements RunwayRepository {
  FirestoreRunwayRepository({
    required String uid,
    FirebaseFirestore? firestore,
  }) : _collection = (firestore ?? FirebaseFirestore.instance)
            .collection('users')
            .doc(uid)
            .collection('plans');

  final CollectionReference<Map<String, dynamic>> _collection;

  DocumentReference<Map<String, dynamic>> get _doc =>
      _collection.doc('current');

  @override
  Stream<RunwayPlan?> watch() => _doc
      .snapshots()
      .map((doc) {
        final data = doc.data();
        if (data == null) return null;
        final ids = data['incomeIds'];
        final end = RunwayPlan.parseDay(data['endDay']);
        if (ids is! List || end == null) return null;
        return RunwayPlan(
          incomeIds: [for (final id in ids) if (id is String) id],
          endDay: end,
        );
      })
      .handleError((Object e) => throw DataException.from(e));

  @override
  Future<void> save(RunwayPlan plan) async {
    try {
      // Each save claims one from today's edit limit, in the same write.
      await _collection.firestore.runTransaction((tx) async {
        await WriteLimit.claimEdit(
          tx,
          WriteLimit.editCounterOf(_collection),
          'plans/current',
        );
        tx.set(_doc, {
          'incomeIds': plan.incomeIds, // list of transaction ids, 1 to 30
          'endDay': plan.endDayId, // string "YYYY-MM-DD"
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });
    } on DataException {
      rethrow;
    } catch (e) {
      throw DataException.from(e);
    }
  }

  @override
  Future<void> delete() async {
    try {
      await _doc.delete();
    } catch (e) {
      throw DataException.from(e);
    }
  }
}
