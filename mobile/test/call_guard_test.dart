import 'package:aqarak_mobile/call_guard.dart';
import 'package:aqarak_mobile/notice_counts.dart';
import 'package:flutter_test/flutter_test.dart';

void main(){
  test('foreground polling emits only new unread event IDs',(){
    final previous=[{'id':1,'read_at':null},{'id':2,'read_at':'now'}];
    final next=[...previous,{'id':3,'read_at':null},{'id':4,'read_at':'now'}];
    expect(unreadEvents(next),2);
    expect(newUnreadEvents(previous,next),1);
    expect(newUnreadEvents(next,next),0);
  });
  test('hangup invalidates outstanding media and signaling callbacks',(){
    final call=CallEpoch(),first=call.next();
    expect(call.valid(first),isTrue);
    call.cancel();
    expect(call.valid(first),isFalse);
    final second=call.next();
    expect(call.valid(second),isTrue);
    expect(call.valid(first),isFalse);
  });
  test('closing a call screen invalidates all late callbacks permanently',(){
    final call=CallEpoch(),token=call.next();
    call.close();
    expect(call.closed,isTrue);
    expect(call.valid(token),isFalse);
    expect(()=>call.next(),throwsStateError);
  });
}
