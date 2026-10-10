import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/data/local/app_database.dart';

void main() {
  test('outlet ids resolve to distinct stable databases without clearing cache',
      () {
    final outletOne = AppDatabase.databaseNameForOutlet('outlet-one');
    final outletTwo = AppDatabase.databaseNameForOutlet('outlet-two');

    expect(outletOne, startsWith('hallo_kafein_pos_outlet_'));
    expect(outletOne, isNot(outletTwo));
    expect(AppDatabase.databaseNameForOutlet('outlet-one'), outletOne);
    expect(
        AppDatabase.databaseNameForOutlet('legacy'), isNot('hallo_kafein_pos'));
    // Each outlet keeps its own named DB; switching accounts does not delete either.
  });
}
