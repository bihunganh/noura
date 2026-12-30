import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/supabase_config.dart';
import 'dev/workout_binding_sink_web.dart';
import 'dev/workout_runtime_binding.dart';
import 'features/profile/domain/nickname_validator.dart';

/// Separate, read-only D2 account-binding utility. Does not initialize the
/// product singleton, change its providers, or persist Supabase credentials.
void main() {
  const runId = String.fromEnvironment('NOURA_WORKOUT_RUN_ID');
  final config = SupabaseConfig.fromEnvironment();
  final valid =
      kDebugMode &&
      kIsWeb &&
      config.isValid &&
      config.normalizedUrl == WorkoutRuntimeBinding.projectUrl &&
      RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$').hasMatch(runId);
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      home: valid
          ? _BindingPage(config: config, runId: runId)
          : const Scaffold(
              body: Center(child: Text('D2 chưa có cấu hình DEV hợp lệ.')),
            ),
    ),
  );
}

class _BindingPage extends StatefulWidget {
  const _BindingPage({required this.config, required this.runId});
  final SupabaseConfig config;
  final String runId;

  @override
  State<_BindingPage> createState() => _BindingPageState();
}

class _BindingPageState extends State<_BindingPage> {
  final _emails = [TextEditingController(), TextEditingController()];
  final _passwords = [TextEditingController(), TextEditingController()];
  late final List<SupabaseClient> _clients;
  final List<String?> _owners = [null, null];
  final _messages = ['Chưa đăng nhập', 'Chưa đăng nhập'];
  final _busy = [false, false];
  bool _dedicated = false, _saving = false, _frozen = false;
  String _status = 'Chỉ đọc hồ sơ của tài khoản đăng nhập; chưa ghi Workout.';

  @override
  void initState() {
    super.initState();
    _clients = List.generate(
      2,
      (_) => SupabaseClient(
        widget.config.normalizedUrl,
        widget.config.normalizedPublishableKey,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      ),
    );
  }

  Future<String> _verifiedOwner(int slot) async {
    final client = _clients[slot];
    final user = (await client.auth.getUser()).user;
    if (user == null || client.auth.currentUser?.id != user.id) {
      throw StateError('Session unavailable.');
    }
    final profile = await client
        .from('profiles')
        .select('id,nickname,onboarding_completed_at')
        .eq('id', user.id)
        .single();
    if (profile['id'] != user.id ||
        profile['onboarding_completed_at'] == null ||
        profile['nickname'] is! String ||
        !NicknameValidator.isValid(profile['nickname'] as String)) {
      throw StateError('Complete the test profile through the normal app.');
    }
    return user.id;
  }

  Future<void> _signIn(int slot) async {
    if (!_dedicated || _busy[slot] || _saving || _frozen) return;
    setState(() {
      _busy[slot] = true;
      _owners[slot] = null;
      _messages[slot] = 'Đang xác minh với Supabase…';
    });
    try {
      await _clients[slot].auth.signInWithPassword(
        email: _emails[slot].text.trim(),
        password: _passwords[slot].text,
      );
      _passwords[slot].clear();
      final owner = await _verifiedOwner(slot);
      if (!mounted) return;
      setState(() {
        _owners[slot] = owner;
        _messages[slot] = 'Hồ sơ hợp lệ — UID: $owner';
      });
    } catch (_) {
      // Never display SDK errors that could include account/credential details.
      if (mounted) {
        setState(() {
          _messages[slot] =
              'Chưa xác minh được. Kiểm tra đăng nhập và hoàn tất hồ sơ test trong app NOURA.';
        });
      }
    } finally {
      _passwords[slot].clear();
      if (mounted) setState(() => _busy[slot] = false);
    }
  }

  Future<void> _confirm() async {
    if (_saving || _frozen || _busy.any((b) => b)) return;
    setState(() => _saving = true);
    try {
      final a = await _verifiedOwner(0), b = await _verifiedOwner(1);
      if (_owners[0] != a || _owners[1] != b) {
        throw StateError('Account changed.');
      }
      final binding = WorkoutRuntimeBinding(
        config: widget.config,
        runId: widget.runId,
        ownerA: a,
        ownerB: b,
        timezoneIana: 'Asia/Ho_Chi_Minh',
        testUseConfirmed: _dedicated,
      );
      await persistWorkoutBinding(binding);
      if (!mounted) return;
      setState(() {
        _frozen = true;
        _status =
            'Đã lưu binding A/B và múi giờ. Chưa chạy ghi D2; giữ trang này mở để tiếp tục.';
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _status =
              'Chưa lưu được binding. Cần hai UID khác nhau, hồ sơ đầy đủ và bộ thu bằng chứng đang chạy.';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    for (final controller in [..._emails, ..._passwords]) {
      controller.dispose();
    }
    for (final client in _clients) {
      client.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('NOURA · Gắn tài khoản test M2')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Text('noura-dev · wuhxwgbhioooibquvbrt'),
            const Text('Múi giờ test đã chọn: Asia/Ho_Chi_Minh'),
            const SizedBox(height: 12),
            const Text(
              'Chỉ đăng nhập hai tài khoản chủ dự án đã cho phép dùng cho lượt M2 này. Giữ nguyên dữ liệu cũ. Mật khẩu/token không gửi vào bộ thu bằng chứng.',
            ),
            CheckboxListTile(
              value: _dedicated,
              onChanged: _frozen || _saving || _busy.any((b) => b)
                  ? null
                  : (value) => setState(() => _dedicated = value ?? false),
              title: const Text(
                'Tôi cho phép dùng hai tài khoản này trong lượt test M2; giữ dữ liệu cũ',
              ),
            ),
            for (var slot = 0; slot < 2; slot++)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('M2-${slot == 0 ? 'A' : 'B'}'),
                      TextField(
                        controller: _emails[slot],
                        enabled: !_frozen && !_busy[slot] && !_saving,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(labelText: 'Email'),
                      ),
                      TextField(
                        controller: _passwords[slot],
                        enabled: !_frozen && !_busy[slot] && !_saving,
                        obscureText: true,
                        enableSuggestions: false,
                        autocorrect: false,
                        decoration: const InputDecoration(
                          labelText: 'Mật khẩu',
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed:
                            !_dedicated || _busy[slot] || _saving || _frozen
                            ? null
                            : () => _signIn(slot),
                        child: const Text('Đăng nhập và xác minh hồ sơ'),
                      ),
                      Text(_messages[slot]),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed:
                  !_dedicated ||
                      _owners.any((id) => id == null) ||
                      _owners[0] == _owners[1] ||
                      _busy.any((b) => b) ||
                      _saving ||
                      _frozen
                  ? null
                  : _confirm,
              child: const Text('Xác nhận binding M2-A / M2-B'),
            ),
            const SizedBox(height: 12),
            Text(_status),
          ],
        ),
      ),
    ),
  );
}
