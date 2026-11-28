import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sti_sync/core/theme/app_colors.dart';
import 'package:sti_sync/core/theme/app_text_styles.dart';
import 'package:sti_sync/features/organizations/models/organization_model.dart';
import 'package:sti_sync/features/organizations/models/organization_rules_model.dart';
import 'package:sti_sync/features/organizations/services/organization_eligibility_evaluator.dart';
import 'package:sti_sync/features/organizations/widgets/organization_detail_sheet.dart';
import 'package:sti_sync/shared/providers/providers.dart';

class JoinOrganizationSheet extends ConsumerStatefulWidget {
  const JoinOrganizationSheet({super.key});

  @override
  ConsumerState<JoinOrganizationSheet> createState() =>
      _JoinOrganizationSheetState();
}

enum OrgFilter {
  allEligible,
  myDepartment,
  crossDepartmental,
  all,
}

class _JoinOrganizationSheetState
    extends ConsumerState<JoinOrganizationSheet> {
  final TextEditingController _searchController = TextEditingController();
  List<OrganizationModel> _organizations = [];
  bool _isLoading = true;
  bool _isSubmitting = false;
  String? _selectedOrgId;
  String _searchQuery = '';
  String? _errorMessage;
  OrgFilter _selectedFilter = OrgFilter.allEligible;

  @override
  void initState() {
    super.initState();
    _loadOrganizations();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadOrganizations() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final repo = ref.read(organizationRepositoryProvider);
      final orgs = await repo.fetchAllOrganizations();

      if (!mounted) return;
      if (orgs.isEmpty) {
        setState(() {
          _errorMessage =
              'You are currently offline or no active organizations are available. Please check your internet connection and try again.';
          _isLoading = false;
        });
        return;
      }

      setState(() {
        _organizations = orgs;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage =
            'You are currently offline. Please connect to the internet to browse and join organizations.';
        _isLoading = false;
      });
    }
  }

  Future<void> _submitJoinRequest({
    required OrganizationModel selectedOrg,
    required OrganizationEligibilityResult eval,
  }) async {
    final student = ref.read(authViewModelProvider).student;
    if (student == null || student.id.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please log in to join an organization.')),
      );
      return;
    }

    if (!eval.canApply) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            eval.message ?? 'You are not eligible to join this organization.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final repo = ref.read(organizationRepositoryProvider);
      await repo.joinOrganization(
        student: student,
        organizationId: selectedOrg.id,
      );

      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Join request sent! Pending officer approval.'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        final errorMsg = e.toString().replaceFirst('Exception:', '').trim();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              errorMsg.isNotEmpty
                  ? errorMsg
                  : 'Failed to send join request: $e',
            ),
            backgroundColor: AppColors.error,
          ),
        );
      }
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

    final activeGlobalCount = memberships
        .where((m) => m.countsTowardMembershipLimit)
        .map((m) => m.organizationId)
        .toSet()
        .length;

    final evaluatedMap = <String, OrganizationEligibilityResult>{};
    for (final org in _organizations) {
      evaluatedMap[org.id] = OrganizationEligibilityEvaluator.evaluate(
        targetOrg: org,
        studentDepartment: resolvedDept,
        studentMemberships: memberships,
        rules: rules,
        organizationTypes: orgTypes,
      );
    }

    final filteredOrgs = _organizations.where((org) {
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.trim().toLowerCase();
        final matchesSearch = org.name.toLowerCase().contains(q) ||
            org.acronym.toLowerCase().contains(q) ||
            org.typeName.toLowerCase().contains(q) ||
            org.displayDepartmentSummary.toLowerCase().contains(q) ||
            org.effectiveAllowedDepartmentNames
                .any((d) => d.toLowerCase().contains(q)) ||
            org.effectiveAllowedDepartmentCodes
                .any((d) => d.toLowerCase().contains(q));
        if (!matchesSearch) return false;
      }

      final eval = evaluatedMap[org.id]!;
      switch (_selectedFilter) {
        case OrgFilter.allEligible:
          return eval.isDepartmentEligible;
        case OrgFilter.myDepartment:
          return !org.isCrossDepartmental && eval.isDepartmentEligible;
        case OrgFilter.crossDepartmental:
          return org.isCrossDepartmental;
        case OrgFilter.all:
          return true;
      }
    }).toList();

    OrganizationModel? selectedOrg;
    OrganizationEligibilityResult? selectedEval;
    if (_selectedOrgId != null) {
      for (final org in _organizations) {
        if (org.id == _selectedOrgId) {
          selectedOrg = org;
          selectedEval = evaluatedMap[org.id];
          break;
        }
      }
    }
    final canSubmitSelected =
        selectedOrg != null && selectedEval != null && selectedEval.canApply;

    return Container(
      height: MediaQuery.of(context).size.height * 0.9,
      padding: const EdgeInsets.all(20),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(24),
          topRight: Radius.circular(24),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Drag handle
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Discover Organizations',
                style: AppTextStyles.h2.copyWith(color: AppColors.primaryDark),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const Text(
            'Cross-departmental organizations are open to all students. Departmental organizations are open to students of the listed department(s).',
            style: TextStyle(color: Colors.grey, fontSize: 12.5),
          ),

          // Global limit banner (ONLY displayed when a global limit is configured)
          if (rules.hasGlobalLimit) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: activeGlobalCount >= rules.maxTotalOrganizationsPerStudent!
                    ? Colors.red.shade50
                    : AppColors.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: activeGlobalCount >=
                          rules.maxTotalOrganizationsPerStudent!
                      ? Colors.red.shade200
                      : AppColors.primary.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    activeGlobalCount >= rules.maxTotalOrganizationsPerStudent!
                        ? Icons.warning_amber_rounded
                        : Icons.groups_outlined,
                    size: 18,
                    color: activeGlobalCount >=
                            rules.maxTotalOrganizationsPerStudent!
                        ? Colors.red.shade700
                        : AppColors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      activeGlobalCount >=
                              rules.maxTotalOrganizationsPerStudent!
                          ? 'Global limit reached: $activeGlobalCount / ${rules.maxTotalOrganizationsPerStudent} active organizations joined.'
                          : 'Active memberships: $activeGlobalCount / ${rules.maxTotalOrganizationsPerStudent} organizations joined',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: activeGlobalCount >=
                                rules.maxTotalOrganizationsPerStudent!
                            ? Colors.red.shade800
                            : AppColors.primaryDark,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),

          // Search bar
          TextField(
            controller: _searchController,
            onChanged: (val) => setState(() => _searchQuery = val),
            decoration: InputDecoration(
              hintText: 'Search by name, code, type, or department...',
              prefixIcon: const Icon(Icons.search, color: Colors.grey),
              filled: true,
              fillColor: AppColors.background,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Filter Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildFilterChip(
                  label: 'All Eligible',
                  filter: OrgFilter.allEligible,
                ),
                const SizedBox(width: 8),
                _buildFilterChip(
                  label: 'My Department',
                  filter: OrgFilter.myDepartment,
                ),
                const SizedBox(width: 8),
                _buildFilterChip(
                  label: 'Cross-Departmental',
                  filter: OrgFilter.crossDepartmental,
                ),
                const SizedBox(width: 8),
                _buildFilterChip(
                  label: 'All Organizations',
                  filter: OrgFilter.all,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Organizations list
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _errorMessage != null
                    ? Center(
                        child: Text(
                          _errorMessage!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppColors.error),
                        ),
                      )
                    : filteredOrgs.isEmpty
                        ? const Center(
                            child: Padding(
                              padding: EdgeInsets.all(24.0),
                              child: Text(
                                'No organizations found matching your criteria.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.grey),
                              ),
                            ),
                          )
                        : ListView.separated(
                            shrinkWrap: true,
                            itemCount: filteredOrgs.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              final org = filteredOrgs[index];
                              final eval = evaluatedMap[org.id]!;
                              return _buildOrgCard(
                                context,
                                org: org,
                                eval: eval,
                                isSelected: _selectedOrgId == org.id,
                              );
                            },
                          ),
          ),

          const SizedBox(height: 14),

          // Submit button
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: (canSubmitSelected && !_isSubmitting)
                  ? () => _submitJoinRequest(
                        selectedOrg: selectedOrg!,
                        eval: selectedEval!,
                      )
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.grey.shade200,
                disabledForegroundColor: Colors.grey.shade500,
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
                      selectedOrg == null
                          ? 'Select an Organization to Join'
                          : 'Request to Join ${selectedOrg.acronym.isNotEmpty ? selectedOrg.acronym : selectedOrg.name}',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrgCard(
    BuildContext context, {
    required OrganizationModel org,
    required OrganizationEligibilityResult eval,
    required bool isSelected,
  }) {
    final canSelect = eval.canApply;
    final orgTypeLabel = eval.orgTypeName != 'this type of'
        ? eval.orgTypeName
        : org.typeName;
    final initials = org.acronym.isNotEmpty
        ? (org.acronym.length > 2
            ? org.acronym.substring(0, 2).toUpperCase()
            : org.acronym.toUpperCase())
        : 'OR';

    return InkWell(
      onTap: () async {
        if (canSelect) {
          setState(() {
            _selectedOrgId = isSelected ? null : org.id;
          });
        } else {
          final joined = await OrganizationDetailSheet.show(
            context,
            organization: org,
          );
          if (joined == true && context.mounted) {
            Navigator.of(context).pop();
          }
        }
      },
      borderRadius: BorderRadius.circular(12),
      child: Opacity(
        opacity: canSelect ? 1.0 : 0.72,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isSelected
                ? AppColors.primary.withValues(alpha: 0.08)
                : (canSelect ? Colors.white : Colors.grey.shade50),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected
                  ? AppColors.primary
                  : (canSelect ? Colors.grey.shade200 : Colors.grey.shade300),
              width: isSelected ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor:
                        canSelect ? AppColors.primary : Colors.grey.shade400,
                    backgroundImage:
                        (org.logoUrl != null && org.logoUrl!.isNotEmpty)
                            ? CachedNetworkImageProvider(org.logoUrl!)
                            : null,
                    child: (org.logoUrl == null || org.logoUrl!.isEmpty)
                        ? Text(
                            initials,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          org.name,
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontWeight: FontWeight.bold,
                            color: canSelect
                                ? AppColors.primaryDark
                                : Colors.grey.shade700,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 6,
                          runSpacing: 5,
                          children: [
                            // Scope / Multi-Department badge
                            _buildDepartmentBadge(org, eval.isDepartmentEligible),
                            // Organization Type badge
                            if (orgTypeLabel.isNotEmpty)
                              _buildSmallBadge(
                                label: orgTypeLabel,
                                bgColor: AppColors.accentPurple
                                    .withValues(alpha: 0.1),
                                textColor: AppColors.accentPurple,
                                borderColor: AppColors.accentPurple
                                    .withValues(alpha: 0.25),
                              ),
                            // Per-type cap usage pill (ONLY when per-type cap is configured)
                            if (eval.hasTypeCap)
                              _buildSmallBadge(
                                label:
                                    '${eval.currentSameTypeActiveCount} / ${eval.typeLimit} $orgTypeLabel orgs joined',
                                bgColor: eval.currentSameTypeActiveCount >=
                                        eval.typeLimit!
                                    ? Colors.red.shade50
                                    : Colors.blue.shade50,
                                textColor: eval.currentSameTypeActiveCount >=
                                        eval.typeLimit!
                                    ? Colors.red.shade700
                                    : AppColors.primary,
                                borderColor: eval.currentSameTypeActiveCount >=
                                        eval.typeLimit!
                                    ? Colors.red.shade200
                                    : AppColors.primary.withValues(alpha: 0.25),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Column(
                    children: [
                      if (canSelect)
                        Icon(
                          isSelected
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_unchecked,
                          color: isSelected
                              ? AppColors.primary
                              : Colors.grey.shade400,
                          size: 22,
                        )
                      else
                        _buildBlockedTrailingIcon(eval),
                      const SizedBox(height: 4),
                      InkWell(
                        onTap: () async {
                          final joined = await OrganizationDetailSheet.show(
                            context,
                            organization: org,
                          );
                          if (joined == true && context.mounted) {
                            Navigator.of(context).pop();
                          }
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 2),
                          child: Text(
                            'Details',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (!eval.canApply && eval.message != null) ...[
                const SizedBox(height: 8),
                Container(
                  margin: const EdgeInsets.only(left: 52.0),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: eval.isAlreadyMember
                        ? AppColors.success.withValues(alpha: 0.1)
                        : eval.isPendingApplication
                            ? const Color(0xFFFFF3E0)
                            : Colors.red.shade50,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    eval.message!,
                    style: TextStyle(
                      color: eval.isAlreadyMember
                          ? AppColors.success
                          : eval.isPendingApplication
                              ? Colors.amber.shade900
                              : Colors.red.shade800,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDepartmentBadge(OrganizationModel org, bool isDeptEligible) {
    if (org.isCrossDepartmental) {
      return _buildSmallBadge(
        label: 'Cross-Departmental',
        bgColor: AppColors.success.withValues(alpha: 0.12),
        textColor: AppColors.success,
        borderColor: AppColors.success.withValues(alpha: 0.3),
      );
    }

    final summary = org.displayDepartmentSummary;
    return _buildSmallBadge(
      label: isDeptEligible ? 'Eligible: $summary' : 'Only: $summary',
      bgColor: isDeptEligible
          ? AppColors.primary.withValues(alpha: 0.12)
          : Colors.red.shade50,
      textColor: isDeptEligible ? AppColors.primary : Colors.red.shade700,
      borderColor: isDeptEligible
          ? AppColors.primary.withValues(alpha: 0.3)
          : Colors.red.shade200,
    );
  }

  Widget _buildBlockedTrailingIcon(OrganizationEligibilityResult eval) {
    if (eval.isAlreadyMember) {
      return const Icon(Icons.verified_rounded,
          color: AppColors.success, size: 22);
    }
    if (eval.isPendingApplication) {
      return Icon(Icons.hourglass_top_rounded,
          color: Colors.amber.shade800, size: 22);
    }
    return Icon(Icons.lock_outline_rounded,
        color: Colors.red.shade400, size: 20);
  }

  Widget _buildSmallBadge({
    required String label,
    required Color bgColor,
    required Color textColor,
    required Color borderColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: borderColor, width: 0.8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: textColor,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required OrgFilter filter,
  }) {
    final isSelected = _selectedFilter == filter;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          color: isSelected ? Colors.white : AppColors.primaryDark,
        ),
      ),
      selected: isSelected,
      onSelected: (selected) {
        if (selected) {
          setState(() {
            _selectedFilter = filter;
          });
        }
      },
      selectedColor: AppColors.primary,
      backgroundColor: Colors.grey.shade100,
      side: BorderSide(
        color: isSelected ? AppColors.primary : Colors.grey.shade300,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
    );
  }
}
