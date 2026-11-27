import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Drift can execute a bound query on in-memory SQLite', () async {
    final database = _ProbeDatabase();
    addTearDown(database.close);

    final result = await database
        .customSelect(
          'SELECT ? + ? AS total',
          variables: [const Variable<int>(12), const Variable<int>(34)],
        )
        .getSingle();

    expect(result.read<int>('total'), 46);
  });
}

class _ProbeDatabase extends GeneratedDatabase {
  _ProbeDatabase() : super(NativeDatabase.memory());

  @override
  int get schemaVersion => 1;

  @override
  Iterable<TableInfo> get allTables => const [];
}
