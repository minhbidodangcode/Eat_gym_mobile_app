import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../main.dart'; // Để navigate tới MainScreen
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_motion.dart';
import 'forgot_password_screen.dart';
import 'onboarding_screen.dart';
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _isLoading = false;
  bool _rememberMe = true;

  @override
  void initState() {
    super.initState();
    _loadSavedCredentials();
    _checkAutoLogin();
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _loadSavedCredentials() async {
    try {
      final creds = await ApiService.getSavedCredentials();
      if (mounted) {
        setState(() {
          _rememberMe = (creds['rememberMe'] as bool?) ?? true;
          if (creds['email'] != null && creds['email'].toString().isNotEmpty) {
            _emailController.text = creds['email'].toString();
          }
          if (_rememberMe &&
              creds['password'] != null &&
              creds['password'].toString().isNotEmpty) {
            _passwordController.text = creds['password'].toString();
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _checkAutoLogin() async {
    final loggedIn = await ApiService.isLoggedIn();
    if (loggedIn && mounted) {
      Map<String, dynamic>? profile;
      try {
        profile = await ApiService.getProfile();
      } catch (_) {
        // Giữ trải nghiệm đăng nhập cũ nếu máy đang mất kết nối tạm thời.
        profile = {};
      }
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (context) =>
              profile == null ? const OnboardingScreen() : const MainScreen(),
        ),
      );
    }
  }

  Future<void> _login() async {
    HapticFeedback.selectionClick();
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (email.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng nhập đầy đủ email và mật khẩu.')),
      );
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      await ApiService.login(email, password, rememberMe: _rememberMe);
      if (mounted) {
        Map<String, dynamic>? profile;
        try {
          profile = await ApiService.getProfile();
        } catch (_) {
          profile = await ApiService.getLocalProfile();
        }
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (context) => (profile == null || profile.isEmpty)
                ? const OnboardingScreen()
                : const MainScreen(),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        final msg = ApiService.friendlyError(
          e,
          fallback: 'Đăng nhập thất bại. Vui lòng kiểm tra lại email hoặc mật khẩu.',
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _showServerSettingsDialog() async {
    final urlController = TextEditingController(text: ApiService.baseUrl);
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final scheme = theme.colorScheme;
        return AlertDialog(
          title: Row(
            children: [
              Icon(Icons.dns_outlined, color: scheme.primary),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Máy chủ Backend',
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
                  'Nhập IP mạng LAN hoặc tên miền Cloudflare / Ngrok để kết nối từ xa:',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: urlController,
                  decoration: const InputDecoration(
                    labelText: 'Server URL',
                    hintText:
                        'http://192.168.1.xx:3000 hoặc https://xxx.ngrok.app',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await ApiService.setBaseUrl('http://192.168.1.54:3000/api');
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Đã khôi phục địa chỉ mặc định: 192.168.1.54:3000',
                      ),
                    ),
                  );
                }
              },
              child: const Text('Mặc định'),
            ),
            ElevatedButton(
              onPressed: () async {
                final newUrl = urlController.text.trim();
                if (newUrl.isNotEmpty) {
                  await ApiService.setBaseUrl(newUrl);
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Đã lưu máy chủ: ${ApiService.baseUrl}'),
                      ),
                    );
                  }
                }
              },
              child: const Text('Lưu'),
            ),
          ],
        );
      },
    );
    urlController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xl,
              vertical: AppSpacing.md,
            ),
            child: AppEntrance(
              child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    AppTapFeedback(
                      onLongPress: _showServerSettingsDialog,
                      borderRadius: AppRadius.mdAll,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: scheme.primary,
                              borderRadius: AppRadius.mdAll,
                            ),
                            child: Icon(
                              Icons.bolt_rounded,
                              size: 22,
                              color: scheme.onPrimary,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Text(
                            'EATGYM',
                            style: theme.textTheme.labelMedium?.copyWith(
                              letterSpacing: 1.4,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.dns_outlined,
                        color: scheme.onSurfaceVariant,
                      ),
                      tooltip: 'Cài đặt kết nối máy chủ',
                      onPressed: _showServerSettingsDialog,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xxl),
                Text(
                  'Chào mừng\ntrở lại.',
                  style: theme.textTheme.displayMedium?.copyWith(
                    height: 1.12,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Đăng nhập để tiếp tục theo dõi dinh dưỡng và mục tiêu tập luyện của bạn.',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.xxl),

                // Email Input
                TextField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    prefixIcon: Icon(Icons.email_outlined),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                // Password Input
                TextField(
                  controller: _passwordController,
                  obscureText: _obscurePassword,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _isLoading ? null : _login(),
                  decoration: InputDecoration(
                    labelText: 'Mật khẩu',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      tooltip:
                          _obscurePassword ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                      ),
                      onPressed: () {
                        setState(() {
                          _obscurePassword = !_obscurePassword;
                        });
                      },
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),

                // Ghi nhớ tài khoản & Quên mật khẩu
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.xs,
                  children: [
                    InkWell(
                      onTap: () {
                        setState(() {
                          _rememberMe = !_rememberMe;
                        });
                      },
                      borderRadius: AppRadius.smAll,
                      child: Padding(
                        padding: const EdgeInsets.only(right: AppSpacing.xs),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Checkbox(
                              value: _rememberMe,
                              shape: const RoundedRectangleBorder(
                                borderRadius: AppRadius.xsAll,
                              ),
                              onChanged: (val) {
                                setState(() {
                                  _rememberMe = val ?? true;
                                });
                              },
                            ),
                            Text(
                              'Ghi nhớ tài khoản',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const ForgotPasswordScreen(),
                          ),
                        );
                      },
                      child: const Text('Quên mật khẩu?'),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),

                // Login Button
                ElevatedButton(
                  onPressed: _isLoading ? null : _login,
                  child: _isLoading
                      ? SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: scheme.onPrimary,
                          ),
                        )
                      : const Text('ĐĂNG NHẬP'),
                ),
                const SizedBox(height: AppSpacing.lg),

                // Register
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Chưa có tài khoản?',
                      style: theme.textTheme.bodyMedium,
                    ),
                    TextButton(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const RegisterScreen(),
                          ),
                        );
                      },
                      child: const Text('Đăng ký ngay'),
                    ),
                  ],
                ),
              ],
            ),
            ),
          ),
        ),
      ),
    );
  }
}
