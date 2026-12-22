import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'users.dart';

class DevicePush {
  static const configured=bool.fromEnvironment('IDE_PUSH_ENABLED');
  static bool get supported=>configured&&!kIsWeb&&[TargetPlatform.android,TargetPlatform.iOS].contains(defaultTargetPlatform);
  StreamSubscription<String>? _refresh;
  String? _registered;
  bool _enabled=false;
  Future<void> _pending=Future.value();
  bool get enabled=>_enabled;
  Future<void> enable(UserRequest request)async{
    if(!supported)throw StateError('Notificações ainda não configuradas neste aplicativo.');
    if(Firebase.apps.isEmpty)await Firebase.initializeApp();
    final m=FirebaseMessaging.instance;
    final permission=await m.requestPermission();
    if(![AuthorizationStatus.authorized,AuthorizationStatus.provisional].contains(permission.authorizationStatus))throw StateError('Autorize as notificações nos ajustes do celular.');
    if(defaultTargetPlatform==TargetPlatform.iOS&&await m.getAPNSToken()==null)throw StateError('O iPhone ainda não disponibilizou o registro APNs. Tente novamente.');
    await m.setAutoInitEnabled(true);
    final token=await m.getToken();
    if(token==null)throw StateError('Não foi possível registrar o dispositivo.');
    await _refresh?.cancel();
    await _register(request,token);
    _enabled=true;
    _refresh=m.onTokenRefresh.listen((token){
      _pending=_pending.then((_)async{if(_enabled)await _register(request,token);}).catchError((Object _){});
    });
  }
  Future<void> _register(UserRequest request,String token)async{
    final previous=_registered;
    await request('/nivel4/push/dispositivo','PUT',{'token':token,'plataforma':defaultTargetPlatform==TargetPlatform.iOS?'ios':'android'});
    _registered=token;
    if(previous!=null&&previous!=token)await request('/nivel4/push/dispositivo','DELETE',{'token':previous});
  }
  Future<void> disable(UserRequest request)async{
    _enabled=false;
    await _refresh?.cancel();_refresh=null;
    await _pending;
    final token=_registered;
    if(token!=null)await request('/nivel4/push/dispositivo','DELETE',{'token':token});
    _registered=null;
    if(supported&&Firebase.apps.isNotEmpty){
      await FirebaseMessaging.instance.setAutoInitEnabled(false);
      await FirebaseMessaging.instance.deleteToken();
    }
  }
  void dispose(){_enabled=false;unawaited(_refresh?.cancel());}
}
