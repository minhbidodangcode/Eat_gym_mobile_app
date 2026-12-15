import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Khối skeleton có hiệu ứng pulse nhẹ, tự thích ứng Light/Dark theo Theme.of(context)
class AppSkeletonBox extends StatefulWidget {
  final double? width;
  final double height;
  final BorderRadius borderRadius;

  const AppSkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.borderRadius = AppRadius.smAll,
  });

  @override
  State<AppSkeletonBox> createState() => _AppSkeletonBoxState();
}

class _AppSkeletonBoxState extends State<AppSkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..repeat(reverse: true);
    _opacity = Tween<double>(begin: 0.45, end: 0.95).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FadeTransition(
      opacity: _opacity,
      child: Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: widget.borderRadius,
        ),
      ),
    );
  }
}

/// Danh sách card skeleton dùng chung khi màn hình đang tải dữ liệu
class AppCardSkeletonList extends StatelessWidget {
  final int itemCount;
  final bool showHeaderBanner;

  const AppCardSkeletonList({
    super.key,
    this.itemCount = 3,
    this.showHeaderBanner = true,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      padding: AppSpacing.screenAll,
      physics: const NeverScrollableScrollPhysics(),
      children: [
        if (showHeaderBanner) ...[
          Container(
            padding: AppSpacing.cardAll,
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: AppRadius.lgAll,
              border: Border.all(color: scheme.outline),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AppSkeletonBox(
                      width: AppSpacing.xl,
                      height: AppSpacing.xl,
                      borderRadius: AppRadius.smAll,
                    ),
                    SizedBox(width: AppSpacing.sm),
                    Expanded(child: AppSkeletonBox(height: 18)),
                  ],
                ),
                SizedBox(height: AppSpacing.sm),
                AppSkeletonBox(height: 12),
                SizedBox(height: AppSpacing.xs),
                AppSkeletonBox(width: 220, height: 12),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              AppSkeletonBox(width: 160, height: 20),
              AppSkeletonBox(width: 96, height: 20),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        ...List.generate(
          itemCount,
          (_) => Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Container(
              padding: AppSpacing.cardAll,
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: AppRadius.lgAll,
                border: Border.all(color: scheme.outline),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      AppSkeletonBox(width: 130, height: 16),
                      AppSkeletonBox(
                        width: 84,
                        height: 24,
                        borderRadius: AppRadius.fullAll,
                      ),
                    ],
                  ),
                  SizedBox(height: AppSpacing.md),
                  AppSkeletonBox(height: 14),
                  SizedBox(height: AppSpacing.xs),
                  AppSkeletonBox(width: 180, height: 16),
                  SizedBox(height: AppSpacing.md),
                  Row(
                    children: [
                      Expanded(
                        child: AppSkeletonBox(
                          height: AppSpacing.minTouchTarget,
                          borderRadius: AppRadius.mdAll,
                        ),
                      ),
                      SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: AppSkeletonBox(
                          height: AppSpacing.minTouchTarget,
                          borderRadius: AppRadius.mdAll,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
