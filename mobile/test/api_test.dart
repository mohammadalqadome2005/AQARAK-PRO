import 'dart:convert';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:aqarak_mobile/api.dart';
import 'package:aqarak_mobile/main.dart';
import 'package:aqarak_mobile/native_finance.dart';
void main(){
 test('maps existing username to existing authentication convention',(){expect(AqarakApi.emailFor(' Fixture_1 '),'aqarak-fixture_1@example.com');expect(AqarakApi.emailFor('a@example.org'),'a@example.org');expect(()=>AqarakApi.emailFor('bad user'),throwsFormatException);});
 test('request IDs are valid and distinct',(){expect(uuid(),matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));expect(uuid(),isNot(uuid()));});
 test('fixture auth verification, scoped favorite and optimistic conflict',()async{
  bool conflict=false, sawCommit=false;final client=MockClient((request)async{
   final path=request.url.path;dynamic body;
   if(path=='/auth/v1/token'){
    expect(jsonDecode(request.body)['email'],'aqarak-fixture_client@example.com');
    body={'access_token':'fixture-token','refresh_token':'fixture-refresh','expires_at':DateTime.now().millisecondsSinceEpoch~/1000+3600,'user':{'id':'fixture-id'}};
   }else if(path=='/auth/v1/user'){
    expect(request.headers['Authorization'],'Bearer fixture-token');body={'id':'fixture-id','app_metadata':{'aqarak_demo':true,'aqarak_username':'fixture_client','aqarak_role':'customer'}};
   }else if(path.endsWith('aqarak_demo_read')){
    expect(request.headers['Authorization'],'Bearer fixture-token');body={'revision':7,'payload':{'properties':[{'id':2,'status':'available'}],'favorites':[]}};
   }else if(path.endsWith('aqarak_demo_commit')){
    final sent=jsonDecode(request.body);expect(sent['p_expected_revision'],7);expect(sent['p_payload']['favorites'],[{'username':'fixture_client','property_id':2}]);sawCommit=true;body=conflict?{'conflict':true}:{'revision':8};
   }else{throw StateError('Unexpected fixture request');}
   return http.Response(jsonEncode(body),200);
  });
  final api=AqarakApi(client:client,baseUrl:'https://fixture.invalid',publishableKey:'fixture-key');await api.login('fixture_client','synthetic-password');expect(api.role,'customer');
  await api.toggleFavorite(2);expect(sawCommit,true);conflict=true;await expectLater(api.toggleFavorite(2),throwsA(isA<Exception>()));
 });
 test('AI role guard, explicit consent and bearer authorization',()async{
  bool invoked=false;
  final client=MockClient((request)async{
   invoked=true;expect(request.url.path,'/functions/v1/aqarak-general-ai');
   expect(request.headers['Authorization'],'Bearer fixture-token');
   expect(jsonDecode(request.body),{'consent':true,'messages':[{'role':'user','content':'Hello'}]});
   return http.Response(jsonEncode({'answer':'Fixture response','source':'general-model'}),200);
  });
  final api=AqarakApi(client:client,baseUrl:'https://fixture.invalid',publishableKey:'fixture-publishable');
  api.session={'access_token':'fixture-token','expires_at':DateTime.now().millisecondsSinceEpoch~/1000+3600};
  api.role='customer';await expectLater(api.generalAi([{'role':'user','content':'Hello'}]),throwsStateError);expect(invoked,false);
  api.role='manager';expect((await api.generalAi([{'role':'user','content':'Hello'}]))['answer'],'Fixture response');expect(invoked,true);
 });

 test('streamed answer deltas are delivered, final result verified',()async{
  final client=MockClient((request)async{
   expect(jsonDecode(request.body)['stream'],true);
   return http.Response('{"delta":"4"}\n{"delta":"2"}\n{"answer":"42","source":"general-model"}\n',200,headers:{'content-type':'application/x-ndjson; charset=utf-8'});
  });
  final api=AqarakApi(client:client,baseUrl:'https://fixture.invalid',publishableKey:'fixture');
  api.session={'access_token':'fixture-token','expires_at':DateTime.now().millisecondsSinceEpoch~/1000+3600};
  api.role='employee';final parts=<String>[];
  final result=await api.generalAi([{'role':'user','content':'6*7?'}],onChunk:parts.add);
  expect(parts,['4','2']);expect(result['answer'],'42');
 });

 test('manual development builds default to staging and reject other origins',(){
  final api=AqarakApi();
  expect(api.base,AqarakApi.stageBase);
  expect(api.key,AqarakApi.stageKey);
  expect(()=>AqarakApi(baseUrl:'https://production.invalid'),throwsStateError);
 });
 test('simultaneous native refresh requests use one refresh token exchange',()async{
  final gate=Completer<void>();var calls=0;
  final client=MockClient((request)async{
   expect(request.url.queryParameters['grant_type'],'refresh_token');
   calls++;await gate.future;
   return http.Response(jsonEncode({'access_token':'new-token','refresh_token':'new-refresh','expires_at':DateTime.now().millisecondsSinceEpoch~/1000+3600}),200);
  });
  final api=AqarakApi(client:client,baseUrl:'https://fixture.invalid',publishableKey:'fixture');
  api.session={'access_token':'old-token','refresh_token':'old-refresh','expires_at':0};
  final one=api.access(),two=api.access();gate.complete();
  expect(await Future.wait([one,two]),['new-token','new-token']);expect(calls,1);
 });
 test('late refresh cannot restore a logged-out session',()async{
  final gate=Completer<void>();
  final client=MockClient((request)async{
   if(request.url.path.endsWith('/logout'))return http.Response('',204);
   await gate.future;
   return http.Response(jsonEncode({'access_token':'late-token','refresh_token':'late-refresh','expires_at':99999999999}),200);
  });
  final api=AqarakApi(client:client,baseUrl:'https://fixture.invalid',publishableKey:'fixture');
  api.role='manager';api.session={'access_token':'old','refresh_token':'old-refresh','expires_at':0};
  final pending=api.access();
  final assertion=expectLater(pending,throwsStateError);
  await api.logout();
  gate.complete();
  await assertion;
  expect(api.session,isNull);expect(api.role,isNull);
 });
 test('in-flight scoped response is discarded after logout',()async{
  final started=Completer<void>(),gate=Completer<void>();
  final client=MockClient((request)async{
   if(request.url.path.endsWith('/logout'))return http.Response('',204);
   started.complete();await gate.future;
   return http.Response('{"private":"fixture"}',200);
  });
  final api=AqarakApi(client:client,baseUrl:'https://fixture.invalid',publishableKey:'fixture');
  api.session={'access_token':'old','expires_at':DateTime.now().millisecondsSinceEpoch~/1000+3600};
  final pending=api.workspace();
  final assertion=expectLater(pending,throwsStateError);
  await started.future;await api.logout();gate.complete();await assertion;
  expect(api.session,isNull);
 });
 test('exact fils calculations and duplicate-ledger protection',(){
  expect(parseFils('100.005'),100005);
  expect(parseFils(0.125),125);
  expect(decimalJod(100005),'100.005');
  expect(()=>parseFils('0.0001'),throwsFormatException);
  final totals=PortfolioTotals.fromReport({'contracts':[{'total':100.005,'installments':[{'paid':10.005}]}],
   'independent_investments':[{'commitment':25,'paid':5,'status':'active'},
    {'commitment':100.005,'paid':10.005,'contract_id':1,'status':'active'},
    {'commitment':90,'paid':0,'status':'cancelled'}]});
  expect(totals.commitment,125005);expect(totals.collected,15005);expect(totals.outstanding,110000);
 });
 test('retry identifier reused until acknowledgement',(){
  final ids=RetryIds();
  final id=ids.id('receipt:1:5000');
  expect(ids.id('receipt:1:5000'),id);expect(ids.id('receipt:1:6000'),isNot(id));
  ids.acknowledge('receipt:1:5000');expect(ids.id('receipt:1:5000'),isNot(id));
 });
}
