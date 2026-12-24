import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

typedef OfflineRequest = Future<Map<String,dynamic>> Function(String,String,Map<String,dynamic>?);
class OfflinePeople extends ChangeNotifier {
  OfflinePeople({required this.request, required this.isCurrent, required this.scope, required this.isNetworkError});
  final OfflineRequest request;
  final bool Function() isCurrent;
  final bool Function(Object) isNetworkError;
  final String scope;
  final _storage=const FlutterSecureStorage();
  Timer? _timer;
  bool _closed=false,_syncing=false,_saving=false;
  bool online=true,ready=false;
  int pending=0;
  String? issue;
  String get _prefix=>'ide_offline_v1_${scope}_';
  String get _cache=>'${_prefix}options';
  String get _queue=>'${_prefix}registration_';
  List<Map<String,dynamic>> cities=[];
  bool get active=>!_closed&&isCurrent();
  void _notify(){if(active)notifyListeners();}
  List<Map<String,dynamic>> _rows(dynamic v)=>(v is List?v:const []).whereType<Map>().map((m)=>Map<String,dynamic>.from(m)).toList();
  Future<void> start() async {
    try{
      final raw=await _storage.read(key:_cache);
      if(!active)return;
      if(raw!=null)cities=_rows(jsonDecode(raw));
      ready=cities.isNotEmpty;
      await _count();
    }catch(_){issue='Armazenamento local indisponível.';}
    if(!active)return;
    _notify();
    unawaited(refresh());
    _timer=Timer.periodic(const Duration(seconds:20),(_){unawaited(sync());if(!ready)unawaited(refresh());});
  }
  Future<void> refresh() async {
    if(!active)return;
    try{
      final result=await request('/pessoas/destinos/offline','GET',null);
      if(!active)return;
      final rows=_rows(result['cidades']);
      await _storage.write(key:_cache,value:jsonEncode(rows));
      if(!active)return;
      cities=rows;ready=rows.isNotEmpty;online=true;_notify();
    }catch(e){if(active){if(isNetworkError(e)){online=false;}else{issue='Não foi possível preparar o cadastro offline.';}_notify();}}
    await sync();
  }
  Future<void> _count()async{
    final all=await _storage.readAll();
    if(active){pending=all.keys.where((k)=>k.startsWith(_queue)).length;_notify();}
  }
  Future<List<Map<String,dynamic>>> readOptions(String path)async{
    if(!active)throw StateError('Sessão alterada.');
    if(path=='/pessoas/destinos/cidades'&&ready)return cities;
    if(path.startsWith('/pessoas/destinos/origens/')&&ready){
      final id=path.split('/').last;
      final row=cities.where((c)=>c['id'].toString()==id).firstOrNull;
      return _rows(row?['origens']);
    }
    throw StateError('Conecte-se para preparar as opções de cadastro.');
  }
  String _uuid(){
    final r=Random.secure(),b=List<int>.generate(16,(_)=>r.nextInt(256));
    b[6]=(b[6]&15)|64;b[8]=(b[8]&63)|128;
    final h=b.map((n)=>n.toRadixString(16).padLeft(2,'0')).join();
    return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-${h.substring(16,20)}-${h.substring(20)}';
  }
  Future<void> save(Map<String,dynamic> body)async{
    if(!active||!ready||_saving)throw StateError('Cadastro offline indisponível.');
    _saving=true;
    try{
      final id=_uuid();
      final payload={...body,'offline_id':id};
      if(body['autoriza_dados']!=true){
        try{
          await request('/pessoas','POST',payload);
          if(active){online=true;_notify();}
          return;
        }catch(e){
          if(isNetworkError(e)){
            if(active){online=false;_notify();}
            throw const FormatException('Sem conexão. Se a pessoa autorizou o uso dos dados, marque a opção de autorização abaixo. Caso contrário, conecte-se à internet para cadastrar sem armazenamento local.');
          }
          rethrow;
        }
      }
      await _storage.write(key:'$_queue$id',value:jsonEncode(payload));
      if(active){pending++;_notify();unawaited(sync());}
    }finally{_saving=false;}
  }
  Future<void> sync()async{
    if(!active||_syncing)return;
    _syncing=true;_notify();
    try{
      final all=await _storage.readAll();
      if(!active)return;
      final keys=all.keys.where((k)=>k.startsWith(_queue)).toList();
      if(keys.isEmpty){
        await request('/health','GET',null);
        if(active){online=true;issue=null;}
      }
      for(final key in keys){
        if(!active)return;
        try{
          final body=Map<String,dynamic>.from(jsonDecode(all[key]!) as Map);
          await request('/pessoas','POST',body);
          if(!active)return;
          await _storage.delete(key:key);
          online=true;issue=null;
        }catch(e){
          if(!active)return;
          if(isNetworkError(e)){online=false;break;}
          issue='Há cadastro pendente que exige revisão: ${e.toString()}';
          break;
        }
      }
      await _count();
    }catch(e){if(active){if(isNetworkError(e)){online=false;}else{issue='Não foi possível acessar ou sincronizar os cadastros locais.';}}}
    finally{_syncing=false;_notify();}
  }
  bool get syncing=>_syncing;
  @override
  void dispose(){_closed=true;_timer?.cancel();super.dispose();}
}
