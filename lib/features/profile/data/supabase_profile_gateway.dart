import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/safe_error_mapper.dart';
import '../domain/profile_gateway.dart';

class SupabaseProfileGateway implements ProfileGateway {
  SupabaseProfileGateway(this._client);

  final SupabaseClient _client;

  @override
  Future<String> updateNickname(String nickname) async {
    try {
      final result = await _client.rpc(
        'set_profile_nickname',
        params: {'p_nickname': nickname},
      );
      if (result is! String) {
        throw StateError('Nickname update returned an invalid response.');
      }
      return result;
    } catch (error) {
      throw SafeErrorMapper.persistence(error);
    }
  }
}
