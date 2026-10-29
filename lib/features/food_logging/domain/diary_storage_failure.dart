enum DiaryStorageProblem {
  unavailable,
  corruptData,
  unsupportedVersion,
  conflict,
}

/// Safe public classification; never includes SQL, paths or diary contents.
final class DiaryStorageFailure implements Exception {
  const DiaryStorageFailure(this.problem);
  final DiaryStorageProblem problem;

  String get message => switch (problem) {
    DiaryStorageProblem.corruptData =>
      'Stored diary data is damaged. Writes are blocked; existing data is preserved.',
    DiaryStorageProblem.unsupportedVersion =>
      'This diary uses an unsupported storage version. Existing data is preserved.',
    DiaryStorageProblem.conflict =>
      'The entry changed. Reload the diary before trying again.',
    DiaryStorageProblem.unavailable =>
      'Could not confirm the storage operation. Input is kept; reload or retry.',
  };

  @override
  String toString() => 'DiaryStorageFailure.${problem.name}';
}
