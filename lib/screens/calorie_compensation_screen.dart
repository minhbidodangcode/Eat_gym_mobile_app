import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/api_service.dart';
import '../services/nutrition_advanced_api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_skeleton.dart';
import '../widgets/app_state_view.dart';
import '../widgets/status_badge.dart';

class CalorieCompensationScreen extends StatefulWidget {
  const CalorieCompensationScreen({super.key});

  @override
  State<CalorieCompensationScreen> createState() =>
      _CalorieCompensationScreenState();
}

class _CalorieCompensationScreenState extends State<CalorieCompensationScreen> {
  bool _isLoading = false;
  bool _isFetching = true;
  bool _showHowItWorks = false;
  String? _errorMessage;
  List<Map<String, dynamic>> _deviations = [];
  double _userTargetKcal = 2000.0;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  double get _pendingExcessKcal {
    double total = 0;
    for (final d in _deviations) {
      if (d['isCompensated'] == true) continue;
      final target = (d['targetKcal'] as num?)?.toDouble() ?? _userTargetKcal;
      final actual = (d['actualKcal'] as num?)?.toDouble() ?? target;
      final delta = (d['deltaKcal'] as num?)?.toDouble() ?? (actual - target);
      if (delta > 0) total += delta;
    }
    return total;
  }

  int get _pendingCount =>
      _deviations.where((d) => d['isCompensated'] != true).length;

  String _friendlyError(Object error) {
    return ApiService.friendlyError(
      error,
      fallback: 'Đã xảy ra lỗi. Vui lòng thử lại sau.',
    );
  }

  void _showStatusSnackBar(String message, {required Color backgroundColor}) {
    if (!mounted) return;
    final foreground = AppColors.contrastOn(backgroundColor);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w600,
              ),
        ),
        backgroundColor: backgroundColor,
        behavior: SnackBarBehavior.floating,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
      ),
    );
  }

  Future<void> _loadData() async {
    setState(() {
      _isFetching = true;
      _errorMessage = null;
    });
    try {
      final profile =
          await ApiService.getLocalProfile() ?? await ApiService.getProfile();
      if (profile != null) {
        final target = (profile['targetMacros']?['calories'] as num?)?.toDouble() ??
            (profile['tdeeKcal'] as num?)?.toDouble() ??
            2000.0;
        _userTargetKcal = target;
      }

      _deviations = await NutritionAdvancedApiService.getDeviations();
    } catch (e) {
      _errorMessage = _friendlyError(e);
    }

    if (mounted) setState(() => _isFetching = false);
  }

  Future<void> _triggerCompensation(String deviationId, int days) async {
    HapticFeedback.mediumImpact();
    setState(() => _isLoading = true);
    try {
      final result = await NutritionAdvancedApiService.allocateCompensation(
        deviationId: deviationId,
        horizonDays: days,
        minKcalPerMeal: 300,
      );

      if (!mounted) return;
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final status = result['compensation']?['status'] ?? 'thành công';
      _showStatusSnackBar(
        'Bù trừ Calo hoàn tất ($status)! Đã tự động giảm chỉ tiêu calo của các ngày tới.',
        backgroundColor: isDark ? AppColorsDark.success : AppColors.success,
      );

      await _loadData();
    } catch (e) {
      if (!mounted) return;
      _showStatusSnackBar(
        'Không thể bù trừ Calo: ${_friendlyError(e)}',
        backgroundColor: Theme.of(context).colorScheme.error,
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _showRecordDeviationDialog() async {
    HapticFeedback.selectionClick();
    final actualCtrl = TextEditingController(
      text: (_userTargetKcal + 500).toStringAsFixed(0),
    );
    final noteCtrl = TextEditingController(text: 'Tiệc nướng cùng bạn bè');
    String? inlineError;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final isDark = theme.brightness == Brightness.dark;
        final warningColor = isDark ? AppColorsDark.warning : AppColors.warning;

        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: warningColor),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      'Ghi nhận ăn vượt Calo',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Mục tiêu hàng ngày: ${_userTargetKcal.toStringAsFixed(0)} kcal',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      controller: actualCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) {
                        if (inlineError != null) {
                          setDialogState(() => inlineError = null);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: 'Tổng Calo thực tế đã nạp (kcal)',
                        errorText: inlineError,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Ghi chú lý do (VD: Cheat meal)',
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Hủy'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final actual = double.tryParse(actualCtrl.text.trim()) ?? 0;
                    if (actual <= _userTargetKcal) {
                      setDialogState(() {
                        inlineError =
                            'Calo thực tế phải lớn hơn ${_userTargetKcal.toStringAsFixed(0)} kcal.';
                      });
                      return;
                    }
                    Navigator.pop(ctx);
                    setState(() => _isLoading = true);
                    try {
                      final todayStr =
                          DateTime.now().toIso8601String().split('T')[0];
                      await NutritionAdvancedApiService.recordDeviation(
                        occurredOn: todayStr,
                        targetKcal: _userTargetKcal,
                        actualKcal: actual,
                        note: noteCtrl.text.trim().isNotEmpty
                            ? noteCtrl.text.trim()
                            : null,
                      );
                      await _loadData();
                    } catch (e) {
                      if (!mounted) return;
                      _showStatusSnackBar(
                        'Không thể ghi nhận: ${_friendlyError(e)}',
                        backgroundColor: Theme.of(context).colorScheme.error,
                      );
                    } finally {
                      if (mounted) setState(() => _isLoading = false);
                    }
                  },
                  child: const Text('Ghi nhận'),
                ),
              ],
            );
          },
        );
      },
    );

    actualCtrl.dispose();
    noteCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final successColor = isDark ? AppColorsDark.success : AppColors.success;
    final pendingKcal = _pendingExcessKcal;
    final hasPending = pendingKcal > 0;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: theme.scaffoldBackgroundColor,
        title: const Text('Bù Trừ Calo'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_rounded),
            tooltip: 'Ghi nhận ăn vượt mức',
            onPressed: _isLoading ? null : _showRecordDeviationDialog,
          ),
        ],
      ),
      body: SafeArea(
        child: _isFetching
            ? const AppCardSkeletonList(itemCount: 3, showHeaderBanner: true)
            : _errorMessage != null
                ? AppErrorStateView(
                    title: 'Không tải được lịch sử bù trừ',
                    message: _errorMessage!,
                    onRetry: _loadData,
                  )
                : Stack(
                    children: [
                      RefreshIndicator(
                        onRefresh: _loadData,
                        color: scheme.primary,
                        child: AppEntrance(
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(
                              AppSpacing.md,
                              AppSpacing.xs,
                              AppSpacing.md,
                              AppSpacing.xxl,
                            ),
                            children: [
                              // 1. ĐIỂM NHẤN CHÍNH (Hero Focal Metric)
                              _HeroBalanceSection(
                                targetKcal: _userTargetKcal,
                                pendingKcal: pendingKcal,
                                pendingCount: _pendingCount,
                                hasPending: hasPending,
                                successColor: successColor,
                                onRecordTap: _isLoading
                                    ? null
                                    : _showRecordDeviationDialog,
                              ),

                              const SizedBox(height: AppSpacing.md),

                              // 2. THÔNG TIN PHỤ CÓ THỂ THU GỌN (Không tranh điểm nhấn)
                              _HowItWorksStrip(
                                expanded: _showHowItWorks,
                                onToggle: () {
                                  HapticFeedback.selectionClick();
                                  setState(
                                    () => _showHowItWorks = !_showHowItWorks,
                                  );
                                },
                              ),

                              const SizedBox(height: AppSpacing.xl),

                              // 3. DANH SÁCH LỊCH SỬ (Phân cấp rõ: số lệch lớn -> metadata phụ)
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Lịch sử điều chỉnh',
                                      style: theme.textTheme.titleLarge,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Text(
                                    '${_deviations.length} bản ghi',
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.sm),

                              if (_deviations.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: AppSpacing.xs,
                                  ),
                                  child: AppEmptyStateView(
                                    icon: Icons.verified_outlined,
                                    accentColor: successColor,
                                    title: 'Đang giữ nhịp calo chuẩn',
                                    description:
                                        'Chưa có ngày nào vượt mức ${_userTargetKcal.toStringAsFixed(0)} kcal. Nếu có bữa tiệc ngoài kế hoạch, ghi nhận tại đây để hệ thống tự cân bằng.',
                                  ),
                                )
                              else
                                ..._deviations.map(
                                  (d) => _DeviationTimelineItem(
                                    deviation: d,
                                    isBusy: _isLoading,
                                    onCompensate: _triggerCompensation,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (_isLoading)
                        Container(
                          color: scheme.scrim.withValues(alpha: 0.35),
                          child: Center(
                            child: CircularProgressIndicator(
                              color: scheme.primary,
                            ),
                          ),
                        ),
                    ],
                  ),
      ),
    );
  }
}

/// Khối điểm nhấn chính: đưa con số cần hành động lên đầu thay vì banner chữ dài
class _HeroBalanceSection extends StatelessWidget {
  final double targetKcal;
  final double pendingKcal;
  final int pendingCount;
  final bool hasPending;
  final Color successColor;
  final VoidCallback? onRecordTap;

  const _HeroBalanceSection({
    required this.targetKcal,
    required this.pendingKcal,
    required this.pendingCount,
    required this.hasPending,
    required this.successColor,
    required this.onRecordTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final statusAccent = hasPending ? scheme.error : successColor;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: AppRadius.xlAll,
        border: Border.all(
          color: hasPending
              ? scheme.error.withValues(alpha: 0.35)
              : scheme.outline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'CÂN BẰNG NĂNG LƯỢNG',
                style: theme.textTheme.labelSmall?.copyWith(
                  letterSpacing: 1.0,
                ),
              ),
              AppStatusBadge(
                label: hasPending ? '$pendingCount ngày chờ bù' : 'Ổn định',
                color: statusAccent,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                hasPending ? '+${pendingKcal.toStringAsFixed(0)}' : '0',
                style: theme.textTheme.displayLarge?.copyWith(
                  color: hasPending ? scheme.error : scheme.onSurface,
                  height: 1.0,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'kcal dư chờ bù trừ',
                  style: theme.textTheme.bodyMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Mục tiêu nền hiện tại: ${targetKcal.toStringAsFixed(0)} kcal / ngày',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.lg),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: onRecordTap,
              icon: const Icon(Icons.add_chart_rounded, size: 18),
              label: const Text('Ghi nhận bữa ăn vượt mức'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Dải giải thích phụ — mặc định thu gọn để giữ khoảng trắng chủ động
class _HowItWorksStrip extends StatelessWidget {
  final bool expanded;
  final VoidCallback onToggle;

  const _HowItWorksStrip({
    required this.expanded,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return AppTapFeedback(
      onTap: onToggle,
      borderRadius: AppRadius.mdAll,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: AppRadius.mdAll,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.auto_fix_high_rounded,
                  size: 16,
                  color: scheme.primary,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Cách thuật toán bù trừ hoạt động',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                Icon(
                  expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
            AnimatedCrossFade(
              duration: const Duration(milliseconds: 200),
              crossFadeState: expanded
                  ? CrossFadeState.showSecond
                  : CrossFadeState.showFirst,
              firstChild: const SizedBox.shrink(),
              secondChild: Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  'Lượng calo dư sẽ được chia đều để giảm nhẹ vào các bữa ăn của 1–2 ngày kế tiếp, luôn giữ sàn tối thiểu 300 kcal/bữa để bảo vệ cơ bắp.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Thẻ lịch sử phân cấp rõ: Con số lệch (+kcal) nổi bật bên trái, metadata phụ gọn nhẹ
class _DeviationTimelineItem extends StatelessWidget {
  final Map<String, dynamic> deviation;
  final bool isBusy;
  final Future<void> Function(String deviationId, int days) onCompensate;

  const _DeviationTimelineItem({
    required this.deviation,
    required this.isBusy,
    required this.onCompensate,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final id = deviation['id']?.toString() ?? '';
    final dateStr = deviation['occurredOn']?.toString() ?? '';
    final target = (deviation['targetKcal'] as num?)?.toDouble() ?? 2000;
    final actual = (deviation['actualKcal'] as num?)?.toDouble() ?? 2000;
    final delta =
        (deviation['deltaKcal'] as num?)?.toDouble() ?? (actual - target);
    final isCompensated = deviation['isCompensated'] == true;
    final note = deviation['note']?.toString();

    final statusColor = isCompensated
        ? (isDark ? AppColorsDark.success : AppColors.success)
        : (isDark ? AppColorsDark.warning : AppColors.warning);

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: AppSpacing.cardAll,
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: AppRadius.lgAll,
        border: Border.all(
          color: isCompensated
              ? scheme.outline
              : scheme.error.withValues(alpha: 0.30),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Điểm nhấn phụ: Con số lệch calo
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '+${delta.toStringAsFixed(0)} kcal',
                      style: theme.textTheme.headlineMedium?.copyWith(
                        color: isCompensated
                            ? scheme.onSurfaceVariant
                            : scheme.error,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      dateStr + (note != null && note.isNotEmpty ? ' · $note' : ''),
                      style: theme.textTheme.bodySmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              AppStatusBadge(
                label: isCompensated ? 'Đã bù' : 'Chờ bù',
                color: statusColor,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Nạp ${actual.toStringAsFixed(0)} / mục tiêu ${target.toStringAsFixed(0)} kcal',
            style: theme.textTheme.bodySmall?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (!isCompensated && delta > 0) ...[
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  flex: 6,
                  child: ElevatedButton(
                    onPressed: isBusy ? null : () => onCompensate(id, 1),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(0, AppSpacing.minTouchTarget),
                      shape: const RoundedRectangleBorder(
                        borderRadius: AppRadius.mdAll,
                      ),
                    ),
                    child: const Text('Trừ ngày mai'),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  flex: 5,
                  child: OutlinedButton(
                    onPressed: isBusy ? null : () => onCompensate(id, 2),
                    child: const Text('Chia 2 ngày'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
