const AULAS_INICIAIS = [
 ['Salvação pela graça','Efésios 2:8–10; João 3:16','Compreender a salvação pela graça mediante a fé.','Conversar sobre graça, fé e boas obras como fruto da fé.','Ler Efésios 2 e anotar o que aprendeu.','A salvação é apresentada como quê em Efésios 2?','Dom de Deus','Recompensa por mérito'],
 ['Arrependimento e nova vida','Atos 3:19; 2 Coríntios 5:17','Entender arrependimento e mudança de vida.','Refletir sobre voltar-se para Deus e viver uma nova vida.','Ler 2 Coríntios 5:17 e escrever uma reflexão.','O arrependimento envolve o quê?','Voltar-se para Deus','Apenas mudar de aparência'],
 ['A Palavra de Deus','2 Timóteo 3:16–17; Salmo 119:105','Cultivar a leitura bíblica.','Conversar sobre ensino, correção e orientação pela Escritura.','Separar um horário diário para leitura bíblica.','Segundo Salmo 119:105, a Palavra é comparada a quê?','Lâmpada para os pés','Uma riqueza material'],
 ['Oração','Mateus 6:5–13; Filipenses 4:6','Desenvolver uma vida de oração.','Estudar o Pai Nosso e conversar sobre gratidão e súplica.','Praticar a oração durante a semana.','Jesus ensina a orar para impressionar pessoas?','Não','Sim'],
 ['Perdão','Mateus 18:21–35; Efésios 4:32','Refletir sobre o perdão recebido e oferecido.','Estudar a parábola do servo que não perdoou.','Ler Mateus 18 e refletir sobre o perdão.','Qual atitude Efésios 4:32 incentiva?','Perdoar uns aos outros','Guardar rancor'],
 ['Comunhão e igreja','Atos 2:42–47; Hebreus 10:24–25','Valorizar a comunhão cristã.','Conversar sobre ensino, oração, cuidado e convivência na igreja.','Participar de uma atividade da igreja.','Atos 2:42 menciona qual prática?','Comunhão','Isolamento'],
 ['O Espírito Santo','João 14:26; Gálatas 5:22–23','Conhecer a atuação do Espírito Santo na vida cristã.','Estudar o ensino de Jesus e o fruto do Espírito.','Ler Gálatas 5 e refletir sobre o fruto do Espírito.','Qual é um fruto do Espírito?','Amor','Inveja'],
 ['Batismo nas águas','Mateus 28:19–20; Romanos 6:3–4; Atos 8:36–38','Compreender o batismo e preparar-se para conversar com o pastor.','Estudar o significado do batismo conforme o ensino da igreja.','Levar dúvidas sobre o batismo ao professor ou pastor.','Mateus 28:19 inclui qual orientação?','Fazer discípulos e batizar','Buscar prestígio pessoal']
];

const NOME='Discipulado — da conversão ao batismo';
async function importarAulas(client,denominacao,cidade,usuario){
 await client.query('SELECT pg_advisory_xact_lock(hashtext($1))',['ide-aulas:'+denominacao+':'+cidade]);
 const existente=(await client.query('SELECT id FROM curriculos WHERE denominacao_id=$1 AND cidade_id IS NOT DISTINCT FROM $2 AND nome=$3 ORDER BY id LIMIT 1',[denominacao,cidade,NOME])).rows[0];
 
 const c=existente||(await client.query('INSERT INTO curriculos(denominacao_id,cidade_id,nome,descricao,criado_por) VALUES($1,$2,$3,$4,$5) RETURNING id',[denominacao,cidade,NOME,'Oito aulas bíblicas com objetivos, referências, explicações, tarefas e perguntas.',usuario])).rows[0];
 const m=(await client.query("SELECT id FROM modulos WHERE curriculo_id=$1 AND nome='Aulas de discipulado' ORDER BY id LIMIT 1",[c.id])).rows[0]||(await client.query("INSERT INTO modulos(curriculo_id,ordem,nome) VALUES($1,1,'Aulas de discipulado') RETURNING id",[c.id])).rows[0];
 const titulos=new Set((await client.query('SELECT l.titulo FROM licoes l JOIN modulos m ON m.id=l.modulo_id WHERE m.curriculo_id=$1',[c.id])).rows.map(l=>l.titulo.trim().toLowerCase()));
 let n=0,importadas=0;
 let ordem=Number((await client.query('SELECT COALESCE(MAX(ordem),0) AS n FROM licoes WHERE modulo_id=$1',[m.id])).rows[0].n);
 for(const [titulo,versiculos,objetivo,resumo,tarefa,pergunta,certa,errada] of AULAS_INICIAIS){
  const opcoes=n++%2?[errada,certa]:[certa,errada];
  if(titulos.has(titulo.trim().toLowerCase()))continue;
  await client.query('INSERT INTO licoes(denominacao_id,cidade_id,modulo_id,ordem,titulo,versiculos,objetivo,resumo,tarefa,perguntas,criado_por) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)',[denominacao,cidade,m.id,++ordem,titulo,versiculos,objetivo,resumo,tarefa,JSON.stringify([{pergunta,opcoes,correta:opcoes.indexOf(certa)}]),usuario]);importadas++;
 }
 return {importadas,curriculo_id:c.id};
}
module.exports={importarAulas,NOME};
