# Validação prática do IDE+ — versão piloto

A aprovação da compilação e dos testes automatizados não substitui o teste
em navegador e aparelho real. Não utilizar dados reais para criar registros
fictícios, excluir cadastros ou simular recebimentos.

## Antes dos testes
- Confirmar no Render a branch flutter-piloto e o commit publicado.
- Confirmar que /api/health responde e /api/versao identifica a versão.
- Conferir se /flutter/index.html abre, inclusive após recarregar a página.
- Preferir ambiente de homologação com PostgreSQL separado e dados fictícios.
- Não enviar senhas, CPF completo, tokens ou fotografias reais nos registros de erro.

## Roteiro por nível
| Nível | Testes principais |
| --- | --- |
| 0 | Login, clientes, planos, mensalidades, recebíveis, suspensão e redefinição de senha. |
| 1 | Primeiros passos, sede, congregações, logotipo, usuários, cargos, configurações, dados gerais. |
| 2 | Cidade de atuação, dirigentes, equipes, campanhas, acompanhamento, batismo, turmas e relatórios. |
| 3 | Cadastro de equipe, permissões autorizadas, acompanhamento e turmas. |
| 4 | Cadastro autorizado, pessoas atribuídas, contatos, chamadas e avaliações permitidas. |

## Fluxos completos
- Criar pessoa sem duplicar CPF; reutilizar cadastro em usuário/equipe.
- Vincular campanha, atribuir responsável, registrar contato e agendar atividade.
- Criar currículo, módulos, lições e materiais; matricular; confirmar chamada.
- Aplicar prova, concluir formação e reemitir certificado com o mesmo número.
- Registrar batismo, afastamento e retorno preservando etapa e histórico.
- Conferir painel e relatórios com os dados da homologação.

## Telas e dispositivos
- Navegador desktop, Android e Safari do iPhone.
- Larguras 320, 390 e 1280 pixels; teclado aberto, retrato e paisagem.
- Menu, rolagem, diálogos, busca, filtros e botões sem cortes.
- Foto pela câmera/galeria, abertura de materiais e compartilhamento PDF.
- Login inválido, senha provisória, conexão lenta, logout durante carregamento.
- Confirmar que dados de uma conta não aparecem em outra.

## Critério de liberação
Todos os fluxos críticos aprovados; sem falha de acesso entre denominações,
sem perda de históricos, sem duplicidade de cobranças ou certificados.
Registrar versão, dispositivo, nível, ação, resultado esperado e resultado
observado. Não publicar nas lojas nesta fase.
