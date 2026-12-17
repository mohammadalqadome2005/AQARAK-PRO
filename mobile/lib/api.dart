import 'dart:convert';
import 'package:http/http.dart' as http;

typedef Json = Map<String, dynamic>;
class AqarakApi {
  static const stageBase='https://obsmjccfwsmsrothrkcz.supabase.co';
  static const stageKey='sb_publishable_tZ5d5Xrlb7eUCrxAyKX3ag_DH2TnmG4';
  AqarakApi({http.Client? client, String? baseUrl, String? publishableKey})
      : client = client ?? http.Client(),
        base = baseUrl ?? const String.fromEnvironment('SUPABASE_URL', defaultValue: stageBase),
        key = publishableKey ?? const String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY', defaultValue: stageKey) {
    // Only dependency-injected test clients may use an alternate origin. A production
    // mobile build requires an explicitly reviewed release change, not a dart-define.
    if (client == null && (base != stageBase || key != stageKey)) {
      throw StateError('Development mobile build may only connect to AQARAK staging');
    }
  }
  final http.Client client;
  final String base, key;
  Json? session;
  String? username, role;
  int _epoch=0;
  Future<String>? _refreshing;
  int get sessionGeneration => _epoch;
  void _assertGeneration(int captured) {
    if(captured!=_epoch) throw StateError('Session changed');
  }
  void _clearSession() { _epoch++; _refreshing=null; session=null; username=null; role=null; }
  static String emailFor(String input) {
    final v = input.trim().toLowerCase();
    if (v.contains('@')) {
      if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v)) throw FormatException('Invalid email');
      return v;
    }
    if (!RegExp(r'^[a-z0-9_.-]{3,40}$').hasMatch(v)) throw FormatException('Invalid username');
    return 'aqarak-$v@example.com';
  }
  Future<dynamic> request(String path, {Json? body, String? token}) async {
    final url=Uri.parse('$base$path');
    final headers={'apikey':key,'Content-Type':'application/json',if(token!=null)'Authorization':'Bearer $token'};
    final response=await (body==null?client.get(url,headers:headers):client.post(url,headers:headers,body:jsonEncode(body))).timeout(Duration(seconds:path=='/functions/v1/aqarak-general-ai'?50:25));
    dynamic data;
    if(response.body.isNotEmpty){try{data=jsonDecode(response.body);}catch(_){}}
    if(response.statusCode<200||response.statusCode>=300) throw Exception(data is Map?(data['message']??data['msg']??'Request failed'):'Request failed');
    return data;
  }
  Future<void> login(String user,String password) async {
    if(session!=null) throw StateError('Sign out first');
    _clearSession();
    final epoch=_epoch;
    final data=(await request('/auth/v1/token?grant_type=password',body:{'email':emailFor(user),'password':password})) as Json;
    _assertGeneration(epoch);
    final token=data['access_token'] as String;
    final verified=(await request('/auth/v1/user',token:token)) as Json;
    _assertGeneration(epoch);
    final meta=verified['app_metadata'] as Json;
    if(verified['id']!=data['user']['id']||meta['aqarak_demo']!=true||
      !['admin','manager','employee','accountant','customer'].contains(meta['aqarak_role'])||
      (!user.contains('@')&&meta['aqarak_username']!=user.trim().toLowerCase())) throw Exception('AQARAK account not active');
    // Do not publish a session before the existing active-account RPC accepts it.
    await request('/rest/v1/rpc/aqarak_demo_read',body:{'p_revision':-1},token:token);
    _assertGeneration(epoch);
    session=data;username=meta['aqarak_username'] as String;role=meta['aqarak_role'] as String;
  }
  Future<String> access() async {
    final s=session;if(s==null)throw StateError('Sign in first');
    final expires=s['expires_at'] as int? ?? 0;
    if(expires>DateTime.now().millisecondsSinceEpoch~/1000+45)return s['access_token'] as String;
    final existing=_refreshing;if(existing!=null)return existing;
    final epoch=_epoch;
    Future<String> refresh() async {
      final newer=(await request('/auth/v1/token?grant_type=refresh_token',body:{'refresh_token':s['refresh_token']})) as Json;
      _assertGeneration(epoch);
      if(!identical(s,session))throw StateError('Session changed');
      session=newer;
      return newer['access_token'] as String;
    }
    final future=refresh();
    _refreshing=future;
    try{return await future;}finally{if(identical(_refreshing,future))_refreshing=null;}
  }
  Future<dynamic> rpc(String name,[Json args=const {}]) async {
    final epoch=_epoch;
    final token=await access();
    _assertGeneration(epoch);
    final result=await request('/rest/v1/rpc/$name',body:args,token:token);
    _assertGeneration(epoch);
    return result;
  }
  Future<Json> snapshot() async=>(await rpc('aqarak_demo_read',{'p_revision':-1})) as Json;
  Future<Json> workspace() async=>(await rpc('aqarak_workspace_read')) as Json;
  Future<Json> contact([int? thread]) async=>(await rpc('aqarak_contact_read',{'p_thread':thread,'p_before':null})) as Json;
  Future<dynamic> action(String name,String action,Json data)=>rpc(name,{'p_action':action,'p_data':data});
  bool get aiAllowed=>['admin','manager','employee'].contains(role);
  Future<Json> generalAi(List<Json> messages,{Json? attachment,void Function(String)? onChunk}) async {
    if(!aiAllowed)throw StateError('Not authorized');
    final epoch=_epoch;
    final body={'consent':true,'messages':messages,if(onChunk!=null)'stream':true,if(attachment!=null)'attachment':attachment,if(attachment!=null)'fileConsent':true};
    final token=await access();
    _assertGeneration(epoch);
    if(onChunk==null){final result=await request('/functions/v1/aqarak-general-ai',body:body,token:token);_assertGeneration(epoch);return result as Json;}
    final req=http.Request('POST',Uri.parse('$base/functions/v1/aqarak-general-ai'));
    req.headers.addAll({'apikey':key,'Content-Type':'application/json','Authorization':'Bearer $token'});
    req.body=jsonEncode(body);
    final resp=await client.send(req).timeout(const Duration(seconds:55));
    _assertGeneration(epoch);
    final content=resp.stream.timeout(const Duration(seconds:55)).transform(utf8.decoder);
    if(resp.statusCode<200||resp.statusCode>=300||!(resp.headers['content-type']??'').contains('application/x-ndjson')){
      final decoded=jsonDecode(await content.join());
      _assertGeneration(epoch);
      if(resp.statusCode<200||resp.statusCode>=300)throw Exception(decoded is Map?decoded['message']??'Request failed':'Request failed');
      return decoded as Json;
    }
    Json? finalAnswer;
    await for(final line in content.transform(const LineSplitter())){
      _assertGeneration(epoch);
      if(line.isEmpty)continue;
      final row=jsonDecode(line) as Json;
      if(row['error']!=null)throw Exception(row['error']);
      if(row['delta'] is String){onChunk(row['delta'] as String);}else if(row['source']=='general-model'){finalAnswer=row;}
    }
    _assertGeneration(epoch);
    if(finalAnswer==null)throw Exception('Incomplete response');
    return finalAnswer;
  }
  Future<Json> aiHistory([int? id]) async=>(await rpc('aqarak_ai_history',{'p_id':id})) as Json;
  Future<Json> aiSearch(String query) async=>(await rpc('aqarak_ai_history_search',{'p_query':query})) as Json;
  Future<bool> aiDelete(int id) async=>(await rpc('aqarak_ai_history_delete',{'p_id':id})) as bool;
  Future<int> aiSave(int? id,String question,String answer) async=>(await rpc('aqarak_ai_history_save',{'p_id':id,'p_question':question,'p_answer':answer,'p_source':'general-model'})) as int;
  Future<Json> aiMetrics() async=>(await rpc('aqarak_ai_metrics')) as Json;
  Future<void> toggleFavorite(int id) async {
    if(role!='customer')throw Exception('Customer only');
    final epoch=_epoch;
    final state=await snapshot(),p=state['payload'] as Json;
    final props=(p['properties'] as List);
    if(!props.any((x)=>x['id']==id&&x['status']=='available'))throw Exception('Property unavailable');
    final favorites=(p['favorites'] as List);
    final i=favorites.indexWhere((x)=>x['username']==username&&x['property_id']==id);
    if(i<0){favorites.add({'username':username,'property_id':id});}else{favorites.removeAt(i);}
    p.remove('warehouse');
    _assertGeneration(epoch);
    final result=(await rpc('aqarak_demo_commit',{'p_expected_revision':state['revision'],'p_payload':p})) as Json;
    if(result['conflict']==true||result['revision']==null)throw Exception('Conflict: refresh and retry');
  }
  Future<void> logout() async {
    final token=session?['access_token'] as String?;
    // Invalidate local state immediately, including in-flight refresh/RPC responses.
    _clearSession();
    if(token!=null)await request('/auth/v1/logout?scope=local',body:{},token:token);
  }
}
