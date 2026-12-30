import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'people.dart';
import 'offline_people.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'users.dart';
import 'communication.dart';
import 'roles.dart';
import 'structure.dart';
import 'study.dart';
import 'campaigns.dart';
import 'reports.dart';
import 'student.dart';
import 'settings.dart';
import 'photos.dart';
import 'followup.dart';
import 'vendor.dart';
import 'vendor_reset.dart';
import 'setup_guide.dart';
import 'agenda.dart';
import 'tasks.dart';
import 'pastoral_panel.dart';
import 'system_overview.dart';
import 'care.dart';
import 'avisos.dart';
import 'device_push.dart';
import 'novidades.dart';

const navy = Color(0xFF13294B);
const gold = Color(0xFFD9A441);
const roles = ['Fornecedor', 'Pastor Presidente', 'Pastor Local', 'Coordenador', 'Líder / Equipe', 'Aluno / Discípulo'];

void main() => runApp(const IdeApp());

class ApiFailure implements Exception {
  final String message;
  final int? status;
  const ApiFailure(this.message, [this.status]);
  @override
  String toString() => message;
}

class IdeApi {
  IdeApi({http.Client? client}) : client = client ?? http.Client();
  final http.Client client;
  String? _token;
  String? _effectiveUserId;
  String? get token=>_token;
  set token(String? value){if(_token!=value){_effectiveUserId=null;}_token=value;}
  void bindIdentity(dynamic id){_effectiveUserId=id?.toString();}
  Future<bool>? _loginWarmup;
  DateTime? _loginReadyAt,_loginCheckAt;

  // Aquece a conexão HTTP e o PostgreSQL enquanto o usuário preenche o login.
  // Nunca envia credenciais nesta etapa, e evita requisições simultâneas.
  Future<bool> prepareLogin({bool force=false}){
    final now=DateTime.now();
    if(_loginReadyAt!=null&&now.difference(_loginReadyAt!)<const Duration(seconds:15)){
      return Future.value(true);
    }
    if(_loginWarmup!=null){return _loginWarmup!;}
    if(!force&&_loginCheckAt!=null&&now.difference(_loginCheckAt!)<const Duration(seconds:3)){
      return Future.value(false);
    }
    _loginCheckAt=now;
    final pending=(()async{
      try{
        final result=await request('/auth/pronto');
        if(result['ok']!=true){return false;}
        _loginReadyAt=DateTime.now();
        return true;
      }catch(_){return false;}
    })();
    _loginWarmup=pending;
    return pending.whenComplete((){if(identical(_loginWarmup,pending)){_loginWarmup=null;}});
  }

  Future<Map<String,dynamic>> authenticate(String login,String password,{String denominationCode='',void Function(String)? onStage})async{
    onStage?.call('Conectando ao servidor…');
    if(!await prepareLogin()&&!await prepareLogin(force:true)){
      throw const ApiFailure('O servidor ainda não conseguiu se conectar ao banco. Tente novamente em instantes.',503);
    }
    onStage?.call('Validando seu acesso…');
    // Uma única tentativa com as credenciais. Repetir um POST poderia
    // contar uma senha incorreta duas vezes e bloquear a conta.
    return request('/auth/login',method:'POST',body:{'login':login.trim(),'senha':password,if(denominationCode.trim().isNotEmpty)'denominacao_id':denominationCode.trim()});
  }

  Uri endpoint(String path) {
    const configured = String.fromEnvironment('IDE_API_URL');
    final base = configured.isNotEmpty
        ? Uri.parse(configured)
        : (kIsWeb ? Uri.base : null);
    if (base == null || !base.hasAuthority ||
        (base.scheme != 'https' &&
          !(base.scheme == 'http' && ['localhost','127.0.0.1'].contains(base.host)))) {
      throw const ApiFailure('Configure o endereço HTTPS do servidor IDE+.');
    }
    return base.resolve('/api$path');
  }

  Future<Map<String, dynamic>> request(String path, {String method = 'GET', Map<String, dynamic>? body}) async {
    final data = await requestRaw(path, method: method, body: body);
    if (data is! Map<String, dynamic>) throw const ApiFailure('Resposta inesperada do servidor.');
    return data;
  }

  Future<List<Map<String,dynamic>>> readList(String path) async {
    final data = await requestRaw(path);
    if (data is! List || data.any((x) => x is! Map<String,dynamic>)) throw const ApiFailure('Lista inválida do servidor.');
    return data.cast<Map<String,dynamic>>();
  }

  Future<Map<String,dynamic>> uploadMaterial(String name,String type,List<int> bytes) async {
    if(token==null)throw const ApiFailure('Faça login novamente.');
    final q=Uri(queryParameters:{'nome':name}).query;
    final req=http.Request('POST',endpoint('/discipulado/arquivos?$q'));
    final session=token;
    req.headers['Authorization']='Bearer $session';
    req.headers['Content-Type']=type;
    req.headers['Accept']='application/json';
    req.bodyBytes=bytes;
    try{
      final response=await (()async=>http.Response.fromStream(await client.send(req)))().timeout(const Duration(seconds:120));
      if(token!=session)throw const ApiFailure('A sessão mudou. Entre novamente.');
      dynamic result;
      try{result=jsonDecode(utf8.decode(response.bodyBytes));}
      catch(_){throw ApiFailure('Resposta inválida do envio (HTTP ${response.statusCode}).',response.statusCode);}
      if(response.statusCode<200||response.statusCode>=300||result is! Map<String,dynamic>){
        throw ApiFailure(result is Map?result['erro']?.toString()??'Falha ao enviar arquivo.':'Falha ao enviar arquivo.',response.statusCode);
      }
      return result;
    } on TimeoutException{
      throw const ApiFailure('O envio demorou demais. Confira a conexão e consulte a lição antes de tentar novamente.');
    } on http.ClientException{
      throw const ApiFailure('Não foi possível enviar o material.');
    }
  }

  Uri resolveMaterial(String path){
    if(!path.startsWith('/api/discipulado/arquivos/'))throw const ApiFailure('Endereço de material inválido.');
    return endpoint(path.substring(4));
  }

  Future<dynamic> requestRaw(String path, {String method = 'GET', Map<String, dynamic>? body}) async {
    final session = token;
    final req = http.Request(method, endpoint(path));
    req.headers['Accept'] = 'application/json';
    if (token != null) req.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    try {
      final timeout=path=='/auth/pronto'||path=='/auth/login'||path=='/auth/me'&&method=='GET'
          ?const Duration(seconds:60):const Duration(seconds:25);
      final response = await (() async => http.Response.fromStream(await client.send(req)))().timeout(timeout);
      if (token != session) throw const ApiFailure('A sessão mudou. Entre novamente.');
      dynamic decoded;
      try {
        decoded = jsonDecode(utf8.decode(response.bodyBytes));
      } catch (_) {
        throw ApiFailure('Resposta inválida do servidor (HTTP ${response.statusCode}).', response.statusCode);
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiFailure(decoded is Map ? (decoded['erro']?.toString() ?? 'Falha na solicitação.') : 'Falha na solicitação.', response.statusCode);
      }
      final actual=response.headers['x-ide-usuario'];
      if(actual!=null&&_effectiveUserId!=null&&actual!=_effectiveUserId){
        throw const ApiFailure('Resposta de outro perfil rejeitada. Atualize a sessão.',409);
      }
      if(path=='/auth/me'&&method=='GET'&&decoded is Map&&actual!=null&&decoded['id'].toString()!=actual){
        throw const ApiFailure('Identidade divergente na sessão.',409);
      }
      return decoded;
    } on TimeoutException {
      if(path=='/auth/login'||path=='/auth/pronto'||path=='/auth/me'&&method=='GET'){
        throw const ApiFailure('O servidor ainda está demorando para responder. Aguarde um instante e tente novamente.',503);
      }
      throw const ApiFailure('O servidor demorou mais de 25 segundos. Tente novamente.');
    } on http.ClientException {
      throw const ApiFailure('Não foi possível conectar ao servidor. Confira a internet e o endereço.');
    }
  }
}

class IdeApp extends StatelessWidget {
  const IdeApp({super.key, this.api});
  final IdeApi? api;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'IDE+',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      fontFamily: 'IDELocal',
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: navy, primary: navy, secondary: gold),
      scaffoldBackgroundColor: const Color(0xFFF4F6FA),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true, fillColor: Colors.white, border: OutlineInputBorder(),
      ),
      cardTheme: const CardThemeData(elevation: 0, margin: EdgeInsets.zero),
      listTileTheme: const ListTileThemeData(selectedColor:navy,selectedTileColor:Color(0xFFE6EDF8),minLeadingWidth:24,horizontalTitleGap:12),
    ),
    home: SessionPage(api: api),
  );
}

class SessionPage extends StatefulWidget {
  const SessionPage({super.key, this.api});
  final IdeApi? api;
  @override
  State<SessionPage> createState() => _SessionPageState();
}

class _SessionPageState extends State<SessionPage> {
  late final IdeApi api = widget.api ?? IdeApi();
  final devicePush=DevicePush();
  OfflinePeople? offlinePeople;
  final offlineSessionStorage=const FlutterSecureStorage();
  bool restrictedOffline=false;
  bool restoringOffline=false;
  bool offlineSessionVerified=false;
  String? offlinePreparationError;
  Future<void> openSavedOffline() async {
    if(restoringOffline||busy)return;
    setState(()=>restoringOffline=true);
    try{await restoreOfflineSession();if(mounted&&profile==null)setState(()=>error='Nenhuma sessão offline válida neste aparelho. Entre com internet uma vez, sem usar Sair antes do acesso offline.');}finally{if(mounted)setState(()=>restoringOffline=false);}
  }
  static const offlineSessionKey='ide_offline_session_v2';
  Future<void> rememberOfflineSession() async {
    if(widget.api!=null)return;
    try {
      if(offlinePeople==null||profile==null||api.token==null){offlineSessionVerified=false;await offlineSessionStorage.delete(key:offlineSessionKey);return;}
      final generation=sessionGeneration;
      final p=profile!;
      final encoded=jsonEncode({'token':api.token,'expires':DateTime.now().add(const Duration(hours:24)).millisecondsSinceEpoch,'profile':{for(final k in ['id','denominacao_id','nivel','cidade_id','permissoes','nome']) k:p[k]}});
      await offlineSessionStorage.write(key:offlineSessionKey,value:encoded);
      final verified=await offlineSessionStorage.read(key:offlineSessionKey)==encoded;
      if(mounted&&generation==sessionGeneration)setState((){offlineSessionVerified=verified;offlinePreparationError=verified?null:'Não foi possível confirmar a sessão local.';});
    }catch(_){if(mounted)setState((){offlineSessionVerified=false;offlinePreparationError='Não foi possível salvar a sessão para acesso offline.';});}
  }
  Future<void> restoreOfflineSession() async {
    if(widget.api!=null||inviteCode!=null)return;
    final generation=sessionGeneration;
    try{
      final raw=await offlineSessionStorage.read(key:offlineSessionKey);
      if(raw==null||!mounted||generation!=sessionGeneration||profile!=null||busy)return;
      final data=jsonDecode(raw) as Map<String,dynamic>;
      if((data['expires'] as int)<=DateTime.now().millisecondsSinceEpoch){await offlineSessionStorage.delete(key:offlineSessionKey);return;}
      final p=Map<String,dynamic>.from(data['profile'] as Map);
      final n=int.tryParse('${p['nivel']}')??-1;
      if(denominationCode.text.trim().isNotEmpty&&denominationCode.text.trim()!='${p['denominacao_id']}')return;
      if(n<1||n>4||p['id']==null||p['denominacao_id']==null||(n!=1&&!(p['permissoes'] is List&&(p['permissoes'] as List).contains('pessoas.cadastrar'))))return;
      api.token=data['token'] as String;api.bindIdentity(p['id']);
      setState((){profile=p;restrictedOffline=true;offlineSessionVerified=true;error=null;});
      // Local cache is opened first; the service probes connectivity in the background.
      prepareOffline();
    }catch(_){if(mounted&&generation==sessionGeneration)setState(()=>offlinePreparationError='Não foi possível recuperar a sessão local neste aparelho.');}
  }
  Widget offlineScreen()=>Scaffold(appBar:AppBar(title:const Text('IDE+ · Cadastro offline'),actions:[IconButton(onPressed:signOut,icon:const Icon(Icons.logout),tooltip:'Sair')]),body:SafeArea(child:ListView(padding:const EdgeInsets.all(20),children:[
    const Icon(Icons.cloud_off_outlined,size:52,color:Colors.orange),
    const Text('Modo restrito · novos convertidos',textAlign:TextAlign.center,style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
    const Text('Os demais módulos exigem conexão e validação do acesso.',textAlign:TextAlign.center),
    const SizedBox(height:20),
    Text('${offlinePeople?.pending??0} cadastro(s) aguardando envio'),
    if(offlinePeople?.issue!=null)Text(offlinePeople!.issue!),
    if(error!=null)Text(error!),
    FilledButton.icon(onPressed:offlinePeople?.ready==true?()async{final service=offlinePeople!;await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>PersonForm(read:service.readOptions,save:service.save,profile:profile!,localRegistration:true));}:null,icon:const Icon(Icons.person_add),label:const Text('Cadastrar novo convertido')),
    OutlinedButton.icon(onPressed:busy?null:loadProfile,icon:const Icon(Icons.sync),label:const Text('Reconectar e abrir sistema completo')),
  ])));

  void stopOffline(){offlinePeople?.dispose();offlinePeople=null;}
  void prepareOffline(){
    stopOffline();
    final p=profile,session=api.token;
    if(p==null||session==null||forcePassword||delegated||!canCreatePeople||level<1||level>4||p['id']==null||p['denominacao_id']==null)return;
    final service=OfflinePeople(scope:'${p['denominacao_id']}_${p['id']}',
      isCurrent:()=>mounted&&api.token==session&&!delegated,
      isNetworkError:(e)=>e is ApiFailure&&(e.status==null||e.status==502||e.status==503||e.status==504),
      request:(path,method,body){
        if(api.token!=session)throw const ApiFailure('Sessão alterada.',401);
        return api.request(path,method:method,body:body);
      });
    if(restrictedOffline)service.online=false;
    offlinePeople=service;
    service.addListener((){if(mounted&&offlinePeople==service){setState((){});if(restrictedOffline&&service.online&&!busy&&!restoringOffline){unawaited(loadProfile());}}});
    unawaited(service.start());
  }
  bool pushBusy=false;
  String? inviteCode=kIsWeb?Uri.base.queryParameters['convite']:null;
  final login = TextEditingController();
  final denominationCode=TextEditingController(text:kIsWeb?Uri.base.queryParameters['denominacao']??'':'');
  bool showDenomCode=kIsWeb&&Uri.base.queryParameters.containsKey('denominacao');
  final password = TextEditingController();
  final newPassword = TextEditingController();
  final confirmPassword = TextEditingController();
  final form = GlobalKey<FormState>();
  Map<String, dynamic>? profile;
  String? presidentToken;
  bool get delegated => profile?['delegacao'] != null;
  bool switchingContext = false;
  bool openingNews = false;
  int approvalCount=0,approvalGeneration=0;
  Timer? approvalRetry;
  Completer<void>? approvalRetryWait;
  void cancelApprovalRetry(){approvalRetry?.cancel();approvalRetry=null;final wait=approvalRetryWait;approvalRetryWait=null;if(wait!=null&&!wait.isCompleted)wait.complete();}
  Future<void> waitApprovalRetry(){final wait=Completer<void>();approvalRetryWait=wait;approvalRetry=Timer(const Duration(seconds:3),(){approvalRetry=null;approvalRetryWait=null;if(!wait.isCompleted)wait.complete();});return wait.future;}
  final approvalUpdates=ValueNotifier<List<Map<String,dynamic>>>([]);
  Future<void> refreshApprovals()async{
    if(!mounted||profile==null||forcePassword||![1,2].contains(level))return;
    final session=api.token;
    try{final r=await api.request('/config/limpeza/pendencias');final n=await congregationPending();if(mounted&&api.token==session)setState(()=>approvalCount=(int.tryParse(r['pendentes'].toString())??0)+n);}catch(_){}
  }
  Future<int> congregationPending()async{try{final r=await api.request('/estrutura/solicitacoes-congregacoes/pendencias');return int.tryParse(r['pendentes'].toString())??0;}catch(_){return 0;}}
  final inboxChanges=ValueNotifier<int>(0);
  Timer? inboxTimer;
  int invitationCount=0,messageCount=0,noticeCount=0,inboxVersion=0;
  bool inboxUnavailable=false;
  GlobalKey<StudentAreaState> studentKey=GlobalKey<StudentAreaState>();

  Future<void> refreshInbox()async{
    if(!mounted||profile==null||forcePassword||level<1||level>5||restrictedOffline)return;
    final version=++inboxVersion;
    final session=api.token;
    final student=level==5;
    Future<Map<String,dynamic>?> read(String path)async{
      try{return await api.request(path);}catch(_){return null;}
    }
    final results=await Future.wait([
      read('/nivel4/comunicados?resumo=1'),
      read(student?'/nivel4/aluno/me/avisos':'/acompanhamento/avisos'),
    ]);
    if(!mounted||session!=api.token||version!=inboxVersion)return;
    final inbox=results.first,notices=results.last;
    int number(dynamic value)=>int.tryParse('$value')??0;
    setState((){
      inboxUnavailable=inbox==null||notices==null;
      if(inbox!=null){
        invitationCount=number(inbox['convites']);
        messageCount=number(inbox['nao_lidos']);
      }
      if(notices!=null){
        noticeCount=notices.containsKey('nao_lidos')?number(notices['nao_lidos']):
          (student?studyRows(notices['avisos']).where((r)=>r['lido_em']==null).length:
          ['acoes_hoje','aulas_hoje','campanhas_hoje','atrasados','sem_responsavel','primeiro_contato','aulas_atrasadas','aulas_proximas']
            .where((key)=>number(notices[key])>0).length);
      }
    });
    inboxChanges.value++;
    if(inbox?.containsKey('convites')==true){
      inboxTimer??=Timer.periodic(const Duration(minutes:1),(_)=>refreshInbox());
    }
  }

  Widget bell(){
    final total=messageCount+invitationCount+approvalCount+unreadNews+noticeCount;
    return IconButton(tooltip:'Central de avisos',onPressed:openAvisos,
      icon:Badge(isLabelVisible:total>0,label:total==0?null:Text(total>99?'99+':'$total'),
        child:Icon(total>0?Icons.notifications_active:Icons.notifications_none)));
  }

  Future<void> openInvitations()async{
    await showDialog<void>(context:context,builder:(_)=>LessonAccess(request:(path,method,body)=>api.request(path,method:method,body:body)));
    if(mounted)await refreshInbox();
  }

  Widget inboxLinks(BuildContext ctx){
    Widget link(String name,int count,String target,IconData icon)=>ListTile(
      contentPadding:const EdgeInsets.symmetric(horizontal:6),
      leading:Icon(icon),title:Text(name),trailing:count>0?Badge(label:Text('$count')):const Icon(Icons.chevron_right),
      onTap:()=>Navigator.pop(ctx,target));
    return Column(mainAxisSize:MainAxisSize.min,children:[
      if(inboxUnavailable)const Text('Alguns avisos não puderam ser atualizados.'),
      if(level!=5)InvitationTile(count:invitationCount,onTap:()=>Navigator.pop(ctx,'CONVITES')),
      link('Comunicados',messageCount,'MENSAGENS',Icons.mail_outline),
      if(level==5)link('Meus avisos',noticeCount,'ALUNO',Icons.school_outlined),
      if(!delegated)link('Novidades do sistema',unreadNews,'NOVIDADES',Icons.auto_awesome_outlined),
      if(level!=5)const Divider(),
    ]);
  }

  void startApprovalPolling(){
    inboxTimer?.cancel();inboxTimer=null;
    inboxVersion++;
    invitationCount=messageCount=noticeCount=0;
    inboxUnavailable=false;
    studentKey=GlobalKey<StudentAreaState>();
    if(profile!=null&&!forcePassword&&level>=1&&level<=5){
      unawaited(refreshInbox());

    }
    final generation=++approvalGeneration;cancelApprovalRetry();approvalCount=0;approvalUpdates.value=[];
    if(profile==null||forcePassword||![1,2].contains(level))return;
    unawaited(watchApprovals(generation,api.token));
  }
  Future<void> watchApprovals(int generation,String? session)async{
    String cursor='';bool first=true;
    while(mounted&&generation==approvalGeneration&&api.token==session){
      try{
        final r=await api.request('/config/limpeza/tempo-real?cursor=$cursor');
        if(!mounted||generation!=approvalGeneration||api.token!=session)return;
        final next=(r['solicitacoes'] as List).map((x)=>Map<String,dynamic>.from(x as Map)).toList();
        final previous={for(final x in approvalUpdates.value)x['id']:x['situacao']};
        if(!first&&level==2){for(final x in next){final state=x['situacao'];if((state=='AUTORIZADA'||state=='RECUSADA')&&previous[x['id']]!=state){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(state=='AUTORIZADA'?'Limpeza autorizada pelo pastor presidente.':'Solicitação recusada pelo pastor presidente.')));}}}
        cursor=r['cursor'].toString();first=false;approvalUpdates.value=next;
        final n=await congregationPending();if(!mounted||generation!=approvalGeneration||api.token!=session)return;
        setState(()=>approvalCount=(int.tryParse(r['pendentes'].toString())??0)+n);
      }catch(_){if(!mounted||generation!=approvalGeneration||api.token!=session)return;await waitApprovalRetry();}
    }
  }

  List<Map<String,dynamic>> get news => delegated ? [] : parseNews(profile?['novidades']);
  int get unreadNews => news.where((n)=>n['ciente_em']==null).length;
  bool newsFor(String route)=>news.any((n)=>n['rota']==route&&n['ciente_em']==null);
  Widget newsTitle(String title,String route)=>Row(children:[Expanded(child:Text(title)),if(newsFor(route))const Padding(padding:EdgeInsets.only(left:4),child:Icon(Icons.fiber_new,color:Color(0xFF8A5700),size:24))]);
  Color? newsTile(String route)=>newsFor(route)?const Color(0xFFFFF1C2):null;
  Future<void> openNews() async {
    if(delegated||openingNews||profile==null)return;
    final session=api.token;
    setState(()=>openingNews=true);
    try{
      final route=await showDialog<String>(context:context,builder:(_)=>NewsCenter(initial:news,
        read:() async {if(api.token!=session)throw const ApiFailure('Sessão alterada.');return api.readList('/auth/novidades');},
        acknowledge:(id) async {if(api.token!=session)throw const ApiFailure('Sessão alterada.');await api.request('/auth/novidades/$id/ciencia',method:'PUT');},
        onChanged:(items){if(mounted&&api.token==session&&profile!=null)setState(()=>profile={...profile!,'novidades':items});}));
      if(!mounted||api.token!=session||route==null)return;
      if(route=='gestor-local'&&level==1){await chooseLocalManager();return;}
      if(route=='configuracoes'&&level>=1&&level<=4&&!delegated){setState((){resetContextViews();settingsMode=true;auxiliaryMode=false;});return;}
      if(route=='cadastros-auxiliares'&&level>=1&&level<=4){setState((){resetContextViews();settingsMode=true;auxiliaryMode=true;});return;}
      if(route=='usuarios'&&level>=1&&level<=4){setState((){resetContextViews();usersMode=true;});return;}
    }finally{if(mounted)setState(()=>openingNews=false);}
  }
  PreferredSizeWidget? newsBanner()=>unreadNews==0?null:PreferredSize(preferredSize:const Size.fromHeight(40),child:Material(color:const Color(0xFFFFE7A3),child:SizedBox(height:40,width:double.infinity,child:TextButton.icon(onPressed:openingNews?null:openNews,icon:const Icon(Icons.auto_awesome,size:19),label:Text('$unreadNews novidade(s) para conhecer',overflow:TextOverflow.ellipsis),style:TextButton.styleFrom(foregroundColor:const Color(0xFF604000))))));
  Map<String, dynamic>? summary;
  int sessionGeneration = 0;
  bool busy = false, loadingSummary = false, visible = false, forcePassword = false;
  String? error, summaryError;
  String? loginStage;
  void prewarmLogin(){unawaited(api.prepareLogin().then<void>((_){}));}
  String initialFollowFilter='PENDENTES',initialAgendaType='TODOS';
  bool initialAgendaToday=false;
  int avisosNavigation=0;
  bool auxiliaryMode = false;
  bool peopleMode = false, usersMode = false, rolesMode = false, structureMode = false, studyMode = false, campaignsMode = false, reportsMode = false, settingsMode = false, profileMode = false, followMode = false, vendorMode = false, agendaMode = false;
  bool get canCreatePeople => level == 1 || (profile?['permissoes'] is List && (profile!['permissoes'] as List).contains('pessoas.cadastrar'));
  int get level => int.tryParse('${profile?['nivel']}') ?? -1;

  @override
  void initState(){
    super.initState();
    if(widget.api==null&&inviteCode==null){restoringOffline=true;unawaited(restoreOfflineSession().whenComplete((){if(mounted)setState(()=>restoringOffline=false);}));}
  }

  @override
  void dispose() {
    inboxTimer?.cancel();inboxChanges.dispose();
    approvalGeneration++;cancelApprovalRetry();approvalUpdates.dispose();
    stopOffline();
    devicePush.dispose();
    if(widget.api==null)api.client.close();
    login.dispose();
    denominationCode.dispose();
    password.dispose();
    newPassword.dispose();
    confirmPassword.dispose();
    super.dispose();
  }

  Future<void> enterActivatedStudent(String token) async {
    if(!mounted)return;
    ++sessionGeneration;
    api.token=token;
    password.clear();
    setState((){inviteCode=null;forcePassword=false;error=null;});
    await loadProfile();
  }

  Future<void> signIn() async {
    if (busy || restoringOffline || !(form.currentState?.validate() ?? false)) return;
    final generation = ++sessionGeneration;
    setState(() { busy = true; error = null; });
    try {
      final data = await api.authenticate(login.text,password.text,denominationCode:denominationCode.text,onStage:(stage){
        if(mounted&&generation==sessionGeneration){setState(()=>loginStage=stage);}
      });
      final token = data['token'];
      if (token is! String || token.isEmpty) throw const ApiFailure('O servidor não retornou uma sessão válida.');
      if (!mounted || generation != sessionGeneration) return;
      api.token = token;
      password.clear();
      forcePassword = data['trocar_senha'] == true;
      await loadProfile();
    } on ApiFailure catch (e) {
      if (mounted && generation == sessionGeneration) setState(() { error = e.message;if(e.status==401)showDenomCode=true; });
    } catch (_) {
      if (mounted && generation == sessionGeneration) setState(() { error = 'Falha inesperada ao entrar.'; });
    } finally {
      if (mounted && generation == sessionGeneration) setState(() { busy = false;loginStage=null; });
    }
  }

  Future<void> loadProfile() async {
    if (!mounted) return;
    final session = api.token;
    setState(() { busy = true; error = null; });
    try {
      Map<String,dynamic> data;
      try{
        data=await api.request('/auth/me');
      }on ApiFailure catch(e){
        if(!mounted||api.token!=session||![null,502,503,504].contains(e.status)){rethrow;}
        // GET do perfil é seguro para repetir; não reenvia a senha.
        data=await api.request('/auth/me');
      }
      if (!mounted || api.token != session) return;
      api.bindIdentity(data['id']);
      setState(() {
        profile = data;
        forcePassword = data['trocar_senha'] == true;
      });
      restrictedOffline=false;
      prepareOffline();
      await rememberOfflineSession();
      if(!mounted||api.token!=session)return;
      startApprovalPolling();
      if (!forcePassword) unawaited(loadSummary());
    } on ApiFailure catch (e) {
      if (!mounted || api.token != session) return;
      if (e.status == 401 && !restrictedOffline) {
        signOut();
      }
      setState(() { error = e.message; });
    } catch (_) {
      if (mounted && api.token == session) setState(() { error = 'Não foi possível carregar seu perfil.'; });
    } finally {
      if (mounted && api.token == session) setState(() { busy = false; });
    }
  }

  Future<void> changePassword() async {
    if (busy) return;
    if (newPassword.text.length < 6 || newPassword.text != confirmPassword.text) {
      setState(() { error = 'Use ao menos 6 caracteres e confirme a mesma senha.'; });
      return;
    }
    setState(() { busy = true; error = null; });
    try {
      await api.request('/auth/me', method: 'PUT', body: {'senha_nova': newPassword.text});
      if (!mounted) return;
      newPassword.clear();
      confirmPassword.clear();
      setState(() { forcePassword = false; profile = null; });
      await loadProfile();
    } on ApiFailure catch (e) {
      if (mounted) setState(() { error = e.message; });
    } catch (_) {
      if (mounted) setState(() { error = 'Não foi possível atualizar a senha.'; });
    } finally {
      if (mounted) setState(() { busy = false; });
    }
  }

  Future<void> loadSummary() async {
    if (loadingSummary || forcePassword || profile == null || level < 0 || level > 4) return;
    final session = api.token;
    setState(() { loadingSummary = true; summaryError = null; });
    try {
      final data = await api.request(level == 0 ? '/fornecedor/resumo' : '/painel/resumo?compacto=1');
      if (!mounted || api.token != session) return;
      setState(() { summary = data; });
    } on ApiFailure catch (e) {
      if (!mounted || api.token != session) return;
      if (e.status == 401) {
        signOut();
        setState(() { error = e.message; });
      } else {
        setState(() { summaryError = e.message; });
      }
    } catch (_) {
      if (mounted && api.token == session) setState(() { summaryError = 'Não foi possível carregar os indicadores.'; });
    } finally {
      if (mounted && api.token == session) setState(() { loadingSummary = false; });
    }
  }

  Future<void> togglePush()async{
    if(pushBusy||api.token==null||delegated)return;
    setState(()=>pushBusy=true);
    final session=api.token;
    Future<Map<String,dynamic>> request(String path,String method,Map<String,dynamic>? body){
      if(api.token!=session)throw const ApiFailure('Sessão alterada.');
      return api.request(path,method:method,body:body);
    }
    try{
      if(devicePush.enabled){await devicePush.disable(request);}else{await devicePush.enable(request);}
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(devicePush.enabled?'Notificações ativadas neste dispositivo.':'Notificações desativadas.')));
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
    finally{if(mounted)setState(()=>pushBusy=false);}
  }
  Future<void> signOut() async {
    approvalGeneration++;cancelApprovalRetry();approvalCount=0;approvalUpdates.value=[];
    if(delegated){await returnToPresident();return;}
    if(pushBusy)return;
    inboxTimer?.cancel();
    if(devicePush.enabled){
      setState(()=>pushBusy=true);
      try{await devicePush.disable((path,method,body)=>api.request(path,method:method,body:body));}
      catch(_){if(mounted){setState(()=>pushBusy=false);ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Não foi possível desvincular o dispositivo. Confira a conexão e tente sair novamente.')));}return;}
      if(!mounted)return;
      setState(()=>pushBusy=false);
    }
    sessionGeneration++;
    if(widget.api==null){try{await offlineSessionStorage.delete(key:offlineSessionKey);}catch(_){/* Storage unavailable. */}}
    restrictedOffline=false;
    offlineSessionVerified=false;
    offlinePreparationError=null;
    stopOffline();
    api.token = null;
    presidentToken = null;
    password.clear();
    newPassword.clear();
    confirmPassword.clear();
    setState(() {
      profile = null; summary = null; peopleMode = false; usersMode = false; rolesMode = false; structureMode = false; studyMode = false; campaignsMode = false; reportsMode = false; settingsMode = false; auxiliaryMode=false; profileMode = false; followMode = false; vendorMode = false; agendaMode = false; forcePassword = false; busy = false;
      loadingSummary = false; error = null; summaryError = null; visible = false;
    });
  }

  Widget brand() => Column(children: [
    RichText(text: const TextSpan(style: TextStyle(fontSize: 48, fontWeight: FontWeight.w800, color: navy), children: [
      TextSpan(text: 'IDE'), TextSpan(text: '+', style: TextStyle(color: gold)),
    ])),
    const Text('Fazendo discípulos em todo lugar', textAlign: TextAlign.center),

  ]);

  Widget message(String? value) => value == null ? const SizedBox.shrink() : Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Text(value, style: TextStyle(color: Theme.of(context).colorScheme.error)),
  );

  Widget action(String title, VoidCallback callback) => SizedBox(width: double.infinity, child: FilledButton(
    onPressed: busy ? null : callback,
    child: Padding(padding: const EdgeInsets.symmetric(vertical: 13), child: busy
      ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
      : Text(title)),
  ));

  Widget loginScreen() => Scaffold(body: SafeArea(child: Center(child: SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 430), child: Card(child: Padding(
      padding: const EdgeInsets.all(24),
      child: Form(key: form, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        brand(), const SizedBox(height: 24),
        if(api.token==null) ...[const Text('Bem-vindo ao IDE+',textAlign:TextAlign.center,style:TextStyle(fontSize:22,fontWeight:FontWeight.bold,color:navy)),const SizedBox(height:6),const Text('Entre na sua conta para continuar.',textAlign:TextAlign.center),const SizedBox(height:24)],
        if (api.token == null) ...[
          TextFormField(controller: login, enabled: !busy,enableInteractiveSelection:true, decoration: const InputDecoration(labelText: 'CPF ou e-mail', prefixIcon: Icon(Icons.person_outline)),
            autocorrect: false, autofillHints: const [AutofillHints.username],
            textInputAction: TextInputAction.next, validator: (v) => (v ?? '').trim().isEmpty ? 'Informe seu CPF ou e-mail.' : null),
          const SizedBox(height: 16),
          TextFormField(controller: password, enabled: !busy,enableInteractiveSelection:true, obscureText: !visible, autocorrect:false, enableSuggestions:false, autofillHints: const [AutofillHints.password],
            onFieldSubmitted: (_) => signIn(),
            decoration: InputDecoration(labelText: 'Senha', prefixIcon: const Icon(Icons.lock_outline), suffixIcon: IconButton(
              onPressed: () => setState(() => visible = !visible), icon: Icon(visible ? Icons.visibility_off : Icons.visibility))),
            validator: (v) => (v ?? '').isEmpty ? 'Informe sua senha.' : null),
          if(error!=null||showDenomCode) TextButton.icon(onPressed:busy?null:()=>setState(()=>showDenomCode=!showDenomCode),icon:Icon(showDenomCode?Icons.expand_less:Icons.expand_more),label:const Text('Identificar denominação')),
          Align(alignment:Alignment.centerRight,child:TextButton(onPressed:busy?null:()=>showDialog<void>(context:context,builder:(_)=>AlertDialog(title:const Text('Esqueci minha senha'),content:const Text('A recuperação por e-mail para todos os usuários ainda não está disponível. Se você não é fornecedor, solicite a redefinição ao responsável pelo seu cadastro.'),actions:[TextButton(onPressed:()=>Navigator.of(context).pop(),child:const Text('Fechar')),TextButton(onPressed:(){Navigator.of(context).pop();showDialog<void>(context:context,builder:(_)=>VendorReset(request:(path,method,body)=>api.request(path,method:method,body:body),initialEmail:login.text.contains('@')?login.text.trim():''));},child:const Text('Recuperar acesso do fornecedor'))])),child:const Text('Esqueci minha senha'))),
          if(showDenomCode) TextFormField(controller:denominationCode,enabled:!busy,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Código da denominação',prefixIcon:Icon(Icons.church_outlined),helperText:'Encontre o código no Meu perfil. Fornecedor: código 0.',helperMaxLines:2),validator:(v)=>(v??'').trim().isNotEmpty&&!RegExp(r'^(0|[1-9][0-9]{0,17})$').hasMatch(v!.trim())?'Informe o código numérico.':null),
          if(widget.api==null&&offlinePreparationError!=null)Text(offlinePreparationError!,style:const TextStyle(color:Colors.red)),
          if(busy&&loginStage!=null)Padding(padding:const EdgeInsets.only(top:8,bottom:10),child:Text(loginStage!,textAlign:TextAlign.center,style:const TextStyle(color:navy,fontWeight:FontWeight.w600))),
          message(error), action('Entrar', signIn),
          const SizedBox(height: 20),
          const Divider(),
          const SizedBox(height: 8),
          const Text('Ainda não tem uma conta?', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: gold, foregroundColor: navy, padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12)),
            onPressed: busy ? null : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PresidentialWelcome())),
            icon: const Icon(Icons.person_add_alt_1),
            label: const Text('Criar minha conta', textAlign: TextAlign.center),
          ),

        ] else ...[
          Text(busy ? 'Sessão iniciada. Carregando seu perfil.' : 'Sessão iniciada. Carregue seu perfil para continuar.', textAlign: TextAlign.center),
          message(error), action('Tentar carregar perfil novamente', loadProfile),
          TextButton(onPressed: signOut, child: const Text('Voltar ao login')),
        ],
      ])),
    ))),
  ))));

  Widget passwordScreen() => Scaffold(body: SafeArea(child: Center(child: SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 430), child: Card(child: Padding(
      padding: const EdgeInsets.all(24), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        brand(), const SizedBox(height: 24),
        const Text('Crie sua senha definitiva', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        TextField(controller: newPassword, obscureText: true, enabled: !busy, decoration: const InputDecoration(labelText: 'Nova senha')),
        const SizedBox(height: 16),
        TextField(controller: confirmPassword, obscureText: true, enabled: !busy, decoration: const InputDecoration(labelText: 'Confirme a nova senha')),
        message(error), action('Salvar senha', changePassword),
        TextButton(onPressed: busy ? null : signOut, child: const Text('Sair')),
      ]),
    ))),
  ))));

  String initialPeopleStatus='';bool quickPerson=false;
  void openIndicator(String label){if(level<1||level>4)return;setState((){resetContextViews();peopleMode=true;initialPeopleStatus=const {'Convertidos':'CONVERTIDO','Discipulados':'DISCIPULADO','Batizados':'BATIZADO','Afastados':'AFASTADO','Convertidos no mês':'CONVERSAO_MES','Batizados no mês':'BATISMO_MES'}[label]??'';quickPerson=label=='Convertidos'&&canCreatePeople;avisosNavigation++;});}
  Widget metric(String label, dynamic value, IconData icon) => Card(
    color:Colors.white,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14),side:const BorderSide(color:Color(0xFFE1E7EF))),
    child:InkWell(borderRadius:BorderRadius.circular(14),onTap:level>=1&&level<=4?()=>openIndicator(label):null,child:Padding(padding:const EdgeInsets.all(10),child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.center,children:[
      Row(children:[Container(padding:const EdgeInsets.all(6),decoration:BoxDecoration(color:const Color(0xFFEDF2F9),borderRadius:BorderRadius.circular(9)),child:Icon(icon,color:navy,size:18)),const SizedBox(width:8),
        Expanded(child:FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,child:Text(value?.toString()??'—',style:const TextStyle(fontSize:23,fontWeight:FontWeight.w800,color:navy))))]),
      const SizedBox(height:7),
      Text(label,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12.5,fontWeight:FontWeight.w500,color:Color(0xFF475569))),
    ]))));
  Widget menuSection(String label)=>Padding(padding:const EdgeInsets.fromLTRB(16,12,12,4),child:Text(label.toUpperCase(),style:const TextStyle(fontSize:11,fontWeight:FontWeight.w700,letterSpacing:1,color:Color(0xFF64748B))));
  void openHome(){setState(resetContextViews);loadSummary();}
  Future<bool> editPersonFromDirectory(String id)async{
    try{
      final record=await api.request('/pessoas/$id');if(!mounted)return false;
      final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>PersonForm(read:api.readList,profile:profile!,initial:record,request:(path,method,body)=>api.request(path,method:method,body:body),save:(body)async{await api.request('/pessoas/$id',method:'PUT',body:body);}));
      return saved==true;
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));return false;}
  }
  void openStudentRole({bool closeDrawer=false}){
    if(level<1||level>4)return;
    if(closeDrawer)Navigator.pop(context);
    final session=api.token;
    Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>Scaffold(appBar:AppBar(title:const Text('Minhas aulas como aluno')),body:SafeArea(child:StudentArea(embedded:true,resolve:api.resolveMaterial,request:(path,method,body){if(api.token!=session)throw const ApiFailure('Sessão alterada.');return api.request(path,method:method,body:body);})))));
  }
  void openMyProfile({bool closeDrawer=false}){if(delegated)return;if(closeDrawer)Navigator.pop(context);setState((){resetContextViews();profileMode=true;});}
  Widget profileShortcut({required double size,bool closeDrawer=false}){
    final avatar=PhotoAvatar(photo:profile?['foto'],size:size);
    if(delegated)return avatar;
    return Tooltip(message:'Meu perfil',child:Semantics(button:true,label:'Abrir meu perfil',child:InkWell(key:ValueKey(closeDrawer?'profile-drawer':'profile-home'),borderRadius:BorderRadius.circular(size),onTap:()=>openMyProfile(closeDrawer:closeDrawer),child:Padding(padding:const EdgeInsets.all(3),child:avatar))));
  }
  Future<void> openGuide()async{
    final route=await showDialog<String>(context:context,builder:(_)=>SetupGuide(request:(path,method,body)=>api.request(path,method:method,body:body)));
    if(!mounted||route==null||profile==null||level<1||level>3)return;
    if(!['estrutura','configuracoes','cargos','usuarios','pessoas'].contains(route))return;
    setState((){
      peopleMode=route=='pessoas';usersMode=route=='usuarios';rolesMode=route=='cargos';structureMode=route=='estrutura';settingsMode=route=='configuracoes';auxiliaryMode=settingsMode;
      studyMode=false;campaignsMode=false;reportsMode=false;profileMode=false;followMode=false;vendorMode=false;agendaMode=false;
    });
  }

  Future<void> openAvisos()async{
    if(profile==null||level<1||level>5)return;
    final session=api.token;
    unawaited(refreshInbox());
    final target=await showDialog<String>(context:context,builder:(ctx)=>AvisosDialog(inbox:ValueListenableBuilder<int>(valueListenable:inboxChanges,builder:(_,value,child)=>inboxLinks(ctx)),level:level,delegated:delegated,updates:approvalUpdates,onRead:refreshInbox,request:(path,method,body)=>api.request(path,method:method,body:body)));
    if(!mounted||api.token!=session||profile==null)return;
    unawaited(refreshApprovals());
    if(target=='CONVITES'){await openInvitations();return;}
    if(target=='NOVIDADES'){await openNews();return;}
    if(target=='MENSAGENS'){
      await showDialog<void>(context:context,builder:(_)=>CommunicationInbox(onRead:refreshInbox,request:(path,method,body)=>api.request(path,method:method,body:body)));
      if(mounted&&session==api.token){
        await studentKey.currentState?.refreshUnread();
        await refreshInbox();
      }
      return;
    }
    if(level==5){
      if(target=='ALUNO'){
        if(profileMode){openHome();await WidgetsBinding.instance.endOfFrame;}
        if(mounted&&session==api.token){await studentKey.currentState?.notices();await refreshInbox();}
      }
      return;
    }
    if(target==null)return;
    if(target=='CONGREGACOES'&&[1,2].contains(level)){setState((){resetContextViews();structureMode=true;});return;}
    if(target=='LIMPEZA'&&level==2&&!delegated){setState((){resetContextViews();settingsMode=true;});return;}
    setState((){
      avisosNavigation++;
      peopleMode=false;usersMode=false;rolesMode=false;structureMode=false;campaignsMode=false;reportsMode=false;settingsMode=false; auxiliaryMode=false;profileMode=false;vendorMode=false;
      agendaMode=target.startsWith('AGENDA_');studyMode=target=='TURMAS';followMode=!agendaMode&&!studyMode;
      initialFollowFilter=followMode?target:'PENDENTES';
      initialAgendaToday=agendaMode;initialAgendaType=target=='AGENDA_HOJE_AULA'?'AULA':target=='AGENDA_HOJE_CAMPANHA'?'CAMPANHA':'TODOS';
    });
  }
  Future<void> openPastoral()async{
    final target=await showDialog<String>(context:context,builder:(ctx)=>PastoralPanel(request:(path,method,body)=>api.request(path,method:method,body:body),read:api.readList,profile:profile!,onOpen:(v)=>Navigator.pop(ctx,v)));
    if(!mounted||profile==null||target==null)return;
    if(target=='AVISOS'){await openAvisos();return;}
    if(target=='TAREFAS'){await showDialog<void>(context:context,builder:(_)=>TasksDialog(request:(path,method,body)=>api.request(path,method:method,body:body),read:api.readList,profile:profile!));return;}
    setState((){peopleMode=false;usersMode=false;rolesMode=false;structureMode=false;campaignsMode=false;settingsMode=false; auxiliaryMode=false;profileMode=false;followMode=false;vendorMode=false;agendaMode=false;reportsMode=target=='RELATORIOS';studyMode=target=='DISCIPULADO';});
  }
  Future<void> openSystemOverview()async{
    final session=api.token;
    final target=await showDialog<String>(context:context,builder:(ctx)=>SystemOverview(request:(path,method,body)=>api.request(path,method:method,body:body),read:api.readList,level:level,onOpen:(v)=>Navigator.pop(ctx,v)));
    if(!mounted||api.token!=session||level!=1||target==null)return;
    if(target=='pastoral'){await openPastoral();return;}
    if(target=='avisos'){await openAvisos();return;}
    if(target=='care'){await showDialog<void>(context:context,builder:(_)=>CareDialog(request:(path,method,body)=>api.request(path,method:method,body:body)));return;}
    if(target=='tasks'){await showDialog<void>(context:context,builder:(_)=>TasksDialog(request:(path,method,body)=>api.request(path,method:method,body:body),read:api.readList,profile:profile!));return;}
    setState((){
      peopleMode=false;usersMode=target=='people'||target=='users';rolesMode=target=='roles';structureMode=target=='structure';
      studyMode=target=='study';campaignsMode=target=='campaigns';reportsMode=target=='reports';settingsMode=target=='settings';auxiliaryMode=settingsMode;
      followMode=target=='follow';agendaMode=target=='agenda';profileMode=false;vendorMode=false;
      if(followMode){initialFollowFilter='PENDENTES';avisosNavigation++;}
      if(agendaMode){initialAgendaToday=false;initialAgendaType='TODOS';avisosNavigation++;}
    });
  }
  void resetContextViews(){
    initialPeopleStatus='';quickPerson=false;
    peopleMode=false;usersMode=false;rolesMode=false;structureMode=false;studyMode=false;campaignsMode=false;reportsMode=false;settingsMode=false; auxiliaryMode=false;profileMode=false;followMode=false;vendorMode=false;agendaMode=false;
    summary=null;summaryError=null;loadingSummary=false;
  }
  // O token real do presidente serve apenas para selecionar perfis.
  Future<void> chooseLocalManager() async {
    if((level!=1&&!delegated)||switchingContext)return;
    final before=api.token;
    final original=delegated?presidentToken:before;
    final oldDelegation=profile?['delegacao'];
    final priorId=oldDelegation is Map?oldDelegation['id']:null;
    if(original==null||before==null)return;
    final control=IdeApi(client:api.client)..token=original;
    var attemptedSwitch=false;
    IdeApi? candidate;
    setState(()=>switchingContext=true);
    try{
      final rows=await control.readList('/auth/niveis/usuarios');
      if(!mounted||api.token!=before)return;
      // Prioriza contas com vínculos reais, sem ocultar usuários novos nem trocar identidades automaticamente.
      rows.sort((a,b){
        final ar=int.tryParse(a['registros']?.toString()??'')??0;
        final br=int.tryParse(b['registros']?.toString()??'')??0;
        final byLinks=(br>0?1:0).compareTo(ar>0?1:0);
        return byLinks!=0?byLinks:(a['nome']??'').toString().compareTo((b['nome']??'').toString());
      });
      final selected=await showDialog<String>(context:context,builder:(_)=>LocalManagerPicker(rows:rows,initialLevel:level,currentUser:delegated ? (profile?['id']?.toString()) : null));
      if(!mounted||api.token!=before||selected==null)return;
      attemptedSwitch=true;
      final result=await control.request('/auth/delegar',method:'POST',body:{'usuario_id':selected,if(priorId!=null)'delegacao_anterior':priorId});
      if(!mounted||api.token!=before)return;
      final token=result['token'];
      if(token is! String||token.isEmpty)throw const ApiFailure('Sessão de atuação não retornada.');
      candidate=IdeApi(client:api.client)..token=token;
      final local=await candidate.request('/auth/me');
      candidate.bindIdentity(local['id']);
      if(!mounted||api.token!=before)return;
      if(local['delegacao']==null||local['id'].toString()!=selected||![2,3,4,5].contains(userLevel(local['nivel'])))throw const ApiFailure('Contexto de atuação inválido.');
      final selectedRow=rows.firstWhere((r)=>r['id'].toString()==selected);
      if(userLevel(selectedRow['nivel'])!=userLevel(local['nivel'])||selectedRow['cidade_id']!=null&&selectedRow['cidade_id'].toString()!=local['cidade_id'].toString()){
        throw const ApiFailure('O vínculo do perfil foi alterado. Selecione novamente.');
      }
      // Se a seleção indica vínculos reais, confirme que a sessão desse mesmo
      // usuário consegue acessar os registros antes de abrir a tela.
      final expected=int.tryParse(selectedRow['registros']?.toString()??'')??0;
      if(expected>0){
        final student=userLevel(local['nivel'])==5;
        final path=student?'/nivel4/aluno/me':'/nivel4/turmas';
        final key=student?'matriculas':'turmas';
        var actual=studyRows((await candidate.request(path))[key]);
        if(actual.isEmpty){actual=studyRows((await candidate.request(path))[key]);}
        if(actual.isEmpty)throw const ApiFailure('Os vínculos reais do perfil não foram carregados. Confira novamente antes de atuar.');
      }
      if(!mounted||api.token!=before)return;
      stopOffline();
      ++sessionGeneration;
      presidentToken=original;
      api.token=token;
      api.bindIdentity(local['id']);
      setState((){profile=local;forcePassword=false;error=null;resetContextViews();});
      startApprovalPolling();
      unawaited(loadSummary());
    }catch(e){
      if(candidate!=null){try{await candidate.request('/auth/encerrar-delegacao',method:'POST');}catch(_){}}
      if(mounted&&api.token==before&&priorId!=null&&attemptedSwitch){
        api.token=original;presidentToken=null;
        setState((){profile=null;resetContextViews();});
        await loadProfile();
      }
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));
    }finally{if(mounted)setState(()=>switchingContext=false);}
  }
  Widget? delegatedBanner()=>!delegated?null:SafeArea(child:Material(color:const Color(0xFFFFE0B2),child:Padding(
    padding:const EdgeInsets.fromLTRB(12,8,12,6),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Função: $profileRole',style:const TextStyle(fontWeight:FontWeight.bold,color:Color(0xFF7A4300))),
      Text('${profile?['nome']??''} · conta #${profile?['id']??''} · ${profile?['cidade']??''} · Presidência em atuação',maxLines:2,overflow:TextOverflow.ellipsis),
      Wrap(alignment:WrapAlignment.end,spacing:8,children:[
        OutlinedButton.icon(onPressed:switchingContext?null:chooseLocalManager,icon:const Icon(Icons.switch_account_outlined),label:const Text('Trocar nível')),
        TextButton.icon(onPressed:switchingContext?null:returnToPresident,icon:const Icon(Icons.home_outlined),label:const Text('Presidente')),
      ]),
    ]))));
  Future<void> returnToPresident() async {
    final original=presidentToken;
    if(original==null||switchingContext)return;
    setState(()=>switchingContext=true);
    try{await api.request('/auth/encerrar-delegacao',method:'POST');}catch(_){/* retorno também após expiração */}
    if(!mounted)return;
    api.token=original;
    presidentToken=null;
    setState((){profile=null;resetContextViews();});
    await loadProfile();
    if(mounted)setState(()=>switchingContext=false);
  }
  Widget navigation({required bool desktop}) => SafeArea(child: ListTileTheme(dense:true,contentPadding:const EdgeInsets.symmetric(horizontal:16),child:ListView(padding: EdgeInsets.zero, children: [
    Container(color: navy, padding: const EdgeInsets.fromLTRB(16, 12, 16, 12), child: Column(
      mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [const Expanded(child: Text('IDE+', style: TextStyle(color: gold, fontWeight: FontWeight.bold, fontSize: 25))), profileShortcut(size:38,closeDrawer:!desktop)]),
      const SizedBox(height: 6),
      Text(profile?['nome']?.toString() ?? '', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white)),
      const SizedBox(height: 4),
      if (level >= 0 && level < roles.length) Text(roles[level], style: const TextStyle(color: Colors.white70)),
    ])),
    ListTile(leading: const Icon(Icons.home_outlined), title: const Text('Início'), selected: !peopleMode && !usersMode && !rolesMode && !structureMode && !studyMode && !campaignsMode && !reportsMode && !settingsMode && !profileMode && !followMode && !vendorMode && !agendaMode,
      onTap: () { if (!desktop) Navigator.pop(context); setState(() { peopleMode = false; usersMode = false; rolesMode = false; structureMode = false; studyMode = false; campaignsMode = false; reportsMode = false; settingsMode = false; auxiliaryMode=false; profileMode = false; followMode = false; vendorMode = false; agendaMode = false; }); loadSummary(); }),
    if(!delegated&&unreadNews==0)ListTile(leading:const Icon(Icons.auto_awesome_outlined),title:const Text('Histórico de novidades'),onTap:openingNews?null:(){if(!desktop)Navigator.pop(context);openNews();}),
    if(level==1) ListTile(tileColor:newsTile('gestor-local'),leading:const Icon(Icons.switch_account_outlined),title:newsTitle('Alternar níveis 1 a 5','gestor-local'),onTap:switchingContext?null:(){if(!desktop)Navigator.pop(context);chooseLocalManager();}),
    if(level==0||level==1)ListTile(leading:const Icon(Icons.account_tree_outlined),title:const Text('Organograma e visão do sistema'),onTap:(){if(!desktop)Navigator.pop(context);openSystemOverview();}),
    if(!delegated&&level>=1&&DevicePush.supported) ListTile(leading:const Icon(Icons.notifications_active_outlined),title:Text(devicePush.enabled?'Desativar notificações':'Ativar notificações'),onTap:pushBusy?null:togglePush),
    if (level == 0) ListTile(leading: const Icon(Icons.business_outlined), title: const Text('Clientes, planos e recebíveis'), selected: vendorMode,
      onTap: () { if (!desktop) Navigator.pop(context); setState(() { vendorMode = true; agendaMode = false; profileMode = false; followMode = false; peopleMode = false; usersMode = false; rolesMode = false; structureMode = false; studyMode = false; campaignsMode = false; reportsMode = false; settingsMode = false; auxiliaryMode=false; }); }),
    if(level>=1&&level<=4)menuSection('Trabalho pastoral'),
    if (level >= 1 && level <= 4) ListTile(leading: const Icon(Icons.people_outline), title: const Text('Pessoas'), selected: peopleMode||usersMode,
      onTap: () { if (!desktop) Navigator.pop(context); setState(() { resetContextViews();usersMode=true; }); }),
    if (level >= 1 && level <= 4) ListTile(leading: const Icon(Icons.assignment_outlined), title: const Text('Acompanhamento'), selected: followMode,
      onTap: () { if (!desktop) Navigator.pop(context); setState(() { initialFollowFilter='PENDENTES'; avisosNavigation++; followMode = true; profileMode = false; settingsMode = false; auxiliaryMode=false; reportsMode = false; campaignsMode = false; studyMode = false; structureMode = false; rolesMode = false; peopleMode = false; usersMode = false; vendorMode = false; agendaMode = false; }); }),
    if(level>=1&&level<=4)ListTile(leading:const Icon(Icons.favorite_border),title:const Text('Central de cuidado pastoral'),onTap:(){if(!desktop)Navigator.pop(context);showDialog<void>(context:context,builder:(_)=>CareDialog(request:(path,method,body)=>api.request(path,method:method,body:body)));}),
    if(level>=1&&level<=4)ListTile(leading:const Icon(Icons.task_alt),title:const Text('Tarefas e responsabilidades'),onTap:()async{if(!desktop)Navigator.pop(context);await showDialog<void>(context:context,builder:(_)=>TasksDialog(request:(path,method,body)=>api.request(path,method:method,body:body),read:api.readList,profile:profile!));}),
    if (level >= 1 && level <= 4) ListTile(leading: const Icon(Icons.calendar_month_outlined), title: const Text('Agenda'), selected: agendaMode,
      onTap: () { if (!desktop) Navigator.pop(context); setState(() { initialAgendaToday=false; initialAgendaType='TODOS'; avisosNavigation++; agendaMode = true; peopleMode = false; usersMode = false; rolesMode = false; structureMode = false; studyMode = false; campaignsMode = false; reportsMode = false; settingsMode = false; auxiliaryMode=false; profileMode = false; followMode = false; vendorMode = false; }); }),
    if(level>=1&&level<=4)menuSection('Gestão e estrutura'),
    if(level>=1&&level<=4)ListTile(leading:const Icon(Icons.school_outlined),title:const Text('Minhas aulas como aluno'),onTap:()=>openStudentRole(closeDrawer:!desktop)),
    if (level >= 1 && level <= 3) ListTile(leading: const Icon(Icons.badge_outlined), title: const Text('Cargos e funções'), selected: rolesMode,
      onTap: () { if (!desktop) Navigator.pop(context); setState(() { rolesMode = true; peopleMode = false; usersMode = false; structureMode = false; studyMode = false; campaignsMode = false; reportsMode = false; settingsMode = false; auxiliaryMode=false; profileMode = false; followMode = false; vendorMode = false; agendaMode = false; }); }),
    if (level >= 1 && level <= 4) ListTile(leading: const Icon(Icons.church_outlined), title: Text(level == 1 ? 'Estrutura' : 'Congregações'), selected: structureMode,
      onTap: () { if (!desktop) Navigator.pop(context); setState(() { structureMode = true; rolesMode = false; peopleMode = false; usersMode = false; studyMode = false; campaignsMode = false; reportsMode = false; settingsMode = false; auxiliaryMode=false; profileMode = false; followMode = false; vendorMode = false; agendaMode = false; }); }),
    if (level >= 1 && level <= 4) ListTile(leading: const Icon(Icons.menu_book_outlined), title: const Text('Discipulado'), selected: studyMode,
      onTap: () { if (!desktop) Navigator.pop(context); setState(() { studyMode = true; structureMode = false; rolesMode = false; peopleMode = false; usersMode = false; campaignsMode = false; reportsMode = false; settingsMode = false; auxiliaryMode=false; profileMode = false; followMode = false; vendorMode = false; agendaMode = false; }); }),
    if (level >= 1 && level <= 4) ListTile(leading: const Icon(Icons.campaign_outlined), title: const Text('Campanhas'), selected: campaignsMode,
      onTap: () { if (!desktop) Navigator.pop(context); setState(() { campaignsMode = true; studyMode = false; structureMode = false; rolesMode = false; peopleMode = false; usersMode = false; reportsMode = false; settingsMode = false; auxiliaryMode=false; profileMode = false; followMode = false; vendorMode = false; agendaMode = false; }); }),
    if(level==1||level==2)ListTile(leading:const Icon(Icons.insights_outlined),title:const Text('Painel estratégico pastoral'),onTap:(){if(!desktop)Navigator.pop(context);openPastoral();}),
    if (level >= 1 && level <= 4) ListTile(leading: const Icon(Icons.bar_chart_outlined), title: const Text('Painel gerencial'), selected: reportsMode,
      onTap: () { if (!desktop) Navigator.pop(context); setState(() { reportsMode = true; campaignsMode = false; studyMode = false; structureMode = false; rolesMode = false; peopleMode = false; usersMode = false; settingsMode = false; auxiliaryMode=false; profileMode = false; followMode = false; vendorMode = false; agendaMode = false; }); }),
    if(level>=1&&level<=4)menuSection('Administração'),
    if (level >= 1 && level <= 4) ListTile(tileColor:newsTile('cadastros-auxiliares'),leading: const Icon(Icons.list_alt_outlined), title: newsTitle('Cadastros auxiliares','cadastros-auxiliares'), selected: settingsMode&&auxiliaryMode,
      onTap: () { if (!desktop) Navigator.pop(context); setState(() { resetContextViews(); settingsMode=true; auxiliaryMode=true; }); }),
    if (level >= 1 && level <= 4) ListTile(tileColor:newsTile('configuracoes'),leading: const Icon(Icons.settings_outlined), title: newsTitle('Configurações','configuracoes'), selected: settingsMode&&!auxiliaryMode,
      onTap: () { if (!desktop) Navigator.pop(context); setState(() { resetContextViews(); settingsMode=true; auxiliaryMode=false; }); }),
  ])));

  Widget dashboard() {
    final desktop = MediaQuery.sizeOf(context).width >= 900;
    final raw = summary?['funil'];
    final f = level == 0 ? summary : (raw is Map ? raw : null);
    final items = level == 0
      ? [('Clientes ativos', f?['clientes_ativos'], Icons.business), ('Clientes', f?['clientes'], Icons.groups),
         ('A receber (R\$)', f?['a_receber'], Icons.payments_outlined), ('Vencido (R\$)', f?['vencido'], Icons.warning_amber),
         ('Recebido no mês (R\$)', f?['recebido_mes'], Icons.check_circle_outline)]
      : [('Convertidos', f?['convertidos'], Icons.people_outline), ('Discipulados', f?['discipulados'], Icons.menu_book),
         ('Batizados', f?['batizados'], Icons.water_drop_outlined), ('Afastados', f?['afastados'], Icons.person_off_outlined),
         ('Convertidos no mês', f?['convertidos_mes'], Icons.person_add_alt), ('Batizados no mês', f?['batizados_mes'], Icons.water_drop)];
    return Scaffold(
      appBar: AppBar(toolbarHeight:52,titleSpacing:8,titleTextStyle:const TextStyle(fontSize:18,fontWeight:FontWeight.w600,color:Colors.white),title: Text(agendaMode ? 'IDE+ · Agenda' : vendorMode ? 'IDE+ · Fornecedor' : followMode ? 'IDE+ · Acompanhamento' : profileMode ? 'IDE+ · Meu perfil' : settingsMode ? (auxiliaryMode?'IDE+ · Cadastros auxiliares':'IDE+ · Configurações') : reportsMode ? 'IDE+ · Painel gerencial' : campaignsMode ? 'IDE+ · Campanhas' : studyMode ? 'IDE+ · Discipulado' : structureMode ? 'IDE+ · Estrutura' : rolesMode ? 'IDE+ · Cargos e funções' : usersMode ? 'IDE+ · Pessoas e acessos' : peopleMode ? 'IDE+ · Pessoas' : 'IDE+ · Início',maxLines:1,overflow:TextOverflow.ellipsis), backgroundColor: navy, foregroundColor: Colors.white, bottom:newsBanner(), actions: [
        if(offlinePeople!=null)IconButton(tooltip:offlinePeople!.online?'Cadastros pendentes: ${offlinePeople!.pending}':'Sem conexão · ${offlinePeople!.pending} cadastros pendentes',onPressed:()=>offlinePeople?.sync(),icon:Badge(isLabelVisible:offlinePeople!.pending>0,label:Text('${offlinePeople!.pending}'),child:Icon(offlinePeople!.online?Icons.cloud_upload_outlined:Icons.cloud_off_outlined))),
        if (!peopleMode && !usersMode && !rolesMode && !structureMode && !studyMode && !campaignsMode && !reportsMode && !settingsMode && !profileMode && !followMode && !vendorMode && !agendaMode) IconButton(tooltip: 'Atualizar indicadores', onPressed: loadingSummary ? null : (){refreshInbox();loadSummary();}, icon: const Icon(Icons.refresh)),
        if(level>=1&&level<=4)bell(),
        if(peopleMode||usersMode||rolesMode||structureMode||studyMode||campaignsMode||reportsMode||settingsMode||profileMode||followMode||vendorMode||agendaMode)IconButton(tooltip:'Início',onPressed:openHome,icon:const Icon(Icons.home_outlined)),
        IconButton(tooltip: 'Sair', onPressed: signOut, icon: const Icon(Icons.logout)),
      ]),
      drawer: desktop ? null : Drawer(child: navigation(desktop: false)),
      bottomNavigationBar: offlinePeople==null?delegatedBanner():SafeArea(child:Material(color:offlineSessionVerified&&offlinePeople!.ready?Colors.green.shade50:Colors.orange.shade50,child:ListTile(dense:true,leading:Icon(offlineSessionVerified&&offlinePeople!.ready?Icons.check_circle:Icons.warning_amber,color:offlineSessionVerified&&offlinePeople!.ready?Colors.green:Colors.orange),title:Text(offlineSessionVerified&&offlinePeople!.ready?'Acesso offline preparado':'Acesso offline não preparado'),subtitle:Text(offlinePreparationError??offlinePeople!.issue??'${offlinePeople!.pending} cadastro(s) aguardando envio'),trailing:IconButton(tooltip:'Preparar acesso offline',onPressed:()async{await rememberOfflineSession();await offlinePeople?.refresh();},icon:const Icon(Icons.refresh))))),
      body: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (desktop) ...[SizedBox(width: 245, child: Material(color: Colors.white, child: navigation(desktop: true))), const VerticalDivider(width: 1)],
        Expanded(child: SafeArea(child: SingleChildScrollView(padding: EdgeInsets.all(desktop ? 20 : 12), child: Center(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1100), child: agendaMode ? AgendaPage(key:ValueKey('agenda-$avisosNavigation'),todayOnly:initialAgendaToday,initialType:initialAgendaType,read: api.readList, profile: profile!, request: (path, method, body) => api.request(path, method: method, body: body), upload: api.uploadMaterial, resolve: api.resolveMaterial) : vendorMode ? VendorPage(read: api.readList, request: (path, method, body) => api.request(path, method: method, body: body), onChanged: () { loadSummary(); }) : followMode ? FollowUpPage(key:ValueKey('follow-$avisosNavigation'),initialFilter:initialFollowFilter,read: api.readList, profile: profile!, request: (path, method, body) => api.request(path, method: method, body: body), onChanged: () { loadSummary(); }) : profileMode ? ProfilePage(profile: profile!, request: (path, method, body) => api.request(path, method: method, body: body), onSaved: loadProfile) : settingsMode ? SettingsPage(key:ValueKey(auxiliaryMode?'auxiliares':'administracao'),auxiliary:auxiliaryMode,read: api.readList, profile: profile!, request: (path, method, body) => api.request(path, method: method, body: body),onReset:loadProfile,updates:approvalUpdates) : reportsMode ? ReportsPage(read: api.readList, profile: profile!, request: (path, method, body) => api.request(path, method: method, body: body)) : campaignsMode ? CampaignsPage(read: api.readList, profile: profile!, request: (path, method, body) => api.request(path, method: method, body: body)) : studyMode ? StudyPage(invites:invitationCount,onInboxClosed:refreshInbox,read: api.readList, profile: profile!, request: (path, method, body) => api.request(path, method: method, body: body), upload: api.uploadMaterial, resolve: api.resolveMaterial) : structureMode ? StructurePage(read: api.readList, profile: profile!, request: (path, method, body) => api.request(path, method: method, body: body), onChanged: () { loadProfile(); }) : rolesMode ? RolesPage(read: api.readList, profile: profile!, request: (path, method, body) => api.request(path, method: method, body: body)) : usersMode ? UsersPage(read: api.readList, profile: profile!, request: (path, method, body) => api.request(path, method: method, body: body),onPastoral:()=>setState((){resetContextViews();peopleMode=true;initialPeopleStatus='';quickPerson=false;avisosNavigation++;}),onNewPerson:()=>setState((){resetContextViews();peopleMode=true;initialPeopleStatus='';quickPerson=true;avisosNavigation++;}),onEditPerson:editPersonFromDirectory) : peopleMode ? PeoplePage(key:ValueKey('people-$avisosNavigation'),initialStatus:initialPeopleStatus,quickCreate:quickPerson,
          read: api.readList, profile: profile!, canCreate: canCreatePeople,offline:offlinePeople,request:(path,method,body)=>api.request(path,method:method,body:body),
          readDetail: (path) => api.request(path),
          action: (id, kind, data) async { await api.request(kind == 'status' ? '/pessoas/$id/status' : '/acompanhamento/pessoas/$id/$kind', method: kind == 'plano' ? 'PUT' : 'POST', body: data); },
          canEdit: level == 1 || (profile?['permissoes'] is List && (profile!['permissoes'] as List).contains('pessoas.editar')),
          edit: (id, data) async { await api.request('/pessoas/$id', method: 'PUT', body: data); },
          save: (data) async { await api.request('/pessoas', method: 'POST', body: data); },
          onChanged: () { loadSummary(); },
        ) : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Card(color:Colors.white,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14),side:const BorderSide(color:Color(0xFFE1E7EF))),child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
                profileShortcut(size:44),const SizedBox(width:10),
                Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  ...profileIdentityLines(),
                ])),
              ]),
              if(invitationCount>0)InvitationTile(count:invitationCount,onTap:openInvitations),
              if(level==1)Padding(padding:const EdgeInsets.only(top:8),child:FilledButton.icon(onPressed:switchingContext?null:chooseLocalManager,icon:const Icon(Icons.switch_account_outlined),label:const Text('Alternar níveis 1 a 5'))),
              if(level==1) Padding(padding:const EdgeInsets.only(top:8),child:OutlinedButton.icon(onPressed:()=>setState((){resetContextViews();usersMode=true;}),icon:const Icon(Icons.groups_outlined),label:const Text('Todas as pessoas'))),
              if(level>=1&&level<=3)Wrap(spacing:6,runSpacing:4,children:[
                TextButton.icon(onPressed:openGuide,icon:const Icon(Icons.checklist_outlined,size:17),label:const Text('Primeiros passos'),style:TextButton.styleFrom(visualDensity:VisualDensity.compact)),
              ])
            ]))),
            const SizedBox(height:12),
            Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, runSpacing: 8, children: [
              const Text('Indicadores', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            ]),
            if (loadingSummary) const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: LinearProgressIndicator()),
            if (summaryError != null) ...[
              message(summaryError),
              OutlinedButton.icon(onPressed: loadSummary, icon: const Icon(Icons.refresh), label: const Text('Tentar novamente')),
            ],
            if (level >= 0 && level <= 4) LayoutBuilder(builder: (context, constraints) => GridView(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: constraints.maxWidth >= 850 ? 4 : constraints.maxWidth >= 260 ? 2 : 1,
                mainAxisExtent: 96 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0).toDouble(),
                crossAxisSpacing: 8, mainAxisSpacing: 8,
              ),
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: items.map((i) => metric(i.$1, i.$2, i.$3)).toList(),
            )),
            const SizedBox(height: 24),
            const Text('IDE+ · Fazendo discípulos em todo lugar'),
          ],
        )),
      )))),
      ]),
    );
  }

  String get profileRole {
    final role=actingRole(level);
    final cargo=profile?['cargo']?.toString().trim()??'';
    if(cargo.isEmpty||cargo.toLowerCase()==role.toLowerCase())return role;
    return '$role · $cargo';
  }

  List<Widget> profileIdentityLines()=>[
    Text('Olá, ${profile?['nome']??''}',style:const TextStyle(fontWeight:FontWeight.w800,fontSize:18,color:navy)),
    if(level>=1&&level<=5)
      Padding(padding:const EdgeInsets.symmetric(vertical:3),child:Text(
        'Função: $profileRole',
        style:const TextStyle(fontSize:14,fontWeight:FontWeight.w700,color:Color(0xFF244B88)),
      )),
    if(level>=2&&level<=5)...[
      Text('Pastor Presidente: ${profile?['pastor_presidente_nome']??'Não definido'}',style:const TextStyle(fontSize:12,color:Color(0xFF475569))),
      Text('Pastor ou gestor local: ${profile?['pastor_local_nome']??'Não definido'}',style:const TextStyle(fontSize:12,color:Color(0xFF475569))),
    ],
  ];
  @override
  Widget build(BuildContext context) {
    if(inviteCode!=null&&profile==null)return Scaffold(body:SafeArea(child:Center(child:StudentInviteAcceptance(initialCode:inviteCode!,onActivated:enterActivatedStudent,onDone:()=>setState(()=>inviteCode=null),request:(path,method,body)=>api.request(path,method:method,body:body)))));
    if (profile == null && restoringOffline) return const Scaffold(body:Center(child:Column(mainAxisSize:MainAxisSize.min,children:[CircularProgressIndicator(),SizedBox(height:16),Text('Verificando acesso salvo no aparelho…')])));
    if (profile == null) return loginScreen();
    if (forcePassword) return passwordScreen();
    if(restrictedOffline||offlinePeople?.online==false)return offlineScreen();
    if(level==5){
      return Scaffold(appBar:AppBar(title:Text(profileMode?'IDE+ · Meu perfil':'IDE+ · Aluno'),bottom:newsBanner(),actions:[
      if(!delegated)IconButton(tooltip:profileMode?'Voltar ao aluno':'Meu perfil',onPressed:profileMode?openHome:()=>openMyProfile(),icon:Icon(profileMode?Icons.home_outlined:Icons.person_outline)),
      bell(),
      if(!delegated&&DevicePush.supported)IconButton(onPressed:pushBusy?null:togglePush,icon:Icon(devicePush.enabled?Icons.notifications_active:Icons.notifications_off_outlined),tooltip:devicePush.enabled?'Desativar notificações':'Ativar notificações'),
      IconButton(onPressed:signOut,icon:const Icon(Icons.logout),tooltip:delegated?'Voltar à presidência':'Sair'),
    ]),bottomNavigationBar:delegatedBanner(),body:SafeArea(child:profileMode?SingleChildScrollView(padding:const EdgeInsets.all(12),child:ProfilePage(profile:profile!,request:(path,method,body)=>api.request(path,method:method,body:body),onSaved:loadProfile)):Column(children:[Padding(padding:const EdgeInsets.fromLTRB(12,8,12,4),child:Card(child:Padding(padding:const EdgeInsets.all(12),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[profileShortcut(size:44),const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:profileIdentityLines()))])))),Expanded(child:StudentArea(key:studentKey,onInboxClosed:refreshInbox,resolve:api.resolveMaterial,request:(path,method,body)=>api.request(path,method:method,body:body),embedded:true))])));
    }
    return KeyedSubtree(key:ValueKey('perfil-$sessionGeneration-${profile?['id']}-${profile?['cidade_id']}'),child:dashboard());
  }
}

String actingRole(int level)=>switch(level){1=>'Pastor Presidente',2=>'Pastor Local',3=>'Coordenador',4=>'Professor',5=>'Aluno',_=>'Outros'};
class LocalManagerPicker extends StatefulWidget {
  const LocalManagerPicker({super.key,required this.rows,this.initialLevel=2,this.currentUser});
  final List<Map<String,dynamic>> rows;
  final int initialLevel;
  final String? currentUser;
  @override
  State<LocalManagerPicker> createState()=>_LocalManagerPickerState();
}
class _LocalManagerPickerState extends State<LocalManagerPicker>{
  String query='';
  late int selectedLevel=widget.initialLevel==1?2:widget.initialLevel;
  static const colors={2:Color(0xFF175DA8),3:Color(0xFF087C83),4:Color(0xFF6542A6),5:Color(0xFF176B42)};
  @override
  Widget build(BuildContext context){
    final list=widget.rows.where((r)=>userLevel(r['nivel'])==selectedLevel&&[r['nome'],r['cidade'],r['estado'],r['id'],r['cpf_final'],r['email_identificacao'],r['nomes_turmas']].any((v)=>v.toString().toLowerCase().contains(query))).toList();
    return AlertDialog(title:const Text('Alternar níveis do IDE+'),content:SizedBox(width:480,height:(MediaQuery.sizeOf(context).height*.55).clamp(200.0,500.0).toDouble(),child:ListView(children:[
      const Text('Escolha um perfil ativo da sua denominação. Sua sessão de presidente será preservada.'),
      const SizedBox(height:8),
      const Text('Atenção: ações feitas aqui alteram dados reais. Para simulações, escolha usuários e turmas de teste.',style:TextStyle(color:Color(0xFF9A4C08),fontWeight:FontWeight.w600)),
      const SizedBox(height:8),
      Wrap(spacing:6,runSpacing:4,children:[
        for(final n in [2,3,4,5]) ChoiceChip(
          label:Text('$n · ${actingRole(n)}'),selected:selectedLevel==n,
          selectedColor:colors[n],showCheckmark:false,labelStyle:TextStyle(color:selectedLevel==n?Colors.white:colors[n]),
          onSelected:(_)=>setState(()=>selectedLevel=n),
        ),
      ]),
      const SizedBox(height:8),
      TextField(decoration:const InputDecoration(labelText:'Buscar nome, cidade ou conta',prefixIcon:Icon(Icons.search)),onChanged:(v)=>setState(()=>query=v.trim().toLowerCase())),
      const SizedBox(height:8),
      if(list.isEmpty)Padding(padding:const EdgeInsets.all(8),child:Text('Nenhum usuário ativo no nível $selectedLevel. Cadastre e ative a conta antes de testar.')),
      for(final r in list) ...[
        ListTile(
          leading:CircleAvatar(backgroundColor:colors[selectedLevel],foregroundColor:Colors.white,child:Text('$selectedLevel')),
          title:Text(r['nome'].toString()),subtitle:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
            Text("${r['cidade']} · ${r['estado']} · conta #${r['id']}"),
            if(r['cpf_final']!=null||r['email_identificacao']!=null)Text([if(r['cpf_final']!=null)'CPF final ${r['cpf_final']}',if(r['email_identificacao']!=null)r['email_identificacao']].join(' · ')),
            if(r['registros']!=null)Text(selectedLevel==5?'${r['registros']} matrícula(s) ativa(s)':'${r['registros']} turma(s) · ${r['matriculas_ativas']??0} matrícula(s) · ${r['aulas_agendadas']??0} aula(s)',style:TextStyle(color:colors[selectedLevel],fontWeight:FontWeight.w600)),
            if(r['nomes_turmas'] is List&&(r['nomes_turmas'] as List).isNotEmpty)Text((r['nomes_turmas'] as List).join(', '),maxLines:2,overflow:TextOverflow.ellipsis),
          ]),
          enabled:r['id'].toString()!=widget.currentUser,
          trailing:r['id'].toString()==widget.currentUser?const Icon(Icons.check_circle,color:Colors.green):const Icon(Icons.chevron_right),
          onTap:r['id'].toString()==widget.currentUser?null:() async {
            final count=int.tryParse(r['registros']?.toString()??'');
            if(count==0){
              final proceed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
                title:const Text('Conta sem vínculos ativos'),
                content:Text("A conta #${r['id']} não possui ${selectedLevel==5?'matrículas ativas':'turmas ativas'}. Se você procura dados existentes, volte e escolha a conta que possui vínculos. Deseja continuar com esta conta mesmo assim?"),
                actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Escolher outra conta')),TextButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Continuar'))],
              ));
              if(proceed!=true||!mounted)return;
            }
            if(context.mounted)Navigator.pop(context,r['id'].toString());
          },
        )
      ],
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancelar'))]);
  }
}

// Entrada pública da adesão; não cria contas ou pagamentos enquanto o serviço
// de contratação ainda não estiver implementado e validado no servidor.
class PresidentialWelcome extends StatelessWidget {
  const PresidentialWelcome({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Primeiro acesso — IDE+')),
    body: SafeArea(child: Center(child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Icon(Icons.church_outlined, size: 56, color: navy),
          const SizedBox(height: 16),
          Text('Adesão do Pastor Presidente', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          const Text('Cadastre sua denominação para começar a utilizar o IDE+.', textAlign: TextAlign.center),
          const SizedBox(height: 24),
          const Card(child: Column(children: [
            ListTile(leading: Icon(Icons.person_outline), title: Text('1. Cadastro do presidente e da denominação')),
            ListTile(leading: Icon(Icons.mail_outline), title: Text('2. Confirmação do e-mail')),
            ListTile(leading: Icon(Icons.layers_outlined), title: Text('3. Escolha do plano')),
            ListTile(leading: Icon(Icons.payment), title: Text('4. Pagamento pelo Asaas')),
            ListTile(leading: Icon(Icons.lock_open), title: Text('5. Liberação do acesso presidencial')),
          ])),
          const SizedBox(height: 20),
          const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('A contratação automática ainda está em preparação. Nenhum cadastro ou pagamento será solicitado nesta tela até o serviço estar disponível.'))),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Voltar ao login')),
        ]),
      ),
    ))),
  );
}

class StudentInviteAcceptance extends StatefulWidget {
  const StudentInviteAcceptance({super.key,required this.request,this.initialCode='',this.onDone,this.onActivated});
  final Future<void> Function(String)? onActivated;
  final String initialCode;
  final VoidCallback? onDone;
  final Future<Map<String,dynamic>> Function(String,String,Map<String,dynamic>?) request;
  @override
  State<StudentInviteAcceptance> createState()=>_StudentInviteAcceptanceState();
}
class _StudentInviteAcceptanceState extends State<StudentInviteAcceptance>{
  late final code=TextEditingController(text:widget.initialCode);
  final password=TextEditingController(), confirmation=TextEditingController();
  bool saving=false, showPassword=false, showConfirmation=false;
  String? error;
  @override
  void dispose(){code.dispose();password.dispose();confirmation.dispose();super.dispose();}
  Future<void> accept()async{
    if(saving)return;
    if(password.text.length<8){setState(()=>error='A senha precisa ter pelo menos 8 caracteres.');return;}
    if(password.text!=confirmation.text){setState(()=>error='As duas senhas estão diferentes. Confira e tente novamente.');return;}
    if(utf8.encode(password.text).length>72){setState(()=>error='A senha excede o limite permitido.');return;}
    setState((){saving=true;error=null;});
    try{
      final result=await widget.request('/auth/convites/aceitar','POST',{'codigo':code.text.trim(),'senha':password.text});
      final token=result['token'];
      if(mounted&&token is String&&token.isNotEmpty&&widget.onActivated!=null){
        final activate=widget.onActivated!;
        setState(()=>saving=false);
        if(widget.onDone==null)Navigator.pop(context);
        await activate(token);
        return;
      }
      if(mounted){setState(()=>saving=false);if(widget.onDone!=null){widget.onDone!();}else{Navigator.pop(context);}ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Acesso ativado. Entre com seu CPF ou e-mail e a nova senha.')));}
    }catch(e){if(mounted)setState((){saving=false;error=e.toString();});}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!saving,child:AlertDialog(title:const Text('Aceitar convite de aluno'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
    if(widget.initialCode.isEmpty)TextField(controller:code,enabled:!saving,decoration:const InputDecoration(labelText:'Código do convite')) else const Padding(padding:EdgeInsets.only(bottom:16),child:Text('Seu convite já está preenchido. Crie e confirme sua senha para ativar o acesso.')),
    TextField(controller:password,enabled:!saving,obscureText:!showPassword,autocorrect:false,enableSuggestions:false,onChanged:(_)=>setState(()=>error=null),decoration:InputDecoration(labelText:'Crie sua senha',helperText:'Mínimo de 8 caracteres',suffixIcon:IconButton(tooltip:showPassword?'Ocultar senha':'Mostrar senha',onPressed:()=>setState(()=>showPassword=!showPassword),icon:Icon(showPassword?Icons.visibility_off:Icons.visibility)))),
    const SizedBox(height:16),
    TextField(controller:confirmation,enabled:!saving,obscureText:!showConfirmation,autocorrect:false,enableSuggestions:false,onChanged:(_)=>setState(()=>error=null),decoration:InputDecoration(labelText:'Confirme sua senha',suffixIcon:IconButton(tooltip:showConfirmation?'Ocultar senha':'Mostrar senha',onPressed:()=>setState(()=>showConfirmation=!showConfirmation),icon:Icon(showConfirmation?Icons.visibility_off:Icons.visibility)))),
    const SizedBox(height:12),
    if(confirmation.text.isNotEmpty&&password.text==confirmation.text&&password.text.length>=8)const Text('As senhas coincidem.',style:TextStyle(color:Colors.green)),
    if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
  ])),actions:[TextButton(onPressed:saving?null:()=>widget.onDone!=null?widget.onDone!():Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:saving?null:accept,child:const Text('Ativar acesso'))]));
}
