import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:rxdart/rxdart.dart';
import '../../../core/constants/firestore_paths.dart';
import '../../auth/models/student_model.dart';
import '../models/organization_member_model.dart';
import '../models/organization_model.dart';
import '../models/organization_rules_model.dart';
import '../models/officer_appointment_model.dart';
import '../services/organization_eligibility_evaluator.dart';
import '../../dashboard/models/student_notification_model.dart';

/// Repository for student organization discovery, memberships, governance rules,
/// and officer assignments.
class OrganizationRepository {
  final FirebaseFirestore _firestore;

  OrganizationRepository({required FirebaseFirestore firestore})
      : _firestore = firestore;

  static int _membershipStatusPriority(String status) {
    switch (status.trim().toLowerCase()) {
      case 'active':
        return 4;
      case 'pending_removal':
        return 3;
      case 'pending':
        return 2;
      default:
        return 1;
    }
  }

  /// Fetches global organization membership rules from
  /// `system_settings/organization_rules`.
  Future<OrganizationRulesModel> fetchOrganizationRules() async {
    try {
      final doc = await _firestore
          .collection(FirestorePaths.systemSettings)
          .doc(FirestorePaths.organizationRulesDoc)
          .get();
      if (!doc.exists) return OrganizationRulesModel.unlimited;
      return OrganizationRulesModel.fromFirestore(doc.data());
    } catch (e) {
      debugPrint('OrganizationRepository: Error fetching org rules: $e');
      return OrganizationRulesModel.unlimited;
    }
  }

  /// Live stream of global organization membership rules.
  Stream<OrganizationRulesModel> watchOrganizationRules() {
    return _firestore
        .collection(FirestorePaths.systemSettings)
        .doc(FirestorePaths.organizationRulesDoc)
        .snapshots()
        .map((doc) => doc.exists
            ? OrganizationRulesModel.fromFirestore(doc.data())
            : OrganizationRulesModel.unlimited)
        .onErrorReturn(OrganizationRulesModel.unlimited);
  }

  /// Fetches all organization types from `/organization_types`.
  Future<Map<String, OrganizationTypeModel>> fetchOrganizationTypes() async {
    try {
      final snap = await _firestore
          .collection(FirestorePaths.organizationTypes)
          .get();
      final result = <String, OrganizationTypeModel>{};
      for (final doc in snap.docs) {
        result[doc.id] = OrganizationTypeModel.fromFirestore(doc.data(), doc.id);
      }
      return result;
    } catch (e) {
      debugPrint('OrganizationRepository: Error fetching org types: $e');
      return {};
    }
  }

  /// Live stream of organization types keyed by `typeId`.
  Stream<Map<String, OrganizationTypeModel>> watchOrganizationTypes() {
    return _firestore
        .collection(FirestorePaths.organizationTypes)
        .snapshots()
        .map((snap) {
          final result = <String, OrganizationTypeModel>{};
          for (final doc in snap.docs) {
            result[doc.id] =
                OrganizationTypeModel.fromFirestore(doc.data(), doc.id);
          }
          return result;
        })
        .onErrorReturn({});
  }

  /// Resolves the student's canonical department from `/students/{uid}` with
  /// fallback via `/courses` (`courseId` / `courseCode` -> `course.departmentId`)
  /// and `/departments/{departmentId}` for code/name enrichment.
  Future<ResolvedStudentDepartment> resolveStudentDepartment(
    StudentModel student,
  ) async {
    String deptId = student.departmentId.trim();
    String deptCode = student.departmentCode.trim();
    String deptName = student.departmentName.trim();

    // Fallback 1: Resolve departmentId via /courses when missing on student doc
    if (deptId.isEmpty) {
      Map<String, dynamic>? courseData;
      final courseId = student.courseId.trim();
      final courseCode = student.courseCode.trim();

      if (courseId.isNotEmpty) {
        try {
          final doc = await _firestore
              .collection(FirestorePaths.courses)
              .doc(courseId)
              .get();
          if (doc.exists) {
            courseData = doc.data();
          }
        } catch (e) {
          debugPrint('OrganizationRepository: Course doc lookup failed: $e');
        }
      }

      if (courseData == null && courseCode.isNotEmpty) {
        try {
          final byCode = await _firestore
              .collection(FirestorePaths.courses)
              .where('code', isEqualTo: courseCode)
              .limit(1)
              .get();
          if (byCode.docs.isNotEmpty) {
            courseData = byCode.docs.first.data();
          } else {
            final byCourseCode = await _firestore
                .collection(FirestorePaths.courses)
                .where('courseCode', isEqualTo: courseCode)
                .limit(1)
                .get();
            if (byCourseCode.docs.isNotEmpty) {
              courseData = byCourseCode.docs.first.data();
            }
          }
        } catch (e) {
          debugPrint('OrganizationRepository: Course code query failed: $e');
        }
      }

      if (courseData != null) {
        deptId = ((courseData['departmentId'] as String?) ??
                (courseData['department_id'] as String?) ??
                '')
            .trim();
        if (deptCode.isEmpty) {
          deptCode = ((courseData['departmentCode'] as String?) ??
                  (courseData['department_code'] as String?) ??
                  '')
              .trim();
        }
        if (deptName.isEmpty) {
          deptName = ((courseData['departmentName'] as String?) ??
                  (courseData['department_name'] as String?) ??
                  (courseData['department'] as String?) ??
                  '')
              .trim();
        }
      }
    }

    // Fallback 2: Enrich department code/name from /departments/{deptId}
    if (deptId.isNotEmpty && (deptCode.isEmpty || deptName.isEmpty)) {
      try {
        final deptDoc = await _firestore
            .collection(FirestorePaths.departments)
            .doc(deptId)
            .get();
        if (deptDoc.exists) {
          final d = deptDoc.data() ?? {};
          if (deptCode.isEmpty) {
            deptCode = ((d['code'] as String?) ??
                    (d['departmentCode'] as String?) ??
                    (d['acronym'] as String?) ??
                    '')
                .trim();
          }
          if (deptName.isEmpty) {
            deptName = ((d['name'] as String?) ??
                    (d['departmentName'] as String?) ??
                    '')
                .trim();
          }
        }
      } catch (e) {
        debugPrint('OrganizationRepository: Department lookup failed: $e');
      }
    }

    return ResolvedStudentDepartment(
      departmentId: deptId,
      departmentCode: deptCode,
      departmentName: deptName,
    );
  }

  /// Live stream of active, pending_removal, and pending organization memberships
  /// for a student Auth UID and/or Student ID Number.
  Stream<List<OrganizationMemberModel>> watchStudentOrganizations(
    String studentAuthUid, {
    String? studentIdNumber,
  }) {
    if (studentAuthUid.isEmpty &&
        (studentIdNumber == null || studentIdNumber.isEmpty)) {
      return Stream.value([]);
    }

    final queryStreams = <Stream<QuerySnapshot>>[];

    void addQueriesForId(String id) {
      if (id.isEmpty) return;
      // organization_members
      queryStreams.add(_firestore
          .collection(FirestorePaths.organizationMembers)
          .where('studentAuthUid', isEqualTo: id)
          .snapshots());
      queryStreams.add(_firestore
          .collection(FirestorePaths.organizationMembers)
          .where('authUid', isEqualTo: id)
          .snapshots());
      queryStreams.add(_firestore
          .collection(FirestorePaths.organizationMembers)
          .where('studentId', isEqualTo: id)
          .snapshots());
      queryStreams.add(_firestore
          .collection(FirestorePaths.organizationMembers)
          .where('student_id', isEqualTo: id)
          .snapshots());
      // organization_officers
      queryStreams.add(_firestore
          .collection(FirestorePaths.organizationOfficers)
          .where('studentAuthUid', isEqualTo: id)
          .snapshots());
      queryStreams.add(_firestore
          .collection(FirestorePaths.organizationOfficers)
          .where('authUid', isEqualTo: id)
          .snapshots());
      queryStreams.add(_firestore
          .collection(FirestorePaths.organizationOfficers)
          .where('studentId', isEqualTo: id)
          .snapshots());
      queryStreams.add(_firestore
          .collection(FirestorePaths.organizationOfficers)
          .where('student_id', isEqualTo: id)
          .snapshots());
    }

    addQueriesForId(studentAuthUid);
    if (studentIdNumber != null &&
        studentIdNumber.isNotEmpty &&
        studentIdNumber != studentAuthUid) {
      addQueriesForId(studentIdNumber);
    }

    return Rx.combineLatest<QuerySnapshot, List<DocumentSnapshot>>(
      queryStreams,
      (snapshots) {
        final docsMap = <String, DocumentSnapshot>{};
        for (final snap in snapshots) {
          for (final doc in snap.docs) {
            docsMap['${doc.reference.parent.id}/${doc.id}'] = doc;
          }
        }
        return docsMap.values.toList();
      },
    ).asyncMap((allDocs) async {
      return _buildMemberModelsFromDocs(
        allDocs,
        studentAuthUid: studentAuthUid,
        studentIdNumber: studentIdNumber,
        includeInactiveStatuses: false,
      );
    });
  }

  /// Helper that turns raw `organization_members` & `organization_officers`
  /// docs into deduplicated [OrganizationMemberModel] records enriched with
  /// live organization metadata (`typeId`, `typeName`, `isActiveForMembership`).
  Future<List<OrganizationMemberModel>> _buildMemberModelsFromDocs(
    List<DocumentSnapshot> allDocs, {
    required String studentAuthUid,
    String? studentIdNumber,
    required bool includeInactiveStatuses,
  }) async {
    final memberDocs = <DocumentSnapshot>[];
    final officerDocs = <DocumentSnapshot>[];

    for (final doc in allDocs) {
      if (doc.reference.parent.id == FirestorePaths.organizationOfficers) {
        officerDocs.add(doc);
      } else {
        memberDocs.add(doc);
      }
    }

    final orgCache = <String, OrganizationModel?>{};
    Future<OrganizationModel?> getOrg(String orgId) async {
      if (orgCache.containsKey(orgId)) return orgCache[orgId];
      try {
        final orgDoc = await _firestore
            .collection(FirestorePaths.organizations)
            .doc(orgId)
            .get();
        if (!orgDoc.exists) {
          orgCache[orgId] = null;
          return null;
        }
        final parsed =
            OrganizationModel.fromFirestore(orgDoc.data() ?? {}, orgDoc.id);
        orgCache[orgId] = parsed;
        return parsed;
      } catch (e) {
        debugPrint('OrganizationRepository: Error fetching org $orgId: $e');
        orgCache[orgId] = null;
        return null;
      }
    }

    final byOrgId = <String, OrganizationMemberModel>{};

    for (final doc in memberDocs) {
      try {
        final data = doc.data() as Map<String, dynamic>? ?? {};
        final orgId = ((data['organizationId'] as String?) ??
                (data['organization_id'] as String?) ??
                '')
            .trim();
        final status = ((data['status'] as String?) ?? 'active').trim();
        final statusLower = status.toLowerCase();

        if (orgId.isEmpty) continue;
        if (!includeInactiveStatuses &&
            statusLower != 'active' &&
            statusLower != 'pending_removal' &&
            statusLower != 'pending') {
          continue;
        }

        final existing = byOrgId[orgId];
        if (existing != null &&
            _membershipStatusPriority(existing.status) >=
                _membershipStatusPriority(status)) {
          continue;
        }

        final org = await getOrg(orgId);
        final isOrgActive = org != null && org.isActiveForMembership;

        // Skip deleted/archived organizations for UI display list
        if (!includeInactiveStatuses && !isOrgActive) {
          continue;
        }

        // Check if active/pending officer record exists for this member or student in this org
        bool isValidOfficerDoc(DocumentSnapshot d) {
          final od = d.data() as Map<String, dynamic>? ?? {};
          final appStatus = ((od['appointmentStatus'] as String?) ?? '')
              .trim()
              .toLowerCase();
          return od['isActive'] != false && appStatus != 'declined';
        }

        DocumentSnapshot? officerDoc;
        final matchingOfficerFromStream = officerDocs.where((d) {
          final od = d.data() as Map<String, dynamic>? ?? {};
          return (od['organizationId'] == orgId ||
                  od['organization_id'] == orgId) &&
              isValidOfficerDoc(d);
        });

        if (matchingOfficerFromStream.isNotEmpty) {
          officerDoc = matchingOfficerFromStream.first;
        }

        if (officerDoc == null) {
          final officerSnap1 = await _firestore
              .collection(FirestorePaths.organizationOfficers)
              .where('memberId', isEqualTo: doc.id)
              .limit(3)
              .get();
          final valid1 = officerSnap1.docs.where(isValidOfficerDoc);
          if (valid1.isNotEmpty) {
            officerDoc = valid1.first;
          }
        }

        if (officerDoc == null && studentAuthUid.isNotEmpty) {
          final officerSnap2 = await _firestore
              .collection(FirestorePaths.organizationOfficers)
              .where('studentId', isEqualTo: studentAuthUid)
              .where('organizationId', isEqualTo: orgId)
              .limit(3)
              .get();
          final valid2 = officerSnap2.docs.where(isValidOfficerDoc);
          if (valid2.isNotEmpty) {
            officerDoc = valid2.first;
          }
        }

        if (officerDoc == null &&
            studentIdNumber != null &&
            studentIdNumber.isNotEmpty) {
          final officerSnap3 = await _firestore
              .collection(FirestorePaths.organizationOfficers)
              .where('studentId', isEqualTo: studentIdNumber)
              .where('organizationId', isEqualTo: orgId)
              .limit(3)
              .get();
          final valid3 = officerSnap3.docs.where(isValidOfficerDoc);
          if (valid3.isNotEmpty) {
            officerDoc = valid3.first;
          }
        }

        final officerData = officerDoc?.data() as Map<String, dynamic>? ?? {};
        final rawAppStatus = ((officerData['appointmentStatus'] as String?) ?? '')
            .trim()
            .toLowerCase();
        final appointmentStatus = officerDoc != null
            ? (rawAppStatus.isNotEmpty ? rawAppStatus : 'accepted')
            : null;
        final isOfficerConfirmed =
            (officerDoc != null && appointmentStatus == 'accepted') ||
                (officerDoc == null && (data['isOfficer'] as bool? ?? false));
        final rawRoleName = ((officerData['roleName'] as String?) ??
                (officerData['position'] as String?) ??
                (officerData['role'] as String?) ??
                '')
            .trim();
        final position = rawRoleName.isNotEmpty
            ? rawRoleName
            : (isOfficerConfirmed ? 'Officer' : 'Member');

        byOrgId[orgId] = OrganizationMemberModel(
          id: doc.id,
          organizationId: orgId,
          organizationName: org?.name ?? 'Organization',
          organizationAcronym: org?.acronym ?? '',
          organizationTypeId: org?.typeId ?? '',
          organizationTypeName: org?.typeName ?? '',
          isOrganizationActive: isOrgActive,
          logoUrl: org?.logoUrl,
          role: position,
          isOfficer: isOfficerConfirmed,
          officerId: officerDoc?.id,
          appointmentStatus: appointmentStatus,
          status: status,
        );
      } catch (e) {
        debugPrint(
            'OrganizationRepository: Error parsing org member ${doc.id}: $e');
      }
    }

    // Also process officers added directly to organization_officers without a separate member doc
    for (final offDoc in officerDocs) {
      try {
        final offData = offDoc.data() as Map<String, dynamic>? ?? {};
        final rawAppStatus = ((offData['appointmentStatus'] as String?) ?? '')
            .trim()
            .toLowerCase();
        if (offData['isActive'] == false || rawAppStatus == 'declined') {
          continue;
        }
        final orgId = ((offData['organizationId'] as String?) ??
                (offData['organization_id'] as String?) ??
                '')
            .trim();
        if (orgId.isEmpty || byOrgId.containsKey(orgId)) continue;

        final offStatus =
            ((offData['status'] as String?) ?? 'active').trim().toLowerCase();
        if (!includeInactiveStatuses &&
            offStatus != 'active' &&
            offStatus != 'pending_removal') {
          continue;
        }

        final org = await getOrg(orgId);
        final isOrgActive = org != null && org.isActiveForMembership;
        if (!includeInactiveStatuses && !isOrgActive) continue;

        final appointmentStatus =
            rawAppStatus.isNotEmpty ? rawAppStatus : 'accepted';
        final rawRoleName = ((offData['roleName'] as String?) ??
                (offData['position'] as String?) ??
                (offData['role'] as String?) ??
                '')
            .trim();
        final position = rawRoleName.isNotEmpty ? rawRoleName : 'Officer';

        byOrgId[orgId] = OrganizationMemberModel(
          id: offDoc.id,
          organizationId: orgId,
          organizationName: org?.name ?? 'Organization',
          organizationAcronym: org?.acronym ?? '',
          organizationTypeId: org?.typeId ?? '',
          organizationTypeName: org?.typeName ?? '',
          isOrganizationActive: isOrgActive,
          logoUrl: org?.logoUrl,
          role: position,
          isOfficer: appointmentStatus == 'accepted',
          officerId: offDoc.id,
          appointmentStatus: appointmentStatus,
          status: offStatus.isEmpty ? 'active' : offStatus,
        );
      } catch (e) {
        debugPrint(
            'OrganizationRepository: Error parsing direct officer ${offDoc.id}: $e');
      }
    }

    return byOrgId.values.toList();
  }

  /// Fresh one-shot query of all membership & officer records for [student]
  /// used to re-validate Global and Per-Type limits right before Firestore write.
  Future<List<OrganizationMemberModel>> fetchStudentMembershipsFresh(
    StudentModel student,
  ) async {
    final ids = <String>{
      if (student.id.trim().isNotEmpty) student.id.trim(),
      if (student.authUid.trim().isNotEmpty) student.authUid.trim(),
      if (student.studentId.trim().isNotEmpty) student.studentId.trim(),
    };
    if (ids.isEmpty) return [];

    final futures = <Future<QuerySnapshot>>[];
    for (final id in ids) {
      futures.add(_firestore
          .collection(FirestorePaths.organizationMembers)
          .where('studentAuthUid', isEqualTo: id)
          .get());
      futures.add(_firestore
          .collection(FirestorePaths.organizationMembers)
          .where('authUid', isEqualTo: id)
          .get());
      futures.add(_firestore
          .collection(FirestorePaths.organizationMembers)
          .where('studentId', isEqualTo: id)
          .get());
      futures.add(_firestore
          .collection(FirestorePaths.organizationMembers)
          .where('student_id', isEqualTo: id)
          .get());
      futures.add(_firestore
          .collection(FirestorePaths.organizationOfficers)
          .where('studentAuthUid', isEqualTo: id)
          .get());
      futures.add(_firestore
          .collection(FirestorePaths.organizationOfficers)
          .where('studentId', isEqualTo: id)
          .get());
    }

    final snapshots = await Future.wait(futures);
    final docsMap = <String, DocumentSnapshot>{};
    for (final snap in snapshots) {
      for (final doc in snap.docs) {
        docsMap['${doc.reference.parent.id}/${doc.id}'] = doc;
      }
    }

    return _buildMemberModelsFromDocs(
      docsMap.values.toList(),
      studentAuthUid: student.id,
      studentIdNumber: student.studentId,
      includeInactiveStatuses: true,
    );
  }

  /// Fetches all active (non-archived, non-deleted) organizations available
  /// for discovery, enriched with organization type names.
  Future<List<OrganizationModel>> fetchAllOrganizations({
    Map<String, OrganizationTypeModel>? organizationTypes,
  }) async {
    try {
      final results = await Future.wait([
        _firestore.collection(FirestorePaths.organizations).get(),
        if (organizationTypes == null)
          fetchOrganizationTypes()
        else
          Future.value(organizationTypes),
      ]);

      final snap = results[0] as QuerySnapshot<Map<String, dynamic>>;
      final typesMap = results[1] as Map<String, OrganizationTypeModel>;

      final orgs = <OrganizationModel>[];
      for (final doc in snap.docs) {
        var org = OrganizationModel.fromFirestore(doc.data(), doc.id);
        if (!org.isActiveForMembership) continue;

        if (org.typeId.isNotEmpty && org.typeName.isEmpty) {
          final type = typesMap[org.typeId];
          if (type != null) {
            org = org.copyWith(typeName: type.name);
          }
        }
        orgs.add(org);
      }

      orgs.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return orgs;
    } catch (e) {
      debugPrint('OrganizationRepository: Error fetching organizations: $e');
      return [];
    }
  }

  /// Fetches a single organization by document ID (for detail view).
  Future<OrganizationModel?> fetchOrganizationById(String organizationId) async {
    if (organizationId.trim().isEmpty) return null;
    try {
      final doc = await _firestore
          .collection(FirestorePaths.organizations)
          .doc(organizationId.trim())
          .get();
      if (!doc.exists) return null;
      var org = OrganizationModel.fromFirestore(doc.data() ?? {}, doc.id);
      if (org.typeId.isNotEmpty && org.typeName.isEmpty) {
        final typeDoc = await _firestore
            .collection(FirestorePaths.organizationTypes)
            .doc(org.typeId)
            .get();
        if (typeDoc.exists) {
          final type =
              OrganizationTypeModel.fromFirestore(typeDoc.data() ?? {}, typeDoc.id);
          org = org.copyWith(typeName: type.name);
        }
      }
      return org;
    } catch (e) {
      debugPrint('OrganizationRepository: Error fetching org $organizationId: $e');
      return null;
    }
  }

  /// Sends a join request for a student to join an organization.
  /// Re-fetches and re-validates all 3 rules (Department Eligibility, Global Cap,
  /// and Per-Organization-Type Cap) live from Firestore before writing.
  Future<void> joinOrganization({
    required StudentModel student,
    required String organizationId,
  }) async {
    final authUid = student.id.trim();
    final officialStudentId = student.studentId.trim().isNotEmpty
        ? student.studentId.trim()
        : authUid;

    if (authUid.isEmpty || organizationId.trim().isEmpty) {
      throw Exception('Student ID or Organization ID is missing.');
    }

    // Re-fetch all live validation inputs right before writing to prevent stale UI bypass
    final orgDocFuture = _firestore
        .collection(FirestorePaths.organizations)
        .doc(organizationId)
        .get();
    final rulesFuture = fetchOrganizationRules();
    final typesFuture = fetchOrganizationTypes();
    final deptFuture = resolveStudentDepartment(student);
    final membershipsFuture = fetchStudentMembershipsFresh(student);

    final orgDoc = await orgDocFuture;
    if (!orgDoc.exists) {
      throw Exception('Organization not found.');
    }

    final rules = await rulesFuture;
    final orgTypes = await typesFuture;
    final resolvedDept = await deptFuture;
    final freshMemberships = await membershipsFuture;

    var targetOrg = OrganizationModel.fromFirestore(orgDoc.data() ?? {}, orgDoc.id);
    if (targetOrg.typeId.isNotEmpty && targetOrg.typeName.isEmpty) {
      final type = orgTypes[targetOrg.typeId];
      if (type != null) {
        targetOrg = targetOrg.copyWith(typeName: type.name);
      }
    }

    final evaluation = OrganizationEligibilityEvaluator.evaluate(
      targetOrg: targetOrg,
      studentDepartment: resolvedDept,
      studentMemberships: freshMemberships,
      rules: rules,
      organizationTypes: orgTypes,
    );

    if (!evaluation.canApply) {
      throw Exception(
        evaluation.message ?? 'You are not eligible to apply to this organization.',
      );
    }

    final studentFullName = '${student.firstName} ${student.lastName}'.trim();

    // Write new document with exact web admin schema + status: "pending"
    await _firestore.collection(FirestorePaths.organizationMembers).add({
      'addedBy': 'self',
      'authUid': authUid,
      'contactNumber': student.contactNumber,
      'course': student.courseCode,
      'createdAt': FieldValue.serverTimestamp(),
      'dateJoined': FieldValue.serverTimestamp(),
      'department': resolvedDept.departmentName.isNotEmpty
          ? resolvedDept.departmentName
          : student.departmentName,
      if (resolvedDept.departmentId.isNotEmpty)
        'departmentId': resolvedDept.departmentId,
      if (resolvedDept.departmentCode.isNotEmpty)
        'departmentCode': resolvedDept.departmentCode,
      'email': student.email,
      'isOfficer': false,
      'organizationId': organizationId,
      'paymentStatus': 'outstanding',
      'status': 'pending',
      'studentId': officialStudentId,
      'studentAuthUid': authUid,
      'studentName': studentFullName.isNotEmpty ? studentFullName : student.email,
      'updatedAt': FieldValue.serverTimestamp(),
      'year': student.yearLevel,
    });
  }

  /// Streams all pending officer appointment offers (`appointmentStatus == 'pending_acceptance'`)
  /// for the logged-in student across authUid, studentId, and email.
  Stream<List<OfficerAppointmentModel>> watchPendingOfficerAppointments({
    required String authUid,
    String? studentId,
    String? email,
  }) {
    final cleanUid = authUid.trim();
    final cleanStudentId = (studentId ?? '').trim();
    final cleanEmail = (email ?? '').trim().toLowerCase();
    if (cleanUid.isEmpty && cleanStudentId.isEmpty && cleanEmail.isEmpty) {
      return Stream.value([]);
    }

    final streams = <Stream<QuerySnapshot<Map<String, dynamic>>>>[];
    if (cleanUid.isNotEmpty) {
      streams.add(_firestore
          .collection(FirestorePaths.organizationOfficers)
          .where('authUid', isEqualTo: cleanUid)
          .snapshots());
      streams.add(_firestore
          .collection(FirestorePaths.organizationOfficers)
          .where('studentAuthUid', isEqualTo: cleanUid)
          .snapshots());
    }
    if (cleanStudentId.isNotEmpty) {
      streams.add(_firestore
          .collection(FirestorePaths.organizationOfficers)
          .where('studentId', isEqualTo: cleanStudentId)
          .snapshots());
    }
    if (cleanEmail.isNotEmpty) {
      streams.add(_firestore
          .collection(FirestorePaths.organizationOfficers)
          .where('email', isEqualTo: cleanEmail)
          .snapshots());
    }

    return Rx.combineLatest<QuerySnapshot<Map<String, dynamic>>,
        List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
      streams,
      (snapshots) {
        final byId = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};
        for (final snap in snapshots) {
          for (final doc in snap.docs) {
            byId[doc.id] = doc;
          }
        }
        return byId.values.toList();
      },
    ).asyncMap((docs) async {
      final results = <OfficerAppointmentModel>[];
      final orgDataCache = <String, Map<String, dynamic>?>{};

      Future<Map<String, dynamic>?> loadOrg(String orgId) async {
        if (orgId.isEmpty) return null;
        if (orgDataCache.containsKey(orgId)) return orgDataCache[orgId];
        try {
          final snap = await _firestore
              .collection(FirestorePaths.organizations)
              .doc(orgId)
              .get();
          orgDataCache[orgId] = snap.exists ? snap.data() : null;
        } catch (e) {
          debugPrint('OrganizationRepository: Failed loading org $orgId: $e');
          orgDataCache[orgId] = null;
        }
        return orgDataCache[orgId];
      }

      for (final doc in docs) {
        try {
          final data = doc.data();
          final status = ((data['appointmentStatus'] as String?) ?? '')
              .trim()
              .toLowerCase();
          if (data['isActive'] == false || status != 'pending_acceptance') {
            continue;
          }

          final orgId = ((data['organizationId'] as String?) ??
                  (data['organization_id'] as String?) ??
                  '')
              .trim();
          final orgData = await loadOrg(orgId);
          final extraTokens = _extractAdviserTokensFromOrg(orgId, orgData);

          results.add(
            OfficerAppointmentModel.fromFirestore(
              data,
              doc.id,
              fallbackOrgName: orgData?['name'] as String?,
              fallbackOrgAcronym: orgData?['acronym'] as String?,
              extraAdviserTokens: extraTokens,
            ),
          );
        } catch (e) {
          debugPrint(
              'OrganizationRepository: Failed parsing appointment ${doc.id}: $e');
        }
      }

      results.sort((a, b) {
        final ta = a.appointedAt;
        final tb = b.appointedAt;
        if (ta == null && tb == null) return 0;
        if (ta == null) return 1;
        if (tb == null) return -1;
        return tb.compareTo(ta);
      });

      return results;
    }).onErrorReturn([]);
  }

  /// Quota-friendly real-time stream of Firestore `notifications` targeted to this student.
  Stream<List<StudentNotificationModel>> watchStudentNotifications({
    required String authUid,
    String? studentId,
    String? email,
  }) {
    final tokens = <String>{
      if (authUid.trim().isNotEmpty) authUid.trim().toLowerCase(),
      if ((studentId ?? '').trim().isNotEmpty) studentId!.trim().toLowerCase(),
      if ((email ?? '').trim().isNotEmpty) email!.trim().toLowerCase(),
    }.take(10).toList();

    if (tokens.isEmpty) {
      return Stream.value([]);
    }

    return _firestore
        .collection(FirestorePaths.notifications)
        .where('recipientTokens', arrayContainsAny: tokens)
        .limit(30)
        .snapshots()
        .map((snap) {
          final items = <StudentNotificationModel>[];
          for (final doc in snap.docs) {
            try {
              final model =
                  StudentNotificationModel.fromFirestore(doc.data(), doc.id);
              // Include student-targeted notifications (or legacy officer appointment alerts)
              if (model.recipientRole == 'student' ||
                  model.type == 'officer_appointment' ||
                  model.type == 'role_assigned') {
                items.add(model);
              }
            } catch (e) {
              debugPrint(
                  'OrganizationRepository: Failed parsing notification ${doc.id}: $e');
            }
          }
          items.sort((a, b) {
            if (a.createdAt == null && b.createdAt == null) return 0;
            if (a.createdAt == null) return 1;
            if (b.createdAt == null) return -1;
            return b.createdAt!.compareTo(a.createdAt!);
          });
          return items;
        })
        .onErrorReturn([]);
  }

  Future<void> markFirestoreNotificationRead(String notificationId) async {
    if (notificationId.trim().isEmpty) return;
    try {
      await _firestore
          .collection(FirestorePaths.notifications)
          .doc(notificationId)
          .update({
        'isRead': true,
        'readAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint(
          'OrganizationRepository: Failed marking notification $notificationId read: $e');
    }
  }

  List<String> _extractAdviserTokensFromOrg(
    String orgId,
    Map<String, dynamic>? orgData,
  ) {
    final tokens = <String>{
      if (orgId.trim().isNotEmpty) 'adviser:${orgId.trim().toLowerCase()}',
    };
    if (orgData != null) {
      final adviser = orgData['adviser'];
      if (adviser is Map) {
        for (final key in ['authUid', 'uid', 'id', 'email']) {
          final v = (adviser[key] as String?)?.trim().toLowerCase();
          if (v != null && v.isNotEmpty) tokens.add(v);
        }
      }
      final coAdviser = orgData['coAdviser'];
      if (coAdviser is Map) {
        for (final key in ['authUid', 'uid', 'id', 'email']) {
          final v = (coAdviser[key] as String?)?.trim().toLowerCase();
          if (v != null && v.isNotEmpty) tokens.add(v);
        }
      }
    }
    return tokens.toList();
  }

  Future<List<String>> _resolveAdviserTokens(
    OfficerAppointmentModel appointment,
  ) async {
    final tokens = <String>{
      ...appointment.adviserRecipientTokens
          .map((t) => t.trim().toLowerCase())
          .where((t) => t.isNotEmpty),
      if (appointment.organizationId.isNotEmpty)
        'adviser:${appointment.organizationId.toLowerCase()}',
    };

    try {
      if (appointment.organizationId.isNotEmpty) {
        final orgSnap = await _firestore
            .collection(FirestorePaths.organizations)
            .doc(appointment.organizationId)
            .get();
        if (orgSnap.exists) {
          tokens.addAll(
            _extractAdviserTokensFromOrg(
              appointment.organizationId,
              orgSnap.data(),
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('OrganizationRepository: Failed resolving adviser tokens: $e');
    }

    return tokens.toList();
  }

  /// Accepts a pending officer appointment, activates officer status, and notifies the Adviser on Web.
  Future<void> acceptOfficerAppointment({
    required OfficerAppointmentModel appointment,
    required StudentModel student,
    required String currentAuthUid,
  }) async {
    final studentFullName = '${student.firstName} ${student.lastName}'.trim();
    final displayName =
        studentFullName.isNotEmpty ? studentFullName : student.email;
    final cleanStudentId = student.studentId.trim();

    // Defense-in-depth validation: ensure student does not already hold Web Portal access elsewhere
    if (appointment.hasWebPortalAccess && cleanStudentId.isNotEmpty) {
      final existingSnap = await _firestore
          .collection(FirestorePaths.organizationOfficers)
          .where('studentId', isEqualTo: cleanStudentId)
          .where('isActive', isEqualTo: true)
          .get();
      final conflict = existingSnap.docs.any((d) {
        if (d.id == appointment.id) return false;
        final other = d.data();
        final otherStatus = ((other['appointmentStatus'] as String?) ?? '')
            .trim()
            .toLowerCase();
        return other['organizationId'] != appointment.organizationId &&
            otherStatus != 'declined' &&
            other['hasWebPortalAccess'] != false;
      });
      if (conflict) {
        throw Exception(
          'You already have Web Portal access in another organization. Please ask your Club Adviser to appoint you without Web Portal access.',
        );
      }
    }

    final adviserTokens = await _resolveAdviserTokens(appointment);

    // Resolve member doc reference to mark isOfficer: true
    DocumentReference<Map<String, dynamic>>? memberRef;
    if (appointment.memberDocId != null && appointment.memberDocId!.isNotEmpty) {
      memberRef = _firestore
          .collection(FirestorePaths.organizationMembers)
          .doc(appointment.memberDocId);
    } else if (appointment.organizationId.isNotEmpty &&
        cleanStudentId.isNotEmpty) {
      final memberSnap = await _firestore
          .collection(FirestorePaths.organizationMembers)
          .where('organizationId', isEqualTo: appointment.organizationId)
          .where('studentId', isEqualTo: cleanStudentId)
          .limit(1)
          .get();
      if (memberSnap.docs.isNotEmpty) {
        memberRef = memberSnap.docs.first.reference;
      }
    }

    // Find student notifications matching this officer appointment to mark as read
    List<QueryDocumentSnapshot<Map<String, dynamic>>> matchingNotifDocs = const [];
    try {
      final snap = await _firestore
          .collection(FirestorePaths.notifications)
          .where('resourceId', isEqualTo: appointment.id)
          .limit(10)
          .get();
      matchingNotifDocs = snap.docs;
    } catch (e) {
      debugPrint('OrganizationRepository: Notification lookup notice: $e');
    }

    final batch = _firestore.batch();

    // 1. Update organization_officers doc to accepted
    final officerRef = _firestore
        .collection(FirestorePaths.organizationOfficers)
        .doc(appointment.id);
    batch.update(officerRef, {
      'appointmentStatus': 'accepted',
      'acceptedAt': FieldValue.serverTimestamp(),
      if (currentAuthUid.trim().isNotEmpty) 'authUid': currentAuthUid.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    // 2. Mark member record as active officer
    if (memberRef != null) {
      batch.update(memberRef, {
        'isOfficer': true,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    // 3. If President, keep organization presidentName in sync
    if (appointment.roleName.trim().toLowerCase() == 'president' &&
        appointment.organizationId.isNotEmpty) {
      final orgRef = _firestore
          .collection(FirestorePaths.organizations)
          .doc(appointment.organizationId);
      batch.update(orgRef, {
        'presidentName': displayName,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    // 4. Mark student appointment notification(s) as read
    for (final notifDoc in matchingNotifDocs) {
      final nd = notifDoc.data();
      if (nd['type'] == 'officer_appointment' && nd['isRead'] != true) {
        batch.update(notifDoc.reference, {
          'isRead': true,
          'readAt': FieldValue.serverTimestamp(),
        });
      }
    }

    // 5. Notify the Club Adviser on Web in real time
    final adviserNotifRef =
        _firestore.collection(FirestorePaths.notifications).doc();
    batch.set(adviserNotifRef, {
      'recipientRole': 'officer',
      'recipientId': adviserTokens.join('|'),
      'recipientTokens': adviserTokens,
      'targetOrgId': appointment.organizationId,
      'targetOrgName': appointment.organizationName,
      'type': 'officer_appointment_accepted',
      'category': 'system',
      'title': 'Officer Appointment Accepted',
      'message':
          '$displayName has accepted their appointment as ${appointment.roleName} of ${appointment.organizationName}.',
      'resourceId': appointment.id,
      'resourceType': 'system',
      'actionRoute': '/officer/members?tab=officers',
      'isRead': false,
      'readAt': null,
      'isUrgent': false,
      'urgencyTier': null,
      'senderId': currentAuthUid.trim().isNotEmpty ? currentAuthUid.trim() : student.id,
      'senderName': displayName,
      'senderRoleTitle': appointment.roleName,
      'createdAt': FieldValue.serverTimestamp(),
    });

    await batch.commit();
  }

  /// Declines a pending officer appointment, frees the role, and notifies the Adviser on Web.
  Future<void> declineOfficerAppointment({
    required OfficerAppointmentModel appointment,
    required StudentModel student,
    required String currentAuthUid,
    String? reason,
  }) async {
    final studentFullName = '${student.firstName} ${student.lastName}'.trim();
    final displayName =
        studentFullName.isNotEmpty ? studentFullName : student.email;
    final cleanReason = (reason ?? '').trim();

    final adviserTokens = await _resolveAdviserTokens(appointment);

    List<QueryDocumentSnapshot<Map<String, dynamic>>> matchingNotifDocs = const [];
    try {
      final snap = await _firestore
          .collection(FirestorePaths.notifications)
          .where('resourceId', isEqualTo: appointment.id)
          .limit(10)
          .get();
      matchingNotifDocs = snap.docs;
    } catch (e) {
      debugPrint('OrganizationRepository: Notification lookup notice: $e');
    }

    final batch = _firestore.batch();

    // 1. Update organization_officers doc to declined & inactive so role is vacant again
    final officerRef = _firestore
        .collection(FirestorePaths.organizationOfficers)
        .doc(appointment.id);
    batch.update(officerRef, {
      'appointmentStatus': 'declined',
      'isActive': false,
      'hasWebPortalAccess': false,
      'declinedAt': FieldValue.serverTimestamp(),
      'declineReason': cleanReason.isNotEmpty ? cleanReason : null,
      if (currentAuthUid.trim().isNotEmpty) 'authUid': currentAuthUid.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    // 2. Mark student appointment notification(s) as read
    for (final notifDoc in matchingNotifDocs) {
      final nd = notifDoc.data();
      if (nd['type'] == 'officer_appointment' && nd['isRead'] != true) {
        batch.update(notifDoc.reference, {
          'isRead': true,
          'readAt': FieldValue.serverTimestamp(),
        });
      }
    }

    // 3. Notify the Club Adviser on Web in real time
    final reasonSuffix = cleanReason.isNotEmpty ? ' Reason: "$cleanReason"' : '';
    final adviserNotifRef =
        _firestore.collection(FirestorePaths.notifications).doc();
    batch.set(adviserNotifRef, {
      'recipientRole': 'officer',
      'recipientId': adviserTokens.join('|'),
      'recipientTokens': adviserTokens,
      'targetOrgId': appointment.organizationId,
      'targetOrgName': appointment.organizationName,
      'type': 'officer_appointment_declined',
      'category': 'system',
      'title': 'Officer Appointment Declined',
      'message':
          '$displayName declined the appointment as ${appointment.roleName} of ${appointment.organizationName}.$reasonSuffix',
      'resourceId': appointment.id,
      'resourceType': 'system',
      'actionRoute': '/officer/members?tab=officers',
      'isRead': false,
      'readAt': null,
      'isUrgent': true,
      'urgencyTier': null,
      'senderId': currentAuthUid.trim().isNotEmpty ? currentAuthUid.trim() : student.id,
      'senderName': displayName,
      'senderRoleTitle': 'Student',
      'createdAt': FieldValue.serverTimestamp(),
    });

    await batch.commit();
  }
}
