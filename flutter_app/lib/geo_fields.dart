import 'package:flutter/material.dart';

String? geoId(dynamic v)=>v==null||v.toString().trim().isEmpty?null:v.toString();
String geoSearch(String value){
  var s=value.toLowerCase().trim();
  const accents={'áàâãä':'a','éèêë':'e','íìîï':'i','óòôõö':'o','úùûü':'u','ç':'c','ñ':'n'};
  for(final e in accents.entries){for(final a in e.key.split('')){s=s.replaceAll(a,e.value);}}
  return s;
}
const brazilStates={'AC':'Acre','AL':'Alagoas','AP':'Amapá','AM':'Amazonas','BA':'Bahia','CE':'Ceará','DF':'Distrito Federal','ES':'Espírito Santo','GO':'Goiás','MA':'Maranhão','MT':'Mato Grosso','MS':'Mato Grosso do Sul','MG':'Minas Gerais','PA':'Pará','PB':'Paraíba','PR':'Paraná','PE':'Pernambuco','PI':'Piauí','RJ':'Rio de Janeiro','RN':'Rio Grande do Norte','RS':'Rio Grande do Sul','RO':'Rondônia','RR':'Roraima','SC':'Santa Catarina','SP':'São Paulo','SE':'Sergipe','TO':'Tocantins'};
String cityCountry(Map<String,dynamic> row){
  final s=(row['pais']??row['geo_pais']??'Não informado').toString();
  return ['br','brasil','brazil'].contains(geoSearch(s))?'Brasil':s;
}
String cityState(Map<String,dynamic> row){
  final s=(row['estado']??'Não informado').toString();
  if(cityCountry(row)=='Brasil'){
    final code=brazilStates.containsKey(s.toUpperCase())?s.toUpperCase():brazilStates.keys.where((k)=>geoSearch(brazilStates[k]!)==geoSearch(s)).firstOrNull;
    if(code!=null)return '${brazilStates[code]} ($code)';
  }
  return s;
}
class SearchChoice extends StatelessWidget{
  const SearchChoice({super.key,required this.label,required this.value,required this.rows,required this.onChanged,this.idKey='id',this.requiredValue=false,this.clearable=false});
  final String label,idKey;
  final String? value;
  final List<Map<String,dynamic>> rows;
  final ValueChanged<String?>? onChanged;
  final bool requiredValue,clearable;
  @override
  Widget build(BuildContext context){
    final selected=rows.where((r)=>geoId(r[idKey])==value).firstOrNull;
    final enabled=onChanged!=null&&rows.isNotEmpty;
    return Padding(padding:const EdgeInsets.only(bottom:12),child:FormField<String>(
      key:ValueKey('$label-$value'),initialValue:value,validator:(v)=>requiredValue&&(v==null||selected==null)?'Selecione uma opção.':null,
      builder:(field)=>InkWell(
        onTap:!enabled?null:()async{
          final pick=await showDialog<String>(context:context,builder:(_)=>_GeoPicker(label:label,rows:rows,idKey:idKey,selected:value,clearable:clearable));
          if(!context.mounted||pick==null)return;
          final next=geoId(pick);field.didChange(next);onChanged!(next);
        },
        child:InputDecorator(decoration:InputDecoration(labelText:label,enabled:enabled,filled:true,fillColor:selected!=null?const Color(0xFFE5F5E8):Colors.white,errorText:field.errorText,suffixIcon:Icon(enabled?Icons.search:Icons.lock_outline)),isEmpty:selected==null,
          child:Text(selected?['nome']?.toString()??(rows.isEmpty?'Nenhuma opção':'Selecionar'),overflow:TextOverflow.ellipsis,maxLines:1)),
      ),
    ));
  }
}
class _GeoPicker extends StatefulWidget{
  const _GeoPicker({required this.label,required this.rows,required this.idKey,required this.selected,required this.clearable});
  final String label,idKey;
  final String? selected;
  final List<Map<String,dynamic>> rows;
  final bool clearable;
  @override
  State<_GeoPicker> createState()=>_GeoPickerState();
}
class _GeoPickerState extends State<_GeoPicker>{
  String query='';
  @override
  Widget build(BuildContext context){
    final q=geoSearch(query);
    final matches=widget.rows.where((r)=>geoSearch('${r['nome']??''} ${r['codigo']??''} ${r['busca']??''}').contains(q)).toList();
    return AlertDialog(title:Text(widget.label),
      content:SizedBox(width:450,child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(autofocus:true,onChanged:(v)=>setState(()=>query=v),textInputAction:TextInputAction.search,decoration:const InputDecoration(labelText:'Digite para pesquisar',prefixIcon:Icon(Icons.search))),
        const SizedBox(height:8),
        Flexible(child:SizedBox(height:300,child:ListView.builder(itemCount:matches.length+(widget.clearable?1:0),itemBuilder:(context,index){
          if(widget.clearable&&index==0)return ListTile(title:const Text('Sem seleção'),onTap:()=>Navigator.pop(context,''));
          final r=matches[index-(widget.clearable?1:0)];
          final id=geoId(r[widget.idKey]);
          return ListTile(title:Text(r['nome']?.toString()??''),trailing:id==widget.selected?const Icon(Icons.check):null,onTap:id==null?null:()=>Navigator.pop(context,id));
        }))),
        if(matches.isEmpty)const Text('Nenhum resultado encontrado.'),
      ])),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancelar'))]);
  }
}
class CityFields extends StatefulWidget{
  const CityFields({super.key,required this.cities,required this.value,required this.onChanged,this.requiredValue=true,this.cityLabel='Cidade',this.clearable=false});
  final List<Map<String,dynamic>> cities;
  final String? value;
  final ValueChanged<String?>? onChanged;
  final bool requiredValue,clearable;
  final String cityLabel;
  @override
  State<CityFields> createState()=>_CityFieldsState();
}
class _CityFieldsState extends State<CityFields>{
  String? country,state;
  List<String> get countries=>widget.cities.map(cityCountry).toSet().toList()..sort((a,b)=>a==b?0:a=='Brasil'?-1:b=='Brasil'?1:a.compareTo(b));
  List<String> get states=>widget.cities.where((r)=>cityCountry(r)==country).map(cityState).toSet().toList()..sort();
  List<Map<String,dynamic>> get cities=>widget.cities.where((r)=>cityCountry(r)==country&&cityState(r)==state).toList()..sort((a,b)=>geoSearch(a['nome'].toString()).compareTo(geoSearch(b['nome'].toString())));
  List<Map<String,dynamic>> rows(List<String> list)=>[for(final s in list){'id':s,'nome':s}];
  void sync(){
    final row=widget.cities.where((r)=>geoId(r['id'])==widget.value).firstOrNull;
    if(row!=null){country=cityCountry(row);state=cityState(row);return;}
    if(!countries.contains(country)){country=countries.contains('Brasil')?'Brasil':countries.length==1?countries.first:null;state=null;}
    if(!states.contains(state)){state=states.length==1?states.first:null;}
  }
  @override
  void initState(){super.initState();sync();}
  @override
  void didUpdateWidget(covariant CityFields oldWidget){super.didUpdateWidget(oldWidget);sync();}
  @override
  Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    SearchChoice(label:'País',value:country,rows:rows(countries),onChanged:widget.onChanged==null?null:(v){
      if(v==country)return;
      setState((){country=v;state=states.length==1?states.first:null;});
      if(widget.value!=null)widget.onChanged!(null);
    }),
    SearchChoice(label:'Estado',value:state,rows:rows(states),onChanged:widget.onChanged==null?null:(v){
      if(v==state)return;
      setState(()=>state=v);
      if(widget.value!=null)widget.onChanged!(null);
    }),
    SearchChoice(label:widget.cityLabel,value:widget.value,rows:cities,onChanged:widget.onChanged,requiredValue:widget.requiredValue,clearable:widget.clearable),
    if(widget.cities.isEmpty)const Padding(padding:EdgeInsets.only(bottom:8),child:Text('Nenhuma cidade autorizada cadastrada na estrutura.')),
  ]);
}
