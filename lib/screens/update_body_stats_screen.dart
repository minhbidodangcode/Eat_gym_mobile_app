import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/user_onboarding_model.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';

class UpdateBodyStatsScreen extends StatefulWidget {
  const UpdateBodyStatsScreen({super.key});

  @override
  State<UpdateBodyStatsScreen> createState() => _UpdateBodyStatsScreenState();
}

class _UpdateBodyStatsScreenState extends State<UpdateBodyStatsScreen> {
  int selectedTabIndex = 0;
  double weight = 70.0;
  double targetWeight = 68.0;
  double bodyFat = 17.5;
  double targetFat = 15.0;
  bool _isSaving = false;
  Map<String, int> measurements = {
    'Vòng ngực': 96,
    'Vòng eo': 78,
    'Vòng mông': 94,
    'Bắp tay': 32,
    'Đùi': 54,
  };
  String notes = '';
  String measurementSource = 'Cân thông minh';

  final TextEditingController _notesController = TextEditingController();
  late final Map<String, TextEditingController> _measurementControllers;

  final List<String> _tabLabels = ['Cân nặng', '% Mỡ', 'Số đo'];
  final List<String> _sourceOptions = [
    'Cân thông minh',
    'Đo tay',
    'DEXA Scan',
    'Khác',
  ];

  @override
  void initState() {
    super.initState();
    _measurementControllers = {
      for (final entry in measurements.entries)
        entry.key: TextEditingController(text: entry.value.toString()),
    };
    _loadInitialProfile();
  }

  Future<void> _loadInitialProfile() async {
    try {
      final profile = await ApiService.getLocalProfile() ?? await ApiService.getProfile();
      final prefs = await SharedPreferences.getInstance();
      final savedMeas = prefs.getString('body_measurements');
      if (savedMeas != null && savedMeas.isNotEmpty) {
        final Map<String, dynamic> decoded = jsonDecode(savedMeas);
        for (final k in measurements.keys) {
          if (decoded.containsKey(k)) {
            measurements[k] = (decoded[k] as num).toInt();
            _measurementControllers[k]?.text = measurements[k].toString();
          }
        }
      }
      final savedFat = prefs.getDouble('body_fat_percent');
      if (savedFat != null && savedFat > 0) {
        bodyFat = savedFat;
      }
      final savedTargetFat = prefs.getDouble('target_fat_percent');
      if (savedTargetFat != null && savedTargetFat > 0) {
        targetFat = savedTargetFat;
      }
      if (profile != null) {
        final w = (profile['weightKg'] as num?)?.toDouble();
        if (w != null && w > 0) {
          weight = w;
        }
      }
      final savedWeight = prefs.getDouble('body_weight_kg');
      if (savedWeight != null && savedWeight > 0) {
        weight = savedWeight;
      }
      final savedTargetWeight = prefs.getDouble('target_weight_kg');
      if (savedTargetWeight != null && savedTargetWeight > 0) {
        targetWeight = savedTargetWeight;
      } else if (profile != null && profile['targetWeightKg'] != null) {
        targetWeight = (profile['targetWeightKg'] as num).toDouble();
      } else {
        targetWeight = weight >= 5 ? weight - 3.0 : weight;
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  @override
  void dispose() {
    _notesController.dispose();
    for (final c in _measurementControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 18,
            color: AppColors.primary,
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        centerTitle: true,
        title: Text(
          'Cập nhật vóc dáng',
          style: AppTypography.titleSmallBold(color: AppColors.onSurface),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Tab Bar
            _buildTabBar(),
            // Scrollable Content
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: _buildTabContent(),
              ),
            ),
            // Save Button
            _buildSaveButton(),
          ],
        ),
      ),
    );
  }

  Widget _buildTabBar() {
    return Container(
      color: AppColors.background,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surfaceContainer,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.outline),
        ),
        padding: const EdgeInsets.all(4),
        child: Row(
          children: List.generate(_tabLabels.length, (index) {
            final bool isSelected = selectedTabIndex == index;
            return Expanded(
              child: GestureDetector(
                onTap: () {
                  setState(() {
                    selectedTabIndex = index;
                  });
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: isSelected ? AppColors.primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    _tabLabels[index],
                    style: AppTypography.labelSemibold(
                      color: isSelected ? AppColors.onPrimary : AppColors.textMuted,
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _buildTabContent() {
    switch (selectedTabIndex) {
      case 0:
        return _buildWeightTab();
      case 1:
        return _buildBodyFatTab();
      case 2:
        return _buildMeasurementsTab();
      default:
        return const SizedBox.shrink();
    }
  }

  // ─── TAB 1: Cân nặng ─────────────────────────────────────────────────

  Widget _buildWeightTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildWeightCard(),
        const SizedBox(height: 16),
        _buildTargetWeightCard(),
        const SizedBox(height: 16),
        _buildWeightInfoBoxes(),
        const SizedBox(height: 24),
        _buildNotesSection(),
      ],
    );
  }

  Widget _buildTargetWeightCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 20),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.15)),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: const [
              Icon(Icons.track_changes, size: 16, color: AppColors.primary),
              SizedBox(width: 6),
              Text(
                'MỤC TIÊU CÂN NẶNG',
                style: TextStyle(
                  color: AppColors.primary,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _buildCircleButton(
                icon: Icons.remove,
                onTap: () {
                  setState(() {
                    targetWeight = double.parse((targetWeight - 0.5).clamp(35.0, 200.0).toStringAsFixed(1));
                  });
                },
              ),
              const SizedBox(width: 20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    targetWeight.toStringAsFixed(1),
                    style: const TextStyle(
                      fontSize: 36,
                      fontWeight: FontWeight.w700,
                      color: AppColors.darkNavy,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    'kg',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: AppColors.grey,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 20),
              _buildCircleButton(
                icon: Icons.add,
                onTap: () {
                  setState(() {
                    targetWeight = double.parse((targetWeight + 0.5).clamp(35.0, 200.0).toStringAsFixed(1));
                  });
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWeightCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 24),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          const Text(
            'CÂN NẶNG HÔM NAY',
            style: TextStyle(
              color: AppColors.grey,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _buildCircleButton(
                icon: Icons.remove,
                onTap: () {
                  setState(() {
                    weight = double.parse((weight - 0.1).toStringAsFixed(1));
                  });
                },
              ),
              const SizedBox(width: 24),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    weight.toStringAsFixed(1),
                    style: const TextStyle(
                      fontSize: 48,
                      fontWeight: FontWeight.w700,
                      color: AppColors.darkNavy,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    'kg',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w500,
                      color: AppColors.grey,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 24),
              _buildCircleButton(
                icon: Icons.add,
                onTap: () {
                  setState(() {
                    weight = double.parse((weight + 0.1).toStringAsFixed(1));
                  });
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWeightInfoBoxes() {
    return Row(
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ngày đo',
                  style: TextStyle(
                    color: AppColors.grey,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Hôm nay, 26/09',
                  style: TextStyle(
                    color: AppColors.darkNavy,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'So với lần trước',
                  style: TextStyle(
                    color: AppColors.grey,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  '▼ 0.3 kg',
                  style: TextStyle(
                    color: AppColors.green,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildNotesSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Ghi chú (không bắt buộc)',
          style: TextStyle(
            color: AppColors.darkNavy,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: AppColors.lightPurple,
            borderRadius: BorderRadius.circular(12),
          ),
          child: TextField(
            controller: _notesController,
            maxLines: 4,
            onChanged: (value) {
              setState(() {
                notes = value;
              });
            },
            decoration: const InputDecoration(
              hintText: 'VD: đo sau khi ngủ dậy, chưa ăn sáng...',
              hintStyle: TextStyle(
                color: AppColors.grey,
                fontSize: 14,
              ),
              border: InputBorder.none,
              contentPadding: EdgeInsets.all(16),
            ),
            style: const TextStyle(
              color: AppColors.darkNavy,
              fontSize: 14,
            ),
          ),
        ),
      ],
    );
  }

  // ─── TAB 2: % Mỡ ─────────────────────────────────────────────────────

  Widget _buildBodyFatTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildBodyFatCard(),
        const SizedBox(height: 16),
        _buildTargetFatCard(),
        const SizedBox(height: 16),
        _buildMeasurementSourceDropdown(),
      ],
    );
  }

  Widget _buildTargetFatCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 20),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.15)),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: const [
              Icon(Icons.track_changes, size: 16, color: AppColors.primary),
              SizedBox(width: 6),
              Text(
                'MỤC TIÊU TỶ LỆ MỠ',
                style: TextStyle(
                  color: AppColors.primary,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _buildCircleButton(
                icon: Icons.remove,
                onTap: () {
                  setState(() {
                    targetFat = double.parse((targetFat - 0.5).clamp(5.0, 50.0).toStringAsFixed(1));
                  });
                },
              ),
              const SizedBox(width: 20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    targetFat.toStringAsFixed(1),
                    style: const TextStyle(
                      fontSize: 36,
                      fontWeight: FontWeight.w700,
                      color: AppColors.darkNavy,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    '%',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: AppColors.grey,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 20),
              _buildCircleButton(
                icon: Icons.add,
                onTap: () {
                  setState(() {
                    targetFat = double.parse((targetFat + 0.5).clamp(5.0, 50.0).toStringAsFixed(1));
                  });
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBodyFatCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 24),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          const Text(
            'TỶ LỆ MỠ CƠ THỂ',
            style: TextStyle(
              color: AppColors.grey,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _buildCircleButton(
                icon: Icons.remove,
                onTap: () {
                  setState(() {
                    bodyFat = double.parse((bodyFat - 0.1).toStringAsFixed(1));
                  });
                },
              ),
              const SizedBox(width: 24),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    bodyFat.toStringAsFixed(1),
                    style: const TextStyle(
                      fontSize: 48,
                      fontWeight: FontWeight.w700,
                      color: AppColors.darkNavy,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    '%',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w500,
                      color: AppColors.grey,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 24),
              _buildCircleButton(
                icon: Icons.add,
                onTap: () {
                  setState(() {
                    bodyFat = double.parse((bodyFat + 0.1).toStringAsFixed(1));
                  });
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMeasurementSourceDropdown() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Nguồn đo',
            style: TextStyle(
              color: AppColors.grey,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: measurementSource,
            decoration: InputDecoration(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: AppColors.grey.withValues(alpha: 0.3)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: AppColors.grey.withValues(alpha: 0.3)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: AppColors.darkNavy),
              ),
            ),
            icon: const Icon(Icons.keyboard_arrow_down, color: AppColors.darkNavy),
            style: const TextStyle(
              color: AppColors.darkNavy,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
            items: _sourceOptions.map((source) {
              return DropdownMenuItem<String>(
                value: source,
                child: Text(source),
              );
            }).toList(),
            onChanged: (value) {
              if (value != null) {
                setState(() {
                  measurementSource = value;
                });
              }
            },
          ),
        ],
      ),
    );
  }

  // ─── TAB 3: Số đo ────────────────────────────────────────────────────

  Widget _buildMeasurementsTab() {
    return Column(
      children: measurements.entries.map((entry) {
        return _buildMeasurementRow(entry.key, entry.value);
      }).toList(),
    );
  }

  Widget _buildMeasurementRow(String label, int value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: AppColors.darkNavy,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
          Row(
            children: [
              Container(
                width: 72,
                height: 42,
                decoration: BoxDecoration(
                  color: AppColors.darkNavy,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Center(
                  child: TextField(
                    controller: _measurementControllers[label],
                    textAlign: TextAlign.center,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(
                      color: AppColors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                      isDense: true,
                    ),
                    onChanged: (val) {
                      final parsed = int.tryParse(val);
                      if (parsed != null) {
                        setState(() {
                          measurements[label] = parsed;
                        });
                      }
                    },
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const Text(
                'cm',
                style: TextStyle(
                  color: AppColors.grey,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ─── Shared Widgets ───────────────────────────────────────────────────

  Widget _buildCircleButton({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: AppColors.darkNavy,
            width: 1.5,
          ),
        ),
        child: Icon(
          icon,
          color: AppColors.darkNavy,
          size: 22,
        ),
      ),
    );
  }

  Future<void> _handleSave() async {
    setState(() => _isSaving = true);
    try {
      // 1. Cập nhật measurements từ controllers
      for (final entry in _measurementControllers.entries) {
        final val = int.tryParse(entry.value.text);
        if (val != null && val > 0) {
          measurements[entry.key] = val;
        }
      }

      // 2. Lưu vào SharedPreferences
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('body_measurements', jsonEncode(measurements));
      await prefs.setDouble('body_fat_percent', bodyFat);
      await prefs.setDouble('body_weight_kg', weight);
      await prefs.setDouble('target_weight_kg', targetWeight);
      await prefs.setDouble('target_fat_percent', targetFat);

      // Lưu lịch sử local để biểu đồ luôn hiển thị dữ liệu đo đạc thực tế
      final todayStr = DateTime.now().toIso8601String().split('T')[0];
      final historyListStr = prefs.getString('local_body_stats_history');
      List<dynamic> historyList = [];
      if (historyListStr != null && historyListStr.isNotEmpty) {
        try {
          historyList = jsonDecode(historyListStr);
        } catch (_) {}
      }
      final existingIndex = historyList.indexWhere((e) => e is Map && e['measuredOn'] == todayStr);
      final newEntry = {
        'measuredOn': todayStr,
        'weightKg': weight,
        'bodyFatPercent': bodyFat,
        'measurements': measurements,
      };
      if (existingIndex >= 0) {
        historyList[existingIndex] = newEntry;
      } else {
        historyList.add(newEntry);
      }
      await prefs.setString('local_body_stats_history', jsonEncode(historyList));

      // 3. Gửi lên backend API
      try {
        await ApiService.addBodyStat(
          measuredOn: todayStr,
          weightKg: weight,
          bodyFatPercent: bodyFat,
        );
      } catch (_) {}

      // 4. Đồng bộ hồ sơ người dùng nếu có thay đổi cân nặng & mục tiêu
      final profile = await ApiService.getLocalProfile();
      if (profile != null) {
        profile['weightKg'] = weight;
        profile['targetWeightKg'] = targetWeight;

        // Tự động tính toán chuẩn xác lại BMR & TDEE theo công thức Mifflin-St Jeor
        final sex = (profile['sex'] ?? 'male').toString().toLowerCase();
        final heightCm = (profile['heightCm'] as num?)?.toDouble() ?? 170.0;
        final dob = profile['dateOfBirth']?.toString() ?? '2000-01-01';
        int age = 24;
        try {
          final birthYear = int.tryParse(dob.split('-')[0]) ?? 2000;
          age = DateTime.now().year - birthYear;
        } catch (_) {}
        final sexAdjustment = (sex == 'female' || sex == 'nữ') ? -161.0 : 5.0;
        final newBmr = (10 * weight) + (6.25 * heightCm) - (5 * age) + sexAdjustment;

        final act = (profile['activityLevel'] ?? 'moderate').toString().toLowerCase();
        double multiplier = 1.55;
        if (act == 'sedentary' || act == 'low' || act == 'ít vận động') {
          multiplier = 1.2;
        } else if (act == 'light' || act == 'nhẹ') {
          multiplier = 1.375;
        } else if (act == 'moderate' || act == 'medium' || act == 'vừa phải') {
          multiplier = 1.55;
        } else if (act == 'active' || act == 'high' || act == 'nhiều') {
          multiplier = 1.725;
        } else if (act == 'very_active' || act == 'rất nhiều') {
          multiplier = 1.9;
        }

        final newTdee = (newBmr * multiplier).round();
        profile['bmrKcal'] = newBmr.round();
        profile['tdeeKcal'] = newTdee;

        // Tự động cập nhật lại targetMacros theo TDEE mới và mục tiêu hiện tại
        final goalStr = (profile['fitnessGoal'] ?? 'maintenance').toString().toLowerCase();
        NutritionGoal navGoal = NutritionGoal.maintenance;
        int targetCal = math.max(1200, newTdee);
        if (goalStr.contains('fat') || goalStr.contains('giảm') || goalStr.contains('cut')) {
          if (goalStr.contains('tăng') && goalStr.contains('giảm')) {
            navGoal = NutritionGoal.fatLoss;
            targetCal = math.max(1200, newTdee - 200);
          } else {
            navGoal = NutritionGoal.fatLoss;
            targetCal = math.max(1200, newTdee - 450);
          }
        } else if (goalStr.contains('muscle') || goalStr.contains('tăng') || goalStr.contains('bulk')) {
          navGoal = NutritionGoal.muscleGain;
          targetCal = math.max(1500, newTdee + 350);
        }
        final macroBreakdown = MacroBreakdown.fromCalories(targetCal, navGoal);
        profile['targetMacros'] = {
          'calories': targetCal,
          'protein': macroBreakdown.proteinGrams,
          'carbs': macroBreakdown.carbsGrams,
          'fat': macroBreakdown.fatGrams,
        };

        await ApiService.saveLocalProfile(profile);
        try {
          final res = await ApiService.saveProfile(
            sex: profile['sex'] ?? 'male',
            dateOfBirth: profile['dateOfBirth'] ?? '2000-01-01',
            heightCm: heightCm,
            weightKg: weight,
            activityLevel: profile['activityLevel'] ?? 'moderate',
            fitnessGoal: profile['fitnessGoal'] ?? 'maintenance',
            targetWeightKg: targetWeight,
            allergies: profile['allergies'] != null ? List<String>.from(profile['allergies']) : null,
            dietaryPreferences: profile['dietaryPreferences'] != null ? List<String>.from(profile['dietaryPreferences']) : null,
            targetMacros: profile['targetMacros'] != null ? Map<String, dynamic>.from(profile['targetMacros']) : null,
          );
          if (res['profile'] != null) {
            await ApiService.saveLocalProfile(Map<String, dynamic>.from(res['profile']));
          }
        } catch (_) {}
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Đã cập nhật chỉ số vóc dáng thành công!'),
          backgroundColor: Color(0xFF00E676),
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi: $e'), backgroundColor: AppColors.fire),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Widget _buildSaveButton() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: SizedBox(
        width: double.infinity,
        height: 52,
        child: ElevatedButton(
          onPressed: _isSaving ? null : _handleSave,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.darkNavy,
            foregroundColor: AppColors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: _isSaving
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Text(
                  'Lưu thay đổi',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
        ),
      ),
    );
  }
}
