import 'dart:math';

String secureRequestId(){
  final random=Random.secure();
  final bytes=List<int>.generate(16,(_)=>random.nextInt(256));
  bytes[6]=(bytes[6]&15)|64;bytes[8]=(bytes[8]&63)|128;
  final s=bytes.map((x)=>x.toRadixString(16).padLeft(2,'0')).join();
  return [s.substring(0,8),s.substring(8,12),s.substring(12,16),s.substring(16,20),s.substring(20)].join('-');
}

int parseFils(Object? raw){
  final value=raw is num?raw.toStringAsFixed(3):raw?.toString().trim()??'';
  final m=RegExp(r'^(\d{1,11})(?:\.(\d{1,3}))?$').firstMatch(value);
  if(m==null)throw const FormatException('Invalid JOD amount');
  return int.parse(m[1]!)*1000+int.parse((m[2]??'').padRight(3,'0'));
}
String decimalJod(int fils){
  if(fils<0)throw const FormatException('Negative JOD amount');
  return (fils~/1000).toString()+'.'+(fils%1000).toString().padLeft(3,'0');
}

class RetryIds{
  final Map<String,String> _ids={};
  String id(String fingerprint)=>_ids.putIfAbsent(fingerprint,secureRequestId);
  void acknowledge(String fingerprint)=>_ids.remove(fingerprint);
  void clear()=>_ids.clear();
}

class PortfolioTotals{
  const PortfolioTotals(this.commitment,this.collected);
  final int commitment,collected;
  int get outstanding=>commitment-collected;
  factory PortfolioTotals.fromReport(Map<String,dynamic> report){
    int total=0,paid=0;
    for(final c in (report['contracts'] as List? ?? [])){
      total+=parseFils(c['total']);
      for(final i in (c['installments'] as List? ?? [])){paid+=parseFils(i['paid']);}
    }
    // Contract-linked investments already contribute through the linked contract.
    for(final i in (report['independent_investments'] as List? ?? [])){
      if(i['status']=='cancelled'||i['contract_id']!=null)continue;
      total+=parseFils(i['commitment']);paid+=parseFils(i['paid']);
    }
    return PortfolioTotals(total,paid);
  }
}

DateTime strictCalendarDate(String value){
  if(!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value))throw const FormatException('Date must be YYYY-MM-DD');
  final date=DateTime.tryParse(value+'T00:00:00Z');
  if(date==null||date.toIso8601String().substring(0,10)!=value)throw const FormatException('Invalid calendar date');
  return date;
}

/// Schedule remains subject to the server's transactional unpaid-contract guard.
List<Map<String,dynamic>> parseContractSchedule(String source,Map<String,dynamic> contract){
  if(contract['archived_at']!=null||(contract['installments'] as List? ?? []).any((i)=>parseFils(i['paid'])>0||(i['receipts'] as List? ?? []).isNotEmpty)){
    throw const FormatException('Only unpaid non-archived contracts can be rescheduled');
  }
  final start=strictCalendarDate(contract['start_date'] as String);
  final end=contract['end_date']==null?null:strictCalendarDate(contract['end_date'] as String);
  final limit=DateTime.utc(start.year+30,start.month,start.day);
  final result=<Map<String,dynamic>>[];
  var total=0;DateTime? previous;
  for(final line in source.split(RegExp(r'\r?\n')).where((v)=>v.trim().isNotEmpty)){
    final fields=line.split(',').map((v)=>v.trim()).toList();
    if(fields.length!=2||result.length>=120)throw const FormatException('Use date,amount on each of 1–120 lines');
    final due=strictCalendarDate(fields[0]),amount=parseFils(fields[1]);
    if(amount<=0||due.isBefore(start)||due.isAfter(limit)||(end!=null&&due.isAfter(end))||(previous!=null&&due.isBefore(previous)))throw const FormatException('Invalid installment date or amount');
    previous=due;total+=amount;result.add({'due_date':fields[0],'amount':decimalJod(amount)});
  }
  if(result.isEmpty||total!=parseFils(contract['total']))throw const FormatException('Schedule must equal contract total');
  final down=parseFils(contract['down_payment']);
  if(down>0&&(result.first['due_date']!=contract['start_date']||parseFils(result.first['amount'])!=down))throw const FormatException('Keep the contractual down payment');
  return result;
}
