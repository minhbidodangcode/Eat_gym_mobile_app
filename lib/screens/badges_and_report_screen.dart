import 'package:flutter/material.dart';
import '../models/badges_and_report_model.dart';
import '../theme/app_theme.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_skeleton.dart';
import '../widgets/app_state_view.dart';
import '../widgets/badge_collection_card.dart';
import '../widgets/level_progress_card.dart';
import '../widgets/pdf_export_card.dart';
import '../widgets/smartwatch_health_card.dart';

class BadgesAndReportScreen extends StatefulWidget {
  final bool isSubPage;

  const BadgesAndReportScreen({
    super.key,
    this.isSubPage = false,
  });

  @override
  State<BadgesAndReportScreen> createState() => _BadgesAndReportScreenState();
}

class _BadgesAndReportScreenState extends State<BadgesAndReportScreen> {
  final BadgesAndReportModel _model = BadgesAndReportModel.instance;
  bool _initialLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _loadAchievements();
      }
    });
  }

  Future<void> _loadAchievements() async {
    setState(() {
      _errorMessage = null;
    });
    try {
      await _model.fetchAchievementsData();
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage =
              'Không thể tải dữ liệu thành tựu và báo cáo. Vui lòng kiểm tra kết nối mạng và thử lại.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _initialLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool canPop = Navigator.canPop(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final infoColor = isDark ? AppColorsDark.info : AppColors.info;

    return PopScope(
      canPop: canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Quay lại',
            icon: const Icon(Icons.chevron_left_rounded, size: 30),
            onPressed: () {
              if (Navigator.canPop(context)) {
                Navigator.pop(context);
              }
            },
          ),
          title: const Text('Thành Tựu & Báo Cáo'),
          centerTitle: true,
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Divider(color: scheme.outline, height: 1),
          ),
        ),
        body: SafeArea(
          child: AnimatedBuilder(
            animation: _model,
            builder: (context, _) {
              if (_initialLoading || _model.isLoading) {
                return const AppCardSkeletonList(
                  itemCount: 3,
                  showHeaderBanner: true,
                );
              }

              if (_errorMessage != null) {
                return AppErrorStateView(
                  title: 'Không tải được báo cáo thành tựu',
                  message: _errorMessage!,
                  onRetry: _loadAchievements,
                );
              }

              return RefreshIndicator(
                onRefresh: _loadAchievements,
                color: scheme.primary,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  padding: AppSpacing.screenAll,
                  child: AppEntrance(
                    child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Subtitle & Header Tag
                      Row(
                        children: [
                          Container(
                            width: AppSpacing.xs,
                            height: AppSpacing.xs,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: infoColor,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Expanded(
                            child: Text(
                              'CLINICAL NUTRI-AUDIT & TROPHIES',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: infoColor,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        'Hồ Sơ Danh Hiệu & Lâm Sàng',
                        style: theme.textTheme.headlineLarge,
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        'Hệ thống vinh danh Gymer Chef & Trích xuất hồ sơ dinh dưỡng y khoa',
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: AppSpacing.lg),

                      // Monolith 1: Overall Level & Progress
                      LevelProgressCard(model: _model),
                      const SizedBox(height: AppSpacing.lg),

                      // Monolith 2: Smartwatch & Health Connect Real-Time Sync
                      SmartwatchHealthCard(model: _model, isDark: isDark),
                      const SizedBox(height: AppSpacing.lg),

                      // Monolith 3: Gymer Chef Badge Collection Grid
                      BadgeCollectionCard(model: _model),
                      const SizedBox(height: AppSpacing.lg),

                      // Monolith 4: PDF Medical & Clinical Nutrition Export Engine
                      PdfExportCard(model: _model),
                      const SizedBox(height: AppSpacing.xxl),
                    ],
                  ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
