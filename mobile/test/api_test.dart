import 'package:flutter_test/flutter_test.dart';
import 'package:aqarak_mobile/api.dart';
import 'package:aqarak_mobile/main.dart';
void main(){
 test('maps existing username to existing authentication convention',(){expect(AqarakApi.emailFor(' Fixture_1 '),'aqarak-fixture_1@example.com');expect(AqarakApi.emailFor('a@example.org'),'a@example.org');expect(()=>AqarakApi.emailFor('bad user'),throwsFormatException);});
 test('request IDs are valid and distinct',(){expect(uuid(),matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));expect(uuid(),isNot(uuid()));});
}
