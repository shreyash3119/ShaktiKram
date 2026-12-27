import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shaktikram/core/db/sqflite_local_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/store_contract.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  runStoreContract('sqlite disk', () async {
    final dir = await Directory.systemTemp.createTemp('skx_sql_contract_');
    final store = await SqfliteLocalStore.open(
      path: p.join(dir.path, 'contract.db'),
    );
    addTearDown(() async {
      await store.close();
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    });
    return store;
  });
}
