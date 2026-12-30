import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import '../../runtime/support/progress_sr2_journal_v01.dart';

void main() {
  late Directory temp;
  const owners = {'A': 'synthetic-A', 'B': 'synthetic-B'},
      namespace = {'rows': 34};
  Sr2SyntheticAdminProof proof() =>
      Sr2SyntheticAdminProof(namespace: namespace, owners: owners);
  Sr2SdkJournal create() => Sr2SdkJournal.create(
    temp,
    Uri.parse('http://127.0.0.1:1'),
    namespace,
    owners,
  );
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('noura-sr2-sdk-');
  });
  tearDown(() async {
    final path = temp.resolveSymbolicLinksSync();
    expect(
      FileSystemEntity.parentOf(path),
      Directory.systemTemp.resolveSymbolicLinksSync(),
    );
    expect(
      path.split(Platform.pathSeparator).last.startsWith('noura-sr2-sdk-'),
      isTrue,
    );
    await Directory(path).delete(recursive: true);
  });
  test('full22slot synthetic admin/SDK journal durable records', () {
    final j = create();
    j.preflight(proof());
    for (var i = 1; i <= 18; i++) {
      final id = Sr2SdkJournal.sdkId(i);
      j.reserve(id, cleanup: i >= 17);
      j.dispatch(id);
      j.response(id, i >= 17 ? 204 : 200);
      j.verified(id);
    }
    expect(j.postflight(proof()), isTrue);
    expect(j.summary['completed'], isTrue);
    expect((j.summary['states'] as Map).length, 22);
    final files = j.root.listSync().whereType<File>().toList();
    expect(files.length, 77);
    expect(
      files.map((p) => p.readAsStringSync()).join().contains('password'),
      isFalse,
    );
  });
  test('old claim is never reopened, even before any request', () {
    create();
    expect(create, throwsA(isA<Sr2JournalFailure>()));
  });
  test('remote target rejected before creating a claim', () {
    expect(
      () => Sr2SdkJournal.create(
        temp,
        Uri.parse('https://wuhxwgbhioooibquvbrt.supabase.co'),
        namespace,
        owners,
      ),
      throwsA(isA<Sr2JournalFailure>()),
    );
    expect(temp.listSync(), isEmpty);
  });
  test('wrong metadata proof does not consume SDK slots', () {
    final j = create();
    expect(
      () => j.preflight(
        Sr2SyntheticAdminProof(namespace: namespace, owners: owners, rows: 33),
      ),
      throwsA(isA<Sr2JournalFailure>()),
    );
    expect((j.summary['states'] as Map), isEmpty);
  });
  test('outstanding unverified request cannot advance normal dispatch', () {
    final j = create();
    j.preflight(proof());
    j.reserve('SRQ01', cleanup: false);
    j.dispatch('SRQ01');
    expect(
      () => j.reserve('SRQ02', cleanup: false),
      throwsA(isA<Sr2JournalFailure>()),
    );
    expect((j.summary['states'] as Map)['SRQ01'], 'UNKNOWN_OR_UNVERIFIED');
    expect(j.postflight(proof()), isFalse);
  });
  test('disk collision stops before network; earlier bytes retained', () {
    final j = create();
    j.preflight(proof());
    final file = File('${j.root.path}/002.json')
      ..writeAsStringSync('original-evidence', flush: true);
    expect(
      () => j.reserve('SRQ01', cleanup: false),
      throwsA(isA<Sr2JournalFailure>()),
    );
    expect(file.readAsStringSync(), 'original-evidence');
  });
  test('namespace is snapshotted, not an alias to mutable caller metadata', () {
    final value = <String, Object>{'rows': 34};
    final j = Sr2SdkJournal.create(
      temp,
      Uri.parse('http://127.0.0.1:1'),
      value,
      owners,
    );
    value['rows'] = 35;
    expect(
      () =>
          j.preflight(Sr2SyntheticAdminProof(namespace: value, owners: owners)),
      throwsA(isA<Sr2JournalFailure>()),
    );
  });
  test('no raw response/credentials stored in pending record', () {
    final j = create();
    j.preflight(proof());
    j.reserve('SRQ01', cleanup: false);
    j.dispatch('SRQ01');
    j.response('SRQ01', 400);
    j.failOutstanding();
    final event = jsonDecode(
      File('${j.root.path}/005.json').readAsStringSync(),
    );
    expect(event['state'], 'UNKNOWN_OR_UNVERIFIED');
    expect(event.keys.toSet(), {'seq', 'slot', 'state', 'evidence'});
  });
}
