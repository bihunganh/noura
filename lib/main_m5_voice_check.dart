import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'features/assistant/presentation/voice_food_input.dart';

/// Isolated, offline hardware check. No Supabase bootstrap or diary access.
void main() {
  if (!kDebugMode || !const bool.fromEnvironment('NOURA_M5_STT_CHECK')) {
    throw StateError('Requires the isolated speech check target.');
  }
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xff00695c)),
      home: Scaffold(
        appBar: AppBar(title: const Text('NOURA · Kiểm tra giọng nói')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: const [
              Text(
                'Kiểm tra tiếng Việt trên máy',
                style: TextStyle(fontSize: 23, fontWeight: FontWeight.w600),
              ),
              SizedBox(height: 12),
              Text(
                'Chỉ dùng câu thử. Không đăng nhập, không gửi dữ liệu và không ghi nhật ký.',
              ),
              SizedBox(height: 18),
              Text(
                'Ví dụ “Thêm 150 gram cơm gạo trắng nấu chín vào bữa trưa hôm nay”.',
              ),
              SizedBox(height: 24),
              VoiceFoodInput.checkOnly(),
            ],
          ),
        ),
      ),
    ),
  );
}
