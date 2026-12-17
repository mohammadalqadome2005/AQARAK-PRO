import 'dart:convert';
import 'package:aqarak_mobile/api.dart';
import 'package:aqarak_mobile/staff_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main(){
  AqarakApi fixture(String role,void Function(String,Map<String,dynamic>) seen){
    final api=AqarakApi(client:MockClient((request)async{
      final path=request.url.path;
      final body=request.body.isEmpty?<String,dynamic>{}:Map<String,dynamic>.from(jsonDecode(request.body) as Map);
      seen(path,body);
      if(path.endsWith('aqarak_workspace_read'))return http.Response(jsonEncode({'projects':[],'reservations':[],'investments':[],'choices':[],'report':{'contracts':[],'independent_investments':[]}}),200);
      if(path.endsWith('aqarak_demo_read'))return http.Response('{"payload":{"properties":[],"deals":[]}}',200);
      throw StateError('Unexpected fixture request');
    }),baseUrl:'https://fixture.invalid',publishableKey:'fixture');
    api.role=role;api.session={'access_token':'fixture','expires_at':DateTime.now().millisecondsSinceEpoch~/1000+3600};
    return api;
  }
  testWidgets('customer and system admin cannot load staff operations', (tester)async{
    for(final role in ['customer','admin','employee']){
      final api=fixture(role,(_,__)=>fail('Unauthorized network request'));
      await tester.pumpWidget(MaterialApp(key:ValueKey(role),home:StaffPage(api:api,ar:false)));
      await tester.pumpAndSettle();
      expect(find.text('Not authorized'),findsOneWidget);
    }
  });
  testWidgets('accountant loads financial workspace but not management snapshot',(tester)async{
    final paths=<String>[];
    final api=fixture('accountant',(path,_)=>paths.add(path));
    await tester.pumpWidget(MaterialApp(home:StaffPage(api:api,ar:false)));
    await tester.pumpAndSettle();
    expect(paths.length,1);
    expect(paths.single,endsWith('aqarak_workspace_read'));
    expect(find.text('Total commitments'),findsOneWidget);
    expect(find.text('New project'),findsNothing);
  });
  testWidgets('manager loads authorized workspace and property/deal choices',(tester)async{
    final paths=<String>[];
    final api=fixture('manager',(path,_)=>paths.add(path));
    await tester.pumpWidget(MaterialApp(home:StaffPage(api:api,ar:false)));
    await tester.pumpAndSettle();
    expect(paths.map((x)=>x.split('/').last),['aqarak_workspace_read','aqarak_demo_read']);
    await tester.scrollUntilVisible(find.text('New project'),200,scrollable:find.byType(Scrollable).first);
    expect(find.text('New project'),findsOneWidget);
  });
}
