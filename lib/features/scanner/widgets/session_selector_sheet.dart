import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sti_sync/core/theme/app_colors.dart';
import 'package:sti_sync/core/theme/app_text_styles.dart';
import 'package:sti_sync/shared/providers/providers.dart';
import '../../events/models/event_model.dart';
import '../models/scanner_assignment_model.dart';
import '../utils/session_timing_evaluator.dart';
import '../../../core/utils/date_formatter.dart';

class SessionSelectorSheet extends ConsumerStatefulWidget {
  final ScannerAssignmentModel assignment;
  final Function(String sessionId, String gateType) onStartScanning;

  const SessionSelectorSheet({
    super.key,
    required this.assignment,
    required this.onStartScanning,
  });

  @override
  ConsumerState<SessionSelectorSheet> createState() =>
      _SessionSelectorSheetState();
}

class _SessionSelectorSheetState extends ConsumerState<SessionSelectorSheet> {
  String? _selectedSessionId;
  String? _selectedGateType;

  @override
  void initState() {
    super.initState();
    // Auto-select session if only one exists
    if (widget.assignment.sessions.length == 1) {
      _selectedSessionId = widget.assignment.sessions.first['id'] as String?;
    }
  }

  /// Merges local scanner session data with live [EventSessionModel] data
  /// when available so Attendance Guide rules stay up to date.
  List<Map<String, dynamic>> _resolveEffectiveSessions(EventModel? liveEvent) {
    final liveById = <String, EventSessionModel>{};
    if (liveEvent != null) {
      for (final ls in liveEvent.sessions) {
        if (ls.id.isNotEmpty) {
          liveById[ls.id] = ls;
        }
      }
    }

    if (widget.assignment.sessions.isNotEmpty) {
      return widget.assignment.sessions.map((raw) {
        final merged = Map<String, dynamic>.from(raw);
        final id = (merged['id'] as String? ?? '').trim();
        final live = liveById[id];
        if (live != null) {
          if (live.title.trim().isNotEmpty) merged['title'] = live.title;
          if (live.date.trim().isNotEmpty) merged['date'] = live.date;
          if (live.startTime.trim().isNotEmpty) {
            merged['startTime'] = live.startTime;
          }
          if (live.endTime.trim().isNotEmpty) merged['endTime'] = live.endTime;
          if (live.timeInOpen.trim().isNotEmpty) {
            merged['timeInOpen'] = live.timeInOpen;
          }
          if (live.timeInClose.trim().isNotEmpty) {
            merged['timeInClose'] = live.timeInClose;
          }
          merged['isLateEnabled'] = live.isLateEnabled;
          if (live.markLateAfter != null && live.markLateAfter!.isNotEmpty) {
            merged['markLateAfter'] = live.markLateAfter;
          }
          merged['hasTimeOut'] = live.hasTimeOut;
          if (live.timeOutOpen != null) merged['timeOutOpen'] = live.timeOutOpen;
          if (live.timeOutClose != null) {
            merged['timeOutClose'] = live.timeOutClose;
          }
        }
        return merged;
      }).toList();
    }

    if (liveEvent != null && liveEvent.sessions.isNotEmpty) {
      final rawAssigned = widget.assignment.permissions['assignedSessionIds'];
      final assignedIds = rawAssigned is List
          ? rawAssigned.map((e) => e.toString()).where((e) => e.isNotEmpty).toSet()
          : <String>{};
      final source = assignedIds.isNotEmpty
          ? liveEvent.sessions.where((s) => assignedIds.contains(s.id))
          : liveEvent.sessions;
      return source.map((s) => s.toMap()).toList();
    }

    return const [];
  }

  String _pickTimeRange(String startRaw, String endRaw) {
    final start = startRaw.trim();
    final end = endRaw.trim();
    final fStart = start.isNotEmpty ? formatAppTime(start, fallback: start) : '';
    final fEnd = end.isNotEmpty ? formatAppTime(end, fallback: end) : '';
    if (fStart.isNotEmpty && fEnd.isNotEmpty) return '$fStart – $fEnd';
    if (fStart.isNotEmpty) return fStart;
    if (fEnd.isNotEmpty) return fEnd;
    return 'TBA';
  }

  void _showLockoutReason(String reason) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.info_outline, color: Colors.white, size: 18),
            const SizedBox(width: 10),
            Expanded(child: Text(reason)),
          ],
        ),
        backgroundColor: AppColors.primaryDark,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final permissions = widget.assignment.permissions;
    final hasCheckInPermission = permissions['canCheckIn'] == true;
    final hasCheckOutPermission = permissions['canCheckOut'] == true;
    final liveEvent =
        ref.watch(eventDetailProvider(widget.assignment.eventId)).valueOrNull;
    final effectiveSessions = _resolveEffectiveSessions(liveEvent);
    final effectiveGrace =
        liveEvent?.gracePeriodMinutes ?? widget.assignment.gracePeriodMinutes;
    final effectiveLateThreshold = liveEvent?.lateThresholdMinutes ??
        widget.assignment.lateThresholdMinutes;

    if (_selectedSessionId == null && effectiveSessions.length == 1) {
      _selectedSessionId = effectiveSessions.first['id'] as String?;
    }

    // Retrieve currently selected session map
    Map<String, dynamic> selectedSession = {};
    if (_selectedSessionId != null) {
      selectedSession = effectiveSessions.firstWhere(
        (s) => s['id'] == _selectedSessionId,
        orElse: () => {},
      );
    } else if (effectiveSessions.isNotEmpty) {
      selectedSession = effectiveSessions.first;
    }

    final bool sessionHasTimeOut = selectedSession['hasTimeOut'] == true;

    // Timing evaluations
    final timeInTiming = SessionTimingEvaluator.evaluateTimeIn(
      selectedSession,
      fallbackGrace: effectiveGrace,
      fallbackLateThreshold: effectiveLateThreshold,
    );

    final timeOutTiming = SessionTimingEvaluator.evaluateTimeOut(
      selectedSession,
      fallbackLateThreshold: effectiveLateThreshold,
    );

    // Gate availability conditions
    final bool isTimeInAllowed = hasCheckInPermission && timeInTiming.isOpen;
    final bool isTimeOutAllowed =
        hasCheckOutPermission && sessionHasTimeOut && timeOutTiming.isOpen;

    // Determine subtitle & lockout reasons for Time-In
    final String timeInSubtitle;
    final String timeInLockoutReason;
    final Color timeInColor;

    if (!hasCheckInPermission) {
      timeInSubtitle = 'No Permission';
      timeInLockoutReason = 'You do not have permission to scan Time-In.';
      timeInColor = Colors.grey;
    } else if (timeInTiming.isNotStarted) {
      timeInSubtitle = timeInTiming.message;
      timeInLockoutReason = 'Time-In has not started yet. ${timeInTiming.message}.';
      timeInColor = Colors.amber.shade800;
    } else if (timeInTiming.isClosed) {
      timeInSubtitle = timeInTiming.message;
      timeInLockoutReason = 'Time-In window has ended. ${timeInTiming.message}.';
      timeInColor = AppColors.error;
    } else {
      timeInSubtitle = timeInTiming.attendanceStatus == 'Late'
          ? 'Late Threshold'
          : 'Open (On-Time)';
      timeInLockoutReason = '';
      timeInColor = timeInTiming.attendanceStatus == 'Late'
          ? Colors.orange.shade800
          : AppColors.success;
    }

    // Determine subtitle & lockout reasons for Time-Out
    final String timeOutSubtitle;
    final String timeOutLockoutReason;
    final Color timeOutColor;

    if (!sessionHasTimeOut) {
      timeOutSubtitle = 'Not Configured';
      timeOutLockoutReason = 'This session does not require a Time-Out scan.';
      timeOutColor = Colors.grey;
    } else if (!hasCheckOutPermission) {
      timeOutSubtitle = 'No Permission';
      timeOutLockoutReason = 'You do not have permission to scan Time-Out.';
      timeOutColor = Colors.grey;
    } else if (timeOutTiming.isNotStarted) {
      timeOutSubtitle = timeOutTiming.message;
      timeOutLockoutReason = 'Time-Out has not started yet. ${timeOutTiming.message}.';
      timeOutColor = Colors.amber.shade800;
    } else if (timeOutTiming.isClosed) {
      timeOutSubtitle = timeOutTiming.message;
      timeOutLockoutReason = 'Time-Out window has ended. ${timeOutTiming.message}.';
      timeOutColor = AppColors.error;
    } else {
      timeOutSubtitle = 'Open';
      timeOutLockoutReason = '';
      timeOutColor = AppColors.success;
    }

    // Auto-select valid gate if selected is no longer valid
    if (_selectedGateType == 'Time-In' && !isTimeInAllowed) {
      _selectedGateType = isTimeOutAllowed ? 'Time-Out' : null;
    } else if (_selectedGateType == 'Time-Out' && !isTimeOutAllowed) {
      _selectedGateType = isTimeInAllowed ? 'Time-In' : null;
    } else if (_selectedGateType == null) {
      if (isTimeInAllowed && !isTimeOutAllowed) {
        _selectedGateType = 'Time-In';
      } else if (!isTimeInAllowed && isTimeOutAllowed) {
        _selectedGateType = 'Time-Out';
      }
    }

    final activeGateType = _selectedGateType;

    final maxSheetHeight = MediaQuery.of(context).size.height * 0.88;

    return Container(
      constraints: BoxConstraints(maxHeight: maxSheetHeight),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Configure Scanner',
                    style: AppTextStyles.h2.copyWith(color: AppColors.primaryDark, fontSize: 20),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'Select Session',
                style: AppTextStyles.bodyMedium.copyWith(color: Colors.grey.shade600),
              ),
              const SizedBox(height: 8),
              if (effectiveSessions.isEmpty)
                Text('No sessions available', style: TextStyle(color: Colors.grey.shade500))
              else
                ...effectiveSessions.asMap().entries.map((entry) {
                  final index = entry.key;
                  final session = entry.value;
                  final id = session['id'] as String?;
                  final rawTitle = (session['title'] ??
                          session['sessionTitle'] ??
                          session['name'] ??
                          session['sessionName'] ??
                          session['label']) as String?;
                  final name = (rawTitle != null && rawTitle.trim().isNotEmpty)
                      ? rawTitle.trim()
                      : 'Session ${index + 1}';
                  final date = session['date'] as String? ?? '';
                  final startTime = (session['startTime'] as String? ?? '').trim();
                  final endTime = (session['endTime'] as String? ?? '').trim();
                  final timeInOpen = (session['timeInOpen'] as String? ?? '').trim();
                  final timeInClose = (session['timeInClose'] as String? ?? '').trim();
                  final hasTimeOut = session['hasTimeOut'] == true;
                  final timeOutOpen = (session['timeOutOpen'] as String? ?? '').trim();
                  final timeOutClose = (session['timeOutClose'] as String? ?? '').trim();
                  final isLateEnabled = session['isLateEnabled'] == true;
                  final markLateAfter = (session['markLateAfter'] as String? ?? '').trim();

                  // Prefer the actual configured Time-In/Time-Out scan bounds over raw defaults.
                  final windowStart = timeInOpen.isNotEmpty ? timeInOpen : startTime;
                  final windowEnd = (hasTimeOut && timeOutClose.isNotEmpty)
                      ? timeOutClose
                      : (timeInClose.isNotEmpty ? timeInClose : endTime);

                  final formattedDate = formatAppDate(date, fallback: date);
                  final timeDisplay = _pickTimeRange(windowStart, windowEnd);
                  final timeInDisplay = _pickTimeRange(
                    timeInOpen.isNotEmpty ? timeInOpen : startTime,
                    timeInClose.isNotEmpty ? timeInClose : endTime,
                  );
                  final timeOutDisplay = hasTimeOut
                      ? _pickTimeRange(timeOutOpen, timeOutClose)
                      : 'Not required (Check-In only)';

                  String lateRuleText;
                  if (isLateEnabled && markLateAfter.isNotEmpty) {
                    lateRuleText =
                        'After ${formatAppTime(markLateAfter, fallback: markLateAfter)}';
                  } else if (effectiveGrace != null && effectiveGrace > 0) {
                    lateRuleText = '$effectiveGrace min grace after start';
                  } else if (isLateEnabled) {
                    lateRuleText = 'Enabled';
                  } else {
                    lateRuleText = 'On-time while Time-In is open';
                  }

                  final sTimeInEval = SessionTimingEvaluator.evaluateTimeIn(
                    session,
                    fallbackGrace: effectiveGrace,
                    fallbackLateThreshold: effectiveLateThreshold,
                  );
                  final sTimeOutEval = hasTimeOut
                      ? SessionTimingEvaluator.evaluateTimeOut(
                          session,
                          fallbackLateThreshold: effectiveLateThreshold,
                        )
                      : null;

                  final String statusBadgeText;
                  final Color statusBadgeColor;
                  if (sTimeInEval.isOpen) {
                    statusBadgeText = sTimeInEval.attendanceStatus == 'Late'
                        ? 'Time-In (Late)'
                        : 'Time-In Open';
                    statusBadgeColor = sTimeInEval.attendanceStatus == 'Late'
                        ? Colors.orange.shade800
                        : AppColors.success;
                  } else if (sTimeOutEval != null && sTimeOutEval.isOpen) {
                    statusBadgeText = 'Time-Out Open';
                    statusBadgeColor = AppColors.primary;
                  } else if (sTimeInEval.isNotStarted ||
                      (sTimeOutEval != null && sTimeOutEval.isNotStarted)) {
                    statusBadgeText = 'Upcoming';
                    statusBadgeColor = Colors.amber.shade800;
                  } else {
                    statusBadgeText = 'Closed';
                    statusBadgeColor = Colors.grey.shade600;
                  }

                  final isSelected = _selectedSessionId == id;

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10.0),
                    child: InkWell(
                      onTap: () {
                        setState(() {
                          _selectedSessionId = id;
                        });
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: isSelected ? AppColors.secondary : Colors.grey.shade300,
                            width: isSelected ? 2 : 1,
                          ),
                          borderRadius: BorderRadius.circular(14),
                          color: isSelected
                              ? AppColors.secondary.withValues(alpha: 0.08)
                              : Colors.white,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Icon(
                                    isSelected
                                        ? Icons.radio_button_checked
                                        : Icons.radio_button_unchecked,
                                    color: isSelected
                                        ? AppColors.secondary
                                        : Colors.grey.shade400,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              name,
                                              style: AppTextStyles.bodyMedium.copyWith(
                                                fontWeight: FontWeight.bold,
                                                color: AppColors.primaryDark,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: statusBadgeColor.withValues(alpha: 0.12),
                                              borderRadius: BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              statusBadgeText,
                                              style: AppTextStyles.labelSmall.copyWith(
                                                color: statusBadgeColor,
                                                fontSize: 10,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '$formattedDate • $timeDisplay',
                                        style: AppTextStyles.labelSmall.copyWith(
                                          color: Colors.grey.shade700,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? Colors.white
                                    : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.grey.shade200),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.schedule_rounded,
                                        size: 13,
                                        color: AppColors.primary,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Attendance Guide',
                                        style: AppTextStyles.labelSmall.copyWith(
                                          color: AppColors.primaryDark,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  _GuideDetailRow(
                                    label: 'Time-In',
                                    value: timeInDisplay,
                                  ),
                                  const SizedBox(height: 4),
                                  _GuideDetailRow(
                                    label: 'Marked Late',
                                    value: lateRuleText,
                                  ),
                                  const SizedBox(height: 4),
                                  _GuideDetailRow(
                                    label: 'Time-Out',
                                    value: timeOutDisplay,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),

          const SizedBox(height: 20),
          Text(
            'Gate Type',
            style: AppTextStyles.bodyMedium.copyWith(color: Colors.grey.shade600),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _GateTypeButton(
                  title: 'Time-In',
                  subtitle: timeInSubtitle,
                  subtitleColor: timeInColor,
                  icon: Icons.login,
                  isSelected: activeGateType == 'Time-In',
                  isEnabled: isTimeInAllowed,
                  onTap: () => setState(() => _selectedGateType = 'Time-In'),
                  onDisabledTap: () => _showLockoutReason(timeInLockoutReason),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _GateTypeButton(
                  title: 'Time-Out',
                  subtitle: timeOutSubtitle,
                  subtitleColor: timeOutColor,
                  icon: Icons.logout,
                  isSelected: activeGateType == 'Time-Out',
                  isEnabled: isTimeOutAllowed,
                  onTap: () => setState(() => _selectedGateType = 'Time-Out'),
                  onDisabledTap: () => _showLockoutReason(timeOutLockoutReason),
                ),
              ),
            ],
          ),

          const SizedBox(height: 28),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: (_selectedSessionId != null && activeGateType != null)
                  ? () {
                      Navigator.of(context).pop();
                      widget.onStartScanning(_selectedSessionId!, activeGateType);
                    }
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: Text(
                'Start Scanning',
                style: AppTextStyles.bodyLarge.copyWith(color: Colors.white, fontWeight: FontWeight.bold),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
        ),
      ),
    );
  }
}

class _GuideDetailRow extends StatelessWidget {
  final String label;
  final String value;

  const _GuideDetailRow({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 88,
          child: Text(
            label,
            style: AppTextStyles.labelSmall.copyWith(
              color: Colors.grey.shade600,
              fontSize: 11,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: AppTextStyles.labelSmall.copyWith(
              color: AppColors.primaryDark,
              fontWeight: FontWeight.w600,
              fontSize: 11,
            ),
          ),
        ),
      ],
    );
  }
}

class _GateTypeButton extends StatelessWidget {
  final String title;
  final String subtitle;
  final Color subtitleColor;
  final IconData icon;
  final bool isSelected;
  final bool isEnabled;
  final VoidCallback onTap;
  final VoidCallback onDisabledTap;

  const _GateTypeButton({
    required this.title,
    required this.subtitle,
    required this.subtitleColor,
    required this.icon,
    required this.isSelected,
    required this.isEnabled,
    required this.onTap,
    required this.onDisabledTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: isEnabled ? onTap : onDisabledTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        decoration: BoxDecoration(
          border: Border.all(
            color: isSelected
                ? AppColors.secondary
                : (isEnabled ? Colors.grey.shade300 : Colors.grey.shade200),
            width: isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(12),
          color: isSelected
              ? AppColors.secondary.withValues(alpha: 0.1)
              : (isEnabled ? Colors.transparent : Colors.grey.shade50),
        ),
        child: Column(
          children: [
            Icon(
              icon,
              color: isSelected
                  ? AppColors.secondary
                  : (isEnabled ? AppColors.primaryDark : Colors.grey.shade400),
            ),
            const SizedBox(height: 6),
            Text(
              title,
              style: AppTextStyles.bodyMedium.copyWith(
                color: isSelected
                    ? AppColors.secondary
                    : (isEnabled ? AppColors.primaryDark : Colors.grey.shade500),
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.labelSmall.copyWith(
                color: subtitleColor,
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
