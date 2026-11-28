import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Clear temporary state only after Firebase accepted the permanent password.
Future<void> clearTemporaryPasswordState(
  FirebaseFirestore firestore, User user, DocumentReference studentRef,
) async {
  final refs = <String, DocumentReference>{studentRef.path: studentRef};
  final student = await studentRef.get();
  final studentData = student.data() as Map<String, dynamic>?;
  final studentId = studentData?['studentId'];
  if (studentId is String && studentId.isNotEmpty) {
    final officers = await firestore.collection('organization_officers').where('studentId', isEqualTo: studentId).get();
    for (final item in officers.docs) { refs[item.reference.path] = item.reference; }
  }
  for (final name in ['students', 'organization_officers', 'organization_advisers', 'institutional_signatories']) {
    for (final entry in {'authUid': user.uid, if (user.email != null) 'email': user.email!.trim().toLowerCase()}.entries) {
      final matches = await firestore.collection(name).where(entry.key, isEqualTo: entry.value).get();
      for (final item in matches.docs) { refs[item.reference.path] = item.reference; }
    }
  }
  if (refs.length > 450) throw StateError('Too many duplicate account records. Contact SAS.');
  final batch = firestore.batch();
  for (final ref in refs.values) {
    batch.update(ref, {
      'tempPass': null, 'requiresPasswordChange': false, 'resetInProgress': false,
      if (ref.parent.id == 'organization_officers') ...{'authUid': user.uid, 'email': user.email},
      'temporaryPassword': FieldValue.delete(), 'defaultPassword': FieldValue.delete(),
      'customPassword': FieldValue.delete(), 'passwordHash': FieldValue.delete(),
      'requiresChangePassword': FieldValue.delete(), 'updatedAt': FieldValue.serverTimestamp(),
    });
  }
  await batch.commit();
}
