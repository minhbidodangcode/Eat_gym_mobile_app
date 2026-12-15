import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';

class AppBottomNavBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onItemSelected;

  const AppBottomNavBar({
    super.key,
    this.selectedIndex = 0, // Mặc định là Tab 0: FoodBlog
    required this.onItemSelected,
  });

  // 5 Mục chuẩn theo hệ thống thiết kế EatGym
  static const List<Map<String, dynamic>> navItems = [
    {
      'label': 'FoodBlog',
      'icon': Icons.restaurant_menu_outlined,
      'activeIcon': Icons.restaurant_menu,
    },
    {
      'label': 'Tìm kiếm',
      'icon': Icons.search_rounded,
      'activeIcon': Icons.search_rounded,
    },
    {
      'label': 'Hồ sơ',
      'icon': Icons.person_outline_rounded,
      'activeIcon': Icons.person_rounded,
    },
    {
      'label': 'Kế hoạch',
      'icon': Icons.calendar_today_outlined,
      'activeIcon': Icons.calendar_today_rounded,
    },
    {
      'label': 'Cài đặt',
      'icon': Icons.settings_outlined,
      'activeIcon': Icons.settings_rounded,
    },
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final bottomPad =
        bottomInset > 0 ? (bottomInset * 0.45).clamp(4.0, 12.0) : 4.0;

    final Color activeColor = isDark ? scheme.onSurface : scheme.primary;
    final Color inactiveColor =
        isDark ? AppColorsDark.textMuted : AppColors.textMuted;
    const topRadius = BorderRadius.vertical(top: Radius.circular(18));

    return ClipRRect(
      borderRadius: topRadius,
      child: Material(
        color: scheme.surface,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: topRadius,
            border: Border(top: BorderSide(color: scheme.outline, width: 1)),
            boxShadow: AppShadows.bottomNav(isDark: isDark),
          ),
          padding: EdgeInsets.only(bottom: bottomPad),
          child: SizedBox(
            height: AppSpacing.bottomNavHeight,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: List.generate(navItems.length, (index) {
                final isSelected = selectedIndex == index;
                final item = navItems[index];
                final IconData icon = isSelected
                    ? (item['activeIcon'] as IconData)
                    : (item['icon'] as IconData);

                return Expanded(
                  child: InkWell(
                    onTap: () {
                      if (!isSelected) {
                        HapticFeedback.selectionClick();
                      }
                      FocusManager.instance.primaryFocus?.unfocus();
                      onItemSelected(index);
                    },
                    borderRadius: AppRadius.mdAll,
                    splashColor: activeColor.withValues(alpha: 0.12),
                    highlightColor: activeColor.withValues(alpha: 0.06),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xxs,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          AnimatedScale(
                            scale: (isSelected && !reduceMotion) ? 1.08 : 1.0,
                            duration: const Duration(milliseconds: 160),
                            curve: Curves.easeOutCubic,
                            child: Icon(
                              icon,
                              size: 21,
                              color: isSelected ? activeColor : inactiveColor,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            item['label'] as String,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: isSelected ? activeColor : inactiveColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}
