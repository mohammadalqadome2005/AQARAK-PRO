import 'api.dart';

int unreadEvents(List<Json> rows)=>rows.where((e)=>e['read_at']==null).length;

/// Emit only genuinely new unread events; polling never recreates acknowledgements.
int newUnreadEvents(List<Json> previous,List<Json> next){
  final known=previous.map((e)=>e['id']).toSet();
  return next.where((e)=>e['id']!=null&&!known.contains(e['id'])&&e['read_at']==null).length;
}
