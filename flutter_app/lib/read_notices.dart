import 'package:flutter/material.dart';

/// A personal confirmation for older informational items without recorded reads.
Future<bool> confirmReadNotices(BuildContext context,int count)async=>
  await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
    title:const Text('Marcar informações como lidas?'),
    content:Text('Confirme se já leu os $count itens informativos exibidos. As informações ficarão no histórico disponível. Nenhuma tarefa ou solicitação será resolvida.'),
    actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),
      FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirmar'))],
  ))==true;
