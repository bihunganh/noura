import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'workout_workspace_controller_test.dart' as h;

void main() {
  test(
    'only a rename keeps unsent assistant input within the same binding',
    () async {
      final r = h.Rig();
      final w = r.workspace;
      addTearDown(w.dispose);
      await w.bindAuth(h.auth('A'), h.a);
      expect(await w.begin(h.draft()), isTrue);
      final initial = w.inputScope;
      for (final s in ['T', 'Ta', 'Tay']) {
        expect(w.setTitle(s), isTrue);
        expect(w.inputScope, same(initial));
      }
      expect(w.edit(h.draft()), isTrue);
      expect(w.inputScope, isNot(same(initial)));
      var scope = w.inputScope;
      for (final identity in [const WorkoutIdentity('A', 'new'), h.b, h.a]) {
        await w.bindAuth(h.auth(identity.ownerId), identity);
        expect(w.inputScope, isNot(same(scope)));
        expect(await w.begin(h.draft()), isTrue);
        expect(w.inputScope, isNot(same(scope)));
        scope = w.inputScope;
      }
      expect(r.gateway.writes, 0);
    },
  );
}
