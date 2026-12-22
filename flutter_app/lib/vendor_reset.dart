import 'package:flutter/material.dart';
import 'users.dart';
class VendorReset extends StatefulWidget{
 const VendorReset({super.key,required this.request,required this.initialEmail});
 final UserRequest request;final String initialEmail;
 @override State<VendorReset> createState()=>_VendorResetState();
}
class _VendorResetState extends State<VendorReset>{
 late final email=TextEditingController(text:widget.initialEmail);
 final code=TextEditingController(),password=TextEditingController(),confirm=TextEditingController();
 bool sent=false,busy=false,done=false;String? error;
 @override void dispose(){email.dispose();code.dispose();password.dispose();confirm.dispose();super.dispose();}
 Future<void> submit()async{
 if(busy)return;
 if(sent&&(password.text.length<12||password.text!=confirm.text)){setState(()=>error='Use ao menos 12 caracteres e confirme a mesma senha.');return;}
 setState((){busy=true;error=null;});
 try{
 await widget.request(sent?'/auth/fornecedor/redefinir':'/auth/fornecedor/recuperar','POST',{'email':email.text.trim(),if(sent)...{'codigo':code.text.trim(),'senha':password.text}});
 if(mounted)setState((){if(sent){done=true;password.clear();confirm.clear();code.clear();}else{sent=true;}});
 }catch(e){if(mounted)setState(()=>error=e.toString());}
 finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(title:const Text('Recuperar senha do fornecedor'),content:SizedBox(width:420,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 if(done)const Text('Senha redefinida. Entre novamente com sua nova senha.')else...[
 TextField(controller:email,enabled:!busy&&!sent,keyboardType:TextInputType.emailAddress,decoration:const InputDecoration(labelText:'E-mail cadastrado')),
 if(sent)...[
 const Text('Se o e-mail estiver cadastrado, você receberá um código válido por 15 minutos. Confira também o spam.'),
 const SizedBox(height:12),TextField(controller:code,enabled:!busy,maxLength:8,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Código de 8 dígitos')),
 TextField(controller:password,enabled:!busy,obscureText:true,decoration:const InputDecoration(labelText:'Nova senha')),
 const SizedBox(height:12),TextField(controller:confirm,enabled:!busy,obscureText:true,decoration:const InputDecoration(labelText:'Confirmar senha')),
 TextButton(onPressed:busy?null:(){setState((){sent=false;error=null;code.clear();password.clear();confirm.clear();});},child:const Text('Solicitar outro código (após 5 minutos)')),
 ],
 if(error!=null)Text(error!),if(busy)const LinearProgressIndicator(),
 ],
 ]))),actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:Text(done?'Voltar ao login':'Cancelar')),if(!done)FilledButton(onPressed:busy?null:submit,child:Text(sent?'Redefinir senha':'Enviar código'))]));
}
