# IDE+ — Organograma vivo

Inventário inicial de 29/12/2026, árvore `ebf5fda1b1c7d8a01a740fc078cb3a4305433cb5` da branch flutter-piloto. Base: README, server.js, roles.dart, system_overview.dart e inventário de arquivos. Não é auditoria integral de permissões nem teste em produção.

## Hierarquia vigente

```mermaid
graph TD
 F["N0 Fornecedor — comercial separado"] -. denominação .-> P["N1 Pastor presidente"]
 P --> L["N2 Pastor local"]
 L --> C["N3 Coordenador"]
 C --> T["N4 Líder / equipe / professor conforme atribuições"]
 T --> A["N5 Aluno / discípulo"]
```

## Módulos

```mermaid
graph TD
 I["IDE+"] --> ADM["Estrutura, pessoas, usuários, cargos, configurações"]
 I --> EV["Evangelismo, campanhas, território"]
 I --> DI["Discipulado, turmas, aulas, materiais, avaliações"]
 I --> AC["Acompanhamento, visitas, tarefas, agenda, batismo"]
 I --> CO["Comunicação, avisos, push"]
 I --> GE["Painéis, metas, relatórios, PDFs"]
 I --> FO["Fornecedor, clientes, planos, recebíveis"]
```

## Jornada

```mermaid
graph TD
 E[Evangelismo] --> P[Cadastro] --> A[Acompanhamento] --> M[Matrícula] --> L[Aulas e frequência] --> V[Avaliação] --> C[Conclusão] --> B[Registro autorizado de batismo] --> S[Cuidado pastoral]
```

Batismo não automático. Supervisão presidencial de alunos é somente leitura na tela system_overview.dart; atalhos mantêm identidade presidencial. Cargos têm permissões adicionais e ajustes locais. Autocadastro comercial não deve ser confundido com o fornecedor existente. Regras detalhadas de cada operação ainda precisam de auditoria das rotas e testes.

## Arquitetura

```mermaid
graph LR
 U[Flutter Web / mobile] --> API[Express API]
 API --> DB[(PostgreSQL)]
 U --> SW[Cache de abertura offline]
 API --> PUSH[Notificações]
 GH[GitHub] --> R[Render / build Flutter]
 R --> U
```

## Inventário técnico inicial

A existência de um arquivo não comprova disponibilidade para todos os níveis nem funcionamento em produção.

- [db/schema.sql](../db/schema.sql)
- [flutter_app/lib/agenda.dart](../flutter_app/lib/agenda.dart)
- [flutter_app/lib/assessments.dart](../flutter_app/lib/assessments.dart)
- [flutter_app/lib/avisos.dart](../flutter_app/lib/avisos.dart)
- [flutter_app/lib/campaigns.dart](../flutter_app/lib/campaigns.dart)
- [flutter_app/lib/care.dart](../flutter_app/lib/care.dart)
- [flutter_app/lib/communication.dart](../flutter_app/lib/communication.dart)
- [flutter_app/lib/course_progress.dart](../flutter_app/lib/course_progress.dart)
- [flutter_app/lib/device_push.dart](../flutter_app/lib/device_push.dart)
- [flutter_app/lib/diploma_pdf.dart](../flutter_app/lib/diploma_pdf.dart)
- [flutter_app/lib/evangelism_panel.dart](../flutter_app/lib/evangelism_panel.dart)
- [flutter_app/lib/followup.dart](../flutter_app/lib/followup.dart)
- [flutter_app/lib/geo_fields.dart](../flutter_app/lib/geo_fields.dart)
- [flutter_app/lib/goals.dart](../flutter_app/lib/goals.dart)
- [flutter_app/lib/lesson_summary.dart](../flutter_app/lib/lesson_summary.dart)
- [flutter_app/lib/main.dart](../flutter_app/lib/main.dart)
- [flutter_app/lib/materials.dart](../flutter_app/lib/materials.dart)
- [flutter_app/lib/novidades.dart](../flutter_app/lib/novidades.dart)
- [flutter_app/lib/offline_people.dart](../flutter_app/lib/offline_people.dart)
- [flutter_app/lib/pastoral_panel.dart](../flutter_app/lib/pastoral_panel.dart)
- [flutter_app/lib/people.dart](../flutter_app/lib/people.dart)
- [flutter_app/lib/photos.dart](../flutter_app/lib/photos.dart)
- [flutter_app/lib/program_import.dart](../flutter_app/lib/program_import.dart)
- [flutter_app/lib/quick_create.dart](../flutter_app/lib/quick_create.dart)
- [flutter_app/lib/report_pdf.dart](../flutter_app/lib/report_pdf.dart)
- [flutter_app/lib/reports.dart](../flutter_app/lib/reports.dart)
- [flutter_app/lib/roles.dart](../flutter_app/lib/roles.dart)
- [flutter_app/lib/settings.dart](../flutter_app/lib/settings.dart)
- [flutter_app/lib/setup_guide.dart](../flutter_app/lib/setup_guide.dart)
- [flutter_app/lib/structure.dart](../flutter_app/lib/structure.dart)
- [flutter_app/lib/student.dart](../flutter_app/lib/student.dart)
- [flutter_app/lib/study.dart](../flutter_app/lib/study.dart)
- [flutter_app/lib/system_overview.dart](../flutter_app/lib/system_overview.dart)
- [flutter_app/lib/task_performance.dart](../flutter_app/lib/task_performance.dart)
- [flutter_app/lib/tasks.dart](../flutter_app/lib/tasks.dart)
- [flutter_app/lib/territory_panel.dart](../flutter_app/lib/territory_panel.dart)
- [flutter_app/lib/users.dart](../flutter_app/lib/users.dart)
- [flutter_app/lib/vendor.dart](../flutter_app/lib/vendor.dart)
- [flutter_app/lib/vendor_reset.dart](../flutter_app/lib/vendor_reset.dart)
- [server.js](../server.js)
- [src/acompanhamento.js](../src/acompanhamento.js)
- [src/aulas-iniciais.js](../src/aulas-iniciais.js)
- [src/auth.js](../src/auth.js)
- [src/avaliacoes.js](../src/avaliacoes.js)
- [src/batismo.js](../src/batismo.js)
- [src/cpf.js](../src/cpf.js)
- [src/db.js](../src/db.js)
- [src/limpeza.js](../src/limpeza.js)
- [src/migrate.js](../src/migrate.js)
- [src/novidades.js](../src/novidades.js)
- [src/novidades.json](../src/novidades.json)
- [src/pessoa_identidade.js](../src/pessoa_identidade.js)
- [src/push.js](../src/push.js)
- [src/routes/acompanhamento.js](../src/routes/acompanhamento.js)
- [src/routes/auth.js](../src/routes/auth.js)
- [src/routes/campanhas.js](../src/routes/campanhas.js)
- [src/routes/cargos.js](../src/routes/cargos.js)
- [src/routes/config.js](../src/routes/config.js)
- [src/routes/discipulado.js](../src/routes/discipulado.js)
- [src/routes/estrutura.js](../src/routes/estrutura.js)
- [src/routes/fornecedor.js](../src/routes/fornecedor.js)
- [src/routes/geo.js](../src/routes/geo.js)
- [src/routes/nivel4.js](../src/routes/nivel4.js)
- [src/routes/painel.js](../src/routes/painel.js)
- [src/routes/pessoas.js](../src/routes/pessoas.js)
- [src/routes/usuarios.js](../src/routes/usuarios.js)
- [src/usuario_escopo.js](../src/usuario_escopo.js)
- [src/usuario_exclusao.js](../src/usuario_exclusao.js)

## Manutenção obrigatória

Toda alteração funcional deve atualizar este documento no mesmo commit: módulo, nível, permissões, fluxo, rotas, dados, efeitos em outros módulos e testes. Diferenciar planejado, implementado e validado. Não registrar dados pessoais nem segredos. Antes de modificar código, consultar este mapa e os arquivos correspondentes. Atualizar também a visão interna system_overview.dart quando a navegação ou hierarquia mudar. Não afirmar que documentação está sincronizada sem revisar o diff.

## Histórico

- 29/12/2026: criação do inventário e diagramas iniciais; auditoria detalhada pendente.

- 29/12/2026: acesso de nível 0 ao organograma versionado via GET /api/fornecedor/organograma, com consulta atualizada e PDF gerado no cliente. Validação em produção pendente.

- 29/12/2026: PDF do fornecedor passa a apresentar uma página gráfica colorida com os seis níveis extraídos do diagrama hierárquico deste documento. As descrições resumidas ficam em vendor_organogram.dart e devem ser revisadas junto com a hierarquia. Validação de compilação e impressão pendente.

- 29/12/2026: mapa gráfico detalhado em docs/mapa-funcional.json, servido pelo endpoint de organograma. Atualizar JSON e Markdown no mesmo commit de qualquer alteração funcional. PDFs geral, por nível e consolidado. Fluxos são sínteses das rotas e menus, não auditoria exaustiva.


## Central de avisos — leitura e pendências

Comunicados, novidades e avisos informativos individuais são marcados como lidos ao abrir. Campanhas de hoje e aulas futuras são informativos operacionais; se o conjunto mudar, o informativo volta a ficar não lido. Pendências reais (sem responsável ativo, primeiro contato, ações de hoje/vencidas, aulas de hoje e anteriores sem confirmação) permanecem enquanto a contagem calculada for positiva, ainda que haja recibos antigos. O sino soma as quantidades de trabalho pendente e informações não lidas; as categorias podem se sobrepor. Recibos antigos válidos são respeitados automaticamente. Se uma leitura antiga não foi registrada, o usuário pode confirmar a leitura dos informativos exibidos em lote, sem alterar dados ou autorizações. O histórico de comunicados e novidades permanece disponível, assim como informativos atuais lidos. Convites e autorizações que exigem decisão permanecem pendentes até a resolução; resultados informativos de solicitações de congregação e recusas de limpeza registram ciência ao abrir a decisão. O aplicativo atualiza o sino após mutações bem-sucedidas.
