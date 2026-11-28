import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sti_sync/core/theme/app_colors.dart';
import 'package:sti_sync/core/theme/app_text_styles.dart';
import '../models/event_model.dart';

class AttendanceGuideBottomSheet extends StatelessWidget {
  final EventModel event;

  const AttendanceGuideBottomSheet({super.key, required this.event});

  static void show(BuildContext context, EventModel event) {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => AttendanceGuideBottomSheet(event: event),
    );
  }

  DateTime? _parseSessionDateTime(EventSessionModel session, String time) {
    if (session.date.isEmpty || time.isEmpty) return null;
    try {
      return DateFormat('yyyy-MM-dd HH:mm')
          .parseStrict('${session.date} $time');
    } catch (_) {
      try {
        return DateFormat('yyyy-MM-dd h:mm a')
            .parseStrict('${session.date} $time');
      } catch (_) {
        return null;
      }
    }
  }

  String _formatTime(DateTime? dt) {
    if (dt == null) return 'TBA';
    return DateFormat('h:mm a').format(dt);
  }

  String _formatSessionTime(EventSessionModel session, String time) {
    if (time.trim().isEmpty) return 'TBA';
    final parsed = _parseSessionDateTime(session, time.trim());
    return parsed != null ? _formatTime(parsed) : time.trim();
  }

  String _formatSessionDate(String date) {
    if (date.trim().isEmpty) return event.displayDate;
    final parsed = DateTime.tryParse(date.trim());
    if (parsed == null) return date;
    return DateFormat('MMM d, yyyy').format(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final sessions = event.sessions;

    return Container(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.schedule_rounded,
                      color: AppColors.primary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Attendance Guide',
                          style: AppTextStyles.h2.copyWith(
                            color: AppColors.primaryDark,
                            fontSize: 18,
                          ),
                        ),
                        Text(
                          event.title,
                          style: AppTextStyles.labelSmall.copyWith(
                            color: Colors.grey.shade600,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              if (sessions.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildGuideRow('Activity Date', event.displayDate),
                      if (event.gracePeriodMinutes != null)
                        _buildGuideRow(
                          'Grace Period',
                          '${event.gracePeriodMinutes} min after start',
                        ),
                      if (event.lateThresholdMinutes != null)
                        _buildGuideRow(
                          'Late Cutoff',
                          '${event.lateThresholdMinutes} min after start',
                        ),
                      const SizedBox(height: 4),
                      Text(
                        'Check in on time when the activity starts so your attendance is not marked late.',
                        style: AppTextStyles.labelSmall.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                )
              else
                ...sessions.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final session = entry.value;
                  return Padding(
                    padding: EdgeInsets.only(
                      bottom: idx == sessions.length - 1 ? 0 : 12,
                    ),
                    child: _buildSessionCard(
                      session,
                      sessionNumber: sessions.length > 1 ? idx + 1 : null,
                    ),
                  );
                }),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryDark,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Got it',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSessionCard(EventSessionModel session, {int? sessionNumber}) {
    final opens = _parseSessionDateTime(session, session.timeInOpen) ??
        _parseSessionDateTime(session, session.startTime);
    final configuredClose = _parseSessionDateTime(session, session.timeInClose);
    final end = _parseSessionDateTime(session, session.endTime);
    final markLateDt = session.isLateEnabled &&
            (session.markLateAfter ?? '').trim().isNotEmpty
        ? _parseSessionDateTime(session, session.markLateAfter!.trim())
        : null;

    final int? graceMinutes = event.gracePeriodMinutes;
    final DateTime? onTimeUntil;
    if (markLateDt != null) {
      onTimeUntil = markLateDt;
    } else if (graceMinutes != null && opens != null) {
      final startRef = _parseSessionDateTime(session, session.startTime) ?? opens;
      onTimeUntil = startRef.add(
        Duration(minutes: graceMinutes.clamp(0, 24 * 60).toInt()),
      );
    } else {
      onTimeUntil = null;
    }

    final fallbackClose = configuredClose ?? end ?? onTimeUntil ?? opens;
    final thresholdClose = configuredClose ??
        (event.lateThresholdMinutes == null || opens == null
            ? fallbackClose
            : (_parseSessionDateTime(session, session.startTime) ?? opens).add(
                Duration(
                  minutes: event.lateThresholdMinutes!.clamp(0, 24 * 60).toInt(),
                ),
              ));
    final lateUntil = thresholdClose != null &&
            onTimeUntil != null &&
            thresholdClose.isBefore(onTimeUntil)
        ? onTimeUntil
        : thresholdClose;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.calendar_today, size: 14, color: AppColors.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  session.title.trim().isNotEmpty
                      ? '${session.title.trim()} • ${_formatSessionDate(session.date)}'
                      : (sessionNumber != null
                          ? 'Session $sessionNumber • ${_formatSessionDate(session.date)}'
                          : _formatSessionDate(session.date)),
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: AppColors.primaryDark,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildGuideRow('Time-In Opens', _formatTime(opens)),
          if (onTimeUntil != null)
            _buildGuideRow(
              markLateDt != null
                  ? 'Considered Late After'
                  : (graceMinutes != null && graceMinutes > 0
                      ? 'On-Time Until ($graceMinutes min grace)'
                      : 'Considered Late After'),
              _formatTime(onTimeUntil),
            ),
          _buildGuideRow('Time-In Closes', _formatTime(lateUntil)),
          if (session.hasTimeOut)
            _buildGuideRow(
              'Time-Out Window',
              '${_formatSessionTime(session, session.timeOutOpen ?? '')} to '
                  '${_formatSessionTime(session, session.timeOutClose ?? '')}',
            ),
          const SizedBox(height: 6),
          Text(
            onTimeUntil != null
                ? 'Check in between ${_formatTime(opens)} and ${_formatTime(onTimeUntil)} to be marked Present. Check-ins after ${_formatTime(onTimeUntil)} up to ${_formatTime(lateUntil)} are marked Late.'
                : 'Check in between ${_formatTime(opens)} and ${_formatTime(lateUntil)} to be marked Present.',
            style: AppTextStyles.labelSmall.copyWith(
              color: AppColors.textSecondary,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGuideRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: AppTextStyles.labelSmall.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ),
          Text(
            value,
            style: AppTextStyles.labelSmall.copyWith(
              color: AppColors.primaryDark,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}
