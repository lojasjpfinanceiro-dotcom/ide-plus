const test=require('node:test');
const assert=require('node:assert/strict');
const {questoesValidas,versao,corrigir}=require('../src/avaliacoes');
const questions=[
  {pergunta:'Primeira questão',opcoes:['A','B'],correta:1},
  {pergunta:'Segunda questão',opcoes:['C','D'],correta:0}
];
test('Corrige respostas e aplica nota mínima',()=>{
  assert.deepEqual(corrigir(questions,[1,0],70),{pontos:2,nota:100,aprovado:true});
  assert.deepEqual(corrigir(questions,[1,1],70),{pontos:1,nota:50,aprovado:false});
  assert.equal(corrigir(questions,[1,1],50).aprovado,true);
});
test('Rejeita prova incompleta e alternativas inválidas',()=>{
  for(const respostas of [[1],[1,2],[1,'0'],null])assert.throws(()=>corrigir(questions,respostas,70),{status:400});
  assert.throws(()=>corrigir([],[],70),{status:400});
});
test('Ignora questões inválidas e detecta mudança no gabarito',()=>{
  assert.deepEqual(questoesValidas([{perguntas:[...questions,{pergunta:'Invalida',opcoes:['A'],correta:0}]}]),questions);
  assert.notEqual(versao(questions),versao([{...questions[0],correta:0},questions[1]]));
});
