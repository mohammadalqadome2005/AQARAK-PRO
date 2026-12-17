import 'package:flutter/material.dart';
import 'api.dart';
import 'staff_page.dart' show rows;

const campaignAudiences=['all','customer','employee','manager','accountant'];
const campaignKinds=['banner','offer','featured'];
const noticeRoles=['customer','employee','accountant','manager'];

Json validatedCampaign(Json fields){
  final title=(fields['title']??'').toString().trim(),body=(fields['body']??'').toString().trim();
  final start=DateTime.tryParse((fields['start_at']??'').toString()),end=DateTime.tryParse((fields['end_at']??'').toString());
  final zoned=RegExp(r'(Z|[+-]\d{2}:\d{2})$',caseSensitive:false);
  if(title.isEmpty||title.runes.length>160||body.isEmpty||body.runes.length>2000||start==null||end==null||!zoned.hasMatch(fields['start_at'].toString())||!zoned.hasMatch(fields['end_at'].toString())||!end.isAfter(start)||!campaignAudiences.contains(fields['audience'])||!campaignKinds.contains(fields['kind'])||fields['enabled'] is! bool)throw const FormatException('Invalid campaign details or dates; explicit timezone required');
  return {...fields,'title':title,'body':body,'start_at':start.toUtc().toIso8601String(),'end_at':end.toUtc().toIso8601String()};
}

class NoticePage extends StatefulWidget{
  const NoticePage({super.key,required this.api,required this.ar});
  final AqarakApi api;final bool ar;
  @override State<NoticePage> createState()=>_NoticePageState();
}
class _NoticePageState extends State<NoticePage>{
  Json? data,snapshot;bool busy=false;String error='',status='';
  late final int epoch;
  AqarakApi get api=>widget.api;
  bool get manager=>api.role=='manager';
  bool get allowed=>api.session!=null&&api.sessionGeneration==epoch&&noticeRoles.contains(api.role);
  String t(String ar,String en)=>widget.ar?ar:en;
  @override void initState(){super.initState();epoch=api.sessionGeneration;if(allowed)run(reload);}
  void guard({bool managerOnly=false}){if(!mounted||!allowed||(managerOnly&&!manager))throw StateError('Not authorized');}
  Future<void> reload()async{guard();final d=await api.contact();final s=manager?await api.snapshot():null;if(mounted&&allowed)setState((){data=d;snapshot=s;});}
  Future<void> run(Future<void> Function() job)async{
    if(busy||!mounted||!allowed)return;
    setState((){busy=true;error='';status='';});
    try{await job();}catch(e){if(mounted&&allowed)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> mutate(String action,Json payload,{bool managerOnly=false})async{
    guard(managerOnly:managerOnly);
    await api.action('aqarak_contact_write',action,payload);
    await saved();
  }
  Future<void> saved()async{
    if(!mounted||!allowed)return;
    setState(()=>status=t('تم الحفظ','Saved'));
    try{await reload();}catch(_){if(mounted&&allowed)setState((){data=null;error=t('تم الحفظ؛ أعد التحميل','Saved; reload required');});}
  }
  Future<bool> confirm(String title,String body)async{
    guard();
    return await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(title),content:Text(body),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(t('إلغاء','Cancel'))),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(t('تأكيد','Confirm')))]))==true;
  }
  Future<void> preferences(bool marketing,bool reminders)async=>mutate('preferences',{'marketing':marketing,'reminders':reminders});
  Future<void> campaign([Json? current])async{
    guard(managerOnly:true);
    final now=DateTime.now().toUtc();
    final values=<String,dynamic>{'title':current?['title']??'','body':current?['body']??'','start_at':current?['start_at']??now.toIso8601String(),'end_at':current?['end_at']??now.add(const Duration(days:7)).toIso8601String(),'audience':current?['audience']??'customer','kind':current?['kind']??'banner','enabled':current?['enabled']??false,'property_id':current?['property_id']?.toString()??''};
    final key=GlobalKey<FormState>();
    final result=await showDialog<Json>(context:context,builder:(ctx)=>StatefulBuilder(builder:(context,update)=>AlertDialog(
      title:Text(current==null?t('حملة جديدة','New campaign'):t('تعديل الحملة','Edit campaign')),
      content:SizedBox(width:450,child:Form(key:key,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        for(final field in {'title':t('العنوان','Title'),'body':t('المحتوى','Content'),'start_at':t('البداية ISO-8601 مع المنطقة الزمنية','Start ISO-8601 with timezone'),'end_at':t('النهاية ISO-8601 مع المنطقة الزمنية','End ISO-8601 with timezone'),'property_id':t('معرف عقار اختياري','Optional property ID')}.entries)
          TextFormField(initialValue:values[field.key].toString(),maxLength:field.key=='title'?160:field.key=='body'?2000:null,maxLines:field.key=='body'?4:1,decoration:InputDecoration(labelText:field.value),validator:(v)=>field.key!='property_id'&&(v??'').trim().isEmpty?t('مطلوب','Required'):null,onSaved:(v)=>values[field.key]=(v??'').trim()),
        DropdownButtonFormField<String>(value:values['audience'] as String,decoration:InputDecoration(labelText:t('الجمهور','Audience')),items:[for(final x in campaignAudiences)DropdownMenuItem(value:x,child:Text(x))],onChanged:(v)=>update(()=>values['audience']=v)),
        DropdownButtonFormField<String>(value:values['kind'] as String,decoration:InputDecoration(labelText:t('النوع','Type')),items:[for(final x in campaignKinds)DropdownMenuItem(value:x,child:Text(x))],onChanged:(v)=>update(()=>values['kind']=v)),
        CheckboxListTile(value:values['enabled'] as bool,title:Text(t('تفعيل الحملة','Enable campaign')),onChanged:(v)=>update(()=>values['enabled']=v??false))
      ])))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(t('إلغاء','Cancel'))),FilledButton(onPressed:(){if(key.currentState!.validate()){key.currentState!.save();Navigator.pop(ctx,Map<String,dynamic>.from(values));}},child:Text(t('متابعة','Continue')))]
    )));
    if(result==null)return;
    final raw=result['property_id'].toString();
    final pid=raw.isEmpty?null:int.tryParse(raw);
    if(raw.isNotEmpty&&(pid==null||!rows(snapshot?['payload']?['properties']).any((x)=>x['id']==pid)))throw const FormatException('Choose an existing property ID');
    final payload=validatedCampaign({...result,'property_id':pid,if(current!=null)'id':current['id']});
    if(!await confirm(t('حفظ الحملة','Save campaign'),payload['title'].toString()+' · '+payload['audience'].toString()+' · '+(payload['enabled']==true?t('مفعلة','Enabled'):t('مسودة','Draft'))))return;
    await mutate('campaign_save',payload,managerOnly:true);
  }
  Future<void> announcement()async{
    guard(managerOnly:true);
    final contacts=rows(data?['contacts']).where((x)=>noticeRoles.contains(x['role'])).toList();
    final key=GlobalKey<FormState>();String target='role:customer',title='';
    final result=await showDialog<Json>(context:context,builder:(ctx)=>StatefulBuilder(builder:(context,update)=>AlertDialog(
      title:Text(t('إعلان داخلي','In-app announcement')),
      content:Form(key:key,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text(t('استخدم عنواناً عاماً دون بيانات شخصية أو مالية.','Use a generic title without personal or financial data.')),
        TextFormField(decoration:InputDecoration(labelText:t('العنوان','Title')),maxLength:160,validator:(v)=>(v??'').trim().isEmpty?t('مطلوب','Required'):null,onSaved:(v)=>title=(v??'').trim()),
        DropdownButtonFormField<String>(value:target,isExpanded:true,decoration:InputDecoration(labelText:t('المستلم','Recipient')),items:[for(final role in noticeRoles)DropdownMenuItem(value:'role:'+role,child:Text(t('الدور: ','Role: ')+role)),for(final x in contacts)DropdownMenuItem(value:'id:'+x['id'].toString(),child:Text(x['name'].toString(),overflow:TextOverflow.ellipsis))],onChanged:(v)=>update(()=>target=v!))
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(t('إلغاء','Cancel'))),FilledButton(onPressed:(){if(key.currentState!.validate()){key.currentState!.save();Navigator.pop(ctx,{'target':target,'title':title});}},child:Text(t('متابعة','Continue')))]
    )));
    if(result==null)return;
    final value=result['target'] as String;final role=value.startsWith('role:')?value.substring(5):null;
    final recipient=role==null?int.parse(value.substring(3)):null;
    if(!await confirm(t('إرسال الإعلان','Send announcement'),result['title'].toString()+'\n'+value))return;
    guard(managerOnly:true);
    // This RPC is not idempotent; never auto-retry transport failures.
    await api.rpc('aqarak_notice_send',{'p_recipient':recipient,'p_role':role,'p_title':result['title']});
    await saved();
  }
  Future<void> openEvent(Json e)async{
    guard();
    final title=e['kind']=='announcement'?(await api.rpc('aqarak_notice_read',{'p_id':e['entity_id']})).toString():label(e['kind'].toString())+' #'+e['entity_id'].toString();
    if(!mounted||!allowed)return;
    await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:Text(t('الإشعار','Notice')),content:Text(title),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(t('إغلاق','Close')))]));
    if(e['read_at']==null)await mutate('event_read',{'id':e['id']});
  }
  String label(String kind)=>{'announcement':t('إعلان','Announcement'),'message':t('رسالة','Message'),'campaign':t('حملة','Campaign'),'support':t('الدعم','Support'),'installment_due':t('قسط مستحق','Installment due'),'installment_overdue':t('قسط متأخر','Overdue installment')}[kind]??kind;
  Future<void> viewCampaign(Json c)async{
    guard();
    if(manager)return campaign(c);
    await api.action('aqarak_contact_write','campaign_view',{'id':c['id']});
    if(!mounted||!allowed)return;
    final clicked=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(c['title'].toString()),content:SingleChildScrollView(child:Text(c['body'].toString())),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(t('إغلاق','Close'))),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(t('مهتم','Interested')))]))==true;
    if(clicked)await mutate('campaign_click',{'id':c['id']});
  }
  @override Widget build(BuildContext context){
    if(!allowed)return Scaffold(appBar:AppBar(),body:Center(child:Text(t('غير مصرح','Not authorized'))));
    final prefs=data?['preferences'] as Map?;
    return Scaffold(appBar:AppBar(title:Text(t('الإشعارات والحملات','Notices and campaigns')),actions:[IconButton(tooltip:t('تحديث','Refresh'),onPressed:busy?null:()=>run(reload),icon:const Icon(Icons.refresh))]),body:SafeArea(child:ListView(padding:const EdgeInsets.all(16),children:[
      if(busy)const LinearProgressIndicator(),
      if(error.isNotEmpty)Text(error,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      if(status.isNotEmpty)Text(status),
      if(data!=null)...[
        Text(t('تفضيلات الإشعارات داخل التطبيق','In-app notification preferences'),style:Theme.of(context).textTheme.titleLarge),
        SwitchListTile(title:Text(t('التسويق','Marketing')),value:prefs?['marketing']!=false,onChanged:busy?null:(v)=>run(()=>preferences(v,prefs?['reminders']!=false))),
        SwitchListTile(title:Text(t('التذكيرات','Reminders')),value:prefs?['reminders']!=false,onChanged:busy?null:(v)=>run(()=>preferences(prefs?['marketing']!=false,v))),
        if(prefs?['reminders']!=false)OutlinedButton(onPressed:busy?null:()=>run(()async{guard();await api.rpc('aqarak_due_reminders');await reload();}),child:Text(t('تحديث التذكيرات','Refresh reminders'))),
        Text(t('تسليم إشعارات الخلفية غير مؤكد على الأجهزة بعد.','Background push delivery is not yet verified on devices.')),
        if(manager)Wrap(spacing:8,children:[FilledButton.tonal(onPressed:busy?null:()=>run(()=>campaign()),child:Text(t('حملة جديدة','New campaign'))),FilledButton.tonal(onPressed:busy?null:()=>run(announcement),child:Text(t('إرسال إعلان','Send announcement')))]),
        Text(t('الإشعارات','Notices'),style:Theme.of(context).textTheme.titleLarge),
        for(final e in rows(data?['events']))Card(child:ListTile(title:Text(label(e['kind'].toString())),subtitle:Text(e['created_at'].toString()),trailing:Icon(e['read_at']==null?Icons.mark_email_unread_outlined:Icons.done),onTap:busy?null:()=>run(()=>openEvent(e)))),
        Text(t('الحملات','Campaigns'),style:Theme.of(context).textTheme.titleLarge),
        for(final c in rows(data?['campaigns']))Card(child:ListTile(title:Text(c['title'].toString()),subtitle:Text(c['body'].toString()+(manager?'\n'+t('المشاهدات: ','Views: ')+c['views'].toString()+' · '+t('النقرات: ','Clicks: ')+c['clicks'].toString()+ ' · '+(c['enabled']==true?t('مفعلة','Enabled'):t('غير مفعلة','Disabled')):'')),onTap:busy?null:()=>run(()=>viewCampaign(c))))
      ]
    ])));
  }
}
