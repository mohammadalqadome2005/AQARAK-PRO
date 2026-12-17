import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'api.dart';
import 'native_finance.dart';

List<Json> rows(dynamic value)=>value is List?value.map((x)=>Map<String,dynamic>.from(x as Map)).toList():[];

/// Separate native staff workspace. The server remains the authority for every
/// mutation; never infer permission from record IDs supplied by a client.
class StaffPage extends StatefulWidget{
  const StaffPage({super.key,required this.api,required this.ar});
  final AqarakApi api;
  final bool ar;
  @override State<StaffPage> createState()=>_StaffPageState();
}
class _StaffPageState extends State<StaffPage>{
  Json? data,snapshot;
  bool busy=false;
  String error='',notice='';
  late final int generation;
  final retry=RetryIds();
  AqarakApi get api=>widget.api;
  bool get manager=>api.role=='manager';
  bool get authorized=>api.session!=null&&api.sessionGeneration==generation&&['manager','accountant'].contains(api.role);
  String t(String ar,String en)=>widget.ar?ar:en;
  List<Json> get projects=>rows(data?['projects']);
  List<Json> get contracts=>rows(data?['report']?['contracts']);
  List<Json> get investments=>rows(data?['investments']);
  List<Json> get reservations=>rows(data?['reservations']);
  List<Json> get properties=>rows(snapshot?['payload']?['properties']);
  List<Json> get deals=>rows(snapshot?['payload']?['deals']);
  @override void initState(){super.initState();generation=api.sessionGeneration;if(authorized)run(reload);}
  Future<void> reload()async{
    if(!authorized)throw StateError('Session changed');
    final w=await api.workspace();
    final s=manager?await api.snapshot():null;
    if(mounted&&authorized)setState((){data=w;snapshot=s;});
  }
  Future<void> run(Future<void> Function() job)async{
    if(busy||!authorized||!mounted)return;
    setState((){busy=true;error='';notice='';});
    try{await job();}catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>busy=false);}
  }
  void ensure(bool managerOnly){
    if(!mounted||!authorized||(managerOnly&&!manager))throw StateError('Not authorized');
  }
  Future<void> write(String rpc,String action,Json payload,{bool managerOnly=true})async{
    ensure(managerOnly);
    await api.action(rpc,action,payload);
    if(!mounted||!authorized)return;
    setState(()=>notice=t('تم الحفظ','Saved'));
    try{await reload();}catch(_){if(mounted)setState((){data=null;error=t('تم الحفظ؛ أعد تحميل البيانات قبل أي عملية أخرى','Saved; reload before another operation');});}
  }
  Future<Map<String,String>?> form(String title,Map<String,String> labels,{Map<String,String> initial=const {},Set<String> optional=const {},Set<String> numeric=const {},Set<String> multi=const {}})async{
    if(!mounted)return null;
    final values={for(final key in labels.keys)key:initial[key]??''};
    final key=GlobalKey<FormState>();
    return showDialog<Map<String,String>>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(title),content:SizedBox(width:460,child:Form(key:key,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        for(final field in labels.entries)Padding(padding:const EdgeInsets.only(bottom:10),child:TextFormField(
          initialValue:values[field.key],decoration:InputDecoration(labelText:field.value),
          keyboardType:numeric.contains(field.key)?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,
          maxLines:multi.contains(field.key)?4:1,
          validator:(s)=>!optional.contains(field.key)&&(s??'').trim().isEmpty?t('حقل مطلوب','Required'):null,
          onSaved:(s)=>values[field.key]=(s??'').trim()))
      ])))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(t('إلغاء','Cancel'))),FilledButton(onPressed:(){if(key.currentState!.validate()){key.currentState!.save();Navigator.pop(ctx,values);}},child:Text(t('متابعة','Continue')))]));
  }
  Future<Json?> pick(String title,List<Json> options,String Function(Json) name)async{
    if(!mounted)return null;
    if(options.isEmpty)throw Exception(t('لا توجد سجلات متاحة','No available records'));
    return showDialog<Json>(context:context,builder:(ctx)=>SimpleDialog(title:Text(title),children:[
      for(final option in options)SimpleDialogOption(onPressed:()=>Navigator.pop(ctx,option),child:Padding(padding:const EdgeInsets.all(8),child:Text(name(option)))),
      SimpleDialogOption(onPressed:()=>Navigator.pop(ctx),child:Text(t('إلغاء','Cancel')))]));
  }
  Future<bool> confirm(String title,String body)async{
    if(!mounted||!authorized)return false;
    return await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(title),content:Text(body),actions:[
      TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(t('إلغاء','Cancel'))),
      FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(t('تأكيد','Confirm')))]))==true;
  }
  String today()=>DateTime.now().toIso8601String().substring(0,10);
  String money(Object? raw)=>decimalJod(parseFils(raw))+' JOD';
  String name(Json x,String field)=>'#'+x['id'].toString()+' · '+(x[field]??'').toString();

  Future<void> project([Json? p])async{
    final result=await form(p==null?t('مشروع جديد','New project'):t('تعديل المشروع','Edit project'),{
      'name':t('اسم المشروع','Project name'),'location':t('الموقع','Location'),'developer':t('المطور','Developer'),
      if(p!=null)'description':t('الوصف','Description')
    },initial:p==null?{}:{for(final k in ['name','location','developer','description'])k:p[k]?.toString()??''},optional:{'description'},multi:{'description'});
    if(result==null)return;
    if(!await confirm(t('حفظ المشروع','Save project'),result['name']!))return;
    await write(p==null?'aqarak_expansion_write':'aqarak_workspace_write',p==null?'project_create':'project_edit',{...result,if(p!=null)'id':p['id']});
  }
  Future<void> linkUnit(Json project)async{
    final linked={for(final p in projects)for(final u in rows(p['units']))u['id']};
    final p=await pick(t('ربط عقار موجود','Link existing property'),properties.where((v)=>!linked.contains(v['id'])).toList(),(x)=>name(x,'title'));
    if(p==null||!await confirm(t('تأكيد الربط','Confirm link'),name(p,'title')+' → '+name(project,'name')))return;
    await write('aqarak_expansion_write','unit_link',{'project_id':project['id'],'property_id':p['id']});
  }
  Future<void> reservation(Json r,String status)async{
    if(!await confirm(t('طلب الحجز','Reservation'),name(r,'property_id')+' · '+(status=='approved'?t('قبول','Approve'):t('رفض','Reject'))))return;
    await write('aqarak_workspace_write','reservation_review',{'id':r['id'],'status':status});
  }
  Future<void> releaseReservation(Json r)async{
    final reason=await form(t('تحرير الحجز المعتمد','Release approved reservation'),{'reason':t('سبب التحرير (حتى 500 حرف)','Release reason (up to 500 characters)')},multi:{'reason'});
    if(reason==null)return;
    if(reason['reason']!.runes.length>500)throw const FormatException('Release reason too long');
    if(!await confirm(t('تأكيد تحرير الحجز','Confirm release'),name(r,'property_id')+' · '+reason['reason']!))return;
    await write('aqarak_workspace_write','reservation_release',{'id':r['id'],'reason':reason['reason']});
  }
  Future<void> reschedule(Json c)async{
    final initial=rows(c['installments']).map((i)=>i['due_date'].toString()+','+decimalJod(parseFils(i['amount']))).join('\n');
    final result=await form(t('إعادة جدولة عقد غير مدفوع','Reschedule unpaid contract'),{'schedule':t('كل سطر: YYYY-MM-DD,amount (JOD)','One line per installment: YYYY-MM-DD,amount (JOD)')},initial:{'schedule':initial},multi:{'schedule'});
    if(result==null)return;
    final schedule=parseContractSchedule(result['schedule']!,c);
    if(!await confirm(t('استبدال جدول الأقساط','Replace installment schedule'),name(c,'title')+' · '+schedule.length.toString()+' · '+money(c['total'])))return;
    await write('aqarak_workspace_write','contract_reschedule',{'id':c['id'],'schedule':schedule});
  }
  Future<void> investment()async{
    final customer=await pick(t('اختر العميل','Choose customer'),rows(data?['choices']).where((x)=>x['role']=='customer').toList(),(x)=>name(x,'name'));
    if(customer==null)return;
    final r=await form(t('استثمار مستقل جديد','New independent investment'),{'title':t('العنوان','Title'),'commitment':t('قيمة الالتزام بالدينار','Commitment (JOD)')},numeric:{'commitment'});
    if(r==null)return;
    final amount=parseFils(r['commitment']);
    if(amount<=0)throw const FormatException('Invalid amount');
    if(!await confirm(t('إضافة الاستثمار','Create investment'),r['title']!+' · '+decimalJod(amount)+' JOD'))return;
    await write('aqarak_workspace_write','investment_create',{'customer_account':customer['id'],'title':r['title'],'commitment':decimalJod(amount)});
  }
  Future<void> contract()async{
    final attached=contracts.map((x)=>x['deal_id']).toSet();
    final deal=await pick(t('صفقة قائمة','Existing deal'),deals.where((d)=>!attached.contains(d['id'])&&['sale','rent'].contains(d['kind'])).toList(),(x)=>name(x,'title')+' · '+x['kind'].toString()+' · '+x['amount'].toString()+' JOD');
    if(deal==null)return;
    final rent=deal['kind']=='rent';
    final kinds=rent?[{'id':'rent','label':t('إيجار','Rent')}]:[{'id':'sale','label':t('بيع','Sale')},{'id':'investment','label':t('استثمار','Investment')}];
    final kind=await pick(t('نوع العقد','Contract type'),kinds,(x)=>x['label'].toString());
    if(kind==null)return;
    final result=await form(t('جدول الأقساط','Installment plan'),{
      if(rent)'rental_total':t('إجمالي قيمة الإيجار المؤكدة','Confirmed total rent (JOD)'),
      'down_payment':t('الدفعة الأولى (JOD)','Down payment (JOD)'),
      'count':t('عدد الأقساط 0–120','Installments 0–120'),
      'months':t('التكرار بالشهور 1 أو 3 أو 12','Interval months: 1, 3 or 12'),
      'first_due':t('أول تاريخ استحقاق YYYY-MM-DD','First due date YYYY-MM-DD')
    },initial:{'down_payment':'0','count':'12','months':'1','first_due':today()},numeric:{'rental_total','down_payment','count','months'});
    if(result==null)return;
    final total=parseFils(rent?result['rental_total']:deal['amount']),down=parseFils(result['down_payment']);
    final count=int.tryParse(result['count']!),months=int.tryParse(result['months']!),due=result['first_due']!;
    if(total<=0||down>total||count==null||count<0||count>120||![1,3,12].contains(months)||due.isEmpty)throw const FormatException('Invalid installment plan');
    strictCalendarDate(due);
    if((total==down&&count!=0)||(total>down&&(count==0||count>total-down)))throw const FormatException('Invalid installment count');
    if(!await confirm(t('إنشاء العقد','Create contract'),name(deal,'title')+' · '+decimalJod(total)+' JOD'))return;
    await write('aqarak_expansion_write','contract_create',{'deal_id':deal['id'],'kind':kind['id'],'down_payment':decimalJod(down),'count':count,'months':months,'first_due':due,if(rent)'rental_total':decimalJod(total)});
  }
  Future<void> payment(Json record,bool independent)async{
    final balance=parseFils(record[independent?'commitment':'amount'])-parseFils(record['paid']);
    if(balance<=0)throw StateError('No outstanding balance');
    final r=await form(t('تسجيل مقبوض','Record receipt'),{'amount':t('المبلغ بالدينار الأردني','Amount (JOD)')},initial:{'amount':decimalJod(balance)},numeric:{'amount'});
    if(r==null)return;
    final amount=parseFils(r['amount']);
    if(amount<=0||amount>balance)throw const FormatException('Amount exceeds outstanding balance');
    final rpc=independent?'aqarak_workspace_write':'aqarak_expansion_write';
    final action=independent?'investment_payment':'payment_record';
    final key=independent?'investment_id':'installment_id';
    final fingerprint=action+':'+record['id'].toString()+':'+amount.toString();
    if(!await confirm(t('تأكيد تسجيل المقبوض','Confirm receipt'),decimalJod(amount)+' JOD · #'+record['id'].toString()))return;
    ensure(false);
    await api.action(rpc,action,{key:record['id'],'amount':decimalJod(amount),'request_id':retry.id(fingerprint)});
    retry.acknowledge(fingerprint);
    if(!mounted||!authorized)return;
    setState(()=>notice=t('تم تسجيل المقبوض','Receipt recorded'));
    try{await reload();}catch(_){if(mounted)setState((){data=null;error=t('تم تسجيل المقبوض؛ أعد تحميل البيانات','Receipt recorded; reload required');});}
  }
  Future<void> archive(Json c)async{
    if(!await confirm(t('أرشفة العقد','Archive contract'),name(c,'title')))return;
    await write('aqarak_expansion_write','contract_archive',{'contract_id':c['id']});
  }
  Future<void> upload(Json record,bool project)async{
    ensure(true);
    final result=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:project?['png','jpg','jpeg','webp']:['pdf','png','jpg','jpeg','webp','txt','csv']);
    if(result==null)return;
    final f=result.files.single;
    final mime={'pdf':'application/pdf','png':'image/png','jpg':'image/jpeg','jpeg':'image/jpeg','webp':'image/webp','txt':'text/plain','csv':'text/csv'}[f.name.toLowerCase().split('.').last];
    if(f.path==null||f.size<1||f.size>1048576||mime==null)throw const FormatException('Invalid file or exceeds 1 MiB');
    final bytes=await File(f.path!).readAsBytes();
    if(bytes.isEmpty||bytes.length>1048576)throw const FormatException('Invalid size');
    if(!await confirm(t('إرفاق المستند','Attach document'),f.name))return;
    await write('aqarak_workspace_write','document_upload',{(project?'project_id':'contract_id'):record['id'],'filename':f.name,'media_type':mime,'base64':base64Encode(bytes)});
  }
  Future<void> exportReport()async{
    ensure(false);
    final lines=<List<String>>[[t('المصدر','Source'),t('المعرف','ID'),t('العنوان','Title'),t('الالتزام JOD','Commitment JOD'),t('المقبوض JOD','Collected JOD'),t('المتبقي JOD','Outstanding JOD')]];
    for(final c in contracts){
      final p=rows(c['installments']).fold<int>(0,(s,i)=>s+parseFils(i['paid'])),total=parseFils(c['total']);
      lines.add([t('عقد','Contract'),c['id'].toString(),(c['title']??'').toString(),decimalJod(total),decimalJod(p),decimalJod(total-p)]);
    }
    for(final i in rows(data?['report']?['independent_investments'])){
      if(i['status']=='cancelled'||i['contract_id']!=null)continue;
      final total=parseFils(i['commitment']),paid=parseFils(i['paid']);
      lines.add([t('استثمار مستقل','Independent investment'),i['id'].toString(),(i['title']??'').toString(),decimalJod(total),decimalJod(paid),decimalJod(total-paid)]);
    }
    // Defend spreadsheet imports against formula injection from titles.
    String cell(String s){final sanitized=RegExp(r'^[\s]*[=+\-@]').hasMatch(s)?"'"+s:s;return '"'+sanitized.replaceAll('"','""')+'"';}
    final csv='\uFEFF'+lines.map((row)=>row.map(cell).join(',')).join('\r\n');
    if(!mounted||!authorized)return;
    final box=context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(ShareParams(files:[XFile.fromData(Uint8List.fromList(utf8.encode(csv)),mimeType:'text/csv')],fileNameOverrides:['aqarak-portfolio.csv'],sharePositionOrigin:box==null?null:box.localToGlobal(Offset.zero)&box.size));
  }
  Widget action(String label,Future<void> Function() job)=>FilledButton.tonal(onPressed:busy?null:()=>run(job),child:Text(label));
  Widget section(String ar,String en)=>Padding(padding:const EdgeInsets.only(top:16,bottom:4),child:Text(t(ar,en),style:Theme.of(context).textTheme.titleLarge));
  Widget detail(String title,String subtitle,List<Widget> actions)=>Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:Theme.of(context).textTheme.titleMedium),Text(subtitle),if(actions.isNotEmpty)Wrap(spacing:8,runSpacing:4,children:actions)])));
  @override Widget build(BuildContext context){
    if(!authorized)return Scaffold(appBar:AppBar(),body:Center(child:Text(t('غير مصرح','Not authorized'))));
    final report=data?['report'];
    final totals=report is Map?PortfolioTotals.fromReport(Map<String,dynamic>.from(report)):null;
    return Scaffold(appBar:AppBar(title:Text(t('إدارة المشاريع والمالية','Staff operations')),actions:[IconButton(tooltip:t('تحديث','Refresh'),onPressed:busy?null:()=>run(reload),icon:const Icon(Icons.refresh))]),body:SafeArea(child:ListView(padding:const EdgeInsets.all(16),children:[
      if(busy)const LinearProgressIndicator(),
      if(error.isNotEmpty)Text(error,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      if(notice.isNotEmpty)Text(notice),
      if(totals!=null)...[
        section('المؤشرات المالية','Financial indicators'),
        Text(t('التزامات العقود والاستثمار المستقل فقط؛ ليست أرباحاً أو عمولات.','Contract and independent investment commitments, not commissions or profit.')),
        detail(t('إجمالي الالتزامات','Total commitments'),decimalJod(totals.commitment)+' JOD',[]),
        detail(t('المقبوض','Collected'),decimalJod(totals.collected)+' JOD',[]),
        detail(t('المتبقي','Outstanding'),decimalJod(totals.outstanding)+' JOD',[action(t('تصدير CSV','Export CSV'),exportReport)]),
        if(manager)...[
          section('المشاريع','Projects'),action(t('مشروع جديد','New project'),()=>project()),
          for(final p in projects)detail(name(p,'name'),(p['location']??'').toString(),[
            action(t('تعديل','Edit'),()=>project(p)),action(t('ربط عقار','Link unit'),()=>linkUnit(p)),action(t('إرفاق صورة','Attach photo'),()=>upload(p,true))]),
          section('الحجوزات','Reservations'),
          for(final r in reservations)detail(name(r,'property_id'),r['status'].toString(),[
            if(r['status']=='pending')...[
              action(t('قبول','Approve'),()=>reservation(r,'approved')),action(t('رفض','Reject'),()=>reservation(r,'rejected'))],
            if(r['status']=='approved')action(t('تحرير الحجز','Release reservation'),()=>releaseReservation(r))]),
          section('إضافة عقد أو استثمار','Create contract or investment'),
          Wrap(spacing:8,children:[action(t('عقد جديد','New contract'),contract),action(t('استثمار مستقل جديد','New independent investment'),investment)])
        ],
        section('الأقساط والعقود','Installments and contracts'),
        for(final c in contracts)Card(child:ExpansionTile(title:Text(name(c,'title')),subtitle:Text(money(c['total'])),children:[
          if(manager)Wrap(spacing:8,children:[
            action(t('إرفاق مستند','Attach document'),()=>upload(c,false)),
            if(c['archived_at']==null&&rows(c['installments']).isNotEmpty&&rows(c['installments']).every((i)=>parseFils(i['paid'])==0&&rows(i['receipts']).isEmpty))action(t('إعادة الجدولة','Reschedule'),()=>reschedule(c)),
            if(c['archived_at']==null&&rows(c['installments']).every((i)=>parseFils(i['paid'])>=parseFils(i['amount'])))action(t('أرشفة العقد','Archive contract'),()=>archive(c))]),
          for(final i in rows(c['installments']))detail(i['due_date'].toString(),money(i['paid'])+' / '+money(i['amount']),[
            if(c['archived_at']==null&&parseFils(i['paid'])<parseFils(i['amount']))action(t('تسجيل مقبوض','Record receipt'),()=>payment(i,false))])
        ])),
        section('الاستثمارات المستقلة','Independent investments'),
        for(final i in investments.where((x)=>x['contract_id']==null))detail(name(i,'title'),money(i['paid'])+' / '+money(i['commitment']),[
          if(i['status']=='active'&&parseFils(i['paid'])<parseFils(i['commitment']))action(t('تسجيل مقبوض','Record receipt'),()=>payment(i,true)),
          if(manager&&i['status']=='active'&&parseFils(i['paid'])==parseFils(i['commitment']))action(t('إكمال الاستثمار','Complete investment'),()async{if(await confirm(t('إكمال الاستثمار','Complete investment'),name(i,'title')))await write('aqarak_workspace_write','investment_status',{'id':i['id'],'status':'completed'});}),
          if(manager&&i['status']=='active'&&parseFils(i['paid'])==0)action(t('إلغاء الاستثمار','Cancel investment'),()async{if(await confirm(t('إلغاء الاستثمار','Cancel investment'),name(i,'title')))await write('aqarak_workspace_write','investment_status',{'id':i['id'],'status':'cancelled'});})])
      ]
    ])));
  }
}
