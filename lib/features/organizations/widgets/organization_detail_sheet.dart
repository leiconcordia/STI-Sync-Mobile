import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sti_sync/core/theme/app_colors.dart';
import 'package:sti_sync/core/theme/app_text_styles.dart';
import 'package:sti_sync/features/organizations/models/organization_model.dart';
import 'package:sti_sync/features/organizations/models/organization_rules_model.dart';
import 'package:sti_sync/features/organizations/services/organization_eligibility_evaluator.dart';
import 'package:sti_sync/shared/providers/providers.dart';

/// Bottom sheet displaying full organization details, multi-department
/// eligibility chips, dynamic global/per-type membership usage, and an
/// Apply / Request to Join action synced with Web maintenance rules.
class OrganizationDetailSheet extends ConsumerStatefulWidget {
  final OrganizationModel? organization;
  final String? organizationId;

  const OrganizationDetailSheet({
    super.key,
    this.organization,
    this.organizationId,
  }) : assert(organization != null || organizationId != null);

  static Future<bool?> show(
    BuildContext context, {
    OrganizationModel? organization,
    String? organizationId,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => OrganizationDetailSheet(
        organization: organization,
        organizationId: organizationId,
      ),
    );
  }

  @override
  ConsumerState<OrganizationDetailSheet> createState() =>
      _OrganizationDetailSheetState();
}

class _OrganizationDetailSheetState
    extends ConsumerState<OrganizationDetailSheet> {
  OrganizationModel? _loadedOrg;
  bool _isLoadingOrg = false;
  bool _isSubmitting = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadedOrg = widget.organization;
    if (_loadedOrg == null && widget.organizationId != null) {
      _fetchOrganization();
    }
  }

  Future<void> _fetchOrganization() async {
    setState(() {
      _isLoadingOrg = true;
      _loadError = null;
    });
    try {
      final repo = ref.read(organizationRepositoryProvider);
      final fetched = await repo.fetchOrganizationById(widget.organizationId!);
      if (!mounted) return;
      if (fetched == null) {
        setState(() {
          _loadError = 'Organization details could not be found.';
          _isLoadingOrg = false;
        });
      } else {
        setState(() {
          _loadedOrg = fetched;
          _isLoadingOrg = false;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Unable to load organization details. Check your connection.';
        _isLoadingOrg = false;
      });
    }
  }

  Future<void> _applyToOrganization(OrganizationModel org) async {
    final student = ref.read(authViewModelProvider).student;
    if (student == null || student.id.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please log in to join an organization.')),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final repo = ref.read(organizationRepositoryProvider);
      await repo.joinOrganization(student: student, organizationId: org.id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Join request sent! Pending officer approval.'),
          backgroundColor: AppColors.success,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      final errorMsg = e.toString().replaceFirst('Exception:', '').trim();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            errorMsg.isNotEmpty ? errorMsg : 'Failed to send join request.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final student = ref.watch(authViewModelProvider).student;
    final memberships = ref.watch(myOrganizationsProvider).valueOrNull ?? [];
    final rules =
        ref.watch(organizationRulesProvider).valueOrNull ?? OrganizationRulesModel.unlimited;
    final orgTypes = ref.watch(organizationTypesProvider).valueOrNull ?? {};
    final resolvedDept = ref.watch(resolvedStudentDepartmentProvider).valueOrNull ??
        ResolvedStudentDepartment(
          departmentId: student?.departmentId ?? '',
          departmentCode: student?.departmentCode ?? '',
          departmentName: student?.departmentName ?? '',
        );

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(24),
          topRight: Radius.circular(24),
        ),
      ),
      child: _isLoadingOrg
          ? const SizedBox(
              height: 220,
              child: Center(child: CircularProgressIndicator()),
            )
          : _loadError != null || _loadedOrg == null
              ? SizedBox(
                  height: 220,
                  child: Center(
                    child: Text(
                      _loadError ?? 'Organization unavailable.',
                      style: const TextStyle(color: AppColors.error),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : _buildContent(
                  context,
                  org: _loadedOrg!,
                  eval: OrganizationEligibilityEvaluator.evaluate(
                    targetOrg: _loadedOrg!,
                    studentDepartment: resolvedDept,
                    studentMemberships: memberships,
                    rules: rules,
                    organizationTypes: orgTypes,
                  ),
                ),
    );
  }

  Widget _buildContent(
    BuildContext context, {
    required OrganizationModel org,
    required OrganizationEligibilityResult eval,
  }) {
    final orgTypeLabel = eval.orgTypeName != 'this type of'
        ? eval.orgTypeName
        : (org.typeName.isNotEmpty ? org.typeName : '');
    final initials = org.acronym.isNotEmpty
        ? (org.acronym.length > 2
            ? org.acronym.substring(0, 2).toUpperCase()
            : org.acronym.toUpperCase())
        : 'OR';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.grey.shade300,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 28,
              backgroundColor: AppColors.primary,
              backgroundImage: (org.logoUrl != null && org.logoUrl!.isNotEmpty)
                  ? CachedNetworkImageProvider(org.logoUrl!)
                  : null,
              child: (org.logoUrl == null || org.logoUrl!.isEmpty)
                  ? Text(
                      initials,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    org.name,
                    style: AppTextStyles.h2.copyWith(
                      color: AppColors.primaryDark,
                      fontSize: 18,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (org.acronym.isNotEmpty)
                        _buildInfoChip(
                          org.acronym,
                          bgColor: Colors.grey.shade100,
                          textColor: AppColors.primaryDark,
                        ),
                      if (orgTypeLabel.isNotEmpty)
                        _buildInfoChip(
                          orgTypeLabel,
                          bgColor: AppColors.accentPurple.withValues(alpha: 0.1),
                          textColor: AppColors.accentPurple,
                        ),
                      _buildInfoChip(
                        '${org.memberCount} member${org.memberCount == 1 ? '' : 's'}',
                        bgColor: Colors.blue.shade50,
                        textColor: AppColors.primary,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Eligible Departments Section
                Text(
                  'Department Eligibility',
                  style: AppTextStyles.labelSmall.copyWith(
                    color: AppColors.primaryDark,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 8),
                if (org.isCrossDepartmental)
                  _buildInfoChip(
                    'Cross-Departmental · Open to All Students',
                    bgColor: AppColors.success.withValues(alpha: 0.12),
                    textColor: AppColors.success,
                    borderColor: AppColors.success.withValues(alpha: 0.3),
                    icon: Icons.public,
                  )
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: org.displayFullDepartmentNames.map((dept) {
                      return _buildInfoChip(
                        dept,
                        bgColor: eval.isDepartmentEligible
                            ? AppColors.primary.withValues(alpha: 0.1)
                            : Colors.red.shade50,
                        textColor: eval.isDepartmentEligible
                            ? AppColors.primary
                            : Colors.red.shade700,
                        borderColor: eval.isDepartmentEligible
                            ? AppColors.primary.withValues(alpha: 0.25)
                            : Colors.red.shade200,
                        icon: eval.isDepartmentEligible
                            ? Icons.account_balance_outlined
                            : Icons.lock_outline,
                      );
                    }).toList(),
                  ),

                // Membership Limit Usage (Only shown when limits are configured)
                if (eval.hasGlobalCap || eval.hasTypeCap) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Membership Capacity',
                    style: AppTextStyles.labelSmall.copyWith(
                      color: AppColors.primaryDark,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (eval.hasTypeCap)
                        _buildLimitPill(
                          label:
                              '${eval.currentSameTypeActiveCount} / ${eval.typeLimit} $orgTypeLabel orgs joined',
                          isReached: eval.currentSameTypeActiveCount >=
                              eval.typeLimit!,
                        ),
                      if (eval.hasGlobalCap)
                        _buildLimitPill(
                          label:
                              '${eval.currentGlobalActiveCount} / ${eval.globalLimit} total active orgs joined',
                          isReached: eval.currentGlobalActiveCount >=
                              eval.globalLimit!,
                        ),
                    ],
                  ),
                ],

                // Description
                if (org.description.trim().isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    'About Organization',
                    style: AppTextStyles.labelSmall.copyWith(
                      color: AppColors.primaryDark,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    org.description.trim(),
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: Colors.grey.shade700,
                      height: 1.45,
                    ),
                  ),
                ],

                // Status / Block Banner
                if (!eval.canApply && eval.message != null) ...[
                  const SizedBox(height: 16),
                  _buildStatusBanner(eval),
                ],
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: ElevatedButton(
            onPressed: (eval.canApply && !_isSubmitting)
                ? () => _applyToOrganization(org)
                : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              disabledBackgroundColor: Colors.grey.shade200,
              disabledForegroundColor: Colors.grey.shade600,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: _isSubmitting
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  )
                : Text(
                    _buttonLabel(eval),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  String _buttonLabel(OrganizationEligibilityResult eval) {
    switch (eval.blockReason) {
      case OrganizationEligibilityBlockReason.none:
        return 'Apply / Request to Join';
      case OrganizationEligibilityBlockReason.alreadyMember:
        return 'Already a Member';
      case OrganizationEligibilityBlockReason.pendingApplication:
        return 'Application Pending Approval';
      case OrganizationEligibilityBlockReason.ineligibleDepartment:
        return 'Department Not Eligible';
      case OrganizationEligibilityBlockReason.globalLimitReached:
        return 'Global Membership Limit Reached';
      case OrganizationEligibilityBlockReason.typeLimitReached:
        return '${eval.orgTypeName} Limit Reached';
      case OrganizationEligibilityBlockReason.organizationInactive:
        return 'Applications Closed';
    }
  }

  Widget _buildStatusBanner(OrganizationEligibilityResult eval) {
    final Color bg;
    final Color border;
    final Color text;
    final IconData icon;

    if (eval.isAlreadyMember) {
      bg = AppColors.success.withValues(alpha: 0.1);
      border = AppColors.success.withValues(alpha: 0.35);
      text = AppColors.success;
      icon = Icons.check_circle_outline;
    } else if (eval.isPendingApplication) {
      bg = const Color(0xFFFFF3E0);
      border = Colors.amber.shade300;
      text = Colors.amber.shade900;
      icon = Icons.hourglass_top_rounded;
    } else {
      bg = Colors.red.shade50;
      border = Colors.red.shade200;
      text = Colors.red.shade800;
      icon = Icons.block_rounded;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: text, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              eval.message!,
              style: TextStyle(
                color: text,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLimitPill({
    required String label,
    required bool isReached,
  }) {
    final color = isReached ? Colors.red.shade700 : AppColors.primary;
    final bg = isReached ? Colors.red.shade50 : AppColors.primary.withValues(alpha: 0.08);
    final border = isReached
        ? Colors.red.shade200
        : AppColors.primary.withValues(alpha: 0.25);

    return _buildInfoChip(
      label,
      bgColor: bg,
      textColor: color,
      borderColor: border,
      icon: isReached ? Icons.error_outline : Icons.groups_outlined,
    );
  }

  Widget _buildInfoChip(
    String label, {
    required Color bgColor,
    required Color textColor,
    Color? borderColor,
    IconData? icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
        border: borderColor != null ? Border.all(color: borderColor) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: textColor),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                color: textColor,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
