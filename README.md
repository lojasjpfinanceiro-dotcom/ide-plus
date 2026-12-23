# IDE+ — Fazendo discípulos em todo lugar

Plataforma configurável de evangelismo, discipulado e congregações (v2).

## Níveis
- **0 – Fornecedor:** clientes (denominações), planos e recebíveis.
- **1 – Pastor Presidente:** estrutura (denominação, cidades, congregações), usuários, cargos, pessoas da sede, configurações padrão e fechamento geral.
- **2 – Pastor Local:** congregações da cidade (dirigentes), usuários e cargos da cidade, batismo, configurações próprias.
- **3 – Coordenador:** equipe (Nível 4), pessoas, campanhas e discipulado.
- **4 – Líder / Equipe:** pessoas e atividades.
- **5 – Aluno / Discípulo:** acesso pessoal a aulas, materiais, frequência, avaliações, comunicados e certificado.

## Encerramento do escopo
Evangelismo → cadastro → acompanhamento → matrícula → aulas, frequência e avaliação → conclusão do discipulado → registro de batismo. Cuidado pastoral e retorno quando necessário. O batismo não é automático pela conclusão do curso.

## Acesso do fornecedor
A mesma tela de login aceita a conta de nível 0. As variáveis `FORNECEDOR_EMAIL` e `FORNECEDOR_SENHA` criam a primeira conta de fornecedor quando ainda não existe. Alterá-las não redefine a senha existente. Não compartilhe credenciais em documentação ou conversas.

## Supervisão presidencial (Flutter)
Menu Organograma e visão do sistema: níveis 1 a 5, quantidade de contas ativas e supervisão de matrículas com busca e cidade. Não há impersonação nem acesso a provas como outro aluno. Nível 0 é separado da administração pastoral.

## Rodar
```
cp .env.example .env   # ajuste DATABASE_URL, JWT_SECRET e o login do Nível 0
npm install
npm start
```
O banco é criado/atualizado sozinho a cada inicialização (`db/schema.sql`).
A versão anterior do código está na branch `legado-v1`, apenas para histórico. A publicação serve exclusivamente o Flutter, em URL por commit. Endereços antigos redirecionam para a versão atual. Para compilar para publicação, execute `bash flutter_app/build-render.sh`.

## Recuperação de acesso do fornecedor (operador autorizado)
A rotina manual `node scripts/recuperar-fornecedor.js` exige as variáveis privadas FORNECEDOR_EMAIL (e-mail já cadastrado), FORNECEDOR_NOVA_SENHA (senha provisória forte) e CONFIRMAR_RECUPERACAO_FORNECEDOR=SIM. Execute somente no ambiente administrativo, verificando antes o banco de destino. Não inclua valores em commits, logs ou mensagens. Remova a senha provisória e a confirmação do ambiente após executar. O próximo login exige troca de senha. A rotina não cria contas nem altera usuários de outros níveis. JWTs já emitidos não são automaticamente invalidados; durante a troca obrigatória as rotas comerciais ficam bloqueadas.

## Recuperação por e-mail do nível 0
No Render configure RESEND_API_KEY (chave privada de envio) e RECUPERACAO_EMAIL_DE (remetente de domínio verificado no Resend). JWT_SECRET deve ser forte e já configurado. Use o botão Esqueci a senha do fornecedor no login Flutter. Código de oito dígitos, 15 minutos de validade, cinco tentativas e intervalo de cinco minutos entre envios. A redefinição invalida as sessões anteriores do fornecedor. Não coloque chaves em commits. A rotina manual continua como contingência.

### Central presidencial de módulos
Na página inicial e no menu Organograma e visão do sistema, o nível 1 pode abrir os módulos organizados por níveis 1 a 4 e consultar a supervisão do nível 5. Os atalhos mantêm a identidade e as permissões do pastor presidente; não simulam contas de outros usuários. Nível 0 permanece isolado.
