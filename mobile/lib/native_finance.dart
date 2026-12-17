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
