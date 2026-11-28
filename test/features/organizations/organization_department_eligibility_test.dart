import 'package:flutter_test/flutter_test.dart';
import 'package:sti_sync/features/organizations/models/organization_member_model.dart';
import 'package:sti_sync/features/organizations/models/organization_model.dart';
import 'package:sti_sync/features/organizations/models/organization_rules_model.dart';
import 'package:sti_sync/features/organizations/services/organization_eligibility_evaluator.dart';

void main() {
  const itDepartment = ResolvedStudentDepartment(
    departmentId: 'dept_it',
    departmentCode: 'IT',
    departmentName: 'Information and Communications Technology',
  );

  const hmDepartment = ResolvedStudentDepartment(
    departmentId: 'dept_hm',
    departmentCode: 'HM',
    departmentName: 'Hospitality Management',
  );

  const baDepartment = ResolvedStudentDepartment(
    departmentId: 'dept_ba',
    departmentCode: 'BA',
    departmentName: 'Business Administration',
  );

  const emptyDepartment = ResolvedStudentDepartment();

  final crossDeptOrg = OrganizationModel(
    id: 'org_ssc',
    name: 'Supreme Student Council',
    acronym: 'SSC',
    description: 'Campus-wide student government',
    departmentId: 'cross-departmental',
    departmentName: 'Institutional',
    scope: 'cross-departmental',
    isCrossDepartmentalFlag: true,
    allowedDepartmentIds: const [],
    allowedCourseIds: const [],
    typeId: 'type_civic',
    typeName: 'Civic',
    academicYear: '2026-2027',
    semester: '1st Semester',
    status: 'active',
    memberCount: 150,
  );

  final multiDeptOrg = OrganizationModel(
    id: 'org_tech_hospitality',
    name: 'Digital Hospitality Innovators',
    acronym: 'DHI',
    description: 'Joint IT and Hospitality organization',
    departmentId: 'dept_it',
    departmentName: 'Information and Communications Technology',
    departmentCode: 'IT',
    scope: 'departmental',
    isCrossDepartmentalFlag: false,
    allowedDepartmentIds: const ['dept_it', 'dept_hm'],
    allowedDepartmentCodes: const ['IT', 'HM'],
    allowedDepartmentNames: const [
      'Information and Communications Technology',
      'Hospitality Management',
    ],
    allowedCourseIds: const [],
    typeId: 'type_academic',
    typeName: 'Academic',
    academicYear: '2026-2027',
    semester: '1st Semester',
    status: 'active',
    memberCount: 45,
  );

  final singleLegacyDeptOrg = OrganizationModel(
    id: 'org_jpcs',
    name: 'Junior Philippine Computer Society',
    acronym: 'JPCS',
    description: 'ICT Department Academic Society',
    departmentId: 'dept_it',
    departmentName: 'Information and Communications Technology',
    departmentCode: 'IT',
    scope: 'departmental',
    allowedDepartmentIds: const [],
    allowedCourseIds: const [],
    typeId: 'type_academic',
    typeName: 'Academic',
    academicYear: '2026-2027',
    semester: '1st Semester',
    status: 'active',
    memberCount: 60,
  );

  final hospitalityOnlyOrg = OrganizationModel(
    id: 'org_hms',
    name: 'Hospitality Management Society',
    acronym: 'HMS',
    description: 'Hospitality Department Society',
    departmentId: 'dept_hm',
    departmentName: 'Hospitality Management',
    departmentCode: 'HM',
    scope: 'departmental',
    allowedDepartmentIds: const ['dept_hm'],
    allowedDepartmentCodes: const ['HM'],
    allowedDepartmentNames: const ['Hospitality Management'],
    allowedCourseIds: const [],
    typeId: 'type_academic',
    typeName: 'Academic',
    academicYear: '2026-2027',
    semester: '1st Semester',
    status: 'active',
    memberCount: 30,
  );

  OrganizationMemberModel makeMembership({
    required String orgId,
    String typeId = 'type_academic',
    String status = 'active',
    bool isOrganizationActive = true,
  }) {
    return OrganizationMemberModel(
      id: 'mem_$orgId',
      organizationId: orgId,
      organizationName: 'Org $orgId',
      organizationAcronym: orgId.toUpperCase(),
      organizationTypeId: typeId,
      isOrganizationActive: isOrganizationActive,
      role: 'Member',
      isOfficer: false,
      status: status,
    );
  }

  group('Multi-Department Scope & Exact Eligibility Matching', () {
    test('detects cross-departmental across explicit, scope, and legacy tokens', () {
      expect(crossDeptOrg.isCrossDepartmental, isTrue);
      expect(crossDeptOrg.displayDepartmentSummary, 'Cross-Departmental');

      for (final token in ['cross-departmental', 'all', 'campus-wide', 'college-wide', '']) {
        final legacyOrg = OrganizationModel.fromFirestore({
          'name': 'Open Org $token',
          'departmentId': token,
        }, 'org_$token');
        expect(legacyOrg.isCrossDepartmental, isTrue, reason: 'token="$token"');
      }

      // Stale legacy departmentId='cross-departmental' does NOT override explicit allowedDepartmentIds
      final explicitMulti = OrganizationModel.fromFirestore({
        'name': 'Joint Club',
        'isCrossDepartmental': false,
        'scope': 'departmental',
        'departmentId': 'cross-departmental',
        'allowedDepartmentIds': ['dept_it', 'dept_hm'],
        'allowedDepartmentCodes': ['IT', 'HM'],
      }, 'org_joint');
      expect(explicitMulti.isCrossDepartmental, isFalse);
      expect(explicitMulti.isDepartmental, isTrue);
      expect(explicitMulti.displayDepartmentSummary, 'IT, HM');
    });

    test('multi-department organization allows students in any allowed department', () {
      expect(
        OrganizationEligibilityEvaluator.isDepartmentEligible(
          organization: multiDeptOrg,
          studentDepartment: itDepartment,
        ),
        isTrue,
      );
      expect(
        OrganizationEligibilityEvaluator.isDepartmentEligible(
          organization: multiDeptOrg,
          studentDepartment: hmDepartment,
        ),
        isTrue,
      );
      expect(
        OrganizationEligibilityEvaluator.isDepartmentEligible(
          organization: multiDeptOrg,
          studentDepartment: baDepartment,
        ),
        isFalse,
      );
      expect(multiDeptOrg.displayDepartmentSummary, 'IT, HM');
    });

    test('legacy single-department org falls back to [departmentId] when allowedDepartmentIds is empty', () {
      expect(singleLegacyDeptOrg.effectiveAllowedDepartmentIds, ['dept_it']);
      expect(
        OrganizationEligibilityEvaluator.isDepartmentEligible(
          organization: singleLegacyDeptOrg,
          studentDepartment: itDepartment,
        ),
        isTrue,
      );
      expect(
        OrganizationEligibilityEvaluator.isDepartmentEligible(
          organization: singleLegacyDeptOrg,
          studentDepartment: hmDepartment,
        ),
        isFalse,
      );
    });

    test('NEVER performs substring matching ("IT" must NOT match "Hospitality")', () {
      // Student has departmentName "Hospitality" (contains substring "it") and code "HM"
      const hospitalitySubstrStudent = ResolvedStudentDepartment(
        departmentId: 'dept_hosp_other',
        departmentCode: 'HM',
        departmentName: 'Hospitality',
      );

      expect(
        OrganizationEligibilityEvaluator.isDepartmentEligible(
          organization: singleLegacyDeptOrg,
          studentDepartment: hospitalitySubstrStudent,
        ),
        isFalse,
      );

      // Reverse: IT student with code "IT" must NOT match Hospitality org
      const itOnlyCodeStudent = ResolvedStudentDepartment(
        departmentId: 'unknown_id',
        departmentCode: 'IT',
        departmentName: 'Information Tech',
      );
      expect(
        OrganizationEligibilityEvaluator.isDepartmentEligible(
          organization: hospitalityOnlyOrg,
          studentDepartment: itOnlyCodeStudent,
        ),
        isFalse,
      );
    });

    test('empty or missing student department is rejected on departmental orgs but allowed on cross-dept orgs', () {
      expect(
        OrganizationEligibilityEvaluator.isDepartmentEligible(
          organization: multiDeptOrg,
          studentDepartment: emptyDepartment,
        ),
        isFalse,
      );
      expect(
        OrganizationEligibilityEvaluator.isDepartmentEligible(
          organization: crossDeptOrg,
          studentDepartment: emptyDepartment,
        ),
        isTrue,
      );
    });

    test('legacy exact normalized token match works on codes/names when IDs differ', () {
      const legacyNameOnlyStudent = ResolvedStudentDepartment(
        departmentId: 'unmapped_id',
        departmentCode: '  hm ',
        departmentName: 'Hospitality   Management',
      );
      expect(
        OrganizationEligibilityEvaluator.isDepartmentEligible(
          organization: multiDeptOrg,
          studentDepartment: legacyNameOnlyStudent,
        ),
        isTrue,
      );
    });
  });

  group('Dynamic Global & Per-Organization-Type Membership Limits', () {
    test('normalizes null, 0, and negative limits to Unlimited (null)', () {
      expect(OrganizationRulesModel.normalizeLimit(null), isNull);
      expect(OrganizationRulesModel.normalizeLimit(0), isNull);
      expect(OrganizationRulesModel.normalizeLimit(-1), isNull);
      expect(OrganizationRulesModel.normalizeLimit(-5), isNull);
      expect(OrganizationRulesModel.normalizeLimit('0'), isNull);
      expect(OrganizationRulesModel.normalizeLimit(1), 1);
      expect(OrganizationRulesModel.normalizeLimit(3), 3);
      expect(OrganizationRulesModel.normalizeLimit('2'), 2);

      final rulesZero = OrganizationRulesModel.fromFirestore({
        'maxTotalOrganizationsPerStudent': 0,
      });
      expect(rulesZero.hasGlobalLimit, isFalse);

      final typeZero = OrganizationTypeModel.fromFirestore({
        'name': 'Academic',
        'maxMembershipsPerStudent': 0,
      }, 'type_academic');
      expect(typeZero.hasLimit, isFalse);
    });

    test('enforces global limit counting only active & pending_removal on active orgs', () {
      const rules = OrganizationRulesModel(maxTotalOrganizationsPerStudent: 2);
      final memberships = [
        makeMembership(orgId: 'org_1', status: 'active'),
        makeMembership(orgId: 'org_2', status: 'pending_removal'),
        // The following MUST NOT count:
        makeMembership(orgId: 'org_3', status: 'removed'),
        makeMembership(orgId: 'org_4', status: 'rejected'),
        makeMembership(orgId: 'org_5', status: 'inactive'),
        makeMembership(orgId: 'org_6', status: 'pending'),
        makeMembership(
          orgId: 'org_7',
          status: 'active',
          isOrganizationActive: false, // archived/deleted org
        ),
      ];

      final blocked = OrganizationEligibilityEvaluator.evaluate(
        targetOrg: crossDeptOrg,
        studentDepartment: itDepartment,
        studentMemberships: memberships,
        rules: rules,
      );

      expect(blocked.canApply, isFalse);
      expect(
        blocked.blockReason,
        OrganizationEligibilityBlockReason.globalLimitReached,
      );
      expect(blocked.currentGlobalActiveCount, 2);
      expect(blocked.globalLimit, 2);
      expect(
        blocked.message,
        'You have reached the global maximum of 2 active organization(s) allowed per student.',
      );

      // Removing one active membership (leaving 1 active + 5 non-counted) allows applying
      final allowed = OrganizationEligibilityEvaluator.evaluate(
        targetOrg: crossDeptOrg,
        studentDepartment: itDepartment,
        studentMemberships: memberships.skip(1).toList(),
        rules: rules,
      );
      expect(allowed.canApply, isTrue);
      expect(allowed.currentGlobalActiveCount, 1);
    });

    test('enforces per-organization-type limit independently per typeId', () {
      const rules = OrganizationRulesModel.unlimited;
      final orgTypes = {
        'type_academic': const OrganizationTypeModel(
          id: 'type_academic',
          name: 'Academic',
          maxMembershipsPerStudent: 1,
        ),
        'type_civic': const OrganizationTypeModel(
          id: 'type_civic',
          name: 'Civic',
          maxMembershipsPerStudent: null, // Unlimited
        ),
      };

      final memberships = [
        makeMembership(orgId: 'org_existing_acad', typeId: 'type_academic'),
        makeMembership(orgId: 'org_existing_civic', typeId: 'type_civic'),
      ];

      // Blocked when applying to another Academic org
      final blockedAcademic = OrganizationEligibilityEvaluator.evaluate(
        targetOrg: multiDeptOrg,
        studentDepartment: itDepartment,
        studentMemberships: memberships,
        rules: rules,
        organizationTypes: orgTypes,
      );
      expect(blockedAcademic.canApply, isFalse);
      expect(
        blockedAcademic.blockReason,
        OrganizationEligibilityBlockReason.typeLimitReached,
      );
      expect(blockedAcademic.currentSameTypeActiveCount, 1);
      expect(blockedAcademic.typeLimit, 1);
      expect(
        blockedAcademic.message,
        'You have already reached the maximum of 1 Academic organization(s) allowed per student.',
      );

      // Allowed when applying to a Civic org (unlimited type cap + unlimited global cap)
      final allowedCivic = OrganizationEligibilityEvaluator.evaluate(
        targetOrg: crossDeptOrg,
        studentDepartment: itDepartment,
        studentMemberships: memberships,
        rules: rules,
        organizationTypes: orgTypes,
      );
      expect(allowedCivic.canApply, isTrue);
      expect(allowedCivic.hasTypeCap, isFalse);
      expect(allowedCivic.hasGlobalCap, isFalse);
    });

    test('unlimited fallback (null / 0) allows joining regardless of active count', () {
      final rules = OrganizationRulesModel.fromFirestore({
        'maxTotalOrganizationsPerStudent': null,
      });
      final orgTypes = {
        'type_academic': OrganizationTypeModel.fromFirestore({
          'name': 'Academic',
          'maxMembershipsPerStudent': 0,
        }, 'type_academic'),
      };
      final memberships = List.generate(
        5,
        (i) => makeMembership(orgId: 'org_$i', typeId: 'type_academic'),
      );

      final result = OrganizationEligibilityEvaluator.evaluate(
        targetOrg: multiDeptOrg,
        studentDepartment: itDepartment,
        studentMemberships: memberships,
        rules: rules,
        organizationTypes: orgTypes,
      );

      expect(result.canApply, isTrue);
      expect(result.hasGlobalCap, isFalse);
      expect(result.hasTypeCap, isFalse);
    });

    test('strict evaluation order: 1. Department -> 2. Global Limit -> 3. Per-Type Limit', () {
      const rules = OrganizationRulesModel(maxTotalOrganizationsPerStudent: 1);
      final orgTypes = {
        'type_academic': const OrganizationTypeModel(
          id: 'type_academic',
          name: 'Academic',
          maxMembershipsPerStudent: 1,
        ),
      };
      final memberships = [
        makeMembership(orgId: 'org_existing', typeId: 'type_academic'),
      ];

      // All 3 fail for BA student applying to IT/HM Academic org -> Department MUST fail first
      final deptFirst = OrganizationEligibilityEvaluator.evaluate(
        targetOrg: multiDeptOrg,
        studentDepartment: baDepartment,
        studentMemberships: memberships,
        rules: rules,
        organizationTypes: orgTypes,
      );
      expect(
        deptFirst.blockReason,
        OrganizationEligibilityBlockReason.ineligibleDepartment,
      );

      // Dept passes for IT student, both Global & Per-Type fail -> Global MUST fail before Per-Type
      final globalSecond = OrganizationEligibilityEvaluator.evaluate(
        targetOrg: multiDeptOrg,
        studentDepartment: itDepartment,
        studentMemberships: memberships,
        rules: rules,
        organizationTypes: orgTypes,
      );
      expect(
        globalSecond.blockReason,
        OrganizationEligibilityBlockReason.globalLimitReached,
      );

      // Dept passes, Global cap raised to 3, Per-Type cap still 1 -> Per-Type fails third
      final typeThird = OrganizationEligibilityEvaluator.evaluate(
        targetOrg: multiDeptOrg,
        studentDepartment: itDepartment,
        studentMemberships: memberships,
        rules: const OrganizationRulesModel(maxTotalOrganizationsPerStudent: 3),
        organizationTypes: orgTypes,
      );
      expect(
        typeThird.blockReason,
        OrganizationEligibilityBlockReason.typeLimitReached,
      );
    });

    test('parses multi-department and type fields cleanly from Firestore map', () {
      final parsed = OrganizationModel.fromFirestore({
        'name': 'Tech & Business Alliance',
        'code': 'TBA',
        'isCrossDepartmental': false,
        'scope': 'departmental',
        'allowedDepartmentIds': ['dept_it', 'dept_ba'],
        'allowedDepartmentCodes': ['IT', 'BA'],
        'allowedDepartmentNames': [
          'Information Technology',
          'Business Administration',
        ],
        'typeId': 'type_academic',
        'typeName': 'Academic',
        'status': 'active',
      }, 'org_tba');

      expect(parsed.isDepartmental, isTrue);
      expect(parsed.isCrossDepartmental, isFalse);
      expect(parsed.allowedDepartmentIds, ['dept_it', 'dept_ba']);
      expect(parsed.allowedDepartmentCodes, ['IT', 'BA']);
      expect(parsed.displayDepartmentSummary, 'IT, BA');
      expect(parsed.typeId, 'type_academic');
      expect(parsed.typeName, 'Academic');
      expect(parsed.isActiveForMembership, isTrue);
    });
  });
}
