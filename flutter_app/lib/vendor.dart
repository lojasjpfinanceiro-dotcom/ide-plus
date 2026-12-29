import 'package:flutter/material.dart';
import 'users.dart';
import 'vendor_organogram.dart';
import 'study.dart' show isoDate;

double vendorNumber(dynamic v)=>double.tryParse(v.toString().trim().replaceAll(',','.'))??0;
String vendorMoney(dynamic v){
  final p=vendorNumber(v).toStringAsFixed(2).split('.');
  final whole=p[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'),(_)=>'.');
  return 'R\$ $whole,${p[1]}';
}
String vendorDate(dynamic v){
  final p=(v?.toString().split('T').first??'').split('-');
  return p.length==3?'${p[2]}/${p[1]}/${p[0]}':'—';
}
const clientStates={'ATIVO':'Ativo','SUSPENSO':'Suspenso','CANCELADO':'Cancelado'};
const billStates={'ABERTA':'Em aberto','PAGA':'Paga','CANCELADA':'Cancelada'};
class VendorPage extends StatefulWidget{
  const VendorPage({super.key,required this.read,required this.request,required this.onChanged});
  final UserList read;
  final UserRequest request;
  final VoidCallback onChanged;
  @override
  State<VendorPage> createState()=>_VendorPageState();
}
class _VendorPageState extends State<VendorPage>{
  List<Map<String,dynamic>> clients=[],plans=[],bills=[];
  final search=TextEditingController();
  int tab=0;
  String status='TODOS',month='';
  bool loading=true,busy=false;
  String? error,notice;
  @override
  void initState(){super.initState();load();}
  @override
  void dispose(){search.dispose();super.dispose();}
  Future<void> load()async{
    setState((){loading=true;error=null;});
    try{
      final r=await Future.wait([widget.read('/fornecedor/clientes'),widget.read('/fornecedor/planos'),widget.read('/fornecedor/cobrancas')]);
      if(mounted){setState((){clients=r[0];plans=r[1];bills=r[2];});}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  Future<void> edit(String kind,[Map<String,dynamic>? row])async{
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>VendorForm(kind:kind,row:row,clients:clients,plans:plans,request:widget.request));
    if(mounted&&saved==true){widget.onChanged();await load();}
  }
  Future<void> changeBill(Map<String,dynamic> row,String target)async{
    final labels={'PAGA':'Registrar recebimento','ABERTA':'Reabrir cobrança','CANCELADA':'Cancelar cobrança'};
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(labels[target]!),content:Text('${row['cliente']} · ${vendorMoney(row['valor'])}\nConfirma a alteração de situação?'),actions:[
      TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Voltar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirmar'))]));
    if(!mounted||ok!=true)return;
    await mutate('/fornecedor/cobrancas/${row['id']}','PUT',{'status':target},'Situação atualizada.');
  }
  Future<void> mutate(String path,String method,Map<String,dynamic> body,String message)async{
    if(busy)return;
    setState((){busy=true;error=null;notice=null;});
    try{
      final r=await widget.request(path,method,body);
      if(mounted){setState(()=>notice=r.containsKey('geradas')?'${r['geradas']} cobrança(s) gerada(s).':message);widget.onChanged();await load();}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>busy=false);}}
  }
  Future<void> generate()async{
    final day=await showDialog<int>(context:context,builder:(_)=>const DueDayForm());
    if(!mounted||day==null)return;
    await mutate('/fornecedor/cobrancas/gerar','POST',{'dia_vencimento':day},'Cobranças geradas.');
  }
  bool matches(Map<String,dynamic> row,String key)=>row[key].toString().toLowerCase().contains(search.text.trim().toLowerCase());
  List<Map<String,dynamic>> get selectedBills=>bills.where((r)=>matches(r,'cliente')&&(month.isEmpty||r['competencia'].toString().startsWith(month))&&(status=='TODOS'||(status=='ATRASADA'?r['atrasada']==true:r['status']==status))).toList();
  @override
  Widget build(BuildContext context){
    final months=bills.map((r)=>r['competencia'].toString().split('T').first).where((s)=>s.length>=7).map((s)=>s.substring(0,7)).toSet().toList()..sort((a,b)=>b.compareTo(a));
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Administração do fornecedor',style:Theme.of(context).textTheme.headlineSmall),
      const Text('Denominações clientes, planos e recebíveis do IDE+.'),
      const SizedBox(height:12),
      Wrap(spacing:8,runSpacing:8,children:[
        for(var i=0;i<6;i++)ChoiceChip(label:Text(['Clientes','Planos','Recebíveis','Auditoria','Diagnóstico','Organograma'][i]),selected:tab==i,onSelected:busy?null:(_)=>setState((){tab=i;status='TODOS';search.clear();})),
        if(tab<3)FilledButton.icon(onPressed:busy||loading?null:()=>edit(['cliente','plano','cobranca'][tab]),icon:const Icon(Icons.add),label:Text(['Novo cliente','Novo plano','Nova cobrança'][tab])),
        if(tab==2)OutlinedButton.icon(onPressed:busy||loading?null:generate,icon:const Icon(Icons.calendar_month_outlined),label:const Text('Gerar mensalidades')),
      ]),
      const SizedBox(height:12),
      if(tab==3)VendorAudit(request:widget.request),
      if(tab==4)VendorDiagnostics(request:widget.request),
      if(tab==5)VendorOrganogram(request:widget.request),
      if(tab<3)...[
      TextField(controller:search,onChanged:(_)=>setState((){}),decoration:InputDecoration(labelText:'Buscar',prefixIcon:const Icon(Icons.search),suffixIcon:IconButton(onPressed:busy||loading?null:load,icon:const Icon(Icons.refresh)))),
      if(tab==2)...[
        const SizedBox(height:10),
        DropdownButtonFormField<String>(key:ValueKey(month),initialValue:months.contains(month)?month:'',isExpanded:true,decoration:const InputDecoration(labelText:'Competência'),items:[const DropdownMenuItem(value:'',child:Text('Todas')),for(final m in months)DropdownMenuItem(value:m,child:Text('${m.substring(5)}/${m.substring(0,4)}'))],onChanged:(v)=>setState(()=>month=v??'')),
        const SizedBox(height:10),
        Wrap(spacing:6,runSpacing:6,children:[for(final e in {'TODOS':'Todas','ABERTA':'Em aberto','ATRASADA':'Atrasadas','PAGA':'Pagas','CANCELADA':'Canceladas'}.entries)ChoiceChip(label:Text(e.value),selected:status==e.key,onSelected:(_)=>setState(()=>status=e.key))]),
        const SizedBox(height:8),
        Text('Total da seleção: ${vendorMoney(selectedBills.fold<double>(0,(s,r)=>s+vendorNumber(r['valor'])))} · ${selectedBills.length} cobrança(s)',style:const TextStyle(fontWeight:FontWeight.bold)),
      ],
      if(tab==0)Wrap(spacing:6,runSpacing:6,children:[for(final e in {'TODOS':'Todos',...clientStates}.entries)ChoiceChip(label:Text(e.value),selected:status==e.key,onSelected:(_)=>setState(()=>status=e.key))]),
      if(loading||busy)const LinearProgressIndicator(),
      if(error!=null)...[Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),TextButton(onPressed:busy||loading?null:load,child:const Text('Atualizar'))],
      if(notice!=null)Text(notice!),
      if(!loading)...[
        if(tab==0)for(final d in clients.where((d)=>matches(d,'nome')&&(status=='TODOS'||status==d['status'])))card(
          title:d['nome'].toString(),subtitle:'${clientStates[d['status']]??d['status']} · ${d['plano']??'Sem plano'}',
          details:['${d['congregacoes']} congregações · ${d['usuarios']} usuários','${d['email_admin']??'Sem e-mail de administrador'}'],
          actions:[OutlinedButton(onPressed:busy?null:()=>edit('cliente',d),child:const Text('Alterar')),TextButton(onPressed:busy?null:()=>edit('senha',d),child:const Text('Redefinir senha'))]),
        if(tab==1)for(final p in plans.where((p)=>matches(p,'nome')))card(
          title:p['nome'].toString(),subtitle:'${vendorMoney(p['preco_mensal'])}/mês · ${p['ativo']==true?'Ativo':'Inativo'}',
          details:['${p['max_congregacoes']??'Sem limite de'} congregações · ${p['clientes']} cliente(s)'],
          actions:[OutlinedButton(onPressed:busy?null:()=>edit('plano',p),child:const Text('Alterar'))]),
        if(tab==2)for(final b in selectedBills)card(title:b['cliente'].toString(),subtitle:'${vendorMoney(b['valor'])} · ${b['atrasada']==true?'Atrasada':billStates[b['status']]??b['status']}',
          details:['Competência: ${vendorDate(b['competencia'])} · Vencimento: ${vendorDate(b['vencimento'])}',if(b['pago_em']!=null)'Recebida em ${vendorDate(b['pago_em'])}'],
          actions:[
            if(b['status']=='ABERTA')FilledButton(onPressed:busy?null:()=>changeBill(b,'PAGA'),child:const Text('Receber')),
            if(b['status']!='ABERTA')OutlinedButton(onPressed:busy?null:()=>changeBill(b,'ABERTA'),child:const Text('Reabrir')),
            if(b['status']=='ABERTA')TextButton(onPressed:busy?null:()=>changeBill(b,'CANCELADA'),child:const Text('Cancelar cobrança')),
            if(b['status']=='ABERTA')TextButton(onPressed:busy?null:()=>edit('cobranca',b),child:const Text('Alterar')),
          ]),
        if((tab==0&&clients.isEmpty)||(tab==1&&plans.isEmpty)||(tab==2&&selectedBills.isEmpty))const Padding(padding:EdgeInsets.all(16),child:Text('Nenhum registro nesta seleção.')),
      ],
      const SizedBox(height:12),
      const Text('Para preservar os históricos, utilize suspensão de clientes, desativação de planos e cancelamento de cobranças em vez de exclusão definitiva.'),
      ],
    ]);
  }
  Widget card({required String title,required String subtitle,required List<String> details,required List<Widget> actions})=>Padding(padding:const EdgeInsets.only(top:10),child:Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text(title,style:Theme.of(context).textTheme.titleMedium),Text(subtitle,style:const TextStyle(fontWeight:FontWeight.bold)),
    for(final d in details)Text(d),const SizedBox(height:8),Wrap(spacing:8,runSpacing:8,children:actions),
  ]))));
}

class VendorForm extends StatefulWidget{
  const VendorForm({super.key,required this.kind,required this.row,required this.clients,required this.plans,required this.request});
  final String kind;
  final Map<String,dynamic>? row;
  final List<Map<String,dynamic>> clients,plans;
  final UserRequest request;
  @override
  State<VendorForm> createState()=>_VendorFormState();
}
class _VendorFormState extends State<VendorForm>{
  final form=GlobalKey<FormState>();
  late Map<String,TextEditingController> fields;
  String? plan,client,error;
  String status='ATIVO';
  bool active=true,busy=false;
  bool get editing=>widget.row!=null;
  @override
  void initState(){
    super.initState();
    final r=widget.row??{};
    fields={for(final k in ['nome','contato_nome','contato_telefone','admin_nome','admin_email','admin_senha','senha','preco_mensal','max_congregacoes','valor','competencia','vencimento','observacao'])
      k:TextEditingController(text:r[k]?.toString()??(k=='preco_mensal'?'0':['competencia','vencimento'].contains(k)?isoDate(DateTime.now()):''))};
    plan=userId(r['plano_id']);client=userId(r['denominacao_id']);status=r['status']?.toString()??'ATIVO';active=r['ativo']!=false;
  }
  @override
  void dispose(){for(final c in fields.values){c.dispose();}super.dispose();}
  String val(String k)=>fields[k]!.text.trim();
  Future<void> save()async{
    if(busy||form.currentState?.validate()!=true)return;
    final row=widget.row??{};
    Map<String,dynamic> data;
    String path,method=editing?'PUT':'POST';
    switch(widget.kind){
      case 'cliente':
        path=editing?'/fornecedor/clientes/${row['id']}':'/fornecedor/clientes';
        data={'nome':val('nome'),'plano_id':plan,'contato_nome':val('contato_nome'),'contato_telefone':val('contato_telefone'),
          if(editing)'status':status,if(!editing)...{'admin_nome':val('admin_nome'),'admin_email':val('admin_email'),'admin_senha':fields['admin_senha']!.text}};
      case 'plano':
        path=editing?'/fornecedor/planos/${row['id']}':'/fornecedor/planos';
        data={'nome':val('nome'),'preco_mensal':vendorNumber(val('preco_mensal')),'max_congregacoes':int.tryParse(val('max_congregacoes')),'ativo':active};
      case 'senha':
        path='/fornecedor/clientes/${row['id']}/senha';method='POST';data={'senha':fields['senha']!.text};
      default:
        path=editing?'/fornecedor/cobrancas/${row['id']}':'/fornecedor/cobrancas';
        if(!editing&&client==null){setState(()=>error='Selecione o cliente.');return;}
        data={'valor':vendorNumber(val('valor')),'vencimento':val('vencimento'),'observacao':val('observacao'),if(!editing)...{'denominacao_id':client,'competencia':val('competencia')}};
    }
    setState((){busy=true;error=null;});
    try{await widget.request(path,method,data);if(mounted)Navigator.pop(context,true);}
    catch(e){if(mounted){setState((){busy=false;error=e.toString();});}}
  }
  Widget field(String k,String label,{bool required=false,bool secret=false,bool money=false,bool integer=false,int max=160})=>Padding(padding:const EdgeInsets.only(bottom:12),child:TextFormField(
    controller:fields[k],enabled:!busy,obscureText:secret,maxLength:secret?null:max,keyboardType:money?const TextInputType.numberWithOptions(decimal:true):integer?TextInputType.number:k=='admin_email'?TextInputType.emailAddress:k=='contato_telefone'?TextInputType.phone:TextInputType.text,
    decoration:InputDecoration(labelText:label,counterText:''),validator:(v){
      final t=(v??'').trim();
      if(required&&t.isEmpty)return 'Campo obrigatório.';
      if(secret&&(v??'').length<6)return 'Mínimo de 6 caracteres.';
      if(k=='admin_email'&&!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t))return 'Informe um e-mail válido.';
      if(money&&(!RegExp(r'^\d{1,8}([,.]\d{1,2})?$').hasMatch(t)||(k=='valor'&&vendorNumber(t)<=0)))return 'Informe um valor válido.';
      if(integer&&t.isNotEmpty&&((int.tryParse(t)??0)<1))return 'Informe um inteiro positivo.';
      return null;
    }));
  Widget date(String k,String label)=>Padding(padding:const EdgeInsets.only(bottom:12),child:OutlinedButton.icon(onPressed:busy?null:()async{
    final date=await showDatePicker(context:context,initialDate:DateTime.tryParse(val(k))??DateTime.now(),firstDate:DateTime(2000),lastDate:DateTime(2100));
    if(mounted&&date!=null)setState(()=>fields[k]!.text=isoDate(date));
  },icon:const Icon(Icons.calendar_today_outlined),label:Text('$label: ${vendorDate(val(k))}')));
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(
    title:Text(widget.kind=='senha'?'Redefinir senha':widget.kind=='cliente'?(editing?'Alterar cliente':'Novo cliente'):widget.kind=='plano'?(editing?'Alterar plano':'Novo plano'):(editing?'Alterar cobrança':'Nova cobrança')),
    content:SizedBox(width:500,child:SingleChildScrollView(child:Form(key:form,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
      if(widget.kind=='cliente')...[
        field('nome','Denominação *',required:true),
        DropdownButtonFormField<String>(initialValue:plan??'',isExpanded:true,decoration:const InputDecoration(labelText:'Plano'),items:[const DropdownMenuItem(value:'',child:Text('Sem plano')),for(final p in widget.plans.where((p)=>p['ativo']==true||userId(p['id'])==plan))DropdownMenuItem(value:userId(p['id']),child:Text('${p['nome']} · ${vendorMoney(p['preco_mensal'])}',overflow:TextOverflow.ellipsis))],onChanged:busy?null:(v)=>setState(()=>plan=userId(v))),
        const SizedBox(height:12),
        field('contato_nome','Nome do contato'),field('contato_telefone','Telefone',max:30),
        if(editing)DropdownButtonFormField<String>(initialValue:status,decoration:const InputDecoration(labelText:'Situação'),items:[for(final e in clientStates.entries)DropdownMenuItem(value:e.key,child:Text(e.value))],onChanged:busy?null:(v)=>setState(()=>status=v!)),
        if(!editing)...[field('admin_nome','Pastor Presidente *',required:true),field('admin_email','E-mail de acesso *',required:true,max:180),field('admin_senha','Senha provisória *',required:true,secret:true),const Text('O administrador deverá criar uma nova senha ao entrar.')],
      ],
      if(widget.kind=='plano')...[
        field('nome','Nome do plano *',required:true,max:80),field('preco_mensal','Mensalidade (R\$) *',required:true,money:true),field('max_congregacoes','Limite de congregações (vazio = ilimitado)',integer:true),
        SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Ativo para novos clientes'),value:active,onChanged:busy?null:(v)=>setState(()=>active=v)),
      ],
      if(widget.kind=='senha')...[Text(widget.row?['email_admin']?.toString()??widget.row?['nome']?.toString()??''),const SizedBox(height:12),field('senha','Nova senha provisória *',required:true,secret:true)],
      if(widget.kind=='cobranca')...[
        if(!editing)...[
          DropdownButtonFormField<String>(initialValue:client,isExpanded:true,decoration:const InputDecoration(labelText:'Cliente *'),items:[for(final d in widget.clients)DropdownMenuItem(value:userId(d['id']),child:Text(d['nome'].toString(),overflow:TextOverflow.ellipsis))],onChanged:busy?null:(v)=>setState(()=>client=v),validator:(v)=>v==null?'Selecione um cliente.':null),
          const SizedBox(height:10),date('competencia','Mês de referência'),
        ],
        date('vencimento','Vencimento'),field('valor','Valor (R\$) *',required:true,money:true),field('observacao','Observação',max:1000),
      ],
      if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      if(busy)const LinearProgressIndicator(),
    ])))),actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:busy?null:save,child:Text(busy?'Salvando…':'Salvar'))]));
}
class DueDayForm extends StatefulWidget{
  const DueDayForm({super.key});
  @override
  State<DueDayForm> createState()=>_DueDayFormState();
}
class _DueDayFormState extends State<DueDayForm>{
  double day=10;
  @override
  Widget build(BuildContext context)=>AlertDialog(title:const Text('Gerar mensalidades do mês atual'),content:Column(mainAxisSize:MainAxisSize.min,children:[
    const Text('Somente clientes ativos com planos pagos. As cobranças existentes não serão duplicadas.'),
    Text('Dia de vencimento: ${day.round()}'),Slider(min:1,max:28,divisions:27,value:day,onChanged:(v)=>setState(()=>day=v)),
  ]),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(context,day.round()),child:const Text('Gerar'))]);
}

const auditEntities={'':'Todas','denominacoes':'Denominações','planos':'Planos','cobrancas':'Cobranças'};
const auditActions={'':'Todas','INSERT':'Cadastro','UPDATE':'Alteração','DELETE':'Exclusão','REDEFINIR_SENHA':'Redefinição de senha','ALTERAR_CONTATO':'Alteração de contato','ALTERAR_OBSERVACAO':'Alteração de observação'};
const auditFields={'id':'Código','nome':'Nome','status':'Situação','plano_id':'Plano','preco_mensal':'Mensalidade','max_congregacoes':'Limite de congregações','ativo':'Ativo','denominacao_id':'Denominação','competencia':'Competência','valor':'Valor','vencimento':'Vencimento','pago_em':'Recebimento'};
class VendorAudit extends StatefulWidget {
  const VendorAudit({super.key,required this.request});
  final UserRequest request;
  @override
  State<VendorAudit> createState()=>_VendorAuditState();
}
class _VendorAuditState extends State<VendorAudit>{
  String entity='',action='';
  DateTime? start,end;
  List<Map<String,dynamic>> rows=[];
  String? cursor,error;
  bool loading=false;
  @override
  void initState(){super.initState();load();}
  Future<void> load({bool more=false})async{
    if(loading)return;
    if(start!=null&&end!=null&&start!.isAfter(end!)){setState(()=>error='A data inicial deve ser anterior à final.');return;}
    final q=Uri(queryParameters:{
      if(entity.isNotEmpty)'entidade':entity,
      if(action.isNotEmpty)'acao':action,
      if(start!=null)'inicio':isoDate(start!),
      if(end!=null)'fim':isoDate(end!),
      if(more&&cursor!=null)'antes_id':cursor!,
    }).query;
    setState((){loading=true;error=null;if(!more){rows=[];cursor=null;}});
    try{
      final r=await widget.request('/fornecedor/auditoria?$q','GET',null);
      final list=r['itens'];
      if(list is! List||list.any((v)=>v is! Map))throw Exception('Resposta inválida da auditoria.');
      final items=list.map((v)=>Map<String,dynamic>.from(v as Map)).toList();
      if(mounted)setState((){rows=[...rows,...items];cursor=r['proximo']?.toString();});
    }catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Future<void> pick(bool initial)async{
    final d=await showDatePicker(context:context,initialDate:(initial?start:end)??DateTime.now(),firstDate:DateTime(2000),lastDate:DateTime(2100));
    if(mounted&&d!=null)setState((){if(initial){start=d;}else{end=d;}cursor=null;rows=[];error=null;});
  }
  String value(String key,dynamic v){
    if(v==null)return '—';
    if(['valor','preco_mensal'].contains(key))return vendorMoney(v);
    if(['competencia','vencimento','pago_em'].contains(key))return vendorDate(v);
    if(v is bool)return v?'Sim':'Não';
    return clientStates[v]??billStates[v]??v.toString();
  }
  String stamp(dynamic v){
    final d=DateTime.tryParse(v?.toString()??'')?.toLocal();
    if(d==null)return '—';
    String pad(int n)=>n.toString().padLeft(2,'0');
    return '${pad(d.day)}/${pad(d.month)}/${d.year} · ${pad(d.hour)}:${pad(d.minute)}';
  }
  Widget record(Map<String,dynamic> r){
    final a=r['antes'] is Map?Map<String,dynamic>.from(r['antes'] as Map):<String,dynamic>{};
    final b=r['depois'] is Map?Map<String,dynamic>.from(r['depois'] as Map):<String,dynamic>{};
    final keys={...a.keys,...b.keys}.where((k)=>a[k]!=b[k]);
    return Card(child:ExpansionTile(
      title:Text('${auditActions[r['acao']]??r['acao']} · ${auditEntities[r['entidade']]??r['entidade']} #${r['entidade_id']}'),
      subtitle:Text('${stamp(r['criado_em'])}\n${r['usuario_nome']??'Administrador'}'),
      childrenPadding:const EdgeInsets.fromLTRB(16,0,16,16),
      expandedCrossAxisAlignment:CrossAxisAlignment.start,
      children:[
        if(b['nome']!=null||a['nome']!=null)Text((b['nome']??a['nome']).toString(),style:const TextStyle(fontWeight:FontWeight.bold)),
        for(final k in keys)Padding(padding:const EdgeInsets.only(top:8),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(auditFields[k]??k,style:const TextStyle(fontWeight:FontWeight.bold)),
          if(a.containsKey(k))Text('Antes: ${value(k,a[k])}'),
          if(b.containsKey(k))Text('Depois: ${value(k,b[k])}'),
        ])),
        if(keys.isEmpty)const Text('Operação registrada sem exposição de dados confidenciais.'),
      ],
    ));
  }
  @override
  Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text('Central de auditoria',style:Theme.of(context).textTheme.titleLarge),
    const Text('Histórico comercial do fornecedor. Período no horário de Recife; registros exibidos no fuso do dispositivo.'),
    const SizedBox(height:12),
    DropdownButtonFormField<String>(key:ValueKey('audit-entity-$entity'),initialValue:entity,isExpanded:true,decoration:const InputDecoration(labelText:'Entidade'),items:[for(final e in auditEntities.entries)DropdownMenuItem(value:e.key,child:Text(e.value))],onChanged:loading?null:(v)=>setState((){entity=v??'';cursor=null;rows=[];})),
    const SizedBox(height:10),
    DropdownButtonFormField<String>(key:ValueKey('audit-action-$action'),initialValue:action,isExpanded:true,decoration:const InputDecoration(labelText:'Operação'),items:[for(final e in auditActions.entries)DropdownMenuItem(value:e.key,child:Text(e.value))],onChanged:loading?null:(v)=>setState((){action=v??'';cursor=null;rows=[];})),
    const SizedBox(height:10),
    Wrap(spacing:8,runSpacing:8,children:[
      OutlinedButton.icon(onPressed:loading?null:()=>pick(true),icon:const Icon(Icons.calendar_today),label:Text(start==null?'Data inicial':vendorDate(isoDate(start!)))),
      OutlinedButton.icon(onPressed:loading?null:()=>pick(false),icon:const Icon(Icons.calendar_today),label:Text(end==null?'Data final':vendorDate(isoDate(end!)))),
      FilledButton.icon(onPressed:loading?null:()=>load(),icon:const Icon(Icons.search),label:const Text('Consultar')),
      TextButton(onPressed:loading?null:(){setState((){entity='';action='';start=null;end=null;});load();},child:const Text('Limpar')),
    ]),
    if(loading)const LinearProgressIndicator(),
    if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    if(!loading&&error==null&&rows.isEmpty)const Padding(padding:EdgeInsets.all(16),child:Text('Nenhuma operação registrada neste período.')),
    for(final r in rows)record(r),
    if(cursor!=null)OutlinedButton(onPressed:loading?null:()=>load(more:true),child:const Text('Carregar mais')),
  ]);
}

class VendorDiagnostics extends StatefulWidget {
  const VendorDiagnostics({super.key,required this.request});
  final UserRequest request;
  @override
  State<VendorDiagnostics> createState()=>_VendorDiagnosticsState();
}
class _VendorDiagnosticsState extends State<VendorDiagnostics>{
  Map<String,dynamic>? result;
  String? error;
  bool loading=false;
  int? roundTrip;
  @override
  void initState(){super.initState();load();}
  Future<void> load()async{
    if(loading)return;
    setState((){loading=true;error=null;result=null;roundTrip=null;});
    final watch=Stopwatch()..start();
    try{
      final r=await widget.request('/fornecedor/diagnostico','GET',null);
      if(mounted)setState((){result=r;roundTrip=watch.elapsedMilliseconds;});
    }catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Map<String,dynamic> section(String key){
    final v=result?[key];
    return v is Map?Map<String,dynamic>.from(v):{};
  }
  String elapsed(dynamic value){
    final n=int.tryParse(value.toString());
    if(n==null||n<0)return '—';
    return '${n~/86400}d ${(n%86400)~/3600}h ${(n%3600)~/60}min';
  }
  Widget metric(String title,String detail,{bool? ok,IconData icon=Icons.info_outline}){
    final color=ok==null?Theme.of(context).colorScheme.primary:ok?Colors.green.shade700:Theme.of(context).colorScheme.error;
    return Card(child:Padding(padding:const EdgeInsets.all(14),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Icon(ok==null?icon:ok?Icons.check_circle_outline:Icons.error_outline,color:color),
      const SizedBox(width:12),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(title,style:Theme.of(context).textTheme.titleMedium),
        const SizedBox(height:4),Text(detail),
      ])),
    ])));
  }
  @override
  Widget build(BuildContext context){
    final server=section('servidor'),bank=section('banco'),pool=section('conexoes'),mail=section('recuperacao');
    final checked=DateTime.tryParse(result?['verificado_em']?.toString()??'')?.toLocal();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Central de diagnóstico',style:Theme.of(context).textTheme.titleLarge),
      const Text('Consulta técnica do ambiente atual, exclusiva do fornecedor.'),
      const SizedBox(height:12),
      Align(alignment:Alignment.centerLeft,child:FilledButton.icon(onPressed:loading?null:load,icon:const Icon(Icons.refresh),label:Text(loading?'Verificando…':'Verificar agora'))),
      if(loading)const LinearProgressIndicator(),
      if(error!=null)Card(child:Padding(padding:const EdgeInsets.all(12),child:Text('Não foi possível consultar o diagnóstico. Verifique a conexão ou entre novamente.\n${error!}',style:TextStyle(color:Theme.of(context).colorScheme.error)))),
      if(result!=null)...[
        if(checked!=null)Text('Última verificação: ${vendorDate(checked.toIso8601String())} ${checked.hour.toString().padLeft(2,'0')}:${checked.minute.toString().padLeft(2,'0')}'),
        metric('Servidor',server['ok']==true?'Respondendo · Versão: ${server['versao']??'—'}':'Estado não confirmado',ok:server['ok']==true),
        metric('PostgreSQL',bank['ok']==true?'Conectado · ${bank['tempo_ms']??'—'} ms':'Falha na consulta de teste',ok:bank['ok']==true),
        metric('Auditoria',bank['auditoria']==true?'Tabela de histórico encontrada':'Tabela não confirmada',ok:bank['ok']==true?bank['auditoria']==true:null),
        metric('Recuperação de senha',mail['configurada']==true?'Variáveis configuradas. Entrega de e-mail ainda não testada.':'Configuração incompleta',ok:mail['configurada']==true?null:false,icon:Icons.mail_outline),
        metric('Tempo de resposta','Dispositivo até API: ${roundTrip??'—'} ms\nProcessamento do diagnóstico: ${result!['tempo_ms']??'—'} ms',icon:Icons.speed),
        metric('Conexões do processo','Total: ${pool['total']??'—'} · Ociosas: ${pool['ociosas']??'—'} · Aguardando: ${pool['aguardando']??'—'}',icon:Icons.storage),
        metric('Recursos do servidor','Em execução: ${elapsed(server['uptime_seg'])}\nMemória do processo: ${server['memoria_rss_mb']??'—'} MB',icon:Icons.memory),
      ],
      const SizedBox(height:8),
      const Text('Este painel não monitora continuamente o serviço. Se o servidor ou banco estiver totalmente indisponível, a própria consulta poderá falhar.'),
    ]);
  }
}
