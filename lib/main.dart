import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:google_fonts/google_fonts.dart';

import 'theme/app_theme.dart';

import 'screens/cooking_mode_hub_screen.dart';
import 'screens/cooking_timer_screen.dart';
import 'screens/login_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/recipe_search_screen.dart';
import 'screens/search_explore_screen.dart';
import 'screens/meal_prep_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/profile_screen.dart';

import 'services/api_service.dart';
import 'services/notification_service.dart';

import 'services/ai/ai_service_factory.dart';

import 'services/ai/ingredient_normalizer.dart';

import 'models/food_recognition_result.dart';

import 'widgets/app_bottom_nav_bar.dart';
import 'widgets/app_motion.dart';
import 'widgets/shopping_cart_sheet.dart';

import 'widgets/voice_ingredient_sheet.dart';

import 'screens/nutrigym_chatbot_screen.dart';
import 'screens/cooking_mode_hub_screen.dart';
import 'screens/cooking_timer_screen.dart';
import 'services/cooking_session_manager.dart';
import 'widgets/cooking_floating_bubble.dart';

import 'package:image_picker/image_picker.dart';
import 'services/settings_service.dart';



Widget buildFoodIconWidget(String? icon, {double size = 22, String? name}) {
  String str = icon ?? '🥗';
  final n = (name ?? '').toLowerCase();
  
  if (n.contains('thanh long')) {
    str = 'assets/icons/thanh_long.png';
  } else if (n.contains('dầu ô liu') || n.contains('olive')) {
    str = 'assets/icons/dau_o_liu.png';
  } else if (n.contains('dầu mè') || n.contains('dầu ăn') || n.contains('dầu thực vật') || (n.contains('dầu') && !n.contains('hào'))) {
    str = 'assets/icons/dau_an.png';
  } else if (n.contains('hạnh nhân') || n.contains('almond')) {
    str = 'assets/icons/hat_hanh_nhan.png';
  } else if (n.contains('óc chó') || n.contains('walnut')) {
    str = 'assets/icons/hat_oc_cho.png';
  } else if (n.contains('hạt điều') || n.contains('cashew')) {
    str = 'assets/icons/hat_dieu.png';
  } else if (n.contains('hạt chia') || n.contains('chia')) {
    str = 'assets/icons/hat_chia.png';
  } else if ((n.contains('mè') || n.contains('vừng') || n.contains('sesame')) && !n.contains('cá') && !n.contains('dầu')) {
    str = 'assets/icons/me.png';
  } else if (n.contains('xì dầu') || n.contains('nước tương') || n.contains('soy sauce')) {
    str = 'assets/icons/xi_dau.png';
  } else if (n.contains('ớt')) {
    str = 'assets/icons/ot_tuoi.png';
  } else if (n.contains('tương cà') || n.contains('ketchup')) {
    str = 'assets/icons/tuong_ca.png';
  } else if (n.contains('tương ớt') || n.contains('chili sauce') || n.contains('sriracha')) {
    str = 'assets/icons/tuong_ot.png';
  } else if (n.contains('tương đen') || n.contains('hoisin')) {
    str = 'assets/icons/tuong_den.png';
  } else if (n.contains('sốt mayonnaise') || n.contains('sốt mè rang') || n.contains('mayo')) {
    str = 'assets/icons/sot_mayo.png';
  } else if (n.contains('sả')) {
    str = 'assets/icons/sa.png';
  } else if (n.contains('rượu')) {
    str = 'assets/icons/ruou_trang.png';
  } else if (n.contains('dầu hào')) {
    str = 'assets/icons/dau_hao.png';
  } else if (n.contains('ngó sen')) {
    str = 'assets/icons/ngo_sen.png';
  } else if (n.contains('măng tây')) {
    str = 'assets/icons/mang_tay.png';
  } else if (n.contains('bắp cải trắng') || (n.contains('bắp cải') && !n.contains('tím'))) {
    str = 'assets/icons/bap_cai_trang.png';
  } else if (n.contains('nấm hương') || n.contains('nấm đông cô') || n.contains('shiitake')) {
    str = 'assets/icons/nam_huong.png';
  } else if (n.contains('nước mắm') || n.contains('fish sauce')) {
    str = 'assets/icons/nuoc_mam.png';
  } else if (n.contains('giấm táo') || n.contains('apple cider')) {
    str = 'assets/icons/giam_tao.png';
  } else if (n.contains('cari') || n.contains('cà ri') || n.contains('curry')) {
    str = 'assets/icons/cari_bot.png';
  } else if (n.contains('nấm kim châm')) {
    str = 'assets/icons/nam_kim_cham.png';
  } else if (n.contains('nấm rơm')) {
    str = 'assets/icons/nam_rom.png';
  } else if (n.contains('nấm đùi gà')) {
    str = 'assets/icons/nam_dui_ga.png';
  } else if (n.contains('giá đỗ')) {
    str = 'assets/icons/gia_do.png';
  } else if (n.contains('bắp cải tím')) {
    str = 'assets/icons/bap_cai_tim.png';
  } else if (n.contains('vải hộp') || n.contains('vải đóng hộp')) {
    str = 'assets/icons/vai_hop.png';
  } else if (n.contains('khoai tây chiên')) {
    str = 'assets/icons/khoai_tay_chien.png';
  } else if (n.contains('khoai tây') || n.contains('potato')) {
    str = 'assets/icons/khoai_tay.png';
  } else if (n.contains('khoai môn') || n.contains('taro')) {
    str = 'assets/icons/khoai_mon.png';
  } else if (n.contains('dứa đóng hộp') || n.contains('dứa hộp')) {
    str = 'assets/icons/dua_hop.png';
  } else if (n.contains('củ sắn') || n.contains('khoai mì')) {
    str = 'assets/icons/cu_san.png';
  } else if (n.contains('mứt đu đủ')) {
    str = 'assets/icons/mut_du_du.png';
  } else if (n.contains('củ từ')) {
    str = 'assets/icons/cu_tu.png';
  } else if (n.contains('wrap')) {
    str = 'assets/icons/banh_wrap.png';
  } else if (n.contains('đậu hũ chiên')) {
    str = 'assets/icons/dau_hu_chien.png';
  } else if (n.contains('đậu hũ') || n.contains('đậu phụ') || n.contains('tofu')) {
    str = 'assets/icons/dau_phu.png';
  } else if (n.contains('mắm tôm') || n.contains('shrimp paste')) {
    str = 'assets/icons/mam_tom.png';
  } else if (n.contains('bột sắn dây') || n.contains('bột sắn')) {
    str = 'assets/icons/bot_san_day.png';
  } else if (n.contains('bánh đúc')) {
    str = 'assets/icons/banh_duc.png';
  } else if (n.contains('bún gạo lứt')) {
    str = 'assets/icons/bun_gao_lut.png';
  } else if (n.contains('miến')) {
    str = 'assets/icons/mien_dong.png';
  } else if (n.contains('bún')) {
    str = 'assets/icons/bun.png';
  } else if (n.contains('hoa chuối')) {
    str = 'assets/icons/hoa_chuoi.png';
  } else if (n.contains('whey') || n.contains('isolate')) {
    str = 'assets/icons/whey_protein.png';
  } else if (n.contains('thịt lợn hộp') || n.contains('thịt heo hộp') || n.contains('spam')) {
    str = 'assets/icons/thit_lon_hop.png';
  } else if (n.contains('thịt bò hộp') || n.contains('bò hộp') || n.contains('corned beef')) {
    str = 'assets/icons/thit_bo_hop.png';
  } else if (n.contains('pate') || n.contains('pa-tê')) {
    str = 'assets/icons/pate.png';
  } else if (n.contains('nem chua')) {
    str = 'assets/icons/nem_chua.png';
  } else if (n.contains('lạp xưởng') || n.contains('lạp sườn')) {
    str = 'assets/icons/lap_xuong.png';
  } else if (n.contains('lươn')) {
    str = 'assets/icons/luon.png';
  } else if (n.contains('lòng lợn') || n.contains('lòng heo') || n.contains('phèo')) {
    str = 'assets/icons/long_lon.png';
  } else if (n.contains('cá trích hộp') || n.contains('cá thu hộp') || n.contains('cá ngừ hộp') || (n.contains('cá') && n.contains('hộp'))) {
    str = 'assets/icons/ca_hop.png';
  } else if (n.contains('phồng tôm')) {
    str = 'assets/icons/banh_phong_tom.png';
  } else if (n.contains('chả lụa') || n.contains('giò lụa')) {
    str = 'assets/icons/cha_lua.png';
  } else if (n.contains('chả quế')) {
    str = 'assets/icons/cha_que.png';
  } else if (n.contains('chà bông') || n.contains('ruốc thịt') || n.contains('ruốc')) {
    str = 'assets/icons/cha_bong.png';
  } else if (n.contains('gan gà')) {
    str = 'assets/icons/con_ga.png';
  } else if (n.contains('gan vịt')) {
            str = 'assets/icons/con_vit.png';
  } else if (n.contains('thịt gà hộp') || (n.contains('gà') && n.contains('hộp'))) {
    str = 'assets/icons/thit_lon_hop.png';
  } else if (n.contains('bánh phở') || n.contains('phở')) {
    str = 'assets/icons/banh_pho.png';
  } else if (n.contains('giá đỗ')) {
    str = 'assets/icons/gia_do.png';
  } else if (n.contains('nem chua')) {
    str = 'assets/icons/nem_chua.png';
  } else if (n.contains('chả bò')) {
    str = 'assets/icons/cha_bo.png';
  } else if (n.contains('thịt vịt') || n.contains('vịt')) {
    str = 'assets/icons/con_vit.png';
  } else if (n.contains('coca') || n.contains('pepsi')) {
    str = 'assets/icons/cocacola.png';
  } else if (n.contains('xoài') || n.contains('mango')) {
    str = 'assets/icons/xoai.png';
  } else if (n.contains('ba khía')) {
    str = 'assets/icons/ba_khia.png';
  } else if (n.contains('trứng vịt')) {
    str = 'assets/icons/trung_vit.png';
  } else if (n.contains('trứng') || n.contains('egg')) {
    str = 'assets/icons/trung_ga.png';
  } else if (n.contains('xúc xích')) {
    str = 'assets/icons/xuc_xich.png';
  } else if (n.contains('cải bó xôi') || n.contains('chân vịt') || n.contains('spinach')) {
    str = 'assets/icons/cai_bo_xoi.png';
  } else if (n.contains('ớt chuông')) {
    str = 'assets/icons/ot_chuong.png';
  } else if (n.contains('bánh tráng')) {
    str = 'assets/icons/banh_trang.png';
  } else if (!n.contains('hộp') && !n.contains('sữa') && (n.contains('thịt bò') || n.contains('bắp bò') || n.contains('gầu bò') || n.contains('thăn bò') || n.contains('bò'))) {
    str = 'assets/icons/con_bo.png';
  } else if (n.contains('gan bò') || n.contains('cật bò') || n.contains('bao tử bò') || n.contains('óc bò') || n.contains('đuôi bò')) {
    str = 'assets/icons/con_bo.png';
  } else if (n.contains('gan lợn') || n.contains('gan heo') || n.contains('cật lợn') || n.contains('cật heo') || n.contains('bao tử lợn') || n.contains('bao tử heo') || n.contains('óc lợn') || n.contains('óc heo')) {
    str = 'assets/icons/thit_lon.png';
  } else if (!n.contains('hộp') && (n.contains('thịt lợn') || n.contains('thịt heo') || n.contains('đầu lợn') || n.contains('đầu heo') || n.contains('đuôi lợn') || n.contains('đuôi heo') || n.contains('tai lợn') || n.contains('tai heo') || n.contains('sườn lợn') || n.contains('sườn non lợn') || n.contains('sườn heo') || n.contains('ba chỉ') || n.contains('ba rọi') || n.contains('giò lợn') || n.contains('giò heo') || n.contains('giò thủ') || n.contains('da lợn') || n.contains('da heo') || n.contains('dăm bông lợn') || n.contains('dăm bông heo') || n.contains('nạc heo') || n.contains('nạc lợn'))) {
    str = 'assets/icons/thit_lon.png';
  }

  if (str.startsWith('assets/') || str.endsWith('.png')) {
    return Image.asset(
      str,
      width: size,
      height: size,
      fit: BoxFit.contain,
      errorBuilder: (context, error, stackTrace) => Text('🥗', style: TextStyle(fontSize: size)),
    );
  }
  return Text(str, style: TextStyle(fontSize: size));
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarContrastEnforced: false,
  ));
  try {
    await NotificationService().initialize();
  } catch (e) {
    debugPrint('NotificationService init error: $e');
  }
  await SettingsService.instance.init();
  await ApiService.initBaseUrl();
  final bool loggedIn = await ApiService.isLoggedIn();
  runApp(NutriGymApp(isLoggedIn: loggedIn));
}

class NutriGymApp extends StatelessWidget {
  final bool isLoggedIn;
  const NutriGymApp({super.key, this.isLoggedIn = false});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: SettingsService.instance.themeModeNotifier,
      builder: (context, currentThemeMode, _) {
        return ValueListenableBuilder<double>(
          valueListenable: SettingsService.instance.fontScaleNotifier,
          builder: (context, fontScale, _) {
            return ValueListenableBuilder<String>(
              valueListenable: SettingsService.instance.accentColorNotifier,
              builder: (context, _, child1) {
                return ValueListenableBuilder<bool>(
                  valueListenable: SettingsService.instance.highContrastNotifier,
                  builder: (context, highContrast, child2) {
                    final primaryAccent = SettingsService.instance.currentColor;
                    return MaterialApp(
                      navigatorKey: CookingSessionManager.navigatorKey,
                      title: 'EatGym',
                      debugShowCheckedModeBanner: false,
                      theme: AppTheme.getDynamicTheme(
                        brightness: Brightness.light,
                        primaryColor: primaryAccent,
                        highContrast: highContrast,
                      ),
                      darkTheme: AppTheme.getDynamicTheme(
                        brightness: Brightness.dark,
                        primaryColor: primaryAccent,
                        highContrast: highContrast,
                      ),
                      themeMode: currentThemeMode,
                      builder: (context, child) {
                        final isDark = Theme.of(context).brightness == Brightness.dark;
                        return AnnotatedRegion<SystemUiOverlayStyle>(
                          value: SystemUiOverlayStyle(
                            statusBarColor: Colors.transparent,
                            systemNavigationBarColor: Colors.transparent,
                            systemNavigationBarDividerColor: Colors.transparent,
                            systemNavigationBarContrastEnforced: false,
                            statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
                            systemNavigationBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
                          ),
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onTap: () {
                              FocusManager.instance.primaryFocus?.unfocus();
                            },
                            child: MediaQuery(
                              data: MediaQuery.of(context).copyWith(
                                textScaler: TextScaler.linear(fontScale),
                              ),
                              child: Stack(
                                children: [
                                  child!,
                                  const CookingFloatingBubble(),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                      home: AppStartupGate(isLoggedIn: isLoggedIn),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}



class AppStartupGate extends StatefulWidget {

  final bool isLoggedIn;

  const AppStartupGate({super.key, required this.isLoggedIn});



  @override

  State<AppStartupGate> createState() => _AppStartupGateState();

}



class _AppStartupGateState extends State<AppStartupGate> {

  late final Future<Map<String, dynamic>?> _profile;



  @override

  void initState() {

    super.initState();

    _profile = widget.isLoggedIn ? ApiService.getProfile() : Future.value(null);

  }



  @override

  Widget build(BuildContext context) {

    if (!widget.isLoggedIn) return const LoginScreen();

    return FutureBuilder<Map<String, dynamic>?>(

      future: _profile,

      builder: (_, snapshot) {

        if (snapshot.connectionState != ConnectionState.done) {

          return const Scaffold(body: Center(child: CircularProgressIndicator()));

        }

        // Khi mạng đang tạm lỗi, vẫn cho người dùng truy cập app đã đăng nhập.

        if (snapshot.hasError || snapshot.data != null) return const MainScreen();

        return const OnboardingScreen();

      },

    );

  }

}



class MainScreen extends StatefulWidget {

  const MainScreen({super.key});



  @override

  State<MainScreen> createState() => _MainScreenState();

}



class _MainScreenState extends State<MainScreen> {
  int _currentTab = 0; // Mặc định là Tab 0: FoodBlog theo chuẩn Figma EatGym
  final Set<int> _initializedTabs = {0};

  late final List<Widget Function()> _screenBuilders = [
    () => RecipeSearchScreen(key: RecipeSearchScreen.recipeScreenKey),
    () => const SearchExploreScreen(),
    () => const ProfileScreen(),
    () => const MealPrepScreen(),
    () => const SettingsScreen(),
  ];
  final Map<int, Widget> _cachedScreens = {};

  Widget _buildTab(int index) {
    if (!_initializedTabs.contains(index)) {
      return const SizedBox.shrink();
    }
    return _cachedScreens.putIfAbsent(index, () => _screenBuilders[index]());
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () {
        FocusManager.instance.primaryFocus?.unfocus();
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: Column(
          children: [
            // 1. TOP HEADER BAR (Tràn viền trên + bo tròn đáy)
            AppHeader(
              currentTab: _currentTab,
              onAvatarTap: () {
                FocusManager.instance.primaryFocus?.unfocus();
                setState(() {
                  _initializedTabs.add(2);
                  _currentTab = 2; // Chuyển sang Tab Hồ Sơ
                });
              },
            ),

            // 2. DYNAMIC BODY (Lazy-init từng tab + bỏ padding top/bottom trùng lặp)
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                removeBottom: true,
                child: IndexedStack(
                  index: _currentTab,
                  children: List.generate(
                    _screenBuilders.length,
                    _buildTab,
                  ),
                ),
              ),
            ),

            // 3. BOTTOM NAVIGATION BAR (Gọn, sát đáy + bo tròn đỉnh)
            AppBottomNavBar(
              selectedIndex: _currentTab,
              onItemSelected: (index) {
                FocusManager.instance.primaryFocus?.unfocus();
                setState(() {
                  _initializedTabs.add(index);
                  _currentTab = index;
                });
              },
            ),
          ],
        ),
      ),
    );
  }
}







// Widget Header EatGym chuẩn theo thiết kế Figma (EATGYM + Tab Name + Actions)
class AppHeader extends StatelessWidget {
  final int currentTab;
  final VoidCallback? onAvatarTap;

  const AppHeader({super.key, this.currentTab = 0, this.onAvatarTap});

  @override
  Widget build(BuildContext context) {
    final String tabTitle;
    switch (currentTab) {
      case 0:
        tabTitle = 'Foodblog';
        break;
      case 1:
        tabTitle = 'Tìm Kiếm';
        break;
      case 2:
        tabTitle = 'Hồ Sơ';
        break;
      case 3:
        tabTitle = 'Kế Hoạch';
        break;
      case 4:
        tabTitle = 'Cài Đặt';
        break;
      default:
        tabTitle = 'EatGym';
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final topPad = MediaQuery.paddingOf(context).top;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFFFFFFF),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(22)),
        border: Border(
          bottom: BorderSide(
            color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE0E9F2),
            width: 1.0,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      padding: EdgeInsets.fromLTRB(16.0, topPad + 10.0, 16.0, 12.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Left: Nhãn nhỏ EATGYM phía trên và Tiêu đề Tab lớn phía dưới theo đúng Figma
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'EATGYM',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                  color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF5B5F63),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                tabTitle,
                style: GoogleFonts.inter(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white : const Color(0xFF000000),
                ),
              ),
            ],
          ),

          // Right: [Nút [+] (Chỉ hiện khi ở tab Hồ sơ cá nhân, bên trái nút AI)] + [Nút Chatbot AI Trợ lý]
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 1. Nút [+] Đăng bài mới / Thêm công thức (Chỉ hiện khi ở tab Hồ sơ cá nhân, nằm bên trái nút AI)
              if (currentTab == 2) ...[
                Tooltip(
                  message: 'Đăng bài mới / Thêm công thức',
                  child: AppTapFeedback(
                    borderRadius: AppRadius.mdAll,
                    onTap: () {
                      final recipeState = RecipeSearchScreen.recipeScreenKey.currentState;
                      if (recipeState != null) {
                        recipeState.showCreateRecipeSheet(customContext: context);
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Vui lòng mở tab FoodBlog để tải dữ liệu đăng bài!'),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      }
                    },
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        borderRadius: AppRadius.mdAll,
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outline,
                          width: 1,
                        ),
                      ),
                      child: Icon(
                        Icons.add_rounded,
                        color: Theme.of(context).colorScheme.onSurface,
                        size: 22,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
              ],

              // 2. Nút Giỏ hàng đi chợ
              Tooltip(
                message: 'Giỏ hàng đi chợ',
                child: AppTapFeedback(
                  borderRadius: AppRadius.mdAll,
                  onTap: () => ShoppingCartSheet.show(context),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      borderRadius: AppRadius.mdAll,
                      border: Border.all(
                        color: Theme.of(context).colorScheme.outline,
                        width: 1,
                      ),
                    ),
                    child: Icon(
                      Icons.shopping_cart_outlined,
                      color: Theme.of(context).colorScheme.onSurface,
                      size: 20,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),

              // 2.5. Nút Trở về màn hình Nấu ăn đang nấu (nằm ngay bên trái nút Chatbot)
              AnimatedBuilder(
                animation: CookingSessionManager.instance,
                builder: (context, _) {
                  final session = CookingSessionManager.instance;
                  final hasActive = session.hasActiveSession;
                  final isRinging = session.hasRingingAlarms;
                  final isRunning = session.hasRunningTimers;

                  return Tooltip(
                    message: hasActive ? 'Quay lại món đang nấu: ${session.activeRecipeTitle}' : 'Màn hình nấu ăn',
                    child: AppTapFeedback(
                      borderRadius: AppRadius.mdAll,
                      onTap: () {
                        showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                          ),
                          builder: (sheetCtx) => SafeArea(
                            child: SingleChildScrollView(
                              padding: EdgeInsets.fromLTRB(
                                20,
                                14,
                                20,
                                20 + MediaQuery.of(sheetCtx).padding.bottom,
                              ),
                              child: Column(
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
                                  const SizedBox(height: 14),
                                  Text(
                                    'Chọn chế độ nấu ăn',
                                    style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(height: 12),
                                  ListTile(
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                    tileColor: const Color(0xFFF0FDFA),
                                    leading: const CircleAvatar(
                                      backgroundColor: Color(0xFFCCFBF1),
                                      child: Icon(Icons.ac_unit_rounded, color: Color(0xFF0F766E)),
                                    ),
                                    title: const Text(
                                      'Nấu Meal Prep cấp đông',
                                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                                    ),
                                    subtitle: const Text(
                                      'Quy đổi sống ↔ chín, tính lượng chín/hộp & chia nhiều ngày',
                                      style: TextStyle(fontSize: 11.5),
                                    ),
                                    trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 15),
                                    onTap: () {
                                      Navigator.pop(sheetCtx);
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => const CookingModeHubScreen(mode: 'mealprep'),
                                        ),
                                      );
                                    },
                                  ),
                                  const SizedBox(height: 10),
                                  ListTile(
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                    tileColor: const Color(0xFFFFF7ED),
                                    leading: const CircleAvatar(
                                      backgroundColor: Color(0xFFFFEDD5),
                                      child: Icon(Icons.soup_kitchen_rounded, color: Color(0xFFEA580C)),
                                    ),
                                    title: const Text(
                                      'Nấu tươi',
                                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                                    ),
                                    subtitle: Text(
                                      hasActive
                                          ? 'Tiếp tục món đang nấu: ${session.activeRecipeTitle}'
                                          : 'Chọn món đã lưu, đang nấu hoặc đã nấu với trợ lý giọng nói',
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                    trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 15),
                                    onTap: () {
                                      Navigator.pop(sheetCtx);
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => const CookingModeHubScreen(mode: 'fresh'),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: isRinging
                                  ? Colors.redAccent.withValues(alpha: 0.16)
                                  : (hasActive
                                      ? const Color(0xFF0F766E).withValues(alpha: 0.14)
                                      : Theme.of(context).colorScheme.surfaceContainerLow),
                              borderRadius: AppRadius.mdAll,
                              border: Border.all(
                                color: isRinging
                                    ? Colors.redAccent
                                    : (hasActive
                                        ? const Color(0xFF0F766E)
                                        : Theme.of(context).colorScheme.outline),
                                width: hasActive ? 1.4 : 1,
                              ),
                            ),
                            child: Icon(
                              Icons.soup_kitchen_rounded,
                              color: isRinging
                                  ? Colors.redAccent
                                  : (hasActive
                                      ? const Color(0xFF0F766E)
                                      : Theme.of(context).colorScheme.onSurface),
                              size: 20,
                            ),
                          ),
                          if (isRinging || isRunning)
                            Positioned(
                              right: -2,
                              top: -2,
                              child: Container(
                                width: 11,
                                height: 11,
                                decoration: BoxDecoration(
                                  color: isRinging ? Colors.redAccent : const Color(0xFF16A34A),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 1.5),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(width: AppSpacing.xs),

              // 3. Nút Chatbot AI Trợ lý
              Tooltip(
                message: 'Trợ lý AI EatGym',
                child: AppTapFeedback(
                  borderRadius: AppRadius.mdAll,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const NutriGymChatbotScreen()),
                    );
                  },
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      borderRadius: AppRadius.mdAll,
                      border: Border.all(
                        color: Theme.of(context).colorScheme.outline,
                        width: 1,
                      ),
                    ),
                    child: Icon(
                      Icons.smart_toy_outlined,
                      color: Theme.of(context).colorScheme.onSurface,
                      size: 20,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// Model cho nguyên liệu được AI nhận diện đang chờ người dùng xem xét & xác nhận

class _DetectedIngredientReviewItem {

  final String name;

  final String icon;

  final double confidence;

  final int kcalPer100g;

  final int protein;

  final int carbs;

  final int fat;

  int weight;

  bool isSelected;



  _DetectedIngredientReviewItem({

    required this.name,

    required this.icon,

    required this.confidence,

    required this.kcalPer100g,

    required this.protein,

    required this.carbs,

    required this.fat,

    this.weight = 100,

    this.isSelected = true,

  });

}



// Nội dung chính của màn hình Quét

class CameraScanContent extends StatefulWidget {

  const CameraScanContent({super.key});



  // Lưu trữ nguyên liệu trong phiên làm việc (tồn tại khi chuyển tab, chỉ xóa khi thoát app)

  static List<Map<String, dynamic>> sessionIngredients = [];



  @override

  State<CameraScanContent> createState() => _CameraScanContentState();

}



class _CameraScanContentState extends State<CameraScanContent> {

  bool _isFlashOn = false;

  double _confidenceThreshold = 0.4; // 4 mức: 0.2 (20%), 0.4 (40%), 0.6 (60%), 0.8 (80%)

  List<Map<String, dynamic>> _availableIngredients = [];



  List<Map<String, dynamic>> _ingredients = [];



  void _syncSession() {

    CameraScanContent.sessionIngredients = List<Map<String, dynamic>>.from(_ingredients);

  }



  @override

  void initState() {

    super.initState();

    _ingredients = List<Map<String, dynamic>>.from(CameraScanContent.sessionIngredients);

    _loadAvailableIngredients();

  }



  Future<void> _loadAvailableIngredients() async {

    try {

      final list = await ApiService.getIngredients();

      if (mounted && list.isNotEmpty) {

        setState(() {

          _availableIngredients = list;

        });

      }

    } catch (_) {}

  }



  void _showIngredientOptions(int index) {

    final item = _ingredients[index];

    final TextEditingController weightCtrl = TextEditingController(text: item['weight'].toString());



    showDialog(

      context: context,

      builder: (context) => AlertDialog(

        backgroundColor: AppColors.surface,

        title: Row(
            children: [
              buildFoodIconWidget(item['icon']?.toString(), size: 24),
              const SizedBox(width: 8),
              Expanded(child: Text(item['name']?.toString() ?? '', style: AppTypography.titleMedium(color: AppColors.onSurface))),
            ],
          ),

        content: TextField(

          controller: weightCtrl,

          keyboardType: TextInputType.number,

          decoration: const InputDecoration(

            labelText: 'Khối lượng (g)',

            suffixText: 'g',

          ),

        ),

        actions: [

          TextButton(

            onPressed: () {

              setState(() {

                _ingredients.removeAt(index);

                _syncSession();

              });

              Navigator.pop(context);

            },

            style: TextButton.styleFrom(foregroundColor: AppColors.fire),

            child: const Text('Xóa', style: TextStyle(fontWeight: FontWeight.bold)),

          ),

          TextButton(

            onPressed: () => Navigator.pop(context),

            child: const Text('Hủy'),

          ),

          ElevatedButton(

            style: ElevatedButton.styleFrom(

              backgroundColor: AppColors.primary,

              foregroundColor: AppColors.onPrimary,

            ),

            onPressed: () {

              setState(() {

                item['weight'] = int.tryParse(weightCtrl.text) ?? item['weight'];

                _syncSession();

              });

              Navigator.pop(context);

            },

            child: const Text('Lưu'),

          ),

        ],

      ),

    );

  }



  void _showAddIngredientDialog() async {

    if (_availableIngredients.isEmpty) {

      try {

        final list = await ApiService.getIngredients();

        if (mounted && list.isNotEmpty) {

          setState(() {

            _availableIngredients = list;

          });

        }

      } catch (_) {}

    }



    if (!mounted) return;



    showModalBottomSheet(

      context: context,

      isScrollControlled: true,

      backgroundColor: AppColors.surface,

      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),

      builder: (context) {

        String filter = '';

        bool isLoadingMore = _availableIngredients.isEmpty;

        return StatefulBuilder(

          builder: (context, setSheetState) {

            if (isLoadingMore) {

              ApiService.getIngredients().then((list) {

                if (list.isNotEmpty && mounted) {

                  setState(() => _availableIngredients = list);

                  setSheetState(() => isLoadingMore = false);

                }

              });

            }



            final db = _availableIngredients;

            final available = db.where((dbItem) {

              final name = (dbItem['name'] ?? '').toString().toLowerCase();

              final matchesFilter = IngredientNormalizer.matchesSearch(name, filter);

              final notYetAdded = !_ingredients.any((i) => i['name'] == dbItem['name']);

              return matchesFilter && notYetAdded;

            }).toList();



            return Container(

              height: MediaQuery.of(context).size.height * 0.75,

              padding: EdgeInsets.only(

                bottom: MediaQuery.of(context).viewInsets.bottom + 16,

                left: 20,

                right: 20,

                top: 20,

              ),

              child: Column(

                crossAxisAlignment: CrossAxisAlignment.start,

                children: [

                  Center(

                    child: Container(

                      width: 40,

                      height: 4,

                      decoration: BoxDecoration(

                        color: AppColors.outlineVariant,

                        borderRadius: BorderRadius.circular(2),

                      ),

                    ),

                  ),

                  const SizedBox(height: 16),

                  Text('Thêm nguyên liệu', style: AppTypography.titleMedium(color: AppColors.onSurface)),

                  const SizedBox(height: 12),

                  TextField(

                    onChanged: (val) {

                      setSheetState(() {

                        filter = val;

                      });

                    },

                    decoration: InputDecoration(

                      hintText: 'Tìm trong ${db.length} nguyên liệu...',

                      prefixIcon: const Icon(Icons.search, size: 20),

                      isDense: true,

                      filled: true,

                      fillColor: AppColors.surfaceContainerLow,

                      border: OutlineInputBorder(

                        borderRadius: BorderRadius.circular(12),

                        borderSide: BorderSide.none,

                      ),

                    ),

                  ),

                  const SizedBox(height: 12),

                  Expanded(

                    child: available.isEmpty

                        ? Center(

                            child: Text(

                              'Không tìm thấy nguyên liệu',

                              style: AppTypography.bodySmall(color: AppColors.onSurfaceVariant),

                            ),

                          )

                        : ListView.separated(

                            itemCount: available.length,

                            separatorBuilder: (context, index) => const Divider(height: 1),

                            itemBuilder: (context, idx) {

                              final item = available[idx];

                              return ListTile(

                                dense: true,

                                contentPadding: EdgeInsets.zero,

                                leading: buildFoodIconWidget(item['icon']?.toString(), size: 24),

                                title: Text(item['name']?.toString() ?? '', style: AppTypography.bodyMedium(color: AppColors.onSurface)),

                                subtitle: Text('${item['kcalPer100g']} kcal / 100g', style: AppTypography.labelCaption(color: AppColors.onSurfaceVariant)),

                                trailing: IconButton(

                                  icon: const Icon(Icons.add_circle, color: AppColors.primary),

                                  onPressed: () {

                                    setState(() {

                                      _ingredients.add({

                                        'name': item['name'],

                                        'icon': item['icon'] ?? '🥗',

                                        'kcalPer100g': item['kcalPer100g'] ?? 100,

                                        'protein': item['protein'] ?? 15,

                                        'carbs': item['carbs'] ?? 5,

                                        'fat': item['fat'] ?? 3,

                                        'weight': 100,

                                      });

                                      _syncSession();

                                    });

                                    Navigator.pop(context);

                                  },

                                ),

                              );

                            },

                          ),

                  ),

                ],

              ),

            );

          },

        );

      },

    );

  }



  Widget _buildConfidenceSelector() {

    final levels = [

      {'val': 0.2, 'label': '20%', 'desc': 'Nhạy'},

      {'val': 0.4, 'label': '40%', 'desc': 'Chuẩn'},

      {'val': 0.6, 'label': '60%', 'desc': 'Rõ'},

      {'val': 0.8, 'label': '80%', 'desc': 'Chính xác'},

    ];



    return Container(

      margin: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),

      padding: const EdgeInsets.all(4),

      decoration: BoxDecoration(

        color: AppColors.surface,

        borderRadius: BorderRadius.circular(16),

        boxShadow: [

          BoxShadow(

            color: Colors.black.withValues(alpha: 0.02),

            blurRadius: 4,

            offset: const Offset(0, 1),

          ),

        ],

        border: Border.all(color: AppColors.outlineVariant.withValues(alpha: 0.7)),

      ),

      child: Row(

        children: levels.map((lvl) {

          final val = lvl['val'] as double;

          final isSelected = (_confidenceThreshold - val).abs() < 0.05;

          return Expanded(

            child: GestureDetector(

              onTap: () {

                setState(() {

                  _confidenceThreshold = val;

                });

                ScaffoldMessenger.of(context).removeCurrentSnackBar();

                ScaffoldMessenger.of(context).showSnackBar(

                  SnackBar(

                    content: Text('Đã chỉnh độ nhận diện AI: ${lvl['label']} (${lvl['desc']})'),

                    duration: const Duration(milliseconds: 1000),

                    behavior: SnackBarBehavior.floating,

                    backgroundColor: AppColors.primary,

                  ),

                );

              },

              child: AnimatedContainer(

                duration: const Duration(milliseconds: 200),

                padding: const EdgeInsets.symmetric(vertical: 8),

                decoration: BoxDecoration(

                  color: isSelected ? AppColors.primary : Colors.transparent,

                  borderRadius: BorderRadius.circular(12),

                ),

                child: Column(

                  mainAxisSize: MainAxisSize.min,

                  children: [

                    Text(

                      lvl['label'] as String,

                      style: TextStyle(

                        color: isSelected ? AppColors.onPrimary : AppColors.onSurface,

                        fontWeight: FontWeight.bold,

                        fontSize: 13,

                      ),

                    ),

                    const SizedBox(height: 1),

                    Text(

                      lvl['desc'] as String,

                      style: TextStyle(

                        color: isSelected ? AppColors.onPrimary.withValues(alpha: 0.85) : AppColors.onSurfaceVariant,

                        fontSize: 10,

                        fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,

                      ),

                    ),

                  ],

                ),

              ),

            ),

          );

        }).toList(),

      ),

    );

  }



  Future<void> _processImageWithAI(XFile image) async {

    showDialog(

      context: context,

      barrierDismissible: false,

      builder: (_) => Center(

        child: Card(

          color: AppColors.surface,

          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),

          child: Padding(

            padding: const EdgeInsets.all(24.0),

            child: Column(

              mainAxisSize: MainAxisSize.min,

              children: [

                const CircularProgressIndicator(color: AppColors.primary),

                const SizedBox(height: 16),

                const Text('AI đang quét nguyên liệu...', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),

                const SizedBox(height: 6),

                Text(

                  'Độ tin cậy lọc ≥ ${(_confidenceThreshold * 100).toInt()}% • YOLOv8 AI',

                  style: const TextStyle(fontSize: 12, color: Colors.grey),

                ),

              ],

            ),

          ),

        ),

      ),

    );



    try {

      final recognitionService = AIServiceFactory.createFoodRecognitionService();

      final results = await recognitionService.recognizeIngredients(

        File(image.path),

        confidence: _confidenceThreshold,

      );



      if (mounted) Navigator.pop(context); // Close loading dialog



      // Lọc các kết quả có confidence >= _confidenceThreshold

      final validResults = results.where((r) => r.confidence >= _confidenceThreshold).toList();



      if (validResults.isEmpty) {

        if (mounted) {

          _showNoIngredientsFoundDialog();

        }

        return;

      }



      // Nhóm và loại bỏ trùng lặp nguyên liệu, lấy độ tin cậy cao nhất cho mỗi loại

      final Map<String, FoodRecognitionResult> uniqueMap = {};

      for (final r in validResults) {

        final key = r.foodName.toLowerCase().trim();

        if (!uniqueMap.containsKey(key) || uniqueMap[key]!.confidence < r.confidence) {

          uniqueMap[key] = r;

        }

      }



      final reviewItems = uniqueMap.values.map((r) {

        final details = IngredientNormalizer.getIngredientDetails(r.foodName);

        return _DetectedIngredientReviewItem(

          name: details['vi']?.toString() ?? r.foodName,

          icon: details['icon']?.toString() ?? '🥗',

          confidence: r.confidence,

          kcalPer100g: (details['kcal'] as num?)?.toInt() ?? 100,

          protein: (details['protein'] as num?)?.toInt() ?? 15,

          carbs: (details['carbs'] as num?)?.toInt() ?? 5,

          fat: (details['fat'] as num?)?.toInt() ?? 3,

          weight: 100,

          isSelected: true,

        );

      }).toList();



      if (mounted) {

        _showDetectionReviewBottomSheet(reviewItems);

      }

    } catch (e) {

      if (mounted) Navigator.pop(context);

      if (mounted) {

        ScaffoldMessenger.of(context).showSnackBar(

          SnackBar(

            content: Text('Lỗi nhận diện AI: $e'),

            backgroundColor: AppColors.fire,

          ),

        );

      }

    }

  }



  void _showNoIngredientsFoundDialog() {

    showDialog(

      context: context,

      builder: (ctx) => AlertDialog(

        backgroundColor: AppColors.surface,

        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),

        title: const Row(

          children: [

            Icon(Icons.search_off, color: AppColors.warning),

            SizedBox(width: 8),

            Text('Chưa thấy nguyên liệu', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),

          ],

        ),

        content: Text(

          'Không tìm thấy nguyên liệu nào đạt độ tin cậy ≥ ${(_confidenceThreshold * 100).toInt()}%.\n\n'

          '💡 Gợi ý:\n'

          '• Thử chọn mức 20% (Nhạy) ở thanh chỉnh độ nhận diện.\n'

          '• Chụp gần vật thể hơn, tránh bị sấp bóng hoặc mờ.\n'

          '• Hoặc bấm "Thêm" để chọn trong 340 nguyên liệu sẵn có.',

          style: const TextStyle(fontSize: 13, height: 1.4),

        ),

        actions: [

          if (_confidenceThreshold > 0.25)

            TextButton(

              onPressed: () {

                Navigator.pop(ctx);

                setState(() => _confidenceThreshold = 0.2);

                ScaffoldMessenger.of(context).showSnackBar(

                  const SnackBar(

                    content: Text('Đã chuyển sang độ nhận diện 20% (Nhạy). Hãy thử chụp lại!'),

                    backgroundColor: AppColors.primary,

                  ),

                );

              },

              child: const Text('HẠ XUỐNG 20% & THỬ LẠI'),

            ),

          TextButton(

            onPressed: () => Navigator.pop(ctx),

            child: const Text('ĐÓNG'),

          ),

        ],

      ),

    );

  }



  void _showDetectionReviewBottomSheet(List<_DetectedIngredientReviewItem> items) {

    showModalBottomSheet(

      context: context,

      isScrollControlled: true,

      backgroundColor: AppColors.surface,

      shape: const RoundedRectangleBorder(

        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),

      ),

      builder: (sheetContext) {

        return StatefulBuilder(

          builder: (context, setSheetState) {

            final selectedCount = items.where((i) => i.isSelected).length;



            return Container(

              height: MediaQuery.of(context).size.height * 0.78,

              padding: EdgeInsets.only(

                bottom: MediaQuery.of(context).viewInsets.bottom + 16,

                left: 20,

                right: 20,

                top: 16,

              ),

              child: Column(

                crossAxisAlignment: CrossAxisAlignment.start,

                children: [

                  Center(

                    child: Container(

                      width: 44,

                      height: 4,

                      decoration: BoxDecoration(

                        color: AppColors.outlineVariant,

                        borderRadius: BorderRadius.circular(2),

                      ),

                    ),

                  ),

                  const SizedBox(height: 14),

                  Row(

                    mainAxisAlignment: MainAxisAlignment.spaceBetween,

                    children: [

                      Column(

                        crossAxisAlignment: CrossAxisAlignment.start,

                        children: [

                          Text('XÁC NHẬN NGUYÊN LIỆU AI', style: AppTypography.titleMedium(color: AppColors.onSurface).copyWith(fontWeight: FontWeight.bold)),

                          const SizedBox(height: 2),

                          Text(

                            'Phát hiện ${items.length} món • Đã chọn $selectedCount món (≥ ${(_confidenceThreshold * 100).toInt()}%)',

                            style: AppTypography.labelCaption(color: AppColors.onSurfaceVariant),

                          ),

                        ],

                      ),

                      TextButton.icon(

                        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),

                        onPressed: () {

                          setSheetState(() {

                            final allSelected = items.every((i) => i.isSelected);

                            for (var it in items) {

                              it.isSelected = !allSelected;

                            }

                          });

                        },

                        icon: Icon(

                          items.every((i) => i.isSelected) ? Icons.deselect : Icons.select_all,

                          size: 16,

                        ),

                        label: Text(

                          items.every((i) => i.isSelected) ? 'Bỏ chọn hết' : 'Chọn tất cả',

                          style: const TextStyle(fontSize: 12),

                        ),

                      ),

                    ],

                  ),

                  const Divider(height: 20),



                  // Danh sách nguyên liệu kèm checkbox và chỉnh khối lượng

                  Expanded(

                    child: ListView.separated(

                      itemCount: items.length,

                      separatorBuilder: (context, index) => const SizedBox(height: 8),

                      itemBuilder: (context, idx) {

                        final item = items[idx];

                        final confPercent = (item.confidence * 100).toInt();

                        final confColor = confPercent >= 70

                            ? AppColors.green

                            : (confPercent >= 40 ? AppColors.warning : AppColors.primary);



                        final itemKcal = ((item.kcalPer100g * item.weight) / 100).round();

                        final itemProtein = ((item.protein * item.weight) / 100).round();



                        return Container(

                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),

                          decoration: BoxDecoration(

                            color: item.isSelected ? AppColors.surfaceContainerLow : AppColors.surfaceContainerLowest,

                            borderRadius: BorderRadius.circular(14),

                            border: Border.all(

                              color: item.isSelected ? AppColors.primary.withValues(alpha: 0.5) : AppColors.outlineVariant.withValues(alpha: 0.4),

                            ),

                          ),

                          child: Row(

                            children: [

                              Checkbox(

                                value: item.isSelected,

                                activeColor: AppColors.primary,

                                onChanged: (val) {

                                  setSheetState(() {

                                    item.isSelected = val ?? false;

                                  });

                                },

                              ),

                              Container(

                                width: 38,

                                height: 38,

                                decoration: BoxDecoration(

                                  color: AppColors.surface,

                                  borderRadius: BorderRadius.circular(10),

                                ),

                                alignment: Alignment.center,

                                child: buildFoodIconWidget(item.icon, size: 20),

                              ),

                              const SizedBox(width: 10),

                              Expanded(

                                child: Column(

                                  crossAxisAlignment: CrossAxisAlignment.start,

                                  children: [

                                    Row(

                                      children: [

                                        Flexible(

                                          child: Text(

                                            item.name,

                                            style: TextStyle(

                                              fontWeight: FontWeight.bold,

                                              fontSize: 14,

                                              color: item.isSelected ? AppColors.onSurface : AppColors.onSurfaceVariant,

                                              decoration: item.isSelected ? null : TextDecoration.lineThrough,

                                            ),

                                            overflow: TextOverflow.ellipsis,

                                          ),

                                        ),

                                        const SizedBox(width: 6),

                                        Container(

                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),

                                          decoration: BoxDecoration(

                                            color: confColor.withValues(alpha: 0.15),

                                            borderRadius: BorderRadius.circular(6),

                                          ),

                                          child: Text(

                                            '$confPercent%',

                                            style: TextStyle(

                                              fontSize: 10,

                                              fontWeight: FontWeight.bold,

                                              color: confColor,

                                            ),

                                          ),

                                        ),

                                      ],

                                    ),

                                    const SizedBox(height: 2),

                                    Text(

                                      '$itemKcal kcal • $itemProtein g Đạm (${item.weight}g)',

                                      style: AppTypography.labelCaption(color: AppColors.onSurfaceVariant),

                                    ),

                                  ],

                                ),

                              ),

                              // Nút tăng giảm khối lượng nhanh

                              Row(

                                mainAxisSize: MainAxisSize.min,

                                children: [

                                  IconButton(

                                    visualDensity: VisualDensity.compact,

                                    padding: EdgeInsets.zero,

                                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),

                                    icon: const Icon(Icons.remove_circle_outline, size: 20, color: AppColors.onSurfaceVariant),

                                    onPressed: item.weight > 50

                                        ? () {

                                            setSheetState(() {

                                              item.weight -= 50;

                                            });

                                          }

                                        : null,

                                  ),

                                  GestureDetector(

                                    onTap: () {

                                      _showEditWeightDialog(item, () => setSheetState(() {}));

                                    },

                                    child: Container(

                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),

                                      decoration: BoxDecoration(

                                        color: AppColors.surface,

                                        borderRadius: BorderRadius.circular(6),

                                        border: Border.all(color: AppColors.outlineVariant),

                                      ),

                                      child: Text(

                                        '${item.weight}g',

                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),

                                      ),

                                    ),

                                  ),

                                  IconButton(

                                    visualDensity: VisualDensity.compact,

                                    padding: EdgeInsets.zero,

                                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),

                                    icon: const Icon(Icons.add_circle_outline, size: 20, color: AppColors.primary),

                                    onPressed: () {

                                      setSheetState(() {

                                        item.weight += 50;

                                      });

                                    },

                                  ),

                                ],

                              ),

                            ],

                          ),

                        );

                      },

                    ),

                  ),



                  const SizedBox(height: 12),



                  // 2 Nút hành động

                  Row(

                    children: [

                      // Nút 1: Lưu danh sách kho

                      Expanded(

                        child: OutlinedButton.icon(

                          style: OutlinedButton.styleFrom(

                            padding: const EdgeInsets.symmetric(vertical: 13),

                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),

                            side: const BorderSide(color: AppColors.primary),

                          ),

                          onPressed: selectedCount == 0

                              ? null

                              : () {

                                  _addConfirmedItemsToCart(items.where((i) => i.isSelected).toList());

                                  Navigator.pop(sheetContext);

                                },

                          icon: const Icon(Icons.playlist_add, size: 18),

                          label: Text('LƯU DANH SÁCH ($selectedCount)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),

                        ),

                      ),

                      const SizedBox(width: 10),

                      // Nút 2: Gợi ý món ăn ngay

                      Expanded(

                        child: ElevatedButton.icon(

                          style: ElevatedButton.styleFrom(

                            backgroundColor: AppColors.primary,

                            foregroundColor: AppColors.onPrimary,

                            padding: const EdgeInsets.symmetric(vertical: 13),

                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),

                          ),

                          onPressed: selectedCount == 0

                              ? null

                              : () {

                                  final confirmed = items.where((i) => i.isSelected).toList();

                                  _addConfirmedItemsToCart(confirmed);

                                  Navigator.pop(sheetContext);

                                  final names = confirmed.map((c) => c.name).toList();

                                  _showRecipesForIngredients(names);

                                },

                          icon: const Icon(Icons.restaurant_menu, size: 18),

                          label: const Text('GỢI Ý MÓN ĂN', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),

                        ),

                      ),

                    ],

                  ),

                ],

              ),

            );

          },

        );

      },

    );

  }



  void _showEditWeightDialog(_DetectedIngredientReviewItem item, VoidCallback onUpdated) {

    final ctrl = TextEditingController(text: item.weight.toString());

    showDialog(

      context: context,

      builder: (ctx) => AlertDialog(

        backgroundColor: AppColors.surface,

        title: Row(
            children: [
              buildFoodIconWidget(item.icon, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text('Chỉnh khối lượng: ${item.name}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
            ],
          ),

        content: TextField(

          controller: ctrl,

          keyboardType: TextInputType.number,

          autofocus: true,

          decoration: const InputDecoration(

            labelText: 'Khối lượng (gam)',

            suffixText: 'g',

          ),

        ),

        actions: [

          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('HỦY')),

          ElevatedButton(

            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: AppColors.onPrimary),

            onPressed: () {

              final w = int.tryParse(ctrl.text.trim());

              if (w != null && w > 0) {

                item.weight = w;

                onUpdated();

              }

              Navigator.pop(ctx);

            },

            child: const Text('XÁC NHẬN'),

          ),

        ],

      ),

    );

  }



  void _addConfirmedItemsToCart(List<_DetectedIngredientReviewItem> confirmed) {

    setState(() {

      for (final item in confirmed) {

        final existingIdx = _ingredients.indexWhere(

          (i) => i['name'].toString().toLowerCase() == item.name.toLowerCase(),

        );

        if (existingIdx >= 0) {

          _ingredients[existingIdx]['weight'] = item.weight;

        } else {

          _ingredients.add({

            'name': item.name,

            'icon': item.icon,

            'weight': item.weight,

            'kcalPer100g': item.kcalPer100g,

            'protein': item.protein,

            'carbs': item.carbs,

            'fat': item.fat,

          });

        }

      }

      _syncSession();

    });



    ScaffoldMessenger.of(context).showSnackBar(

      SnackBar(

        content: Text('Đã cập nhật ${confirmed.length} nguyên liệu vào danh sách!'),

        backgroundColor: AppColors.primary,

        duration: const Duration(seconds: 2),

      ),

    );

  }



  Future<List<Map<String, dynamic>>> _fetchSuggestedRecipes(List<String> names) async {
    try {
      final res = await ApiService.suggestRecipes(names);
      if (res.isNotEmpty) return res;
    } catch (_) {}
    try {
      final all = await ApiService.getRecipes();
      if (all.isNotEmpty) {
        if (names.isNotEmpty) {
          final matched = all.where((r) {
            final t = (r['title'] ?? '').toString().toLowerCase();
            final ings = (r['ingredients'] as List?)?.map((i) => i.toString().toLowerCase()).join(' ') ?? '';
            return names.any((n) => t.contains(n.toLowerCase()) || ings.contains(n.toLowerCase()));
          }).toList();
          if (matched.isNotEmpty) return matched;
        }
        return all.take(6).toList();
      }
    } catch (_) {}
    return [];
  }

  void _showRecipesForIngredients(List<String> ingNames) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        surfaceTintColor: AppColors.surface,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Column(
          children: [
            Text(
              'CÔNG THỨC GỢI Ý TỪ AI',
              style: AppTypography.badge(color: AppColors.primary).copyWith(
                letterSpacing: 1.5,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Xếp theo thời gian nấu từ nhanh đến lâu • CSDL 4,008 món',
              style: AppTypography.labelCaption(color: AppColors.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Container(width: 30, height: 2, color: AppColors.outlineVariant),
          ],
        ),
        contentPadding: const EdgeInsets.all(16),
        content: SizedBox(
          width: double.maxFinite,
          height: 380,
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _fetchSuggestedRecipes(ingNames),

            builder: (context, snapshot) {

              if (snapshot.connectionState == ConnectionState.waiting) {

                return const Center(child: CircularProgressIndicator());

              }

              final recipes = snapshot.data ?? [];

              if (recipes.isEmpty) {

                return Center(

                  child: Text(

                    'Không tìm thấy công thức phù hợp với nguyên liệu đã chọn.\nHãy thử bổ sung thêm nguyên liệu khác!',

                    textAlign: TextAlign.center,

                    style: AppTypography.bodyMedium(color: AppColors.onSurfaceVariant),

                  ),

                );

              }

              return ListView.builder(

                shrinkWrap: true,

                itemCount: recipes.length,

                itemBuilder: (context, idx) {

                  final r = recipes[idx];

                  final title = r['title'] ?? 'Món ăn';

                  final kcal = r['kcal'] ?? 0;

                  final time = r['time'] ?? 15;

                  final protein = r['protein'] ?? 0;

                  final matchCount = r['matchingCount'] ?? 0;

                  final tag = matchCount > 0

                      ? 'Khớp $matchCount NVL'

                      : (r['tags'] != null && (r['tags'] as List).isNotEmpty

                          ? (r['tags'] as List).first.toString()

                          : 'Gợi ý');

                  return _buildRecipeItem(

                    title,

                    '$kcal kcal • $time phút • $protein g Pro',

                    tag,

                    onTap: () {

                      Navigator.pop(context);

                      Navigator.push(

                        context,

                        MaterialPageRoute(

                          builder: (_) => CookingTimerScreen(recipe: r),

                        ),

                      );

                    },

                  );

                },

              );

            },

          ),

        ),

        actions: [

          TextButton(

            onPressed: () => Navigator.pop(context),

            child: Text('ĐÓNG', style: AppTypography.bodyMedium(color: AppColors.onSurface).copyWith(fontWeight: FontWeight.bold)),

          ),

        ],

      ),

    );

  }



  Future<void> _simulateCapture() async {

    final ImagePicker picker = ImagePicker();

    try {

      final XFile? image = await picker.pickImage(source: ImageSource.camera);

      if (image != null) {

        await _processImageWithAI(image);

      }

    } catch (e) {

      if (mounted) {

        ScaffoldMessenger.of(context).showSnackBar(

          SnackBar(

            content: Text('Không thể mở camera: $e'),

            backgroundColor: AppColors.fire,

          ),

        );

      }

    }

  }



  Future<void> _simulateGallery() async {

    final ImagePicker picker = ImagePicker();

    try {

      final XFile? image = await picker.pickImage(source: ImageSource.gallery);

      if (image != null) {

        await _processImageWithAI(image);

      }

    } catch (e) {

      if (mounted) {

        ScaffoldMessenger.of(context).showSnackBar(

          SnackBar(

            content: Text('Không thể mở thư viện: $e'),

            backgroundColor: AppColors.fire,

          ),

        );

      }

    }

  }



  void _openVoiceIngredientInput() {

    VoiceIngredientSheet.show(

      context: context,

      availableIngredients: _availableIngredients,

      onConfirm: (results) {

        setState(() {

          for (final r in results) {

            final existingIdx = _ingredients.indexWhere(

              (i) => i['name'].toString().toLowerCase() == r.name.toLowerCase(),

            );

            if (existingIdx >= 0) {

              _ingredients[existingIdx]['weight'] = r.weight;

            } else {

              _ingredients.add(r.toIngredientItem());

            }

          }

          _syncSession();

        });

        ScaffoldMessenger.of(context).showSnackBar(

          SnackBar(

            content: Text('Đã thêm ${results.length} nguyên liệu bằng giọng nói vào danh sách!'),

            backgroundColor: AppColors.primary,

          ),

        );

      },

    );

  }



  int get _totalCalories {

    if (_ingredients.isEmpty) return 0;

    double total = 0;

    for (var ing in _ingredients) {

      final kcal = (ing['kcalPer100g'] ?? 100) as num;

      final w = (ing['weight'] ?? 100) as num;

      total += kcal * w / 100;

    }

    return total.round();

  }



  int get _totalProtein {

    if (_ingredients.isEmpty) return 0;

    double total = 0;

    for (var ing in _ingredients) {

      final p = (ing['protein'] ?? (ing['name'].toString().toLowerCase().contains('gà') ? 24 : 12)) as num;

      final w = (ing['weight'] ?? 100) as num;

      total += p * w / 100;

    }

    return total.round();

  }



  int get _totalCarbs {

    if (_ingredients.isEmpty) return 0;

    double total = 0;

    for (var ing in _ingredients) {

      final c = (ing['carbs'] ?? (ing['name'].toString().toLowerCase().contains('cải') ? 7 : 3)) as num;

      final w = (ing['weight'] ?? 100) as num;

      total += c * w / 100;

    }

    return total.round();

  }



  int get _totalFat {

    if (_ingredients.isEmpty) return 0;

    double total = 0;

    for (var ing in _ingredients) {

      final f = (ing['fat'] ?? 3) as num;

      final w = (ing['weight'] ?? 100) as num;

      total += f * w / 100;

    }

    return total.round();

  }



  void _saveToInventory() async {

    if (_ingredients.isEmpty) {

      ScaffoldMessenger.of(context).showSnackBar(

        const SnackBar(

          content: Text('Vui lòng thêm nguyên liệu trước khi lưu vào kho!'),

          backgroundColor: AppColors.warning,

        ),

      );

      return;

    }



    try {

      final List<Map<String, dynamic>> items = _ingredients.map((ing) {

        final weight = (ing['weight'] ?? 100) as num;

        final kcal100 = (ing['kcalPer100g'] ?? 100) as num;

        return {

          'name': ing['name'],

          'quantity': weight,

          'unit': 'g',

          'calories': (kcal100 * weight / 100).toDouble(),

          'protein': ((ing['protein'] ?? 15) as num).toDouble(),

          'carbs': ((ing['carbs'] ?? 5) as num).toDouble(),

          'fat': ((ing['fat'] ?? 3) as num).toDouble(),

          'category': ing['category'] ?? 'other',

          'icon': ing['icon'] ?? '🥗',

        };

      }).toList();

      await ApiService.addInventoryBatch(items);

      if (mounted) {

        ScaffoldMessenger.of(context).showSnackBar(

          SnackBar(

            content: Text('Đã lưu thành công ${items.length} nguyên liệu vào kho!'),

            backgroundColor: AppColors.green,

          ),

        );

      }

    } catch (e) {

      if (mounted) {

        ScaffoldMessenger.of(context).showSnackBar(

          SnackBar(

            content: Text('Lỗi khi lưu vào kho: $e'),

            backgroundColor: AppColors.fire,

          ),

        );

      }

    }

  }



  Widget _buildRecipeItem(String title, String info, String tag, {VoidCallback? onTap}) {

    return InkWell(

      onTap: onTap,

      borderRadius: BorderRadius.circular(8),

      child: Container(

        margin: const EdgeInsets.only(bottom: 12),

        padding: const EdgeInsets.all(12),

        decoration: BoxDecoration(

          color: AppColors.surface,

          borderRadius: BorderRadius.circular(8),

          border: Border.all(color: AppColors.outlineVariant),

        ),

        child: Row(

          children: [

            Expanded(

              child: Column(

                crossAxisAlignment: CrossAxisAlignment.start,

                children: [

                  Text(title, style: AppTypography.bodyMedium(color: AppColors.onSurface).copyWith(fontWeight: FontWeight.bold)),

                  const SizedBox(height: 4),

                  Text(info, style: AppTypography.bodySmall(color: AppColors.onSurfaceVariant)),

                ],

              ),

            ),

            Container(

              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),

              decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(6)),

              child: Text(tag, style: AppTypography.labelCaption(color: AppColors.onPrimary).copyWith(fontWeight: FontWeight.bold)),

            ),

          ],

        ),

      ),

    );

  }



  void _showNutritionDetailDialog(String title, List<Map<String, String>> items) {

    // Logic 4: Popup chi tiết dinh dưỡng

    showDialog(

      context: context,

      builder: (context) => AlertDialog(

        backgroundColor: AppColors.surface,

        surfaceTintColor: AppColors.surface,

        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),

        title: Text(

          'CHI TIẾT ${title.toUpperCase()}',

          style: AppTypography.badge(color: AppColors.onSurface).copyWith(

            letterSpacing: 1.2,

          ),

        ),

        contentPadding: const EdgeInsets.all(10),

        content: Container(

          padding: const EdgeInsets.all(20),

          decoration: BoxDecoration(

            color: AppColors.surfaceContainer,

            borderRadius: BorderRadius.circular(8),

            border: const Border(

              left: BorderSide(color: AppColors.outline, width: 2),

              right: BorderSide(color: AppColors.outline, width: 2),

            ),

          ),

          child: Column(

            mainAxisSize: MainAxisSize.min,

            children: items.map((item) => Padding(

              padding: const EdgeInsets.symmetric(vertical: 8.0),

              child: Row(

                mainAxisAlignment: MainAxisAlignment.spaceBetween,

                children: [

                  Text(item['name']!, style: AppTypography.bodyMedium(color: AppColors.onSurface).copyWith(fontWeight: FontWeight.w600)),

                  Text(item['value']!, style: AppTypography.bodyMedium(color: AppColors.onSurface).copyWith(fontWeight: FontWeight.bold)),

                ],

              ),

            )).toList(),

          ),

        ),

        actions: [

          TextButton(

            onPressed: () => Navigator.pop(context),

            child: Text('HIỂU RỒI', style: AppTypography.bodyMedium(color: AppColors.onSurface).copyWith(fontWeight: FontWeight.bold)),

          ),

        ],

      ),

    );

  }



  @override

  Widget build(BuildContext context) {

    return CustomScrollView(

      physics: const BouncingScrollPhysics(),

      slivers: [

        // 1. AI Status Pill Bar

        SliverToBoxAdapter(

          child: Padding(

            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),

            child: Container(

              padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),

              decoration: BoxDecoration(

                color: AppColors.surface,

                borderRadius: BorderRadius.circular(30),

                boxShadow: [

                  BoxShadow(

                    color: Colors.black.withValues(alpha: 0.02),

                    blurRadius: 6,

                    offset: const Offset(0, 2),

                  ),

                ],

              ),

              child: Row(

                children: [

                  const SizedBox(width: 12),

                  GestureDetector(

                    onTap: () => setState(() => _isFlashOn = !_isFlashOn),

                    child: Icon(

                      _isFlashOn ? Icons.flash_on : Icons.flash_off,

                      color: _isFlashOn ? AppColors.warning : AppColors.onSurfaceVariant,

                      size: 20,

                    ),

                  ),

                  const SizedBox(width: 16),

                  Container(

                    width: 8,

                    height: 8,

                    decoration: const BoxDecoration(color: AppColors.green, shape: BoxShape.circle),

                  ),

                  const SizedBox(width: 8),

                  Text(

                    'AI VISION 4.2 • SẴN SÀNG',

                    style: AppTypography.badge(color: AppColors.onSurface).copyWith(letterSpacing: 0.5),

                  ),

                  const Spacer(),

                  const Icon(Icons.videocam_outlined, color: AppColors.onSurfaceVariant, size: 18),

                  const SizedBox(width: 12),

                  const Icon(Icons.close, color: AppColors.onSurfaceVariant, size: 18),

                  const SizedBox(width: 12),

                ],

              ),

            ),

          ),

        ),



        // 1.5. Nút chỉnh độ nhận diện AI (20%, 40%, 60%, 80%)

        SliverToBoxAdapter(

          child: _buildConfidenceSelector(),

        ),



        // 2. Khối Camera có hiệu ứng thu nhỏ mượt mà thành icon bar (như Ảnh 3) khi vuốt lên

        SliverPersistentHeader(

          pinned: true,

          delegate: _CameraScanHeaderDelegate(

            maxHeight: 330.0,

            minHeight: 80.0,

            onCapture: _simulateCapture,

            onGallery: _simulateGallery,

            onVoice: _openVoiceIngredientInput,

            confidenceThreshold: _confidenceThreshold,

          ),

        ),



        // 3. Khối kết quả với danh sách nguyên liệu hiển thị theo chiều dọc

        SliverToBoxAdapter(

          child: Padding(

            padding: const EdgeInsets.fromLTRB(16.0, 10.0, 16.0, 28.0),

            child: Container(

              width: double.infinity,

              padding: const EdgeInsets.all(16.0),

              decoration: BoxDecoration(

                color: AppColors.surface,

                borderRadius: BorderRadius.circular(24),

                boxShadow: [

                  BoxShadow(

                    color: Colors.black.withValues(alpha: 0.03),

                    blurRadius: 10,

                    offset: const Offset(0, 2),

                  ),

                ],

              ),

              child: Column(

                crossAxisAlignment: CrossAxisAlignment.start,

                children: [

                  Row(

                    children: [

                      Text(

                        'Đã nhận diện (${_ingredients.length})',

                        style: AppTypography.titleMedium(color: AppColors.onSurface).copyWith(fontWeight: FontWeight.bold),

                      ),

                      const Spacer(),

                      // Nút Thêm bằng giọng nói

                      GestureDetector(

                        onTap: _openVoiceIngredientInput,

                        child: Container(

                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),

                          decoration: BoxDecoration(

                            color: AppColors.primary.withValues(alpha: 0.1),

                            borderRadius: BorderRadius.circular(12),

                          ),

                          child: Row(

                            mainAxisSize: MainAxisSize.min,

                            children: [

                              const Icon(Icons.mic, size: 14, color: AppColors.primary),

                              const SizedBox(width: 4),

                              Text(

                                'GIỌNG NÓI',

                                style: AppTypography.labelCaption(color: AppColors.primary).copyWith(fontWeight: FontWeight.bold),

                              ),

                            ],

                          ),

                        ),

                      ),

                      const SizedBox(width: 8),

                      // Nút Thêm thủ công

                      GestureDetector(

                        onTap: _showAddIngredientDialog,

                        child: Container(

                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),

                          decoration: BoxDecoration(

                            color: AppColors.surfaceContainer,

                            borderRadius: BorderRadius.circular(12),

                          ),

                          child: Row(

                            mainAxisSize: MainAxisSize.min,

                            children: [

                              const Icon(Icons.add, size: 14, color: AppColors.onSurface),

                              const SizedBox(width: 2),

                              Text('THÊM', style: AppTypography.labelCaption(color: AppColors.onSurface)),

                            ],

                          ),

                        ),

                      ),

                    ],

                  ),

                  const SizedBox(height: 14),



                  // DANH SÁCH NGUYÊN LIỆU THEO CHIỀU DỌC

                  if (_ingredients.isEmpty)

                    Center(

                      child: Padding(

                        padding: const EdgeInsets.symmetric(vertical: 24.0),

                        child: Text(

                          'Chưa có nguyên liệu nào được nhận diện.\nHãy chụp ảnh hoặc thêm thủ công!',

                          textAlign: TextAlign.center,

                          style: AppTypography.bodySmall(color: AppColors.onSurfaceVariant),

                        ),

                      ),

                    )

                  else

                    ListView.separated(

                      shrinkWrap: true,

                      physics: const NeverScrollableScrollPhysics(),

                      itemCount: _ingredients.length,

                      separatorBuilder: (context, index) => const SizedBox(height: 8),

                      itemBuilder: (context, index) {

                        final ing = _ingredients[index];

                        final kcal = ((ing['kcalPer100g'] ?? 100) * (ing['weight'] ?? 100) / 100).round();

                        final weight = ing['weight'] ?? 100;

                        return Container(

                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),

                          decoration: BoxDecoration(

                            color: AppColors.surfaceContainerLow,

                            borderRadius: BorderRadius.circular(14),

                            border: Border.all(color: AppColors.outlineVariant.withValues(alpha: 0.6)),

                          ),

                          child: Row(

                            children: [

                              Container(

                                width: 42,

                                height: 42,

                                decoration: BoxDecoration(

                                  color: AppColors.surface,

                                  borderRadius: BorderRadius.circular(10),

                                ),

                                alignment: Alignment.center,

                                child: buildFoodIconWidget(ing['icon']?.toString(), size: 22),

                              ),

                              const SizedBox(width: 12),

                              Expanded(

                                child: Column(

                                  crossAxisAlignment: CrossAxisAlignment.start,

                                  children: [

                                    Text(

                                      ing['name']?.toString() ?? '',

                                      style: AppTypography.bodyMedium(color: AppColors.onSurface).copyWith(fontWeight: FontWeight.bold),

                                    ),

                                    const SizedBox(height: 2),

                                    Text(

                                      '$kcal kcal • ${ing['kcalPer100g'] ?? 100} kcal/100g',

                                      style: AppTypography.bodySmall(color: AppColors.onSurfaceVariant),

                                    ),

                                  ],

                                ),

                              ),

                              // Nút chỉnh sửa khối lượng

                              GestureDetector(

                                onTap: () => _showIngredientOptions(index),

                                child: Container(

                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),

                                  decoration: BoxDecoration(

                                    color: AppColors.surface,

                                    borderRadius: BorderRadius.circular(10),

                                    border: Border.all(color: AppColors.outlineVariant),

                                  ),

                                  child: Row(

                                    mainAxisSize: MainAxisSize.min,

                                    children: [

                                      Text(

                                        '${weight}g',

                                        style: AppTypography.bodyMedium(color: AppColors.primary).copyWith(fontWeight: FontWeight.bold),

                                      ),

                                      const SizedBox(width: 4),

                                      const Icon(Icons.edit_outlined, size: 14, color: AppColors.onSurfaceVariant),

                                    ],

                                  ),

                                ),

                              ),

                              const SizedBox(width: 6),

                              // Nút xóa nguyên liệu

                              IconButton(

                                icon: const Icon(Icons.remove_circle_outline, color: AppColors.fire, size: 20),

                                padding: EdgeInsets.zero,

                                constraints: const BoxConstraints(),

                                onPressed: () {

                                  setState(() {

                                    _ingredients.removeAt(index);

                                    _syncSession();

                                  });

                                },

                              ),

                            ],

                          ),

                        );

                      },

                    ),



                  const SizedBox(height: 10),

                  // Nút bấm thêm nguyên liệu dạng hàng

                  // Hai nút bấm thêm nguyên liệu: Nói bằng giọng nói & Tìm thủ công

                  Row(

                    children: [

                      Expanded(

                        child: InkWell(

                          onTap: _openVoiceIngredientInput,

                          borderRadius: BorderRadius.circular(12),

                          child: Container(

                            padding: const EdgeInsets.symmetric(vertical: 12),

                            decoration: BoxDecoration(

                              color: AppColors.primary.withValues(alpha: 0.08),

                              borderRadius: BorderRadius.circular(12),

                              border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),

                            ),

                            child: Row(

                              mainAxisAlignment: MainAxisAlignment.center,

                              children: [

                                const Icon(Icons.mic, color: AppColors.primary, size: 18),

                                const SizedBox(width: 6),

                                Text(

                                  'Nói để thêm',

                                  style: AppTypography.bodyMedium(color: AppColors.primary).copyWith(fontWeight: FontWeight.bold),

                                ),

                              ],

                            ),

                          ),

                        ),

                      ),

                      const SizedBox(width: 10),

                      Expanded(

                        child: InkWell(

                          onTap: _showAddIngredientDialog,

                          borderRadius: BorderRadius.circular(12),

                          child: Container(

                            padding: const EdgeInsets.symmetric(vertical: 12),

                            decoration: BoxDecoration(

                              color: AppColors.surfaceContainerLow.withValues(alpha: 0.5),

                              borderRadius: BorderRadius.circular(12),

                              border: Border.all(color: AppColors.outlineVariant),

                            ),

                            child: Row(

                              mainAxisAlignment: MainAxisAlignment.center,

                              children: [

                                const Icon(Icons.search, color: AppColors.onSurface, size: 18),

                                const SizedBox(width: 6),

                                Text(

                                  'Tìm thủ công',

                                  style: AppTypography.bodyMedium(color: AppColors.onSurface).copyWith(fontWeight: FontWeight.w600),

                                ),

                              ],

                            ),

                          ),

                        ),

                      ),

                    ],

                  ),



                  const SizedBox(height: 20),



                  // Chỉ số dinh dưỡng tổng hợp (Macros)

                  Row(

                    mainAxisAlignment: MainAxisAlignment.spaceBetween,

                    children: [

                      _buildNutritionClickable(

                        label: "NĂNG LƯỢNG", value: "$_totalCalories", unit: "KCAL",

                        onTap: () => _showNutritionDetailDialog("Năng lượng", _ingredients.map((i) => {

                          "name": "${i['name']} (${i['weight']}g)",

                          "value": "${((i['kcalPer100g'] ?? 100) * (i['weight'] ?? 100) / 100).round()} kcal",

                        }).toList()..add({"name": "Tổng cộng", "value": "$_totalCalories kcal"})),

                      ),

                      _buildNutritionClickable(

                        label: "PROTEIN", value: "${_totalProtein}g", unit: "HIGH",

                        onTap: () => _showNutritionDetailDialog("Protein", _ingredients.map((i) => {

                          "name": "${i['name']} (${i['weight']}g)",

                          "value": "${((i['protein'] ?? 15) * (i['weight'] ?? 100) / 100).round()}g",

                        }).toList()..add({"name": "Tổng cộng", "value": "${_totalProtein}g"})),

                      ),

                      _buildNutritionClickable(

                        label: "CARBS", value: "${_totalCarbs}g", unit: "CLEAN",

                        onTap: () => _showNutritionDetailDialog("Carbs", _ingredients.map((i) => {

                          "name": "${i['name']} (${i['weight']}g)",

                          "value": "${((i['carbs'] ?? 5) * (i['weight'] ?? 100) / 100).round()}g",

                        }).toList()..add({"name": "Tổng cộng", "value": "${_totalCarbs}g"})),

                      ),

                      _buildNutritionClickable(

                        label: "CHẤT BÉO", value: "${_totalFat}g", unit: "FIT",

                        onTap: () => _showNutritionDetailDialog("Chất béo", _ingredients.map((i) => {

                          "name": "${i['name']} (${i['weight']}g)",

                          "value": "${((i['fat'] ?? 3) * (i['weight'] ?? 100) / 100).round()}g",

                        }).toList()..add({"name": "Tổng cộng", "value": "${_totalFat}g"})),

                      ),

                    ],

                  ),

                  const SizedBox(height: 24),



                  // Nút Lưu vào kho & Tạo công thức

                  SizedBox(

                    width: double.infinity,

                    height: 52,

                    child: ElevatedButton.icon(

                      style: ElevatedButton.styleFrom(

                        backgroundColor: AppColors.green,

                        foregroundColor: AppColors.onPrimary,

                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),

                      ),

                      icon: const Icon(Icons.save_outlined),

                      onPressed: _saveToInventory,

                      label: const Text('Lưu vào kho', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),

                    ),

                  ),

                  const SizedBox(height: 12),

                  SizedBox(

                    width: double.infinity,

                    height: 52,

                    child: ElevatedButton.icon(

                      style: ElevatedButton.styleFrom(

                        backgroundColor: AppColors.primary,

                        foregroundColor: AppColors.onPrimary,

                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),

                      ),

                      icon: const Icon(Icons.kitchen_rounded),

                      onPressed: _saveToInventory,

                      label: const Text('Thêm nguyên liệu vào tủ lạnh', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),

                    ),

                  ),

                ],

              ),

            ),

          ),

        ),

      ],

    );

  }



  Widget _buildNutritionClickable({required String label, required String value, required String unit, required VoidCallback onTap}) {

    return GestureDetector(

      onTap: onTap,

      child: Column(

        children: [

          Text(label, style: AppTypography.labelCaption(color: AppColors.onSurfaceVariant).copyWith(fontWeight: FontWeight.bold)),

          const SizedBox(height: 6),

          Container(

            width: 68,

            height: 68,

            decoration: BoxDecoration(

              color: AppColors.surfaceContainerLow,

              shape: BoxShape.circle,

              border: Border.all(color: AppColors.outlineVariant, width: 2),

            ),

            child: Column(

              mainAxisAlignment: MainAxisAlignment.center,

              children: [

                Text(value, style: AppTypography.headline(color: AppColors.onSurface).copyWith(fontWeight: FontWeight.w900)),

                Text(unit, style: AppTypography.labelCaption(color: AppColors.grey)),

              ],

            ),

          ),

        ],

      ),

    );

  }

}



class _CameraScanHeaderDelegate extends SliverPersistentHeaderDelegate {

  final double maxHeight;

  final double minHeight;

  final VoidCallback onCapture;

  final VoidCallback onGallery;

  final VoidCallback? onVoice;

  final double confidenceThreshold;



  _CameraScanHeaderDelegate({

    required this.maxHeight,

    required this.minHeight,

    required this.onCapture,

    required this.onGallery,

    this.onVoice,

    required this.confidenceThreshold,

  });



  @override

  double get minExtent => minHeight;



  @override

  double get maxExtent => maxHeight;



  @override

  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {

    final progress = (shrinkOffset / (maxExtent - minExtent)).clamp(0.0, 1.0);

    final bottomPos = 16.0 - 5.0 * progress;



    return Container(

      color: AppColors.background,

      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),

      child: Container(

        width: double.infinity,

        decoration: BoxDecoration(

          color: AppColors.surface,

          borderRadius: BorderRadius.circular(24.0),

          border: Border.all(

            color: const Color(0xFFE2E4E8).withValues(alpha: 0.8 + 0.2 * progress),

            width: 1.0,

          ),

          boxShadow: [

            BoxShadow(

              color: Colors.black.withValues(alpha: 0.02 + 0.05 * progress),

              blurRadius: 4.0 + 6.0 * progress,

              offset: Offset(0, 1.0 + 2.0 * progress),

            ),

          ],

        ),

        child: ClipRRect(

          borderRadius: BorderRadius.circular(23.0),

          child: Stack(

            fit: StackFit.expand,

            children: [

              // 1. Nền Gradient nhẹ chuẩn như thiết kế gốc

              Container(

                decoration: const BoxDecoration(

                  gradient: LinearGradient(

                    begin: Alignment.topCenter,

                    end: Alignment.bottomCenter,

                    colors: [

                      Color(0xFFECEEF2),

                      Color(0xFFF7F8FA),

                      Colors.white,

                    ],

                  ),

                ),

              ),



              // 2. Watermark Dao & Nĩa (Icons.restaurant - Filled)

              // Đặt ở phần trên-giữa khi chưa vuốt, mờ dần khi cuộn lên

              if (progress < 0.95)

                Opacity(

                  opacity: (1.0 - progress * 2.5).clamp(0.0, 1.0),

                  child: Align(

                    alignment: Alignment(0.0, -0.28 - 0.25 * progress),

                    child: Transform.scale(

                      scale: (1.0 - progress * 0.3).clamp(0.6, 1.0),

                      child: const Icon(

                        Icons.restaurant,

                        size: 82,

                        color: Color(0xFFDCDFE4),

                      ),

                    ),

                  ),

                ),



              // 3. Thanh điều khiển Camera (GALLERY, VOICE, Nút chụp, AUTO-DETECT)

              Positioned(

                bottom: bottomPos,

                left: 16.0,

                right: 16.0,

                child: Row(

                  children: [

                    // Nút GALLERY & VOICE

                    Expanded(

                      child: Align(

                        alignment: Alignment.centerLeft,

                        child: Row(

                          mainAxisSize: MainAxisSize.min,

                          children: [

                            GestureDetector(

                              onTap: onGallery,

                              child: Column(

                                mainAxisSize: MainAxisSize.min,

                                children: [

                                  Container(

                                    padding: const EdgeInsets.all(9),

                                    decoration: BoxDecoration(

                                      color: AppColors.surface,

                                      shape: BoxShape.circle,

                                      boxShadow: [

                                        BoxShadow(

                                          color: Colors.black.withValues(alpha: 0.06),

                                          blurRadius: 4,

                                          offset: const Offset(0, 1),

                                        ),

                                      ],

                                    ),

                                    child: const Icon(Icons.image_outlined, color: AppColors.onSurface, size: 20),

                                  ),

                                  const SizedBox(height: 3),

                                  Text(

                                    'GALLERY',

                                    style: AppTypography.labelCaption(color: AppColors.onSurfaceVariant)

                                        .copyWith(fontWeight: FontWeight.bold, fontSize: 9),

                                  ),

                                ],

                              ),

                            ),

                            if (onVoice != null) ...[

                              const SizedBox(width: 12),

                              GestureDetector(

                                onTap: onVoice,

                                child: Column(

                                  mainAxisSize: MainAxisSize.min,

                                  children: [

                                    Container(

                                      padding: const EdgeInsets.all(9),

                                      decoration: BoxDecoration(

                                        color: AppColors.surfaceContainer,

                                        shape: BoxShape.circle,

                                        boxShadow: [

                                          BoxShadow(

                                            color: AppColors.primary.withValues(alpha: 0.18),

                                            blurRadius: 4,

                                            offset: const Offset(0, 1),

                                          ),

                                        ],

                                      ),

                                      child: const Icon(Icons.mic, color: AppColors.primary, size: 20),

                                    ),

                                    const SizedBox(height: 3),

                                    Text(

                                      'VOICE',

                                      style: AppTypography.labelCaption(color: AppColors.primary)

                                          .copyWith(fontWeight: FontWeight.bold, fontSize: 9),

                                    ),

                                  ],

                                ),

                              ),

                            ],

                          ],

                        ),

                      ),

                    ),



                    // Nút Chụp ảnh trung tâm (Vòng tròn kép đen viền trắng)

                    GestureDetector(

                      onTap: onCapture,

                      child: Container(

                        padding: const EdgeInsets.all(4),

                        decoration: BoxDecoration(

                          shape: BoxShape.circle,

                          border: Border.all(color: AppColors.primary, width: 2.5),

                        ),

                        child: Container(

                          width: 48,

                          height: 48,

                          decoration: const BoxDecoration(

                            color: AppColors.primary,

                            shape: BoxShape.circle,

                          ),

                          child: const Icon(Icons.camera_alt, color: AppColors.onPrimary, size: 22),

                        ),

                      ),

                    ),



                    // Auto-detect & Confidence indicator

                    Expanded(

                      child: Align(

                        alignment: Alignment.centerRight,

                        child: Row(

                          mainAxisSize: MainAxisSize.min,

                          children: [

                            const Icon(Icons.tune, color: AppColors.primary, size: 14),

                            const SizedBox(width: 4),

                            Column(

                              mainAxisSize: MainAxisSize.min,

                              crossAxisAlignment: CrossAxisAlignment.start,

                              children: [

                                Text(

                                  'ĐỘ NHẬN: ${(confidenceThreshold * 100).toInt()}%',

                                  style: AppTypography.labelCaption(color: AppColors.onSurface)

                                      .copyWith(fontWeight: FontWeight.w900, fontSize: 10),

                                ),

                                Text(

                                  'YOLOv8 AI',

                                  style: AppTypography.labelCaption(color: AppColors.primary)

                                      .copyWith(fontSize: 9, fontWeight: FontWeight.bold),

                                ),

                              ],

                            ),

                          ],

                        ),

                      ),

                    ),

                  ],

                ),

              ),

            ],

          ),

        ),

      ),

    );

  }



  @override

  bool shouldRebuild(covariant _CameraScanHeaderDelegate oldDelegate) => true;

}

