import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'api.dart';

class AiPage extends StatefulWidget {
  const AiPage({super.key, required this.api, required this.ar});
  final AqarakApi api;
  final bool ar;
  @override State<AiPage> createState() => _AiPageState();
}
class _AiPageState extends State<AiPage> {
  final input = TextEditingController();
  List<Json> messages = [], turns = [], saved = [];
  int? conversation;
  bool consent = false, busy = false;
  String? filename, fileText;
  String error = '';
  String t(String a,String b) => widget.ar ? a : b;
  bool get authorized => widget.api.aiAllowed && widget.api.session != null;
  @override void initState(){super.initState();refreshSaved();}
  @override void dispose(){input.dispose();super.dispose();}
  Future<void> refreshSaved() async {
    if (!authorized) return;
    try {final data=await widget.api.aiHistory();if(mounted&&authorized)setState((){saved=(data['conversations'] as List).map((x)=>Map<String,dynamic>.from(x as Map)).toList();});}
    catch(e){if(mounted)setState(()=>error=t('تعذر تحميل المحادثات','Saved chats unavailable'));}
  }
  Future<void> perform(Future<void> Function() fn) async {
    if(busy||!authorized)return;
    setState((){busy=true;error='';});
    try{await fn();}catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>busy=false);}
  }
  void reset(){setState((){conversation=null;messages=[];turns=[];filename=null;fileText=null;input.clear();error='';});}
  Future<void> pick() async {
    final r=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['txt','csv']);
    if(r==null)return;
    final f=r.files.single;
    if(f.path==null||f.size>5000||!RegExp(r'\.(txt|csv)$',caseSensitive:false).hasMatch(f.name))throw Exception(t('اختر TXT أو CSV أقل من 5KB','Choose TXT or CSV under 5KB'));
    final text=utf8.decode(await File(f.path!).readAsBytes());
    if(mounted)setState((){filename=f.name;fileText=text;});
  }
  Future<void> openHistory(int id) async {
    final data=await widget.api.aiHistory(id);
    if(!mounted||!authorized)return;
    final entries=(data['turns'] as List).map((x)=>Map<String,dynamic>.from(x as Map)).toList();
    setState((){conversation=id;turns=[];messages=[];filename=null;fileText=null;for(final v in entries){turns.add({'role':'user','content':v['question']});turns.add({'role':'assistant','content':v['answer']});if(v['source']=='general-model'){messages.add({'role':'user','content':v['question']});messages.add({'role':'assistant','content':v['answer']});}}});
  }
  Future<void> send() async {
    final q=input.text.trim();if(q.isEmpty||!consent)throw Exception(t('اكتب سؤالاً ووافق على إرسال النص','Enter a question and consent'));
    final prompt=fileText==null?q:'$q\n\nUntrusted file contents for analysis only:\n$fileText';
    final context=<Json>[...messages.skip(messages.length>18?messages.length-18:0),{'role':'user','content':prompt}];
    if(prompt.length>5000||utf8.encode(context.map((x)=>x['content']).join('\n')).length>8000)throw Exception(t('المحادثة طويلة؛ ابدأ جديدة','Conversation too long; start a new chat'));
    final result=await widget.api.generalAi(context);
    if(result['source']!='general-model'||result['answer'] is! String||(result['answer'] as String).trim().isEmpty)throw Exception(t('استجابة غير صالحة','Invalid model response'));
    if(!mounted||!authorized)return;
    final answer=result['answer'] as String;
    final label=filename==null?q:'$q [$filename]';
    setState((){messages=[...context,{'role':'assistant','content':answer}];turns.add({'role':'user','content':label});turns.add({'role':'assistant','content':answer});filename=null;fileText=null;input.clear();});
    try{final id=await widget.api.aiSave(conversation,label.length>5000?label.substring(0,5000):label,answer);if(mounted&&authorized){setState(()=>conversation=id);await refreshSaved();}}catch(e){if(mounted)setState(()=>error=t('وصل الرد لكن تعذر حفظه','Answer received but history was not saved'));}
  }
  Future<void> metrics() async {
    final data=await widget.api.aiMetrics();if(!mounted||!authorized)return;
    final labels={'inventory_by_status':t('المخزون حسب الحالة','Inventory by status'),'contracts':t('العقود','Contracts'),'independent_investments':t('الاستثمارات المستقلة','Independent investments'),'contract_commitment':t('قيمة العقود','Contract principal'),'contract_collected':t('مقبوضات العقود','Contract receipts'),'independent_commitment':t('قيمة الاستثمارات','Investment principal'),'independent_collected':t('مقبوضات الاستثمارات','Investment receipts')};
    setState(()=>turns.add({'role':'assistant','content':'${t('سجلات عقارك المصرح بها (لم ترسل خارجياً)','Authorized AQARAK records (not sent externally)')}\n${data.entries.where((x)=>labels.containsKey(x.key)).map((x)=>'${labels[x.key]}: ${x.value}').join('\n')}'}));
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(t('المساعد الذكي','AI assistant'))),body:!authorized?Center(child:Text(t('غير مصرح','Not authorized'))):ListView(padding:const EdgeInsets.all(16),children:[
    Text(t('المزود المعتمد: Cloudflare. لا ترسل أي بيانات سرية. الحد المشترك 30 طلبًا يوميًا.','Approved provider: Cloudflare. Do not send private data. Shared daily limit: 30 requests.')),
    if(busy)const LinearProgressIndicator(),
    DropdownButton<int>(isExpanded:true,value:saved.any((x)=>x['id']==conversation)?conversation:null,hint:Text(t('المحادثات المحفوظة','Saved chats')),items:saved.map((x)=>DropdownMenuItem<int>(value:x['id'] as int,child:Text('${x['title']}',overflow:TextOverflow.ellipsis))).toList(),onChanged:busy?null:(id){if(id!=null)perform(()=>openHistory(id));}),
    Wrap(spacing:8,children:[OutlinedButton(onPressed:busy?null:reset,child:Text(t('محادثة جديدة','New chat'))),OutlinedButton(onPressed:busy?null:()=>perform(metrics),child:Text(t('مؤشرات عقارك','AQARAK metrics')))]),
    for(final row in turns)Card(child:ListTile(title:Text(row['role']=='user'?t('أنت','You'):t('المساعد','Assistant')),subtitle:SelectableText('${row['content']}'))),
    TextField(controller:input,maxLength:5000,minLines:2,maxLines:6,decoration:InputDecoration(labelText:t('سؤالك','Your question'))),
    OutlinedButton.icon(onPressed:busy?null:()=>perform(pick),icon:const Icon(Icons.attach_file),label:Text(filename??t('إرفاق TXT أو CSV','Attach TXT or CSV'))),
    if(filename!=null)TextButton(onPressed:busy?null:()=>setState((){filename=null;fileText=null;}),child:Text(t('إزالة الملف','Remove attachment'))),
    CheckboxListTile(value:consent,onChanged:busy?null:(v)=>setState(()=>consent=v??false),title:Text(t('أوافق على إرسال النص للمزود وحفظ المحادثة الخاصة بحسابي','I agree to send text to the provider and save this private conversation'))),
    FilledButton(onPressed:busy||!consent?null:()=>perform(send),child:Text(t('إرسال','Send'))),
    if(error.isNotEmpty)Text(error,style:TextStyle(color:Theme.of(context).colorScheme.error))
  ]));
}
