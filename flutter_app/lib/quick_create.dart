import 'package:flutter/material.dart';
import 'users.dart';
import 'structure.dart';
import 'roles.dart';
import 'settings.dart';

bool canQuick(Map<String,dynamic> profile,String permission,{int maxLevel=3}){
  final n=userLevel(profile['nivel']);
  return n==1||(n>=2&&n<=maxLevel&&profile['permissoes'] is List&&(profile['permissoes'] as List).contains(permission));
}
Widget quickButton(String label,VoidCallback? action)=>Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:action,icon:const Icon(Icons.add_circle_outline,size:19),label:Text(label)));
Future<String?> quickCapture(BuildContext context,UserRequest request,String endpoint,Widget Function(UserRequest) builder)async{
  String? savedId;
  final ok=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>builder((path,method,body)async{
    final r=await request(path,method,body);
    if(method=='POST'&&path==endpoint){savedId=userId(r['id']);}
    if(method=='PUT'&&path.startsWith('$endpoint/')){savedId=path.substring(endpoint.length+1);}
    return r;
  }));
  return ok==true?savedId:null;
}
Future<String?> quickStructure(BuildContext context,UserList read,UserRequest request,Map<String,dynamic> profile,String kind,{String? city})async{
  final rows=await Future.wait([read('/estrutura/cidades'),read('/estrutura/responsaveis')]);
  if(!context.mounted)return null;
  return quickCapture(context,request,kind=='cidade'?'/estrutura/cidades':'/estrutura/congregacoes',(send)=>StructureForm(
    kind:kind,initial:{if(city!=null)'cidade_id':city},level:userLevel(profile['nivel']),cities:rows[0],users:rows[1],read:read,request:send,profile:profile,fixedCity:kind=='congregacao'?city:null));
}
Future<String?> quickUser(BuildContext context,UserList read,UserRequest request,Map<String,dynamic> profile,{String? city,int? preferredLevel,String manualLabel='Cadastro manual',bool forStructure=false})async{
  final rows=await Future.wait([read('/estrutura/cidades'),read('/cargos'),read(forStructure?'/estrutura/responsaveis':'/usuarios')]);
  if(!context.mounted)return null;
  final picked=await showDialog<Map<String,dynamic>>(context:context,barrierDismissible:false,builder:(_)=>ExistingPersonPicker(read:read,request:request,manualLabel:manualLabel,users:rows[2].where((u)=>userLevel(u['nivel'])>=1&&userLevel(u['nivel'])<=4&&(city==null||userId(u['cidade_id'])==city)).toList()));
  if(!context.mounted||picked==null)return null;
  if(picked['id']!=null){
    if(picked['ativo']==false)throw Exception('Reative este usuário no cadastro de equipes antes de vinculá-lo.');
    if(city!=null&&userId(picked['cidade_id'])!=city)throw Exception('Selecione uma pessoa da cidade do cadastro.');
    return userId(picked['id']);
  }
  return quickCapture(context,request,'/usuarios',(send)=>UserForm(initial:{...picked,if(city!=null)'cidade_id':city,if(preferredLevel!=null)'nivel':preferredLevel},profile:profile,cities:rows[0],cargos:rows[1],request:send,read:read,fixedCity:city));
}
Future<String?> quickRole(BuildContext context,UserList read,UserRequest request,Map<String,dynamic> profile,int level)async{
  final permissions=await read('/cargos/permissoes');
  if(!context.mounted)return null;
  return quickCapture(context,request,'/cargos',(send)=>RoleForm(initial:null,level:userLevel(profile['nivel']),permissions:permissions,request:send,editable:true,preferredLevel:level));
}
Future<String?> quickConfig(BuildContext context,UserRequest request,String type,String label)async{
  final name=await showDialog<String>(context:context,builder:(_)=>SettingNameForm(initial:'',title:label));
  if(name==null||!context.mounted)return null;
  final row=await request('/config','POST',{'tipo':type,'nome':name.trim()});
  return userId(row['id']);
}
