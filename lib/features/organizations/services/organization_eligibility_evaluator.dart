import '../models/organization_member_model.dart';
import '../models/organization_model.dart';
import '../models/organization_rules_model.dart';

enum OrganizationEligibilityBlockReason {
  none,
  organizationInactive,
  alreadyMember,
  pendingApplication,
  ineligibleDepartment,
  globalLimitReached,
  typeLimitReached,
}

class OrganizationEligibilityResult {
  final bool canApply;
  final OrganizationEligibilityBlockReason blockReason;
  final String? message;
  final bool isDepartmentEligible;
  final int currentGlobalActiveCount;
  final int? globalLimit;
  final int currentSameTypeActiveCount;
  final int? typeLimit;
  final String orgTypeName;

  const OrganizationEligibilityResult({
    required this.canApply,
    required this.blockReason,
    this.message,
    required this.isDepartmentEligible,
    required this.currentGlobalActiveCount,
    required this.globalLimit,
    required this.currentSameTypeActiveCount,
    required this.typeLimit,
    required this.orgTypeName,
  });

  bool get isAlreadyMember =>
      blockReason == OrganizationEligibilityBlockReason.alreadyMember;
  bool get isPendingApplication =>
      blockReason == OrganizationEligibilityBlockReason.pendingApplication;
  bool get hasGlobalCap => globalLimit != null;
  bool get hasTypeCap => typeLimit != null;
}

/// Pure, deterministic evaluator for organization eligibility and dynamic
/// membership limits. Shared between UI display, pre-write repository
/// re-validation, and unit tests.
class OrganizationEligibilityEvaluator {
  const OrganizationEligibilityEvaluator._();

  /// Normalizes a token for exact comparison (trim, lowercase, collapse spaces).
  /// Never performs substring matching.
  static String _normalizeToken(String value) {
    return value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  /// Exact multi-department eligibility check:
  /// 1. Cross-departmental organizations are open to all students.
  /// 2. Empty/missing student department on a departmental org => NOT eligible.
  /// 3. Exact ID match against `effectiveAllowedDepartmentIds`.
  /// 4. Legacy exact normalized token match against `effectiveAllowedDepartmentCodes`
  ///    and `effectiveAllowedDepartmentNames` (NEVER substring `.contains()`).
  static bool isDepartmentEligible({
    required OrganizationModel organization,
    required ResolvedStudentDepartment studentDepartment,
  }) {
    if (organization.isCrossDepartmental) return true;
    if (studentDepartment.isEmpty) return false;

    final studentIdNorm = _normalizeToken(studentDepartment.departmentId);
    final studentCodeNorm = _normalizeToken(studentDepartment.departmentCode);
    final studentNameNorm = _normalizeToken(studentDepartment.departmentName);

    // 1. Canonical departmentId match against allowedDepartmentIds (or legacy [departmentId])
    if (studentIdNorm.isNotEmpty) {
      final allowedIds = organization.effectiveAllowedDepartmentIds;
      if (allowedIds.any((id) => _normalizeToken(id) == studentIdNorm)) {
        return true;
      }
    }

    // 2. Exact normalized token match against allowedDepartmentCodes / legacy departmentCode
    final allowedCodes = organization.effectiveAllowedDepartmentCodes
        .map(_normalizeToken)
        .where((c) => c.isNotEmpty)
        .toSet();
    if (allowedCodes.isNotEmpty) {
      if (studentCodeNorm.isNotEmpty && allowedCodes.contains(studentCodeNorm)) {
        return true;
      }
      if (studentNameNorm.isNotEmpty && allowedCodes.contains(studentNameNorm)) {
        return true;
      }
    }

    // 3. Exact normalized token match against allowedDepartmentNames / legacy departmentName
    final allowedNames = organization.effectiveAllowedDepartmentNames
        .map(_normalizeToken)
        .where((n) => n.isNotEmpty)
        .toSet();
    if (allowedNames.isNotEmpty) {
      if (studentNameNorm.isNotEmpty && allowedNames.contains(studentNameNorm)) {
        return true;
      }
      if (studentCodeNorm.isNotEmpty && allowedNames.contains(studentCodeNorm)) {
        return true;
      }
    }

    return false;
  }

  /// Evaluates all organization join rules in strict precedence order:
  /// 0. Active organization & existing membership on targetOrg
  /// 1. Department Eligibility (multi-department exact match)
  /// 2. Global Membership Limit (`system_settings/organization_rules`)
  /// 3. Per-Organization-Type Limit (`organization_types/{typeId}`)
  static OrganizationEligibilityResult evaluate({
    required OrganizationModel targetOrg,
    required ResolvedStudentDepartment studentDepartment,
    required List<OrganizationMemberModel> studentMemberships,
    required OrganizationRulesModel rules,
    Map<String, OrganizationTypeModel> organizationTypes = const {},
  }) {
    final typeId = targetOrg.typeId.trim();
    final orgType = typeId.isNotEmpty ? organizationTypes[typeId] : null;
    final resolvedTypeName = (orgType != null && orgType.name.trim().isNotEmpty)
        ? orgType.name.trim()
        : (targetOrg.typeName.trim().isNotEmpty
            ? targetOrg.typeName.trim()
            : 'this type of');

    final globalLimit = rules.maxTotalOrganizationsPerStudent;
    final typeLimit = orgType?.maxMembershipsPerStudent;

    // Deduplicate memberships by organizationId to avoid double counting
    final activeOrgIds = <String>{};
    final sameTypeActiveOrgIds = <String>{};
    bool isAlreadyActiveInTarget = false;
    bool isPendingInTarget = false;

    for (final membership in studentMemberships) {
      final orgId = membership.organizationId.trim();
      if (orgId.isEmpty) continue;

      if (orgId == targetOrg.id) {
        if (membership.isActive || membership.isPendingRemoval) {
          isAlreadyActiveInTarget = true;
        } else if (membership.isPending) {
          isPendingInTarget = true;
        }
        // Exclude targetOrg.id from cap counts
        continue;
      }

      if (!membership.countsTowardMembershipLimit) continue;

      activeOrgIds.add(orgId);
      if (typeId.isNotEmpty && membership.organizationTypeId.trim() == typeId) {
        sameTypeActiveOrgIds.add(orgId);
      }
    }

    final currentGlobalActiveCount = activeOrgIds.length;
    final currentSameTypeActiveCount = sameTypeActiveOrgIds.length;

    final deptEligible = isDepartmentEligible(
      organization: targetOrg,
      studentDepartment: studentDepartment,
    );

    if (!targetOrg.isActiveForMembership) {
      return OrganizationEligibilityResult(
        canApply: false,
        blockReason: OrganizationEligibilityBlockReason.organizationInactive,
        message: 'This organization is currently not accepting applications.',
        isDepartmentEligible: deptEligible,
        currentGlobalActiveCount: currentGlobalActiveCount,
        globalLimit: globalLimit,
        currentSameTypeActiveCount: currentSameTypeActiveCount,
        typeLimit: typeLimit,
        orgTypeName: resolvedTypeName,
      );
    }

    if (isAlreadyActiveInTarget) {
      return OrganizationEligibilityResult(
        canApply: false,
        blockReason: OrganizationEligibilityBlockReason.alreadyMember,
        message: 'You are already a member of this organization.',
        isDepartmentEligible: deptEligible,
        currentGlobalActiveCount: currentGlobalActiveCount,
        globalLimit: globalLimit,
        currentSameTypeActiveCount: currentSameTypeActiveCount,
        typeLimit: typeLimit,
        orgTypeName: resolvedTypeName,
      );
    }

    if (isPendingInTarget) {
      return OrganizationEligibilityResult(
        canApply: false,
        blockReason: OrganizationEligibilityBlockReason.pendingApplication,
        message:
            'Your join request for this organization is pending officer approval.',
        isDepartmentEligible: deptEligible,
        currentGlobalActiveCount: currentGlobalActiveCount,
        globalLimit: globalLimit,
        currentSameTypeActiveCount: currentSameTypeActiveCount,
        typeLimit: typeLimit,
        orgTypeName: resolvedTypeName,
      );
    }

    // 1. Department Eligibility (strictly evaluated first)
    if (!deptEligible) {
      final deptLabel = targetOrg.displayDepartmentSummary;
      return OrganizationEligibilityResult(
        canApply: false,
        blockReason: OrganizationEligibilityBlockReason.ineligibleDepartment,
        message:
            'This organization is restricted to $deptLabel students. Your department (${studentDepartment.displayLabel}) is not eligible.',
        isDepartmentEligible: false,
        currentGlobalActiveCount: currentGlobalActiveCount,
        globalLimit: globalLimit,
        currentSameTypeActiveCount: currentSameTypeActiveCount,
        typeLimit: typeLimit,
        orgTypeName: resolvedTypeName,
      );
    }

    // 2. Global Membership Limit
    if (globalLimit != null && currentGlobalActiveCount >= globalLimit) {
      return OrganizationEligibilityResult(
        canApply: false,
        blockReason: OrganizationEligibilityBlockReason.globalLimitReached,
        message:
            'You have reached the global maximum of $globalLimit active organization(s) allowed per student.',
        isDepartmentEligible: true,
        currentGlobalActiveCount: currentGlobalActiveCount,
        globalLimit: globalLimit,
        currentSameTypeActiveCount: currentSameTypeActiveCount,
        typeLimit: typeLimit,
        orgTypeName: resolvedTypeName,
      );
    }

    // 3. Per-Organization-Type Limit
    if (typeLimit != null && currentSameTypeActiveCount >= typeLimit) {
      return OrganizationEligibilityResult(
        canApply: false,
        blockReason: OrganizationEligibilityBlockReason.typeLimitReached,
        message:
            'You have already reached the maximum of $typeLimit $resolvedTypeName organization(s) allowed per student.',
        isDepartmentEligible: true,
        currentGlobalActiveCount: currentGlobalActiveCount,
        globalLimit: globalLimit,
        currentSameTypeActiveCount: currentSameTypeActiveCount,
        typeLimit: typeLimit,
        orgTypeName: resolvedTypeName,
      );
    }

    return OrganizationEligibilityResult(
      canApply: true,
      blockReason: OrganizationEligibilityBlockReason.none,
      message: null,
      isDepartmentEligible: true,
      currentGlobalActiveCount: currentGlobalActiveCount,
      globalLimit: globalLimit,
      currentSameTypeActiveCount: currentSameTypeActiveCount,
      typeLimit: typeLimit,
      orgTypeName: resolvedTypeName,
    );
  }
}
