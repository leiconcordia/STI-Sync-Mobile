import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:sti_sync/core/theme/app_colors.dart';
import 'package:sti_sync/core/theme/app_text_styles.dart';
import '../../../core/local/app_database.dart';

enum ScanResultType {
  success,
  duplicate,
  notRegistered,
  wrongEvent,
  paymentRequired,
  invalidFormat,
  windowNotOpen,
  windowClosed,
  eventCancelled,
}

class ScanResultOverlay extends StatefulWidget {
  final ScanResultType type;
  final CachedParticipant? participant;
  final String? extraMessage;
  final VoidCallback onDismiss;
  final String? gateType; // 'Time-In' or 'Time-Out'
  final String? status; // 'Present' or 'Late'

  const ScanResultOverlay({
    super.key,
    required this.type,
    required this.onDismiss,
    this.participant,
    this.extraMessage,
    this.gateType,
    this.status,
  });

  @override
  State<ScanResultOverlay> createState() => _ScanResultOverlayState();
}

class _ScanResultOverlayState extends State<ScanResultOverlay> with SingleTickerProviderStateMixin {
  late AnimationController _progressController;

  @override
  void initState() {
    super.initState();
    _progressController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
    
    _progressController.reverse(from: 1.0).then((_) {
      if (mounted) widget.onDismiss();
    });
  }

  @override
  void dispose() {
    _progressController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Color bgColor;
    IconData icon;
    String title;
    String subtitle;

    switch (widget.type) {
      case ScanResultType.success:
        final isLate = widget.status?.toLowerCase() == 'late';
        bgColor = isLate ? Colors.orange.shade800 : Colors.green.shade700;
        icon = isLate ? Icons.access_time : Icons.check_circle_outline;
        if (widget.participant != null) {
          String coursePart = 'Student';
          if (widget.participant!.course != null && widget.participant!.course!.trim().isNotEmpty) {
            coursePart = widget.participant!.course!.trim();
            if (coursePart.contains('-')) {
              coursePart = coursePart.split('-').first.trim();
            } else if (coursePart.contains('•')) {
              coursePart = coursePart.split('•').first.trim();
            }
          }
          final actionPart = widget.gateType == 'Time-Out'
              ? (isLate ? 'Checked Out (Late)' : 'Checked Out')
              : (isLate ? 'Checked In (Late)' : 'Checked In');
          title = '${widget.participant!.studentName} • $coursePart • $actionPart';
        } else {
          title = widget.gateType == 'Time-Out'
              ? (isLate ? 'CHECKED OUT (LATE)' : 'CHECKED OUT ✓')
              : (isLate ? 'CHECKED IN (LATE)' : 'CHECKED IN ✓');
        }
        subtitle = widget.extraMessage ?? (isLate ? 'Recorded as Late' : 'Recorded as On-Time');
        break;
      case ScanResultType.duplicate:
        bgColor = Colors.red.shade700;
        icon = Icons.cancel_outlined;
        title = widget.gateType == 'Time-Out' ? 'Already Checked Out' : 'Already Checked In';
        subtitle = widget.extraMessage ?? 'Already scanned for this session.';
        break;
      case ScanResultType.windowNotOpen:
        bgColor = Colors.indigo.shade800;
        icon = Icons.lock_clock;
        title = 'Window Not Open';
        subtitle = widget.extraMessage ?? 'Attendance window is not yet open.';
        break;
      case ScanResultType.windowClosed:
        bgColor = Colors.deepOrange.shade900;
        icon = Icons.timer_off_outlined;
        title = 'Window Closed';
        subtitle = widget.extraMessage ?? 'Attendance window has closed for this session.';
        break;
      case ScanResultType.paymentRequired:
        bgColor = AppColors.primaryDark; // Dark navy
        icon = Icons.lock_outline;
        title = 'Payment Required';
        subtitle = widget.extraMessage ?? 'QR ticket is locked due to unpaid fees.';
        break;
      case ScanResultType.wrongEvent:
        bgColor = Colors.red.shade700;
        icon = Icons.error_outline;
        title = 'Not Eligible for this Event';
        subtitle = widget.extraMessage ?? 'This QR ticket is for a different event.';
        break;
      case ScanResultType.notRegistered:
        bgColor = Colors.red.shade700;
        icon = Icons.person_off_outlined;
        title = 'Not Eligible for this Event';
        subtitle = widget.extraMessage ?? 'Student is not in the eligible roster for this event.';
        break;
      case ScanResultType.invalidFormat:
        bgColor = Colors.red.shade700;
        icon = Icons.qr_code_scanner;
        title = 'Invalid QR Code!';
        subtitle = widget.extraMessage ?? 'The scanned QR code is not recognized.';
        break;
      case ScanResultType.eventCancelled:
        bgColor = Colors.red.shade900;
        icon = Icons.cancel_outlined;
        title = 'Event Cancelled!';
        subtitle = widget.extraMessage ?? 'Attendance scanning is voided because this event was cancelled.';
        break;
    }

    return GestureDetector(
      onTap: widget.onDismiss,
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: double.infinity,
          height: double.infinity,
          color: bgColor.withValues(alpha: 0.95),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Spacer(),
              Icon(icon, size: 80, color: Colors.white),
              const SizedBox(height: 24),
              Text(
                title,
                style: AppTextStyles.h1.copyWith(color: Colors.white, fontSize: 28),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  subtitle,
                  style: AppTextStyles.bodyMedium.copyWith(color: Colors.white70),
                  textAlign: TextAlign.center,
                ),
              ),
              if (widget.participant != null) ...[
                const SizedBox(height: 48),
                Container(
                  padding: const EdgeInsets.all(24),
                  margin: const EdgeInsets.symmetric(horizontal: 32),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.1),
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),

                  child: Column(
                    children: [
                      CircleAvatar(
                        radius: 40,
                        backgroundColor: AppColors.background,
                        backgroundImage: widget.participant!.profilePhotoUrl != null &&
                                widget.participant!.profilePhotoUrl!.isNotEmpty
                            ? CachedNetworkImageProvider(widget.participant!.profilePhotoUrl!)
                            : null,
                        child: widget.participant!.profilePhotoUrl == null ||
                                widget.participant!.profilePhotoUrl!.isEmpty
                            ? const Icon(Icons.person, size: 40, color: AppColors.primary)
                            : null,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        widget.participant!.studentName,
                        style: AppTextStyles.h2.copyWith(color: AppColors.primaryDark),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${widget.participant!.studentNumber} • ${widget.participant!.course} ${widget.participant!.yearLevel}',
                        style: AppTextStyles.bodyMedium.copyWith(color: Colors.grey.shade600),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ],
              const Spacer(),
              AnimatedBuilder(
                animation: _progressController,
                builder: (context, child) {
                  return LinearProgressIndicator(
                    value: _progressController.value,
                    backgroundColor: Colors.transparent,
                    valueColor: const AlwaysStoppedAnimation<Color>(Colors.amber),
                    minHeight: 6,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
