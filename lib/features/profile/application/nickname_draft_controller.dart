import 'package:flutter_riverpod/flutter_riverpod.dart';

final nicknameDraftControllerProvider =
    NotifierProvider<NicknameDraftController, String>(
      NicknameDraftController.new,
    );

class NicknameDraftController extends Notifier<String> {
  @override
  String build() => '';

  void update(String value) => state = value;

  void reset() => state = '';
}
