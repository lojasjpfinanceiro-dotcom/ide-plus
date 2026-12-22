const crypto = require('node:crypto');

function questoesValidas(rows) {
  const questions=[];
  for(const row of rows) {
    for(const q of Array.isArray(row.perguntas)?row.perguntas:[]) {
      if(!q || typeof q.pergunta!=='string' || !q.pergunta.trim() || !Array.isArray(q.opcoes) ||
         q.opcoes.length<2 || q.opcoes.length>6 || q.opcoes.some(o=>typeof o!=='string'||!o.trim()) ||
         !Number.isInteger(q.correta)||q.correta<0||q.correta>=q.opcoes.length) continue;
      questions.push({pergunta:q.pergunta,opcoes:q.opcoes,correta:q.correta});
    }
  }
  return questions;
}
function versao(questions) {
  return crypto.createHash('sha256').update(JSON.stringify(questions)).digest('hex');
}
function corrigir(questions, answers, minimum) {
  if(!questions.length || questions.length>200 || !Array.isArray(answers) || answers.length!==questions.length ||
      answers.some((v,i)=>!Number.isInteger(v)||v<0||v>=questions[i].opcoes.length)) {
    throw Object.assign(new Error('Responda todas as questões com uma opção válida.'),{status:400});
  }
  const pontos=answers.filter((v,i)=>v===questions[i].correta).length;
  const nota=Math.round(pontos/questions.length*10000)/100;
  return {pontos,nota,aprovado:nota>=Number(minimum)};
}
module.exports={questoesValidas,versao,corrigir};
