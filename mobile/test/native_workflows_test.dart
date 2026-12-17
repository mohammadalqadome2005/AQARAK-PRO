import 'dart:convert';
import 'package:aqarak_mobile/api.dart';
import 'package:aqarak_mobile/native_finance.dart';
import 'package:aqarak_mobile/notice_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main(){
  final contract={'start_date':'2026-12-17','end_date':'2027-12-17','down_payment':'10.001','total':'30.003','archived_at':null,'installments':[{'paid':0,'receipts':[]}]};
  test('reschedule preserves down payment, exact fils and contract dates',(){
    expect(parseContractSchedule('2026-12-17,10.001\n2027-01-17,20.002',contract),[
      {'due_date':'2026-12-17','amount':'10.001'},{'due_date':'2027-01-17','amount':'20.002'}]);
    for(final value in ['2026-12-17,10.002\n2027-01-17,20.001','2026-12-17,10.001\n2027-02-30,20.002','2026-12-17,10.001\n2027-01-17,20.001','2026-12-17,10.001\n2028-01-17,20.002']){
      expect(()=>parseContractSchedule(value,contract),throwsFormatException);
    }
    expect(()=>parseContractSchedule('2026-12-17,10.001\n2027-01-17,20.002',{...contract,'installments':[{'paid':'0.001','receipts':[]}]}),throwsFormatException);
  });
  test('campaign input accepts explicit timezone and rejects invalid state',(){
    final fields={'title':' New offer ','body':' Details ','start_at':'2026-12-17T09:00:00+03:00','end_at':'2026-12-18T09:00:00+03:00','audience':'customer','kind':'offer','enabled':false};
    expect(validatedCampaign(fields)['start_at'],'2026-12-17T06:00:00.000Z');
    expect(validatedCampaign(fields)['title'],'New offer');
    for(final bad in [{'audience':'admin'},{'end_at':'2026-12-16T00:00:00Z'},{'start_at':'2026-12-17T00:00:00'},{'enabled':'true'},{'title':''}]){
      expect(()=>validatedCampaign({...fields,...bad}),throwsFormatException);
    }
  });
  AqarakApi fixture(String role,List<Json> requests){
    final api=AqarakApi(client:MockClient((r)async{
      final body=r.body.isEmpty?<String,dynamic>{}:Map<String,dynamic>.from(jsonDecode(r.body) as Map);
      requests.add({'path':r.url.path,'body':body});
      if(r.url.path.endsWith('aqarak_contact_read'))return http.Response(jsonEncode({'actor':5,'contacts':[],'events':[],'campaigns':[],'preferences':{'marketing':true,'reminders':false}}),200);
      if(r.url.path.endsWith('aqarak_demo_read'))return http.Response('{"payload":{"properties":[]}}',200);
      if(r.url.path.endsWith('aqarak_contact_write'))return http.Response('{"id":5}',200);
      throw StateError('Unexpected RPC');
    }),baseUrl:'https://fixture.invalid',publishableKey:'fixture');
    api.role=role;api.session={'access_token':'fixture','expires_at':DateTime.now().millisecondsSinceEpoch~/1000+3600};return api;
  }
  testWidgets('admin cannot load notices, customer can save only own preferences',(tester)async{
    final admin=<Json>[];
    await tester.pumpWidget(MaterialApp(home:NoticePage(api:fixture('admin',admin),ar:false)));
    await tester.pumpAndSettle();
    expect(find.text('Not authorized'),findsOneWidget);expect(admin,isEmpty);
    final customer=<Json>[];
    await tester.pumpWidget(MaterialApp(key:const ValueKey('customer'),home:NoticePage(api:fixture('customer',customer),ar:false)));
    await tester.pumpAndSettle();
    expect(find.text('New campaign'),findsNothing);expect(find.text('Send announcement'),findsNothing);
    await tester.tap(find.text('Marketing'));await tester.pumpAndSettle();
    final write=customer.firstWhere((r)=>r['path'].toString().endsWith('aqarak_contact_write'));
    expect(write['body'],{'p_action':'preferences','p_data':{'marketing':false,'reminders':false}});
    expect(customer.any((r)=>r['path'].toString().endsWith('aqarak_demo_read')),isFalse);
  });
  testWidgets('manager can open campaign management without recording a campaign click',(tester)async{
    final requests=<Json>[];
    await tester.pumpWidget(MaterialApp(home:NoticePage(api:fixture('manager',requests),ar:false)));
    await tester.pumpAndSettle();
    expect(find.text('New campaign'),findsOneWidget);
    expect(find.text('Send announcement'),findsOneWidget);
    await tester.tap(find.text('New campaign'));await tester.pump();await tester.pump(const Duration(milliseconds:400)); // Busy indicator animates until the modal is dismissed.
    expect(find.text('Enable campaign'),findsOneWidget);
    expect(requests.any((r)=>r['path'].toString().endsWith('aqarak_contact_write')),isFalse);
    await tester.tap(find.text('Cancel'));await tester.pumpAndSettle();
  });
}
