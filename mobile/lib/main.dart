import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'api.dart';
import 'ai_page.dart';
import 'staff_page.dart';
import 'native_finance.dart';
import 'notice_page.dart';
import 'call_guard.dart';
import 'notice_counts.dart';

void main()=>runApp(const Aqarak());
String uuid()=>secureRequestId();
List<Json> list(dynamic x)=>x is List?x.map((v)=>Map<String,dynamic>.from(v as Map)).toList():[];
class Aqarak extends StatefulWidget {const Aqarak({super.key});@override State<Aqarak> createState()=>_AqarakState();}
class _AqarakState extends State<Aqarak>{
 bool ar=true;final api=AqarakApi();
 @override Widget build(BuildContext context)=>MaterialApp(title:'AQARAK',locale:Locale(ar?'ar':'en'),supportedLocales:const [Locale('ar'),Locale('en')],localizationsDelegates:GlobalMaterialLocalizations.delegates,theme:ThemeData(colorScheme:ColorScheme.fromSeed(seedColor:const Color(0xff267866),brightness:Brightness.dark),useMaterial3:true),home:Home(api:api,ar:ar,onLanguage:()=>setState(()=>ar=!ar)));
}
class Home extends StatefulWidget {const Home({super.key,required this.api,required this.ar,required this.onLanguage});final AqarakApi api;final bool ar;final VoidCallback onLanguage;@override State<Home> createState()=>_HomeState();}
class _HomeState extends State<Home> with WidgetsBindingObserver{
 final username=TextEditingController(),password=TextEditingController(),search=TextEditingController(),message=TextEditingController();
 Json? snapshot,work,contact,attachment;bool busy=false,recording=false;final recorder=AudioRecorder();Timer? voiceTimer;String error='';int tab=0;int? thread;Timer? poll;bool polling=false,foreground=true;final retryIds=RetryIds();
 AqarakApi get api=>widget.api;String t(String a,String b)=>widget.ar?a:b;
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);}
 @override void didChangeAppLifecycleState(AppLifecycleState state){
  foreground=state==AppLifecycleState.resumed;
  if(foreground&&api.session!=null)unawaited(pollContact());
 }
 @override void dispose(){WidgetsBinding.instance.removeObserver(this);poll?.cancel();voiceTimer?.cancel();recorder.dispose();username.dispose();password.dispose();search.dispose();message.dispose();super.dispose();}
 Future<void> run(Future<void> Function() action) async {if(busy)return;setState((){busy=true;error='';});try{await action();}catch(e){if(mounted)setState(()=>error=e.toString());}finally{if(mounted)setState(()=>busy=false);}}
 Future<void> refresh() async {final s=await api.snapshot();Json? w,c;if(api.role!='admin'){w=await api.workspace();c=await api.contact(thread);}if(mounted)setState((){snapshot=s;work=w;contact=c;});}
 Future<void> login() async{await run(()async{await api.login(username.text,password.text);password.clear();try{await refresh();}catch(e){await api.logout();rethrow;}poll?.cancel();poll=Timer.periodic(const Duration(seconds:5),(_)=>pollContact());});}
 Future<void> pollContact() async {
  if(polling||busy||!mounted||!foreground||api.session==null||api.role=='admin')return;
  final selected=thread,selectedTab=tab,epoch=api.sessionGeneration,previous=contact;
  polling=true;
  try{
   final data=await api.contact(selectedTab==2?selected:null);
   if(!mounted||busy||!foreground||tab!=selectedTab||thread!=selected||api.sessionGeneration!=epoch)return;
   final newCount=newUnreadEvents(list(previous?['events']),list(data['events']));
   setState(()=>contact={...data,if(selectedTab!=2&&selected!=null)'messages':previous?['messages']??[]});
   if(newCount>0&&ModalRoute.of(context)?.isCurrent==true&&selectedTab!=3){
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content:Text(t('لديك إشعار جديد في عقارك','You have a new AQARAK notice'))));
   }
  }catch(_){}finally{polling=false;}
 }
 String mime(String name){final ext=name.toLowerCase().split('.').last;return {'pdf':'application/pdf','jpg':'image/jpeg','jpeg':'image/jpeg','png':'image/png','webp':'image/webp','txt':'text/plain','csv':'text/csv','m4a':'audio/mp4','wav':'audio/wav'}[ext]??'';}
 Future<void> pick()async{final result=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['pdf','jpg','jpeg','png','webp','txt','csv','m4a','wav']);if(result==null)return;final f=result.files.single;if(f.size<1||f.size>1048576||f.path==null||mime(f.name).isEmpty)throw Exception(t('ملف غير صالح أو أكبر من 1 MiB','Unsupported file or over 1 MiB'));final bytes=await File(f.path!).readAsBytes();if(!mounted)return;setState(()=>attachment={'filename':f.name,'media_type':mime(f.name),'base64':base64Encode(bytes)});}
 Future<void> voice()async{if(recording){voiceTimer?.cancel();final path=await recorder.stop();if(path==null)return;final f=File(path),bytes=await f.readAsBytes();await f.delete();if(!mounted)return;setState(()=>recording=false);if(bytes.isEmpty||bytes.length>1048576)throw Exception('Invalid voice note');setState(()=>attachment={'filename':'voice.m4a','media_type':'audio/mp4','base64':base64Encode(bytes)});}else{if(!await recorder.hasPermission())throw Exception(t('يلزم إذن الميكروفون','Microphone permission required'));final dir=await getTemporaryDirectory();await recorder.start(const RecordConfig(encoder:AudioEncoder.aacLc,bitRate:24000,sampleRate:16000),path:'${dir.path}/aq-${uuid()}.m4a');if(!mounted){await recorder.stop();return;}setState(()=>recording=true);voiceTimer=Timer(const Duration(seconds:60),()=>run(voice));}}
 Future<void> download(String rpc,int id)async{final data=await api.rpc(rpc,{'p_id':id}) as Json;final bytes=base64Decode(data['base64'] as String),name=data['filename'] as String;if(!mounted)return;final box=context.findRenderObject() as RenderBox?;await SharePlus.instance.share(ShareParams(files:[XFile.fromData(bytes,mimeType:data['media_type'] as String)],fileNameOverrides:[name],sharePositionOrigin:box==null?null:box.localToGlobal(Offset.zero)&box.size));}
 Widget card(String title,String subtitle,{Widget? trailing,VoidCallback? onTap})=>Card(child:ListTile(title:Text(title),subtitle:Text(subtitle),trailing:trailing,onTap:onTap));
 Widget button(String label,VoidCallback fn)=>FilledButton.tonal(onPressed:busy?null:fn,child:Text(label));
 @override Widget build(BuildContext context){
  final signed=api.session!=null;
  return Scaffold(appBar:AppBar(title:Text('عقارك | AQARAK'),actions:[TextButton(onPressed:widget.onLanguage,child:Text(widget.ar?'EN':'العربية')),if(signed&&['manager','accountant'].contains(api.role))IconButton(tooltip:t('إدارة المشاريع والمالية','Staff operations'),onPressed:()async{await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>StaffPage(api:api,ar:widget.ar)));if(mounted&&api.session!=null)await run(refresh);},icon:const Icon(Icons.business_center_outlined)),if(signed&&api.aiAllowed)IconButton(tooltip:t('المساعد الذكي','AI assistant'),onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>AiPage(api:api,ar:widget.ar))),icon:const Icon(Icons.auto_awesome_outlined)),if(signed)IconButton(onPressed:()=>run(()async{poll?.cancel();voiceTimer?.cancel();if(recording){await recorder.cancel();recording=false;}attachment=null;message.clear();search.clear();password.clear();retryIds.clear();try{await api.logout();}finally{setState((){snapshot=null;work=null;contact=null;tab=0;thread=null;recording=false;});}}),icon:const Icon(Icons.logout))]),body:SafeArea(child:Column(children:[if(busy)const LinearProgressIndicator(),if(error.isNotEmpty)Padding(padding:const EdgeInsets.all(12),child:Text(error,style:const TextStyle(color:Colors.orange))),Expanded(child:!signed?loginForm():RefreshIndicator(onRefresh:()=>run(refresh),child:ListView(padding:const EdgeInsets.all(16),children:[if(tab==0)...catalog(),if(tab==1)...portfolio(),if(tab==2)...communications(),if(tab==3)...notices()])))])),bottomNavigationBar:signed?NavigationBar(selectedIndex:tab,onDestinationSelected:(i)=>setState(()=>tab=i),destinations:[NavigationDestination(icon:const Icon(Icons.home_work_outlined),label:t('عقارات','Properties')),NavigationDestination(icon:const Icon(Icons.account_balance_wallet_outlined),label:t('محفظة','Portfolio')),NavigationDestination(icon:const Icon(Icons.forum_outlined),label:t('محادثات','Chats')),NavigationDestination(icon:Badge(isLabelVisible:unreadEvents(list(contact?['events']))>0,label:Text(unreadEvents(list(contact?['events'])).toString()),child:const Icon(Icons.notifications_outlined)),label:t('إشعارات','Notices'))]):null);
 }
 Widget loginForm()=>ListView(padding:const EdgeInsets.all(24),children:[const Icon(Icons.apartment,size:86),const SizedBox(height:24),Text(t('حساب عقارك','Your AQARAK account'),style:Theme.of(context).textTheme.headlineMedium),TextField(controller:username,decoration:InputDecoration(labelText:t('اسم المستخدم أو البريد','Username or email'))),TextField(controller:password,obscureText:true,decoration:InputDecoration(labelText:t('كلمة المرور','Password')),onSubmitted:(_)=>login()),const SizedBox(height:20),button(t('دخول','Sign in'),login)]);
 List<Widget> catalog(){final p=(snapshot?['payload'] as Json?)??{},props=list(p['properties']),favs=list(p['favorites']);
  final items=props.where((x)=>(api.role!='customer'||x['status']=='available')&&('${x['title']} ${x['area']}').toLowerCase().contains(search.text.toLowerCase()));
  return [TextField(controller:search,onChanged:(_)=>setState((){}),decoration:InputDecoration(prefixIcon:const Icon(Icons.search),hintText:t('بحث العقارات','Search properties'))),for(final x in items)card('${x['title']}','${x['price']} JOD · ${x['status']}',trailing:api.role=='customer'?IconButton(icon:Icon(favs.any((f)=>f['property_id']==x['id']&&f['username']==api.username)?Icons.favorite:Icons.favorite_border),onPressed:()=>run(()async{await api.toggleFavorite(x['id'] as int);await refresh();})):null)];
 }
 List<Widget> portfolio(){
  if(work==null)return [Text(t('لا تتوفر بيانات مالية لهذا الحساب','No financial data available to this account'))];
  final contracts=list(work?['report']?['contracts']);return [
   Text(t('المشاريع','Projects'),style:Theme.of(context).textTheme.titleLarge),
   for(final p in list(work?['projects']))Card(child:ExpansionTile(title:Text('${p['name']}'),subtitle:Text('${p['location']}'),children:[for(final u in list(p['units']))card('${u['title']}','${u['status']} · ${u['price']} JOD',trailing:api.role=='customer'&&u['status']=='available'?button(t('حجز','Reserve'),()=>run(()async{await api.action('aqarak_workspace_write','reservation_create',{'property_id':u['id'],'note':''});await refresh();})):null)])),
   Text(t('استثماراتي','Investments')),for(final i in list(work?['investments']))card('${i['title']}','${i['commitment']} JOD · ${t('مدفوع','Paid')} ${i['paid']} · ${i['status']}'),
   Text(t('العقود والأقساط','Contracts and installments')),for(final c in contracts)Card(child:ExpansionTile(title:Text('${c['title']}'),subtitle:Text('${c['total']} JOD'),children:[for(final i in list(c['installments']))card('${i['due_date']}','${i['amount']} JOD · ${t('مدفوع','Paid')} ${i['paid']}')])),
   Text(t('المستندات','Documents')),for(final d in list(work?['documents']))card('${d['filename']}','${d['bytes']} bytes',trailing:IconButton(icon:const Icon(Icons.download),onPressed:()=>run(()=>download('aqarak_workspace_document',d['id'] as int)))),
   Text(t('الحجوزات','Reservations')),for(final r in list(work?['reservations']))card('#${r['id']}','${r['status']}',trailing:api.role=='customer'&&['pending','approved'].contains(r['status'])?button(t('إلغاء','Cancel'),()=>run(()async{await api.action('aqarak_workspace_write','reservation_cancel',{'id':r['id']});await refresh();})):null)];
 }
 List<Widget> communications(){
  if(contact==null)return [Text(t('غير متاح لهذا الحساب','Unavailable for this account'))];
  final people=list(contact?['contacts']),threads=list(contact?['threads']);
  if(thread==null)return [Text(t('المحادثات وتذاكر الدعم','Chats and support')),for(final p in people)card('${p['name']}','${p['role']}',trailing:button(t('محادثة','Chat'),()=>run(()async{final response=await api.action('aqarak_contact_write','thread_create',{'other':p['id'],'kind':'chat'});thread=response['id'] as int;contact=await api.contact(thread);}))),for(final p in people.where((x)=>x['role']=='manager'))button(t('طلب دعم','Support ticket'),()=>run(()async{final response=await api.action('aqarak_contact_write','thread_create',{'other':p['id'],'kind':'support','subject':t('طلب دعم','Support request')});thread=response['id'] as int;contact=await api.contact(thread);})),for(final x in threads)card('${x['subject']??x['kind']} #${x['id']}','${x['state']} · ${x['unread']}',onTap:()=>run(()async{thread=x['id'] as int;contact=await api.contact(thread);})) ,button(t('المكالمات','Calls'),()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>CallPage(api:api,ar:widget.ar))))];
  final rows=list(contact?['messages']);final selected=threads.where((x)=>x['id']==thread).firstOrNull;return [button(t('رجوع','Back'),()=>run(()async{if(recording){await recorder.cancel();voiceTimer?.cancel();recording=false;}setState((){thread=null;attachment=null;message.clear();});})),if(api.role=='manager'&&selected?['kind']=='support'&&selected?['state']!='closed')Wrap(spacing:8,children:[for(final state in ['open','resolved','closed'].where((x)=>x!=selected?['state']))button({'open':t('إعادة فتح','Reopen'),'resolved':t('تم الحل','Resolve'),'closed':t('إغلاق التذكرة','Close ticket')}[state]!,()=>run(()async{final approved=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(t('تأكيد تغيير حالة الدعم','Confirm ticket status')),content:Text(state),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(t('إلغاء','Cancel'))),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(t('تأكيد','Confirm')))]));if(approved!=true||!mounted||api.role!='manager')return;await api.action('aqarak_contact_write','support_state',{'id':thread,'state':state});contact=await api.contact(thread);} ))]),if(selected?['kind']=='chat'&&selected?['state']=='open')Row(children:[Expanded(child:button(t('صوت','Audio'),()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>CallPage(api:api,ar:widget.ar,thread:thread,mode:'audio'))))),Expanded(child:button(t('فيديو','Video'),()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>CallPage(api:api,ar:widget.ar,thread:thread,mode:'video')))))]),for(final m in rows)card(m['author']==contact?['actor']?t('أنت','You'):t('الطرف الآخر','Other person'),'${m['body']} ${m['filename']??''}',trailing:m['filename']!=null?IconButton(icon:const Icon(Icons.download),onPressed:()=>run(()=>download('aqarak_contact_attachment',m['id'] as int))):null),TextField(controller:message,maxLength:4000,decoration:InputDecoration(labelText:t('الرسالة','Message'))),Row(children:[Expanded(child:button(t('ملف','Attach'),()=>run(pick))),Expanded(child:button(recording?t('إيقاف التسجيل','Stop recording'):t('رسالة صوتية','Voice note'),()=>run(voice)))]),if(attachment!=null)card('${attachment!['filename']}','',trailing:IconButton(icon:const Icon(Icons.close),onPressed:()=>setState(()=>attachment=null))),button(t('إرسال','Send'),()=>run(()async{if(recording||(message.text.trim().isEmpty&&attachment==null))return;final payload={'thread_id':thread,'body':message.text,...?attachment};final fingerprint=jsonEncode(payload);await api.action('aqarak_contact_write','message_send',{...payload,'request_id':retryIds.id(fingerprint)});retryIds.acknowledge(fingerprint);message.clear();attachment=null;contact=await api.contact(thread);})),if(rows.isNotEmpty)button(t('تحديد كمقروء','Mark read'),()=>run(()async{await api.action('aqarak_contact_write','thread_read',{'id':thread,'through':rows.last['id']});contact=await api.contact(thread);}))];
 }
 List<Widget> notices()=>api.role=='admin'||contact==null?[Text(t('غير متاح لهذا الحساب','Unavailable for this account'))]:[
  button(t('الإشعارات والحملات والتفضيلات','Notices, campaigns and preferences'),()async{await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NoticePage(api:api,ar:widget.ar)));if(mounted&&api.session!=null)await run(refresh);}),
  Text(t('غير المقروءة: ','Unread: ')+list(contact?['events']).where((e)=>e['read_at']==null).length.toString())
 ];
}
class CallPage extends StatefulWidget {
 const CallPage({super.key,required this.api,required this.ar,this.thread,this.mode});
 final AqarakApi api;final bool ar;final int? thread;final String? mode;
 @override State<CallPage> createState()=>_CallPageState();
}
class _CallPageState extends State<CallPage>{
 final localView=RTCVideoRenderer(),remoteView=RTCVideoRenderer(),lifecycle=CallEpoch();
 RTCPeerConnection? pc;MediaStream? stream;Timer? timer;int? id,actor;
 late final int sessionEpoch;late final Future<void> initialization;
 bool ready=false,localInitialized=false,remoteInitialized=false,remoteSet=false,polling=false,negotiating=false,ending=false;
 String status='';List<Json> calls=[];
 String t(String a,String b)=>widget.ar?a:b;
 AqarakApi get api=>widget.api;
 bool get sessionAuthorized=>api.session!=null&&api.sessionGeneration==sessionEpoch;
 bool valid(int token)=>mounted&&sessionAuthorized&&lifecycle.valid(token);
 void check(int token){if(!valid(token))throw StateError('Call cancelled');}
 @override void initState(){super.initState();sessionEpoch=api.sessionGeneration;initialization=initialize();}
 Future<void> initialize()async{
  final token=lifecycle.token;
  try{
   await localView.initialize();localInitialized=true;check(token);
   await remoteView.initialize();remoteInitialized=true;check(token);
   actor=(await api.contact())['actor'] as int;check(token);
   setState(()=>ready=true);
   timer=Timer.periodic(const Duration(seconds:2),(_)=>unawaited(refresh()));
   if(widget.thread!=null){unawaited(start());}else{unawaited(refresh());}
  }catch(e){if(valid(token))setState(()=>status=e.toString());}
 }
 Future<void> releaseStream(MediaStream? source)async{
  if(source==null)return;
  for(final track in source.getTracks()){try{await track.stop();}catch(_){}}
  try{await source.dispose();}catch(_){}
 }
 Future<void> closePeer(RTCPeerConnection? peer)async{try{await peer?.close();}catch(_){}}
 Future<void> detachMedia()async{
  final source=stream,peer=pc;stream=null;pc=null;remoteSet=false;
  if(mounted&&!lifecycle.closed&&ready){setState((){localView.srcObject=null;remoteView.srcObject=null;});}
  await Future.wait([releaseStream(source),closePeer(peer)]);
 }
 Future<RTCPeerConnection> setup(String mode,int token)async{
  check(token);
  final source=await navigator.mediaDevices.getUserMedia({'audio':true,'video':mode=='video'});
  if(!valid(token)){await releaseStream(source);throw StateError('Call cancelled');}
  stream=source;localView.srcObject=source;
  final peer=await createPeerConnection({'iceServers':[{'urls':'stun:stun.cloudflare.com:3478'}]});
  if(!valid(token)){await closePeer(peer);throw StateError('Call cancelled');}
  pc=peer;
  peer.onTrack=(event){if(valid(token)&&identical(pc,peer)&&event.streams.isNotEmpty){setState(()=>remoteView.srcObject=event.streams[0]);}};
  peer.onConnectionState=(state){if(valid(token)&&identical(pc,peer)){setState(()=>status=state.toString());}};
  for(final track in source.getTracks()){check(token);await peer.addTrack(track,source);}
  check(token);return peer;
 }
 Future<String> collect(RTCPeerConnection peer,RTCSessionDescription description,int token)async{
  check(token);await peer.setLocalDescription(description);
  for(var i=0;i<30;i++){
   check(token);
   if(await peer.getIceGatheringState()==RTCIceGatheringState.RTCIceGatheringStateComplete)break;
   await Future<void>.delayed(const Duration(milliseconds:200));
  }
  check(token);final sdp=(await peer.getLocalDescription())?.sdp;
  check(token);if(sdp==null||sdp.isEmpty)throw StateError('No call description');
  return sdp;
 }
 Future<void> remoteEnd(int? callId)async{
  if(callId==null||!sessionAuthorized)return;
  try{await api.action('aqarak_call_write','end',{'id':callId});}catch(_){}
 }
 bool get canBegin=>ready&&sessionAuthorized&&!lifecycle.closed&&!negotiating&&!ending&&id==null;
 Future<void> start()async{
  if(!canBegin||widget.thread==null||!['audio','video'].contains(widget.mode))return;
  final token=lifecycle.next();setState((){negotiating=true;status=t('جارٍ الاتصال','Connecting');});
  try{
   final peer=await setup(widget.mode!,token);
   final offer=await peer.createOffer();check(token);
   final sdp=await collect(peer,offer,token);check(token);
   final result=await api.action('aqarak_call_write','start',{'thread_id':widget.thread,'mode':widget.mode,'offer':sdp});
   final created=result['id'] as int;
   if(!valid(token)){await remoteEnd(created);return;}
   setState(()=>id=created);
  }catch(e){if(valid(token)){setState(()=>status=e.toString());await end(true,preserveStatus:true);}}
  finally{if(valid(token))setState(()=>negotiating=false);}
 }
 Future<void> accept(Json c)async{
  if(!canBegin||c['state']!='ringing'||c['callee']!=actor)return;
  final token=lifecycle.next(),callId=c['id'] as int;
  setState((){negotiating=true;id=callId;status=t('جارٍ قبول المكالمة','Accepting call');});
  try{
   final peer=await setup(c['mode'] as String,token);
   await peer.setRemoteDescription(RTCSessionDescription(c['offer'] as String,'offer'));
   check(token);remoteSet=true;
   final answer=await peer.createAnswer();check(token);
   final sdp=await collect(peer,answer,token);check(token);
   await api.action('aqarak_call_write','accept',{'id':callId,'answer':sdp});
   if(!valid(token)){await remoteEnd(callId);return;}
  }catch(e){if(valid(token)){setState(()=>status=e.toString());await end(true,preserveStatus:true);}}
  finally{if(valid(token))setState(()=>negotiating=false);}
 }
 Future<void> reject(Json c)async{
  if(!canBegin||c['state']!='ringing'||c['callee']!=actor)return;
  final token=lifecycle.next();setState(()=>negotiating=true);
  try{await api.action('aqarak_call_write','reject',{'id':c['id']});}
  catch(e){if(valid(token))setState(()=>status=e.toString());}
  finally{if(valid(token)){setState(()=>negotiating=false);unawaited(refresh());}}
 }
 Future<void> refresh()async{
  if(!mounted||lifecycle.closed||!ready||polling||negotiating||ending)return;
  if(!sessionAuthorized){timer?.cancel();await end(false);return;}
  final token=lifecycle.token,active=id;polling=true;
  try{
   final rows=list(await api.rpc('aqarak_call_read'));if(!valid(token)||negotiating||ending)return;
   final current=active==null?null:rows.where((c)=>c['id']==active).firstOrNull;
   if(active!=null&&(current==null||['ended','rejected'].contains(current['state']))){
    await end(false);if(mounted&&!lifecycle.closed&&sessionAuthorized)setState(()=>calls=rows);return;
   }
   final peer=pc;
   if(current!=null&&current['state']=='accepted'&&!remoteSet&&current['answer']!=null&&peer!=null){
    await peer.setRemoteDescription(RTCSessionDescription(current['answer'] as String,'answer'));
    if(!valid(token)||!identical(pc,peer))return;
    remoteSet=true;
   }
   if(valid(token))setState(()=>calls=rows);
  }catch(e){if(valid(token))setState(()=>status=e.toString());}
  finally{polling=false;}
 }
 Future<void> end(bool signal,{bool preserveStatus=false})async{
  if(ending||lifecycle.closed)return;
  lifecycle.cancel();final token=lifecycle.token,old=id;
  id=null;negotiating=false;ending=true;
  if(mounted)setState((){if(!preserveStatus)status=t('انتهت المكالمة','Call ended');});
  // Stop the local microphone/camera independently of network availability.
  await detachMedia();
  if(signal)await remoteEnd(old);
  if(mounted&&lifecycle.valid(token))setState(()=>ending=false);
 }
 @override void dispose(){
  lifecycle.close();timer?.cancel();final old=id;id=null;
  unawaited(remoteEnd(old));unawaited(detachMedia());
  unawaited(initialization.then((_)async{
   if(localInitialized){try{await localView.dispose();}catch(_){}}
   if(remoteInitialized){try{await remoteView.dispose();}catch(_){}}
  }));
  super.dispose();
 }
 @override Widget build(BuildContext context)=>Scaffold(
  appBar:AppBar(title:Text(t('المكالمات','Calls'))),
  body:ListView(padding:const EdgeInsets.all(16),children:[
   Text(status),if(negotiating||ending)const LinearProgressIndicator(),
   if(ready)SizedBox(height:180,child:RTCVideoView(remoteView)),
   if(ready)SizedBox(height:100,child:RTCVideoView(localView,mirror:true)),
   if(ready)FilledButton(onPressed:ending||(!negotiating&&id==null&&pc==null)?null:()=>end(true),child:Text(t('إنهاء','Hang up'))),
   for(final c in calls)ListTile(title:Text('#'+c['id'].toString()+' '+c['mode'].toString()+' '+c['state'].toString()),
    trailing:c['state']=='ringing'&&c['callee']==actor&&canBegin?Wrap(children:[TextButton(onPressed:()=>accept(c),child:Text(t('قبول','Accept'))),TextButton(onPressed:()=>reject(c),child:Text(t('رفض','Reject')))]):null)
  ]));
}
