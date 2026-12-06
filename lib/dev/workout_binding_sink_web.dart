import 'dart:convert';
import 'dart:js_interop';

import 'workout_runtime_binding.dart';

@JS('fetch')
external JSPromise<JSObject> _fetch(JSString input, JSObject options);

extension type _BindingResponse(JSObject _) implements JSObject {
  external int get status;
  external JSPromise<JSString> text();
}

/// Sends only the noncredential account/run scope to the local evidence sink.
/// Supabase clients and their bearer/refresh credentials never reach this sink.
Future<void> persistWorkoutBinding(WorkoutRuntimeBinding binding) async {
  final response = _BindingResponse(
    await _fetch(
      'http://127.0.0.1:8895/binding'.toJS,
      {
            'method': 'POST',
            'headers': {'Content-Type': 'application/json'},
            'body': jsonEncode(binding.toJson()),
          }.jsify()
          as JSObject,
    ).toDart,
  );
  if (response.status != 200 && response.status != 201) {
    throw StateError('Local binding could not be confirmed.');
  }
  final value = jsonDecode((await response.text().toDart).toDart);
  if (value is! Map ||
      value['run_id'] != binding.runId ||
      value['target_project'] != WorkoutRuntimeBinding.projectId) {
    throw StateError('Local binding response mismatch.');
  }
}
