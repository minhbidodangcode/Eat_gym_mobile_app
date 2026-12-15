import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

List<Map<String, dynamic>> _parseRecipesPayload(String body) {
  final data = json.decode(body);
  return List<Map<String, dynamic>>.from(data['recipes'] ?? []);
}

class ApiService {
  // Base URL ngrok công khai kết nối trực tiếp backend máy tính (dùng tốt cả Wi-Fi và 4G ngoài đường)
  static String _baseUrl = 'https://kindly-absolve-concur.ngrok-free.dev/api';

  static String get baseUrl => _baseUrl;

  static Future<void> initBaseUrl() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('custom_base_url');
    if (saved != null && saved.trim().isNotEmpty) {
      if (saved.contains('192.168.')) {
        _baseUrl = 'https://kindly-absolve-concur.ngrok-free.dev/api';
        await prefs.setString('custom_base_url', _baseUrl);
      } else {
        _baseUrl = _normalizeUrl(saved);
      }
    } else {
      _baseUrl = 'https://kindly-absolve-concur.ngrok-free.dev/api';
      await prefs.setString('custom_base_url', _baseUrl);
    }
  }

  static Future<void> setBaseUrl(String newUrl) async {
    final normalized = _normalizeUrl(newUrl);
    _baseUrl = normalized;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('custom_base_url', normalized);
  }

  static String _normalizeUrl(String input) {
    var url = input.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'http://$url';
    }
    url = url.replaceAll(RegExp(r'/+$'), '');
    if (!url.endsWith('/api')) {
      url = '$url/api';
    }
    return url;
  }

  static bool isTokenExpired(String? token) {
    if (token == null || token.isEmpty || token == 'dummy_token') return true;
    try {
      final parts = token.split('.');
      if (parts.length != 3) return true;
      final payload = parts[1];
      final normalized = base64Url.normalize(payload);
      final decoded = utf8.decode(base64Url.decode(normalized));
      final Map<String, dynamic> data = json.decode(decoded);
      if (data.containsKey('exp')) {
        final exp = (data['exp'] as num).toInt();
        final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        return now >= exp;
      }
      return false;
    } catch (_) {
      return true;
    }
  }

  static Future<String?> _getToken() async {
    final prefs = await SharedPreferences.getInstance();
    String? token = prefs.getString('auth_token');
    if (token == null) return null;

    if (isTokenExpired(token)) {
      final rememberMe = prefs.getBool('remember_me') ?? true;
      if (rememberMe) {
        final savedEmail = prefs.getString('saved_login_email') ?? prefs.getString('user_email');
        final savedPassword = prefs.getString('saved_login_password');
        if (savedEmail != null && savedEmail.isNotEmpty && savedPassword != null && savedPassword.isNotEmpty) {
          try {
            final res = await login(savedEmail, savedPassword, rememberMe: true);
            return res['accessToken'];
          } catch (_) {}
        }
      }
      return token; // Trả về fallback cho offline cache nếu không kết nối được server
    }
    return token;
  }

  static Future<Map<String, dynamic>?> getJwtPayload() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('auth_token');
    if (token == null || token.isEmpty || token == 'dummy_token') return null;
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final payload = parts[1];
      final normalized = base64Url.normalize(payload);
      final decoded = utf8.decode(base64Url.decode(normalized));
      return Map<String, dynamic>.from(json.decode(decoded));
    } catch (_) {
      return null;
    }
  }

  static Future<String?> getUserId() async {
    final token = await _getToken();
    if (token == null) return null;
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final payload = parts[1];
      final normalized = base64Url.normalize(payload);
      final decoded = utf8.decode(base64Url.decode(normalized));
      final Map<String, dynamic> data = json.decode(decoded);
      return data['sub']?.toString() ?? data['userId']?.toString() ?? data['id']?.toString();
    } catch (_) {
      return null;
    }
  }

  static Future<String?> getUserEmail() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString('user_email');
    if (cached != null && cached.isNotEmpty) return cached;
    final payload = await getJwtPayload();
    if (payload != null && payload['email'] != null) {
      final email = payload['email'].toString();
      await prefs.setString('user_email', email);
      return email;
    }
    return null;
  }

  /// Khóa định danh riêng cho từng tài khoản (ưu tiên userId từ JWT, fallback email)
  static Future<String> getAccountStorageSuffix() async {
    final uid = await getUserId();
    if (uid != null && uid.trim().isNotEmpty) {
      return uid.trim();
    }
    final email = await getUserEmail();
    if (email != null && email.trim().isNotEmpty) {
      return email.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_@.-]'), '_');
    }
    return 'guest';
  }

  static Map<String, String> _headers(String? token) {
    return {
      'Content-Type': 'application/json',
      'ngrok-skip-browser-warning': 'true',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  // ---------------------------------------------------------
  // AUTH & GHI NHỚ TÀI KHOẢN (REMEMBER ME)
  // ---------------------------------------------------------

  static Future<Map<String, dynamic>> login(String email, String password, {bool rememberMe = true}) async {
    final url = Uri.parse('$baseUrl/auth/login');
    final response = await http.post(
      url,
      headers: {
        'Content-Type': 'application/json',
        'ngrok-skip-browser-warning': 'true',
      },
      body: json.encode({'email': email, 'password': password}),
    );
    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('auth_token', data['accessToken']);
      await prefs.setString('user_email', email);
      await prefs.setBool('remember_me', rememberMe);

      if (rememberMe) {
        await prefs.setString('saved_login_email', email);
        await prefs.setString('saved_login_password', password);
      } else {
        await prefs.remove('saved_login_email');
        await prefs.remove('saved_login_password');
      }

      if (data['user'] != null) {
        final user = data['user'];
        if (user['email'] != null) await prefs.setString('user_email', user['email'].toString());
        if (user['fullName'] != null) await prefs.setString('user_full_name', user['fullName'].toString());
        if (user['role'] != null) await prefs.setString('user_role', user['role'].toString());
        await prefs.setString('user_data', json.encode(user));
      }
      return data;
    } else {
      throw Exception(
      parseApiError(
        response.body,
        statusCode: response.statusCode,
        fallback: 'Đăng nhập thất bại. Vui lòng kiểm tra lại email hoặc mật khẩu.',
      ),
    );
    }
  }

  static Future<Map<String, dynamic>> getSavedCredentials() async {
    final prefs = await SharedPreferences.getInstance();
    final bool rememberMe = prefs.getBool('remember_me') ?? true;
    final String email = prefs.getString('saved_login_email') ?? prefs.getString('user_email') ?? '';
    final String password = rememberMe ? (prefs.getString('saved_login_password') ?? '') : '';
    return {
      'rememberMe': rememberMe,
      'email': email,
      'password': password,
    };
  }

  static Future<bool> isLoggedIn() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('auth_token');
    final bool rememberMe = prefs.getBool('remember_me') ?? true;

    // 1. Nếu token còn hạn hợp lệ, tiếp tục phiên
    if (token != null && token.isNotEmpty && token != 'dummy_token') {
      if (!isTokenExpired(token)) {
        return true;
      }
    }

    // 2. Nếu token hết hạn hoặc chưa có, nhưng người dùng bật "Nhớ tài khoản"
    if (rememberMe) {
      final savedEmail = prefs.getString('saved_login_email') ?? prefs.getString('user_email');
      final savedPassword = prefs.getString('saved_login_password');
      if (savedEmail != null && savedEmail.isNotEmpty && savedPassword != null && savedPassword.isNotEmpty) {
        try {
          final res = await login(savedEmail, savedPassword, rememberMe: true);
          if (res['accessToken'] != null) {
            return true;
          }
        } catch (_) {
          // Khi ngoại tuyến hoặc server chưa khởi động, vẫn giữ phiên làm việc
          if (token != null && token.isNotEmpty && token != 'dummy_token') {
            return true;
          }
          if (prefs.getString('user_profile') != null || prefs.getString('user_data') != null) {
            return true;
          }
        }
      }
    }

    // 3. Nếu không chọn nhớ tài khoản và token hết hạn thì đăng xuất
    if (!rememberMe) {
      await logout();
    }
    return false;
  }

  static Future<Map<String, dynamic>?> getUserInfo() async {
    final prefs = await SharedPreferences.getInstance();
    final token = await _getToken();
    if (token != null) {
      try {
        final response = await http.get(
          Uri.parse('$baseUrl/auth/me'),
          headers: _headers(token),
        ).timeout(const Duration(seconds: 4));
        if (response.statusCode == 200) {
          final user = Map<String, dynamic>.from(json.decode(response.body)['user']);
          await prefs.setString('user_data', json.encode(user));
          if (user['email'] != null) await prefs.setString('user_email', user['email'].toString());
          if (user['fullName'] != null) await prefs.setString('user_full_name', user['fullName'].toString());
          if (user['role'] != null) await prefs.setString('user_role', user['role'].toString());
          return user;
        }
      } catch (_) {}
    }

    // Fallback 1: cached user_data
    final cachedUserData = prefs.getString('user_data');
    if (cachedUserData != null && cachedUserData.isNotEmpty) {
      try {
        return Map<String, dynamic>.from(json.decode(cachedUserData));
      } catch (_) {}
    }

    // Fallback 2: JWT payload (contains email, role, sub)
    final jwt = await getJwtPayload();
    if (jwt != null) {
      final email = jwt['email']?.toString() ?? prefs.getString('user_email');
      final role = jwt['role']?.toString() ?? prefs.getString('user_role') ?? 'ATHLETE';
      final fullName = prefs.getString('user_full_name');
      return {
        'id': jwt['sub']?.toString(),
        'email': email,
        'fullName': fullName ?? (email != null && email.contains('@') ? email.split('@')[0] : 'Vận động viên'),
        'role': role,
      };
    }

    // Fallback 3: user_email in prefs
    final savedEmail = prefs.getString('user_email');
    if (savedEmail != null && savedEmail.isNotEmpty) {
      return {
        'email': savedEmail,
        'fullName': prefs.getString('user_full_name') ?? savedEmail.split('@')[0],
        'role': prefs.getString('user_role') ?? 'ATHLETE',
      };
    }

    return null;
  }

  static Future<Map<String, dynamic>> changePassword(String oldPassword, String newPassword) async {
    final token = await _getToken();
    final response = await http.post(
      Uri.parse('$baseUrl/auth/change-password'),
      headers: _headers(token),
      body: json.encode({'oldPassword': oldPassword, 'newPassword': newPassword}),
    );
    final data = json.decode(response.body);
    if (response.statusCode == 200) {
      return data;
    } else {
      throw Exception(
        parseApiError(
          response.body,
          statusCode: response.statusCode,
          fallback: 'Đổi mật khẩu thất bại. Vui lòng thử lại.',
        ),
      );
    }
  }

  static Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = await getUserId();
    if (userId != null) {
      await prefs.remove('smart_fridge_items_$userId');
    }
    await prefs.remove('eatgym_smart_fridge_items_v4');
    await prefs.remove('auth_token');
    await prefs.remove('user_profile');
    await prefs.remove('user_full_name');
    await prefs.remove('user_role');
    await prefs.remove('user_data');

    final rememberMe = prefs.getBool('remember_me') ?? true;
    if (!rememberMe) {
      await prefs.remove('saved_login_email');
      await prefs.remove('saved_login_password');
      await prefs.remove('user_email');
      await prefs.remove('remember_me');
    } else {
      // Khi chủ động đăng xuất, xóa mật khẩu tự động đăng nhập nhưng giữ lại email để người dùng không phải gõ lại
      await prefs.remove('saved_login_password');
    }
  }

  // ---------------------------------------------------------
  // HỒ SƠ KHỞI TẠO (ONBOARDING PROFILE)
  // ---------------------------------------------------------

  static Future<void> saveLocalProfile(Map<String, dynamic> profile) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('user_profile', json.encode(profile));
  }

  static Future<Map<String, dynamic>?> getLocalProfile() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString('user_profile');
    if (cached != null && cached.isNotEmpty) {
      try {
        return Map<String, dynamic>.from(json.decode(cached));
      } catch (_) {}
    }
    return null;
  }

  /// Trả về `null` khi tài khoản chưa tạo hồ sơ lần đầu.
  static Future<Map<String, dynamic>?> getProfile() async {
    final token = await _getToken();
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/profile'),
        headers: _headers(token),
      );
      if (response.statusCode == 200) {
        final profile = Map<String, dynamic>.from(json.decode(response.body)['profile']);
        await saveLocalProfile(profile);
        return profile;
      }
      if (response.statusCode == 404) {
        return await getLocalProfile();
      }
    } catch (_) {
      return await getLocalProfile();
    }
    return await getLocalProfile();
  }

  static String parseApiError(
    String responseBody, {
    int? statusCode,
    String fallback = 'Đã xảy ra lỗi. Vui lòng thử lại sau.',
  }) {
    String code = '';
    String msg = '';

    try {
      final decoded = json.decode(responseBody);
      if (decoded is Map) {
        if (decoded['error'] is Map) {
          final err = decoded['error'] as Map;
          code = (err['code'] ?? '').toString().toUpperCase();
          msg = (err['message'] ?? '').toString();
        } else {
          code = (decoded['code'] ?? '').toString().toUpperCase();
          msg = (decoded['message'] ?? decoded['error'] ?? '').toString();
        }
      }
    } catch (_) {
      msg = responseBody;
    }

    final lower = '$code $msg'.toLowerCase();

    if (code == 'INVALID_CREDENTIALS' ||
        lower.contains('invalid email or password') ||
        lower.contains('invalid credentials') ||
        lower.contains('wrong password') ||
        lower.contains('incorrect password')) {
      return 'Email hoặc mật khẩu không chính xác.';
    }
    if (code == 'EMAIL_EXISTS' ||
        code == 'USER_EXISTS' ||
        lower.contains('already exists') ||
        lower.contains('already registered') ||
        lower.contains('email is already') ||
        statusCode == 409) {
      return 'Email này đã được đăng ký. Vui lòng sử dụng email khác.';
    }
    if (code == 'USER_NOT_FOUND' ||
        lower.contains('user not found') ||
        lower.contains('email not found') ||
        lower.contains('account not found')) {
      return 'Không tìm thấy tài khoản tương ứng với email này.';
    }
    if (code == 'UNAUTHORIZED' ||
        lower.contains('unauthorized') ||
        lower.contains('jwt expired') ||
        lower.contains('invalid token') ||
        statusCode == 401) {
      return 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
    }
    if (statusCode == 403 || lower.contains('forbidden')) {
      return 'Bạn không có quyền thực hiện thao tác này.';
    }
    if (lower.contains('dateofbirth must use yyyy-mm-dd')) {
      return 'Ngày sinh phải đúng định dạng YYYY-MM-DD.';
    }
    if (lower.contains('between 13 and 120')) {
      return 'Độ tuổi phải từ 13 đến 120 tuổi.';
    }
    if (lower.contains('sex must be either')) {
      return 'Giới tính không hợp lệ.';
    }
    if (lower.contains('heightcm')) {
      return 'Chiều cao không hợp lệ (50 – 300 cm).';
    }
    if (lower.contains('weightkg')) {
      return 'Cân nặng không hợp lệ (10 – 500 kg).';
    }
    if (lower.contains('activitylevel')) {
      return 'Mức độ vận động không hợp lệ.';
    }
    if (lower.contains('password') && lower.contains('6')) {
      return 'Mật khẩu phải có ít nhất 6 ký tự.';
    }
    if (lower.contains('invalid email')) {
      return 'Địa chỉ email không hợp lệ.';
    }
    if (statusCode != null && statusCode >= 500) {
      return 'Máy chủ đang bận. Vui lòng thử lại sau ít phút.';
    }

    final trimmed = msg.trim();
    final looksTechnical = trimmed.isEmpty ||
        trimmed.startsWith('{') ||
        trimmed.startsWith('[') ||
        trimmed.startsWith('<') ||
        trimmed.contains('Exception:') ||
        trimmed.contains('Failed to ') ||
        trimmed.contains('SocketException') ||
        trimmed.contains('ClientException') ||
        trimmed.contains('HttpException');
    if (!looksTechnical &&
        RegExp(
          r'[àáảãạăằắẳẵặâầấẩẫậèéẻẽẹêềếểễệìíỉĩịòóỏõọôồốổỗộơờớởỡợùúủũụưừứửữựỳýỷỹỵđ]',
          caseSensitive: false,
        ).hasMatch(trimmed)) {
      return trimmed;
    }

    return fallback;
  }

  /// Chuyển mọi Exception thành thông báo tiếng Việt tự nhiên, không lộ code kỹ thuật
  static String friendlyError(
    Object error, {
    String fallback = 'Đã xảy ra lỗi. Vui lòng thử lại sau.',
  }) {
    final raw = error.toString().replaceFirst('Exception: ', '').trim();
    final lower = raw.toLowerCase();

    if (lower.contains('socketexception') ||
        lower.contains('clientexception') ||
        lower.contains('connection refused') ||
        lower.contains('connection reset') ||
        lower.contains('failed host lookup') ||
        lower.contains('network is unreachable') ||
        lower.contains('handshakeexception')) {
      return 'Không thể kết nối tới máy chủ. Vui lòng kiểm tra Wi-Fi hoặc mạng di động.';
    }
    if (lower.contains('timeoutexception') || lower.contains('timed out')) {
      return 'Kết nối tới máy chủ quá lâu. Vui lòng thử lại.';
    }

    final jsonStart = raw.indexOf('{');
    if (jsonStart >= 0) {
      return parseApiError(raw.substring(jsonStart), fallback: fallback);
    }

    return parseApiError(raw, fallback: fallback);
  }

  static Future<Map<String, dynamic>> saveProfile({
    required String sex,
    required String dateOfBirth,
    required double heightCm,
    required double weightKg,
    required String activityLevel,
    required String fitnessGoal,
    double? targetWeightKg,
    List<String>? allergies,
    List<String>? dietaryPreferences,
    List<String>? medicalHistory,
    List<String>? favoriteFoods,
    bool? isVegan,
    List<String>? dietLifestyle,
    String? cookingFrequency,
    String? groceryFrequency,
    bool? onlineShoppingWhenNeeded,
    List<String>? linkedShoppingApps,
    bool? mealPrepEnabled,
    String? creatorName,
    String? creatorHandle,
    String? creatorBio,
    List<String>? cookingSpecialties,
    bool? kitchenSyncEnabled,
    bool? isFoodBlogPrivate,
    String? avatarUrl,
    bool? onboardingCompleted,
    Map<String, dynamic>? targetMacros,
  }) async {
    final token = await _getToken();
    final payload = <String, dynamic>{
      'sex': sex,
      'dateOfBirth': dateOfBirth,
      'heightCm': heightCm,
      'weightKg': weightKg,
      'activityLevel': activityLevel,
      'fitnessGoal': fitnessGoal,
      if (targetWeightKg != null) 'targetWeightKg': targetWeightKg,
      if (allergies != null) 'allergies': allergies,
      if (dietaryPreferences != null) 'dietaryPreferences': dietaryPreferences,
      if (medicalHistory != null) 'medicalHistory': medicalHistory,
      if (favoriteFoods != null) 'favoriteFoods': favoriteFoods,
      if (isVegan != null) 'isVegan': isVegan,
      if (dietLifestyle != null) 'dietLifestyle': dietLifestyle,
      if (cookingFrequency != null) 'cookingFrequency': cookingFrequency,
      if (groceryFrequency != null) 'groceryFrequency': groceryFrequency,
      if (onlineShoppingWhenNeeded != null) 'onlineShoppingWhenNeeded': onlineShoppingWhenNeeded,
      if (linkedShoppingApps != null) 'linkedShoppingApps': linkedShoppingApps,
      if (mealPrepEnabled != null) 'mealPrepEnabled': mealPrepEnabled,
      if (creatorName != null) 'creatorName': creatorName,
      if (creatorHandle != null) 'creatorHandle': creatorHandle,
      if (creatorBio != null) 'creatorBio': creatorBio,
      if (cookingSpecialties != null) 'cookingSpecialties': cookingSpecialties,
      if (kitchenSyncEnabled != null) 'kitchenSyncEnabled': kitchenSyncEnabled,
      if (isFoodBlogPrivate != null) 'isFoodBlogPrivate': isFoodBlogPrivate,
      if (avatarUrl != null) 'avatarUrl': avatarUrl,
      if (onboardingCompleted != null) 'onboardingCompleted': onboardingCompleted,
      if (targetMacros != null) 'targetMacros': targetMacros,
    };
    final response = await http.put(
      Uri.parse('$baseUrl/profile'),
      headers: _headers(token),
      body: json.encode(payload),
    );
    if (response.statusCode == 200) {
      final res = Map<String, dynamic>.from(json.decode(response.body));
      if (res['profile'] != null) {
        await saveLocalProfile(Map<String, dynamic>.from(res['profile']));
      }
      return res;
    }
    throw Exception(parseApiError(response.body));
  }

  static Future<void> saveOnboardingPreferences({
    required Iterable<String> allergies,
    required Iterable<String> preferences,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('food_allergies', allergies.toList());
    await prefs.setStringList('food_preferences', preferences.toList());
  }

  static Future<Map<String, dynamic>> register(String fullName, String email, String password) async {
    final url = Uri.parse('$baseUrl/auth/register');
    final response = await http.post(
      url,
      headers: {
        'Content-Type': 'application/json',
        'ngrok-skip-browser-warning': 'true',
      },
      body: json.encode({'fullName': fullName, 'email': email, 'password': password}),
    );
    if (response.statusCode == 201 || response.statusCode == 200) {
      final data = json.decode(response.body);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('auth_token', data['accessToken']);
      await prefs.setString('user_email', email);
      await prefs.setString('user_full_name', fullName);
      if (data['user'] != null) {
        await prefs.setString('user_data', json.encode(data['user']));
      }
      return data;
    } else {
      throw Exception(
      parseApiError(
        response.body,
        statusCode: response.statusCode,
        fallback: 'Đăng ký thất bại. Vui lòng kiểm tra lại thông tin.',
      ),
    );
    }
  }

  static Future<Map<String, dynamic>> resetPassword(String email, String newPassword) async {
    final url = Uri.parse('$baseUrl/auth/reset-password');
    final response = await http.post(
      url,
      headers: {
        'Content-Type': 'application/json',
        'ngrok-skip-browser-warning': 'true',
      },
      body: json.encode({'email': email, 'newPassword': newPassword}),
    );
    if (response.statusCode == 200) {
      return json.decode(response.body);
    } else {
      throw Exception(parseApiError(response.body));
    }
  }

  // ---------------------------------------------------------
  // CHỈ SỐ VÓC DÁNG (BODY STATS & HISTORY)
  // ---------------------------------------------------------

  static Future<List<Map<String, dynamic>>> getBodyStatsHistory() async {
    final token = await _getToken();
    final url = Uri.parse('$baseUrl/profile/stats');
    final response = await http.get(url, headers: _headers(token));
    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      if (data is Map && data['history'] is List) {
        return List<Map<String, dynamic>>.from(data['history']);
      }
      return [];
    }
    return [];
  }

  static Future<Map<String, dynamic>> addBodyStat({
    required String measuredOn,
    required double weightKg,
    double? heightCm,
    double? bodyFatPercent,
  }) async {
    final token = await _getToken();
    final url = Uri.parse('$baseUrl/profile/stats');
    final response = await http.post(
      url,
      headers: _headers(token),
      body: json.encode({
        'measuredOn': measuredOn,
        'weightKg': weightKg,
        if (heightCm != null) 'heightCm': heightCm,
        if (bodyFatPercent != null) 'bodyFatPercent': bodyFatPercent,
      }),
    );
    if (response.statusCode == 201 || response.statusCode == 200) {
      return json.decode(response.body);
    }
    throw Exception(parseApiError(response.body));
  }

  // ---------------------------------------------------------
  // KHO NGUYÊN LIỆU (INVENTORY)
  // ---------------------------------------------------------

  static Future<Map<String, dynamic>> getInventory({String? category, String? query, String? sort}) async {
    final token = await _getToken();
    
    var url = Uri.parse('$baseUrl/inventory');
    var queryParams = <String, String>{};
    if (category != null) queryParams['category'] = category;
    if (query != null) queryParams['q'] = query;
    if (sort != null) queryParams['sort'] = sort;
    
    if (queryParams.isNotEmpty) {
      url = url.replace(queryParameters: queryParams);
    }

    final response = await http.get(url, headers: _headers(token));
    if (response.statusCode == 200) {
      return json.decode(response.body);
    } else {
      throw Exception('Failed to load inventory: ${response.body}');
    }
  }

  static Future<Map<String, dynamic>> addInventoryBatch(List<Map<String, dynamic>> items) async {
    final token = await _getToken();
    final url = Uri.parse('$baseUrl/inventory');
    
    final response = await http.post(
      url,
      headers: _headers(token),
      body: json.encode({'items': items}),
    );
    
    if (response.statusCode == 200 || response.statusCode == 201) {
      return json.decode(response.body);
    } else {
      throw Exception('Failed to add inventory batch: ${response.body}');
    }
  }

  static Future<Map<String, dynamic>> consumeInventoryItem(String id, double amount, bool deleteIfDepleted) async {
    final token = await _getToken();
    final url = Uri.parse('$baseUrl/inventory/$id/consume');
    
    final response = await http.post(
      url,
      headers: _headers(token),
      body: json.encode({
        'amount': amount,
        'deleteIfDepleted': deleteIfDepleted,
      }),
    );

    if (response.statusCode == 200) {
      return json.decode(response.body);
    } else {
      throw Exception('Failed to consume inventory: ${response.body}');
    }
  }

  static Future<void> deleteInventoryItem(String id) async {
    final token = await _getToken();
    final url = Uri.parse('$baseUrl/inventory/$id');
    try {
      await http.delete(url, headers: _headers(token));
    } catch (_) {}
  }

  static Future<void> clearInventory() async {
    final token = await _getToken();
    final url = Uri.parse('$baseUrl/inventory');
    try {
      await http.delete(url, headers: _headers(token));
    } catch (_) {}
  }

  // ---------------------------------------------------------
  // NHẬT KÝ (NUTRITION LOGS)
  // ---------------------------------------------------------

  static Future<Map<String, dynamic>> getNutritionSummary({String? from, String? to}) async {
    final token = await _getToken();
    var url = Uri.parse('$baseUrl/nutrition-logs/summary');
    var queryParams = <String, String>{};
    if (from != null) queryParams['from'] = from;
    if (to != null) queryParams['to'] = to;
    
    if (queryParams.isNotEmpty) {
      url = url.replace(queryParameters: queryParams);
    }

    final response = await http.get(url, headers: _headers(token));
    if (response.statusCode == 200) {
      return json.decode(response.body);
    } else {
      throw Exception('Failed to load nutrition summary: ${response.body}');
    }
  }

  static Future<Map<String, dynamic>> getNutritionLogs(String date) async {
    final token = await _getToken();
    final url = Uri.parse('$baseUrl/nutrition-logs?date=$date');
    
    final response = await http.get(url, headers: _headers(token));
    if (response.statusCode == 200) {
      return json.decode(response.body);
    } else {
      throw Exception('Failed to load nutrition logs: ${response.body}');
    }
  }

  static Future<Map<String, dynamic>> addNutritionLog(Map<String, dynamic> logData) async {
    final token = await _getToken();
    final url = Uri.parse('$baseUrl/nutrition-logs');
    
    final response = await http.post(
      url,
      headers: _headers(token),
      body: json.encode(logData),
    );

    if (response.statusCode == 201) {
      return json.decode(response.body);
    } else {
      throw Exception('Failed to add nutrition log: ${response.body}');
    }
  }

  // ---------------------------------------------------------
  // MÓN ĂN & NGUYÊN LIỆU (RECIPES & INGREDIENTS)
  // ---------------------------------------------------------

  static Future<List<Map<String, dynamic>>> getIngredients({String? category, String? query}) async {
    final token = await _getToken();
    var url = Uri.parse('$baseUrl/ingredients');
    var queryParams = <String, String>{};
    if (category != null && category.isNotEmpty) queryParams['category'] = category;
    if (query != null && query.isNotEmpty) queryParams['q'] = query;
    if (queryParams.isNotEmpty) url = url.replace(queryParameters: queryParams);

    try {
      final response = await http.get(url, headers: _headers(token));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return List<Map<String, dynamic>>.from(data['ingredients'] ?? []);
      }
    } catch (_) {}
    return [];
  }

  static List<Map<String, dynamic>>? _cachedRecipes;
  static DateTime? _cachedRecipesAt;
  static Future<List<Map<String, dynamic>>>? _inFlightRecipes;

  static Future<List<Map<String, dynamic>>> getRecipes({String? search, String? tag, int? limit = 3000}) async {
    final isUnfilteredDefault = (search == null || search.isEmpty) &&
        (tag == null || tag.isEmpty || tag == 'Tất cả') &&
        (limit == null || limit >= 2500);

    if (isUnfilteredDefault &&
        _cachedRecipes != null &&
        _cachedRecipesAt != null &&
        DateTime.now().difference(_cachedRecipesAt!).inMinutes < 10) {
      return _cachedRecipes!;
    }

    if (isUnfilteredDefault && _inFlightRecipes != null) {
      return _inFlightRecipes!;
    }

    Future<List<Map<String, dynamic>>> fetch() async {
      final token = await _getToken();
      var url = Uri.parse('$baseUrl/recipes');
      var queryParams = <String, String>{};
      if (search != null && search.isNotEmpty) queryParams['q'] = search;
      if (tag != null && tag.isNotEmpty && tag != 'Tất cả') queryParams['tag'] = tag;
      if (limit != null) queryParams['limit'] = limit.toString();
      if (queryParams.isNotEmpty) url = url.replace(queryParameters: queryParams);

      try {
        final response = await http.get(url, headers: _headers(token));
        if (response.statusCode == 200) {
          final parsed = await compute(_parseRecipesPayload, response.body);
          if (isUnfilteredDefault && parsed.isNotEmpty) {
            _cachedRecipes = parsed;
            _cachedRecipesAt = DateTime.now();
          }
          return parsed;
        }
      } catch (_) {}
      return [];
    }

    if (isUnfilteredDefault) {
      final fut = fetch();
      _inFlightRecipes = fut;
      try {
        return await fut;
      } finally {
        _inFlightRecipes = null;
      }
    }
    return fetch();
  }

  static Future<List<Map<String, dynamic>>> suggestRecipes(List<String> ingredients, {int? maxTime}) async {
    final token = await _getToken();
    final url = Uri.parse('$baseUrl/recipes/suggest');
    try {
      final response = await http.post(
        url,
        headers: _headers(token),
        body: json.encode({
          'ingredients': ingredients,
          if (maxTime != null) 'maxTime': maxTime,
        }),
      );
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return List<Map<String, dynamic>>.from(data['recipes'] ?? []);
      }
    } catch (_) {}
    return [];
  }

  static Future<List<Map<String, dynamic>>> getCommunityPosts() async {
    final token = await _getToken();
    final url = Uri.parse('$baseUrl/community-posts');
    try {
      final response = await http.get(url, headers: _headers(token));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return List<Map<String, dynamic>>.from(data['posts'] ?? []);
      }
    } catch (_) {}
    return [];
  }

  static Future<bool> saveCommunityPost(Map<String, dynamic> post) async {
    final token = await _getToken();
    final url = Uri.parse('$baseUrl/community-posts');
    try {
      final response = await http.post(
        url,
        headers: _headers(token),
        body: json.encode(post),
      );
      return response.statusCode == 200 || response.statusCode == 201;
    } catch (_) {}
    return false;
  }

  static Future<bool> deleteCommunityPost(String id) async {
    final token = await _getToken();
    final url = Uri.parse('$baseUrl/community-posts/$id');
    try {
      final response = await http.delete(url, headers: _headers(token));
      return response.statusCode == 200;
    } catch (_) {}
    return false;
  }

  static Future<List<Map<String, dynamic>>> searchUsers(String query) async {
    final token = await _getToken();
    final url = Uri.parse('$baseUrl/users/search').replace(queryParameters: {
      if (query.trim().isNotEmpty) 'q': query.trim(),
    });
    try {
      final response = await http.get(url, headers: _headers(token));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return List<Map<String, dynamic>>.from(data['users'] ?? []);
      }
    } catch (_) {}
    return [];
  }

  // ---------------------------------------------------------
  // GAMIFICATION & STREAK (ACHIEVEMENTS)
  // ---------------------------------------------------------

  static Future<Map<String, dynamic>> getStreak() async {
    final token = await _getToken();
    final url = Uri.parse('$baseUrl/achievements/streak');
    final response = await http.get(url, headers: _headers(token));
    if (response.statusCode == 200) {
      return json.decode(response.body);
    } else {
      throw Exception('Failed to get streak: ${response.body}');
    }
  }

  static Future<List<Map<String, dynamic>>> getBadges() async {
    final token = await _getToken();
    final url = Uri.parse('$baseUrl/achievements/badges');
    final response = await http.get(url, headers: _headers(token));
    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      return List<Map<String, dynamic>>.from(data['badges'] ?? []);
    } else {
      throw Exception('Failed to get badges: ${response.body}');
    }
  }

  static Future<Map<String, dynamic>> recordCookingDay({
    required String cookedOn,
    String? note,
    String? mealPrepBatchId,
  }) async {
    final token = await _getToken();
    final url = Uri.parse('$baseUrl/achievements/cooking-days');
    final response = await http.post(
      url,
      headers: _headers(token),
      body: json.encode({
        'cookedOn': cookedOn,
        if (note != null) 'note': note,
        if (mealPrepBatchId != null) 'mealPrepBatchId': mealPrepBatchId,
      }),
    );
    if (response.statusCode == 200 || response.statusCode == 201) {
      return json.decode(response.body);
    } else {
      throw Exception('Failed to record cooking day (${response.statusCode}): ${response.body}');
    }
  }

  // ---------------------------------------------------------
  // DAILY HEALTH & SMARTWATCH METRICS
  // ---------------------------------------------------------

  static Future<Map<String, dynamic>> saveDailyHealthMetrics({
    String? logDate,
    required int steps,
    required double caloriesBurned,
    int? heartRateAvg,
    int? activeMinutes,
    String source = 'Nothing X',
  }) async {
    final token = await _getToken();
    final url = Uri.parse('$baseUrl/health/daily');
    final response = await http.post(
      url,
      headers: _headers(token),
      body: json.encode({
        if (logDate != null) 'logDate': logDate,
        'steps': steps,
        'caloriesBurned': caloriesBurned,
        if (heartRateAvg != null) 'heartRateAvg': heartRateAvg,
        if (activeMinutes != null) 'activeMinutes': activeMinutes,
        'source': source,
      }),
    );
    if (response.statusCode == 200 || response.statusCode == 201) {
      return json.decode(utf8.decode(response.bodyBytes));
    } else {
      throw Exception('Lỗi lưu chỉ số sức khỏe: ${response.body}');
    }
  }

  static Future<List<dynamic>> getDailyHealthMetrics({
    String? startDate,
    String? endDate,
    int limit = 30,
  }) async {
    final token = await _getToken();
    String query = '?limit=$limit';
    if (startDate != null) query += '&startDate=$startDate';
    if (endDate != null) query += '&endDate=$endDate';

    final url = Uri.parse('$baseUrl/health/daily$query');
    final response = await http.get(url, headers: _headers(token));
    if (response.statusCode == 200) {
      final data = json.decode(utf8.decode(response.bodyBytes));
      return data['metrics'] as List<dynamic>? ?? [];
    } else {
      throw Exception('Lỗi tải lịch sử sức khỏe: ${response.body}');
    }
  }
}

