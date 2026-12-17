/// An operation token prevents late camera, network and signaling callbacks from
/// reopening a call after the user hangs up or leaves the screen.
class CallEpoch {
  int _generation=0;
  bool _closed=false;
  int get token=>_generation;
  bool get closed=>_closed;
  bool valid(int token)=>!_closed&&token==_generation;
  int next(){if(_closed)throw StateError('Call page closed');return ++_generation;}
  void cancel(){_generation++;}
  void close(){_closed=true;_generation++;}
}
