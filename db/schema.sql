-- IDE+ v2 — estrutura de banco
-- Hierarquia: Denominação → Cidade (com país/estado) → Congregação
-- Níveis: 0 Fornecedor · 1 Pastor Presidente · 2 Pastor Local · 3 Coordenador · 4 Líder/Equipe
-- Idempotente: pode rodar a cada inicialização.

CREATE TABLE IF NOT EXISTS ide_versao (
  versao INTEGER PRIMARY KEY,
  aplicado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============ Nível 0: fornecedor, planos e recebíveis ============
CREATE TABLE IF NOT EXISTS planos (
  id BIGSERIAL PRIMARY KEY,
  nome VARCHAR(80) NOT NULL,
  preco_mensal NUMERIC(10,2) NOT NULL DEFAULT 0,
  max_congregacoes INTEGER,              -- NULL = ilimitado
  ativo BOOLEAN NOT NULL DEFAULT TRUE,
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS denominacoes (
  id BIGSERIAL PRIMARY KEY,
  nome VARCHAR(160) NOT NULL,
  logo TEXT,                              -- data URI (imagem reduzida)
  plano_id BIGINT REFERENCES planos(id),
  status VARCHAR(20) NOT NULL DEFAULT 'ATIVO' CHECK (status IN ('ATIVO','SUSPENSO','CANCELADO')),
  contato_nome VARCHAR(160),
  contato_telefone VARCHAR(30),
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS cobrancas (
  id BIGSERIAL PRIMARY KEY,
  denominacao_id BIGINT NOT NULL REFERENCES denominacoes(id) ON DELETE CASCADE,
  competencia DATE NOT NULL,              -- primeiro dia do mês
  valor NUMERIC(10,2) NOT NULL,
  vencimento DATE NOT NULL,
  status VARCHAR(20) NOT NULL DEFAULT 'ABERTA' CHECK (status IN ('ABERTA','PAGA','CANCELADA')),
  pago_em DATE,
  observacao TEXT,
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (denominacao_id, competencia)
);

-- ============ Estrutura ministerial ============
CREATE TABLE IF NOT EXISTS cidades (
  id BIGSERIAL PRIMARY KEY,
  denominacao_id BIGINT NOT NULL REFERENCES denominacoes(id) ON DELETE CASCADE,
  pais VARCHAR(80) NOT NULL DEFAULT 'Brasil',
  estado VARCHAR(80) NOT NULL,
  nome VARCHAR(120) NOT NULL,
  is_sede BOOLEAN NOT NULL DEFAULT FALSE, -- cidade da igreja sede (Nível 1)
  responsavel_id BIGINT,                  -- Pastor Local (usuário nível 2)
  responsavel_todas BOOLEAN NOT NULL DEFAULT FALSE,
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS congregacoes (
  id BIGSERIAL PRIMARY KEY,
  denominacao_id BIGINT NOT NULL REFERENCES denominacoes(id) ON DELETE CASCADE,
  cidade_id BIGINT NOT NULL REFERENCES cidades(id) ON DELETE CASCADE,
  nome VARCHAR(160) NOT NULL,
  endereco VARCHAR(200),
  bairro VARCHAR(100),
  is_sede BOOLEAN NOT NULL DEFAULT FALSE,
  responsavel_id BIGINT,                  -- pastor/evangelista/presbítero da congregação
  dirigente_id BIGINT,                    -- dirigente definido pelo Nível 2
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============ Usuários, cargos e permissões ============
CREATE TABLE IF NOT EXISTS cargos (
  id BIGSERIAL PRIMARY KEY,
  denominacao_id BIGINT NOT NULL REFERENCES denominacoes(id) ON DELETE CASCADE,
  cidade_id BIGINT REFERENCES cidades(id) ON DELETE CASCADE, -- NULL = padrão do Nível 1
  nivel SMALLINT NOT NULL CHECK (nivel BETWEEN 1 AND 4),
  nome VARCHAR(100) NOT NULL,
  ativo BOOLEAN NOT NULL DEFAULT TRUE,
  criado_por BIGINT,
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS usuarios (
  id BIGSERIAL PRIMARY KEY,
  denominacao_id BIGINT REFERENCES denominacoes(id) ON DELETE CASCADE, -- NULL só no Nível 0
  nivel SMALLINT NOT NULL CHECK (nivel BETWEEN 0 AND 5),
  nome VARCHAR(160) NOT NULL,
  email VARCHAR(180) NOT NULL,
  senha_hash VARCHAR(200) NOT NULL,
  telefone VARCHAR(30),
  foto TEXT,
  cidade_id BIGINT REFERENCES cidades(id) ON DELETE SET NULL,
  cargo_id BIGINT REFERENCES cargos(id) ON DELETE SET NULL,
  ativo BOOLEAN NOT NULL DEFAULT TRUE,
  criado_por BIGINT,
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
-- Identidade de acesso é única dentro de cada denominação. O fornecedor tem escopo próprio.
CREATE UNIQUE INDEX IF NOT EXISTS usuarios_email_den_unq ON usuarios (denominacao_id,LOWER(email)) WHERE denominacao_id IS NOT NULL AND email IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS usuarios_email_fornecedor_unq ON usuarios (LOWER(email)) WHERE denominacao_id IS NULL AND email IS NOT NULL;
CREATE INDEX IF NOT EXISTS usuarios_email_login_idx ON usuarios (LOWER(email)) WHERE email IS NOT NULL;
DROP INDEX IF EXISTS usuarios_email_unq;

DO $$ BEGIN
  ALTER TABLE cidades ADD CONSTRAINT cidades_resp_fk FOREIGN KEY (responsavel_id) REFERENCES usuarios(id) ON DELETE SET NULL;
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
  ALTER TABLE congregacoes ADD CONSTRAINT congregacoes_resp_fk FOREIGN KEY (responsavel_id) REFERENCES usuarios(id) ON DELETE SET NULL;
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
  ALTER TABLE congregacoes ADD CONSTRAINT congregacoes_dir_fk FOREIGN KEY (dirigente_id) REFERENCES usuarios(id) ON DELETE SET NULL;
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

CREATE TABLE IF NOT EXISTS permissoes (
  codigo VARCHAR(60) PRIMARY KEY,
  modulo VARCHAR(40) NOT NULL,
  descricao VARCHAR(160) NOT NULL,
  ordem INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS cargo_permissoes (
  cargo_id BIGINT NOT NULL REFERENCES cargos(id) ON DELETE CASCADE,
  codigo VARCHAR(60) NOT NULL REFERENCES permissoes(codigo) ON DELETE CASCADE,
  PRIMARY KEY (cargo_id, codigo)
);

-- Ajuste de um cargo padrão (do Nível 1) só para uma cidade: desativar ou personalizar permissões
CREATE TABLE IF NOT EXISTS cargo_cidade_ajustes (
  cargo_id BIGINT NOT NULL REFERENCES cargos(id) ON DELETE CASCADE,
  cidade_id BIGINT NOT NULL REFERENCES cidades(id) ON DELETE CASCADE,
  ativo BOOLEAN NOT NULL DEFAULT TRUE,
  permissoes TEXT[], -- NULL = segue o padrão da denominação
  PRIMARY KEY (cargo_id, cidade_id)
);

-- Exceção individual: marca acesso sim/não para um usuário específico
CREATE TABLE IF NOT EXISTS usuario_permissoes (
  usuario_id BIGINT NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
  codigo VARCHAR(60) NOT NULL REFERENCES permissoes(codigo) ON DELETE CASCADE,
  permitido BOOLEAN NOT NULL,
  PRIMARY KEY (usuario_id, codigo)
);

-- ============ Configurações (padrão do N1, herdado e ampliado pelo N2) ============
CREATE TABLE IF NOT EXISTS config_itens (
  id BIGSERIAL PRIMARY KEY,
  denominacao_id BIGINT NOT NULL REFERENCES denominacoes(id) ON DELETE CASCADE,
  cidade_id BIGINT REFERENCES cidades(id) ON DELETE CASCADE, -- NULL = padrão do Nível 1
  tipo VARCHAR(30) NOT NULL CHECK (tipo IN ('COMO_CHEGOU','TIPO_TRABALHO','TIPO_EVENTO','TIPO_VISITA')),
  nome VARCHAR(120) NOT NULL,
  ativo BOOLEAN NOT NULL DEFAULT TRUE,
  criado_por BIGINT,
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Item padrão desativado por uma cidade (Nível 2), sem afetar o Nível 1
CREATE TABLE IF NOT EXISTS config_desativados (
  item_id BIGINT NOT NULL REFERENCES config_itens(id) ON DELETE CASCADE,
  cidade_id BIGINT NOT NULL REFERENCES cidades(id) ON DELETE CASCADE,
  PRIMARY KEY (item_id, cidade_id)
);

-- ============ Pessoas (convertidos) ============
CREATE TABLE IF NOT EXISTS pessoas (
  id BIGSERIAL PRIMARY KEY,
  denominacao_id BIGINT NOT NULL REFERENCES denominacoes(id) ON DELETE CASCADE,
  cidade_id BIGINT NOT NULL REFERENCES cidades(id) ON DELETE CASCADE,
  congregacao_id BIGINT REFERENCES congregacoes(id) ON DELETE SET NULL,
  nome VARCHAR(160) NOT NULL,
  foto TEXT,
  cpf VARCHAR(14),
  telefone VARCHAR(30),
  nascimento DATE,
  endereco VARCHAR(200),
  numero VARCHAR(20),
  bairro VARCHAR(100),
  observacao TEXT,
  como_chegou_id BIGINT REFERENCES config_itens(id) ON DELETE SET NULL,
  status VARCHAR(20) NOT NULL DEFAULT 'CONVERTIDO' CHECK (status IN ('CONVERTIDO','DISCIPULADO','BATIZADO','CADASTRO')),
  data_conversao DATE DEFAULT CURRENT_DATE,
  data_batismo DATE,
  batizado_por BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
  autoriza_dados BOOLEAN NOT NULL DEFAULT FALSE,
  criado_por BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS pessoas_cidade_idx ON pessoas (cidade_id, status);

-- ============ Campanhas, agenda e discipulado (telas nas próximas etapas) ============
CREATE TABLE IF NOT EXISTS campanhas (
  id BIGSERIAL PRIMARY KEY,
  denominacao_id BIGINT NOT NULL REFERENCES denominacoes(id) ON DELETE CASCADE,
  cidade_id BIGINT NOT NULL REFERENCES cidades(id) ON DELETE CASCADE,
  nome VARCHAR(160) NOT NULL,
  tipo_trabalho_id BIGINT REFERENCES config_itens(id) ON DELETE SET NULL,
  inicio DATE,
  fim DATE,
  criado_por BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS campanha_colaboradores (
  campanha_id BIGINT NOT NULL REFERENCES campanhas(id) ON DELETE CASCADE,
  usuario_id BIGINT NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
  funcao VARCHAR(100),
  PRIMARY KEY (campanha_id, usuario_id)
);

CREATE TABLE IF NOT EXISTS agenda_eventos (
  id BIGSERIAL PRIMARY KEY,
  denominacao_id BIGINT NOT NULL REFERENCES denominacoes(id) ON DELETE CASCADE,
  cidade_id BIGINT REFERENCES cidades(id) ON DELETE CASCADE,
  campanha_id BIGINT REFERENCES campanhas(id) ON DELETE SET NULL,
  tipo_evento_id BIGINT REFERENCES config_itens(id) ON DELETE SET NULL,
  titulo VARCHAR(160) NOT NULL,
  inicio TIMESTAMPTZ NOT NULL,
  fim TIMESTAMPTZ,
  local VARCHAR(200),
  privado BOOLEAN NOT NULL DEFAULT FALSE,  -- agenda privada do Nível 1
  criado_por BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS licoes (
  id BIGSERIAL PRIMARY KEY,
  denominacao_id BIGINT NOT NULL REFERENCES denominacoes(id) ON DELETE CASCADE,
  cidade_id BIGINT REFERENCES cidades(id) ON DELETE CASCADE, -- NULL = padrão do Nível 1
  ordem INTEGER NOT NULL DEFAULT 1,
  titulo VARCHAR(160) NOT NULL,
  resumo TEXT,
  slides_url TEXT,
  ativo BOOLEAN NOT NULL DEFAULT TRUE,
  criado_por BIGINT REFERENCES usuarios(id) ON DELETE SET NULL
);

CREATE TABLE IF NOT EXISTS discipulados (
  id BIGSERIAL PRIMARY KEY,
  pessoa_id BIGINT NOT NULL REFERENCES pessoas(id) ON DELETE CASCADE,
  discipulador_id BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
  inicio DATE NOT NULL DEFAULT CURRENT_DATE,
  concluido_em DATE,
  token_aluno VARCHAR(40) UNIQUE,           -- link pessoal do aluno, sem senha
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS discipulado_aulas (
  id BIGSERIAL PRIMARY KEY,
  discipulado_id BIGINT NOT NULL REFERENCES discipulados(id) ON DELETE CASCADE,
  licao_id BIGINT REFERENCES licoes(id) ON DELETE SET NULL,
  data DATE NOT NULL DEFAULT CURRENT_DATE,
  presente BOOLEAN NOT NULL DEFAULT TRUE,
  observacao TEXT
);

CREATE TABLE IF NOT EXISTS visitas (
  id BIGSERIAL PRIMARY KEY,
  pessoa_id BIGINT NOT NULL REFERENCES pessoas(id) ON DELETE CASCADE,
  usuario_id BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
  tipo_visita_id BIGINT REFERENCES config_itens(id) ON DELETE SET NULL,
  data DATE NOT NULL DEFAULT CURRENT_DATE,
  observacao TEXT
);

INSERT INTO ide_versao (versao) VALUES (2) ON CONFLICT DO NOTHING;

-- ============ Base geográfica (países, estados e cidades para seleção) ============
CREATE TABLE IF NOT EXISTS geo_paises (
  codigo CHAR(2) PRIMARY KEY,           -- ISO 3166-1 (BR, US, PT…)
  nome VARCHAR(120) NOT NULL
);
CREATE TABLE IF NOT EXISTS geo_estados (
  id SERIAL PRIMARY KEY,
  pais CHAR(2) NOT NULL REFERENCES geo_paises(codigo),
  codigo VARCHAR(10) NOT NULL,          -- sigla (PE, SP…) ou código ISO
  nome VARCHAR(120) NOT NULL,
  UNIQUE (pais, codigo)
);
CREATE TABLE IF NOT EXISTS geo_cidades (
  id SERIAL PRIMARY KEY,
  estado_id INTEGER NOT NULL REFERENCES geo_estados(id),
  nome VARCHAR(160) NOT NULL,
  ibge INTEGER                           -- código IBGE (municípios do Brasil)
);
CREATE INDEX IF NOT EXISTS geo_cidades_estado_idx ON geo_cidades (estado_id, nome);

ALTER TABLE cidades ADD COLUMN IF NOT EXISTS geo_cidade_id INTEGER REFERENCES geo_cidades(id);

-- ============ Login por CPF (Brasil) ou e-mail (fora do país) ============
ALTER TABLE usuarios ALTER COLUMN email DROP NOT NULL;
ALTER TABLE usuarios ADD COLUMN IF NOT EXISTS cpf VARCHAR(11);
ALTER TABLE usuarios ADD COLUMN IF NOT EXISTS fora_do_brasil BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE usuarios ADD COLUMN IF NOT EXISTS trocar_senha BOOLEAN NOT NULL DEFAULT FALSE;   -- senha provisória
ALTER TABLE usuarios ADD COLUMN IF NOT EXISTS tentativas_login SMALLINT NOT NULL DEFAULT 0;
ALTER TABLE usuarios ADD COLUMN IF NOT EXISTS bloqueado_ate TIMESTAMPTZ;
CREATE UNIQUE INDEX IF NOT EXISTS usuarios_cpf_den_unq ON usuarios (denominacao_id,cpf) WHERE denominacao_id IS NOT NULL AND cpf IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS usuarios_cpf_fornecedor_unq ON usuarios (cpf) WHERE denominacao_id IS NULL AND cpf IS NOT NULL;
CREATE INDEX IF NOT EXISTS usuarios_cpf_login_idx ON usuarios (cpf) WHERE cpf IS NOT NULL;
DROP INDEX IF EXISTS usuarios_cpf_unq;

-- ============ Afastados ============
ALTER TABLE pessoas DROP CONSTRAINT IF EXISTS pessoas_status_check;
ALTER TABLE pessoas ADD CONSTRAINT pessoas_status_check CHECK (status IN ('CONVERTIDO','DISCIPULADO','BATIZADO','AFASTADO','CADASTRO'));
ALTER TABLE pessoas ADD COLUMN IF NOT EXISTS etapa_antes_afastar VARCHAR(20);  -- etapa em que estava quando se afastou
ALTER TABLE pessoas ADD COLUMN IF NOT EXISTS data_afastamento DATE;
ALTER TABLE pessoas ADD COLUMN IF NOT EXISTS motivo_afastamento TEXT;

-- ============ Discipulado: currículo → módulos → lições ============
-- Currículo com cidade_id NULL é o padrão do Nível 1; as cidades desativam o padrão
-- ou criam os seus (inclusive copiando o padrão para adaptar).
CREATE TABLE IF NOT EXISTS curriculos (
  id BIGSERIAL PRIMARY KEY,
  denominacao_id BIGINT NOT NULL REFERENCES denominacoes(id) ON DELETE CASCADE,
  cidade_id BIGINT REFERENCES cidades(id) ON DELETE CASCADE,
  nome VARCHAR(160) NOT NULL,
  descricao TEXT,
  frequencia_minima SMALLINT NOT NULL DEFAULT 75,   -- % de presença para aprovação
  nota_minima SMALLINT NOT NULL DEFAULT 70,         -- % de acertos na prova final
  tentativas_prova SMALLINT NOT NULL DEFAULT 2,
  ativo BOOLEAN NOT NULL DEFAULT TRUE,
  copiado_de BIGINT REFERENCES curriculos(id) ON DELETE SET NULL,
  criado_por BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS curriculo_desativados (
  curriculo_id BIGINT NOT NULL REFERENCES curriculos(id) ON DELETE CASCADE,
  cidade_id BIGINT NOT NULL REFERENCES cidades(id) ON DELETE CASCADE,
  PRIMARY KEY (curriculo_id, cidade_id)
);

CREATE TABLE IF NOT EXISTS modulos (
  id BIGSERIAL PRIMARY KEY,
  curriculo_id BIGINT NOT NULL REFERENCES curriculos(id) ON DELETE CASCADE,
  ordem INTEGER NOT NULL DEFAULT 1,
  nome VARCHAR(160) NOT NULL,
  descricao TEXT
);

-- Arquivos enviados (slides em PDF ou imagem), guardados no próprio banco
CREATE TABLE IF NOT EXISTS arquivos (
  id BIGSERIAL PRIMARY KEY,
  denominacao_id BIGINT NOT NULL REFERENCES denominacoes(id) ON DELETE CASCADE,
  nome VARCHAR(200) NOT NULL,
  tipo VARCHAR(100) NOT NULL,
  tamanho INTEGER NOT NULL,
  dados BYTEA NOT NULL,
  criado_por BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE licoes ADD COLUMN IF NOT EXISTS modulo_id BIGINT REFERENCES modulos(id) ON DELETE CASCADE;
ALTER TABLE licoes ADD COLUMN IF NOT EXISTS objetivo TEXT;
ALTER TABLE licoes ADD COLUMN IF NOT EXISTS versiculos TEXT;
ALTER TABLE licoes ADD COLUMN IF NOT EXISTS video_url TEXT;
ALTER TABLE licoes ADD COLUMN IF NOT EXISTS slides_arquivo_id BIGINT REFERENCES arquivos(id) ON DELETE SET NULL;
ALTER TABLE licoes ADD COLUMN IF NOT EXISTS perguntas JSONB NOT NULL DEFAULT '[]';
CREATE INDEX IF NOT EXISTS licoes_modulo_idx ON licoes (modulo_id, ordem);

-- ============ Discipulado Nível 4: Turmas, Alunos e Acompanhamento ============
CREATE TABLE IF NOT EXISTS turmas (
  id BIGSERIAL PRIMARY KEY,
  denominacao_id BIGINT NOT NULL REFERENCES denominacoes(id) ON DELETE CASCADE,
  cidade_id BIGINT NOT NULL REFERENCES cidades(id) ON DELETE CASCADE,
  congregacao_id BIGINT REFERENCES congregacoes(id) ON DELETE SET NULL,
  curriculo_id BIGINT NOT NULL REFERENCES curriculos(id) ON DELETE CASCADE,
  nome VARCHAR(160) NOT NULL,
  descricao TEXT,
  professor_id BIGINT NOT NULL REFERENCES usuarios(id) ON DELETE RESTRICT,
  co_professor_id BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
  data_inicio DATE NOT NULL DEFAULT CURRENT_DATE,
  data_fim DATE,
  status VARCHAR(20) NOT NULL DEFAULT 'ATIVA' CHECK (status IN ('PLANEJAMENTO','ATIVA','CONCLUIDA','PAUSADA','CANCELADA')),
  minimo_alunos INTEGER NOT NULL DEFAULT 2,
  minimo_presenca SMALLINT NOT NULL DEFAULT 75,    -- % mínimo de presença
  nota_minima_prova SMALLINT NOT NULL DEFAULT 70,  -- % mínimo na prova final
  criado_por BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (denominacao_id, cidade_id, congregacao_id, curriculo_id, nome)
);
CREATE INDEX IF NOT EXISTS turmas_professor_idx ON turmas (professor_id, status);
CREATE INDEX IF NOT EXISTS turmas_cidade_idx ON turmas (cidade_id, status);

CREATE TABLE IF NOT EXISTS inscricoes_turma (
  id BIGSERIAL PRIMARY KEY,
  turma_id BIGINT NOT NULL REFERENCES turmas(id) ON DELETE CASCADE,
  pessoa_id BIGINT NOT NULL REFERENCES pessoas(id) ON DELETE CASCADE,
  usuario_aluno_id BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,  -- aluno acessa pelo app com CPF/senha
  data_inscricao DATE NOT NULL DEFAULT CURRENT_DATE,
  status VARCHAR(20) NOT NULL DEFAULT 'INSCRITO' CHECK (status IN ('INSCRITO','ATIVO','CONCLUIDO','DESISTENTE','TRANSFERIDO')),
  presenca_total_aulas INTEGER NOT NULL DEFAULT 0,
  nota_prova NUMERIC(5,2),
  tentativas_prova SMALLINT NOT NULL DEFAULT 0,
  prova_concluida BOOLEAN NOT NULL DEFAULT FALSE,
  data_conclusao DATE,
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (turma_id, pessoa_id)
);
CREATE INDEX IF NOT EXISTS inscricoes_pessoa_idx ON inscricoes_turma (pessoa_id, status);
CREATE INDEX IF NOT EXISTS inscricoes_concluido_idx ON inscricoes_turma (turma_id, status);

CREATE TABLE IF NOT EXISTS aulas_ministradas (
  id BIGSERIAL PRIMARY KEY,
  turma_id BIGINT NOT NULL REFERENCES turmas(id) ON DELETE CASCADE,
  licao_id BIGINT NOT NULL REFERENCES licoes(id) ON DELETE CASCADE,
  modulo_id BIGINT NOT NULL REFERENCES modulos(id) ON DELETE CASCADE,
  data_aula DATE NOT NULL,
  hora_inicio TIME,
  hora_fim TIME,
  tipo_aula VARCHAR(20) NOT NULL DEFAULT 'PRESENCIAL' CHECK (tipo_aula IN ('PRESENCIAL','ONLINE','HIBRIDA')),
  local VARCHAR(200),
  link_live TEXT,   -- URL para aula ao vivo
  confirmada BOOLEAN NOT NULL DEFAULT FALSE,
  professora_confirmou BOOLEAN NOT NULL DEFAULT FALSE,
  data_confirmacao TIMESTAMPTZ,
  observacao TEXT,
  criado_por BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS aulas_ministradas_turma_idx ON aulas_ministradas (turma_id, data_aula);

CREATE TABLE IF NOT EXISTS presenca_aulas (
  id BIGSERIAL PRIMARY KEY,
  aula_id BIGINT NOT NULL REFERENCES aulas_ministradas(id) ON DELETE CASCADE,
  inscricao_id BIGINT NOT NULL REFERENCES inscricoes_turma(id) ON DELETE CASCADE,
  presente BOOLEAN NOT NULL DEFAULT FALSE,
  justificativa TEXT,
  registrado_em TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (aula_id, inscricao_id)
);
CREATE INDEX IF NOT EXISTS presenca_aula_idx ON presenca_aulas (aula_id);

CREATE TABLE IF NOT EXISTS provas (
  id BIGSERIAL PRIMARY KEY,
  turma_id BIGINT NOT NULL REFERENCES turmas(id) ON DELETE CASCADE,
  curriculo_id BIGINT NOT NULL REFERENCES curriculos(id) ON DELETE CASCADE,
  numero_tentativa SMALLINT NOT NULL DEFAULT 1,
  perguntas JSONB NOT NULL,  -- cópia das perguntas do currículo no momento da prova
  tempo_limite_minutos SMALLINT,
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS provas_turma_idx ON provas (turma_id);

CREATE TABLE IF NOT EXISTS respostas_prova (
  id BIGSERIAL PRIMARY KEY,
  prova_id BIGINT NOT NULL REFERENCES provas(id) ON DELETE CASCADE,
  inscricao_id BIGINT NOT NULL REFERENCES inscricoes_turma(id) ON DELETE CASCADE,
  respostas JSONB NOT NULL,  -- array de índices das respostas escolhidas
  pontuacao NUMERIC(5,2) NOT NULL DEFAULT 0,
  percentual NUMERIC(5,2) NOT NULL DEFAULT 0,
  aprovado BOOLEAN NOT NULL DEFAULT FALSE,
  tempo_decorrido_minutos SMALLINT,
  respondida_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS respostas_inscricao_idx ON respostas_prova (inscricao_id);

CREATE TABLE IF NOT EXISTS diplomas (
  id BIGSERIAL PRIMARY KEY,
  inscricao_id BIGINT NOT NULL REFERENCES inscricoes_turma(id) ON DELETE CASCADE,
  turma_id BIGINT NOT NULL REFERENCES turmas(id) ON DELETE CASCADE,
  pessoa_id BIGINT NOT NULL REFERENCES pessoas(id) ON DELETE CASCADE,
  curriculo_id BIGINT NOT NULL REFERENCES curriculos(id) ON DELETE CASCADE,
  numero_diploma VARCHAR(40),  -- código único do diploma
  data_emissao DATE NOT NULL DEFAULT CURRENT_DATE,
  data_conclusao DATE NOT NULL,
  carga_horaria_minutos INTEGER,
  presenca_percentual NUMERIC(5,2),
  nota_final NUMERIC(5,2),
  arquivo_pdf BYTEA,  -- PDF gerado
  url_diploma TEXT,   -- link público temporário para visualizar/baixar
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (numero_diploma)
);
CREATE INDEX IF NOT EXISTS diplomas_pessoa_idx ON diplomas (pessoa_id);
CREATE INDEX IF NOT EXISTS diplomas_turma_idx ON diplomas (turma_id);

-- Campanhas e acompanhamento: migração aditiva, preserva os cadastros existentes.
ALTER TABLE campanhas ADD COLUMN IF NOT EXISTS local VARCHAR(200);
ALTER TABLE campanhas ADD COLUMN IF NOT EXISTS descricao TEXT;
ALTER TABLE campanhas ADD COLUMN IF NOT EXISTS status VARCHAR(20) NOT NULL DEFAULT 'PLANEJADA'
  CHECK (status IN ('PLANEJADA','EM_ANDAMENTO','CONCLUIDA','CANCELADA'));
ALTER TABLE campanhas ADD COLUMN IF NOT EXISTS responsavel_id BIGINT REFERENCES usuarios(id) ON DELETE SET NULL;
ALTER TABLE campanhas ADD COLUMN IF NOT EXISTS recorrencia VARCHAR(20) NOT NULL DEFAULT 'UNICA'
  CHECK (recorrencia IN ('UNICA','SEMANAL','QUINZENAL','MENSAL'));
ALTER TABLE cidades ADD COLUMN IF NOT EXISTS prazo_contato_dias INTEGER NOT NULL DEFAULT 2
  CHECK (prazo_contato_dias BETWEEN 1 AND 90);
CREATE TABLE IF NOT EXISTS campanha_congregacoes (
  campanha_id BIGINT NOT NULL REFERENCES campanhas(id) ON DELETE CASCADE,
  congregacao_id BIGINT NOT NULL REFERENCES congregacoes(id) ON DELETE CASCADE,
  PRIMARY KEY (campanha_id, congregacao_id)
);
CREATE TABLE IF NOT EXISTS campanha_pessoas (
  campanha_id BIGINT NOT NULL REFERENCES campanhas(id) ON DELETE CASCADE,
  pessoa_id BIGINT NOT NULL REFERENCES pessoas(id) ON DELETE CASCADE,
  registrado_por BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
  registrado_em TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (campanha_id, pessoa_id)
);
CREATE INDEX IF NOT EXISTS campanha_pessoas_pessoa_idx ON campanha_pessoas (pessoa_id);
ALTER TABLE pessoas ADD COLUMN IF NOT EXISTS responsavel_id BIGINT REFERENCES usuarios(id) ON DELETE SET NULL;
ALTER TABLE pessoas ADD COLUMN IF NOT EXISTS proxima_acao VARCHAR(200);
ALTER TABLE pessoas ADD COLUMN IF NOT EXISTS proxima_acao_data DATE;
CREATE INDEX IF NOT EXISTS pessoas_responsavel_idx ON pessoas (responsavel_id, proxima_acao_data);
CREATE TABLE IF NOT EXISTS pessoa_acompanhamentos (
  id BIGSERIAL PRIMARY KEY,
  pessoa_id BIGINT NOT NULL REFERENCES pessoas(id) ON DELETE CASCADE,
  usuario_id BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
  tipo VARCHAR(20) NOT NULL CHECK (tipo IN ('CONTATO','VISITA','AULA','OBSERVACAO','ENCAMINHAMENTO','ETAPA')),
  data DATE NOT NULL DEFAULT CURRENT_DATE,
  observacao TEXT NOT NULL,
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS pessoa_acompanhamentos_idx ON pessoa_acompanhamentos (pessoa_id, data DESC, id DESC);

-- Resumos de turmas para relatórios rápidos
CREATE TABLE IF NOT EXISTS resumos_turma (
  turma_id BIGINT PRIMARY KEY REFERENCES turmas(id) ON DELETE CASCADE,
  total_inscricoes INTEGER NOT NULL DEFAULT 0,
  total_ativos INTEGER NOT NULL DEFAULT 0,
  total_concluidos INTEGER NOT NULL DEFAULT 0,
  total_desistentes INTEGER NOT NULL DEFAULT 0,
  aulas_ministradas INTEGER NOT NULL DEFAULT 0,
  media_presenca NUMERIC(5,2),
  media_nota_prova NUMERIC(5,2),
  atualizado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Preserva a identificação e o conteúdo do diploma emitido, inclusive nas reimpressões.
ALTER TABLE diplomas ADD COLUMN IF NOT EXISTS dados_emissao JSONB;

-- Nível 5: aluno, sem permissões administrativas.
ALTER TABLE usuarios DROP CONSTRAINT IF EXISTS usuarios_nivel_check;
ALTER TABLE usuarios ADD CONSTRAINT usuarios_nivel_check CHECK (nivel BETWEEN 0 AND 5);

-- Liberação individual da avaliação digital pelo docente.
ALTER TABLE inscricoes_turma ADD COLUMN IF NOT EXISTS avaliacao_digital_liberada BOOLEAN NOT NULL DEFAULT FALSE;

-- Comunicados com destinatários definidos no momento do envio.
CREATE TABLE IF NOT EXISTS comunicados (
  id BIGSERIAL PRIMARY KEY,
  denominacao_id BIGINT NOT NULL REFERENCES denominacoes(id) ON DELETE CASCADE,
  autor_id BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
  titulo VARCHAR(160) NOT NULL,
  mensagem TEXT NOT NULL,
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE TABLE IF NOT EXISTS comunicado_destinatarios (
  comunicado_id BIGINT NOT NULL REFERENCES comunicados(id) ON DELETE CASCADE,
  usuario_id BIGINT NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
  lido_em TIMESTAMPTZ,
  PRIMARY KEY(comunicado_id,usuario_id)
);
CREATE INDEX IF NOT EXISTS comunicado_dest_usuario_idx ON comunicado_destinatarios(usuario_id,comunicado_id DESC);

-- Registro opt-in de instalações e fila transacional de push.
CREATE TABLE IF NOT EXISTS push_dispositivos (
 id BIGSERIAL PRIMARY KEY, usuario_id BIGINT NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
 token TEXT NOT NULL UNIQUE, plataforma VARCHAR(10) NOT NULL CHECK(plataforma IN ('android','ios','web')),
 atualizado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS push_usuario_idx ON push_dispositivos(usuario_id);
CREATE TABLE IF NOT EXISTS push_fila (
 id BIGSERIAL PRIMARY KEY, comunicado_id BIGINT NOT NULL REFERENCES comunicados(id) ON DELETE CASCADE,
 dispositivo_id BIGINT NOT NULL REFERENCES push_dispositivos(id) ON DELETE CASCADE,
 usuario_id BIGINT NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
 tentativas INTEGER NOT NULL DEFAULT 0, proxima_tentativa TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 estado VARCHAR(12) NOT NULL DEFAULT 'PENDENTE' CHECK(estado IN ('PENDENTE','ENVIADO','FALHOU')),
 enviado_em TIMESTAMPTZ, UNIQUE(comunicado_id,dispositivo_id)
);
CREATE INDEX IF NOT EXISTS push_fila_pendente_idx ON push_fila(proxima_tentativa,id) WHERE estado='PENDENTE';

-- Eventos administrativos da agenda, distintos das aulas e campanhas existentes.
CREATE TABLE IF NOT EXISTS agenda_eventos_administrativos (
 id BIGSERIAL PRIMARY KEY,
 denominacao_id BIGINT NOT NULL REFERENCES denominacoes(id) ON DELETE CASCADE,
 cidade_id BIGINT NOT NULL REFERENCES cidades(id) ON DELETE CASCADE,
 congregacao_id BIGINT REFERENCES congregacoes(id) ON DELETE SET NULL,
 responsavel_id BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
 criado_por BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
 categoria VARCHAR(20) NOT NULL CHECK(categoria IN ('CULTO','REUNIAO','CONGRESSO','EVENTO','ADMINISTRATIVO')),
 titulo VARCHAR(160) NOT NULL,
 descricao TEXT,
 inicio DATE NOT NULL, fim DATE NOT NULL CHECK(fim>=inicio),
 hora_inicio TIME, hora_fim TIME,
 local VARCHAR(200),
 status VARCHAR(20) NOT NULL DEFAULT 'PLANEJADO' CHECK(status IN ('PLANEJADO','CONFIRMADO','REALIZADO','CANCELADO')),
 criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 CHECK(hora_fim IS NULL OR hora_inicio IS NOT NULL),
 CHECK(fim>inicio OR hora_fim IS NULL OR hora_fim>hora_inicio)
);
CREATE INDEX IF NOT EXISTS agenda_eventos_administrativos_periodo_idx ON agenda_eventos_administrativos(denominacao_id,cidade_id,inicio,fim);

CREATE TABLE IF NOT EXISTS tarefas_equipes (
 id BIGSERIAL PRIMARY KEY, denominacao_id BIGINT NOT NULL REFERENCES denominacoes(id) ON DELETE CASCADE,
 cidade_id BIGINT NOT NULL REFERENCES cidades(id) ON DELETE CASCADE,
 responsavel_id BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
 criado_por BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
 titulo VARCHAR(160) NOT NULL, descricao TEXT, prazo DATE NOT NULL,
 prioridade VARCHAR(10) NOT NULL DEFAULT 'NORMAL' CHECK(prioridade IN ('BAIXA','NORMAL','ALTA')),
 status VARCHAR(15) NOT NULL DEFAULT 'PENDENTE' CHECK(status IN ('PENDENTE','ANDAMENTO','CONCLUIDA','CANCELADA')),
 iniciado_em TIMESTAMPTZ, concluido_em TIMESTAMPTZ, criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS tarefas_equipes_escopo_idx ON tarefas_equipes(denominacao_id,cidade_id,prazo);
CREATE TABLE IF NOT EXISTS tarefas_historico (
 id BIGSERIAL PRIMARY KEY, tarefa_id BIGINT NOT NULL REFERENCES tarefas_equipes(id) ON DELETE CASCADE,
 usuario_id BIGINT REFERENCES usuarios(id) ON DELETE SET NULL, status VARCHAR(15) NOT NULL,
 observacao TEXT, criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Metas independentes por escopo e período, sem somar metas globais e locais.
CREATE TABLE IF NOT EXISTS metas_estrategicas (
 id BIGSERIAL PRIMARY KEY, denominacao_id BIGINT NOT NULL REFERENCES denominacoes(id) ON DELETE CASCADE,
 cidade_id BIGINT REFERENCES cidades(id) ON DELETE CASCADE,
 indicador VARCHAR(30) NOT NULL CHECK(indicador IN ('CONVERSOES','BATISMOS','DISCIPULADO_CONCLUIDO','VISITAS','CONTATOS','TAREFAS_CONCLUIDAS')),
 inicio DATE NOT NULL, fim DATE NOT NULL CHECK(fim>=inicio),
 meta INTEGER NOT NULL CHECK(meta>0 AND meta<=1000000),
 criado_por BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
 atualizado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE UNIQUE INDEX IF NOT EXISTS metas_estrategicas_escopo_unq ON metas_estrategicas(denominacao_id,COALESCE(cidade_id,0),indicador,inicio,fim);

-- Episódios de afastamento: histórico estruturado a partir desta versão.
CREATE TABLE IF NOT EXISTS pessoa_afastamentos (
 id BIGSERIAL PRIMARY KEY, pessoa_id BIGINT NOT NULL REFERENCES pessoas(id) ON DELETE CASCADE,
 denominacao_id BIGINT NOT NULL REFERENCES denominacoes(id) ON DELETE CASCADE,
 cidade_id BIGINT NOT NULL REFERENCES cidades(id) ON DELETE CASCADE,
 etapa_anterior VARCHAR(20) NOT NULL, data_afastamento DATE NOT NULL,
 data_retorno DATE CHECK(data_retorno>=data_afastamento),
 registrado_por BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
 retorno_por BIGINT REFERENCES usuarios(id) ON DELETE SET NULL
);
CREATE UNIQUE INDEX IF NOT EXISTS pessoa_afastamento_aberto_unq ON pessoa_afastamentos(pessoa_id) WHERE data_retorno IS NULL;
CREATE INDEX IF NOT EXISTS pessoa_afastamento_retorno_idx ON pessoa_afastamentos(denominacao_id,cidade_id,data_retorno);
-- Recuperar somente afastamentos atuais com data conhecida. Não inferir retornos antigos.
INSERT INTO pessoa_afastamentos(pessoa_id,denominacao_id,cidade_id,etapa_anterior,data_afastamento)
SELECT id,denominacao_id,cidade_id,COALESCE(etapa_antes_afastar,'CONVERTIDO'),data_afastamento
FROM pessoas WHERE status='AFASTADO' AND data_afastamento IS NOT NULL
ON CONFLICT(pessoa_id) WHERE data_retorno IS NULL DO NOTHING;
ALTER TABLE metas_estrategicas DROP CONSTRAINT IF EXISTS metas_estrategicas_indicador_check;
ALTER TABLE metas_estrategicas ADD CONSTRAINT metas_estrategicas_indicador_check CHECK(indicador IN ('CONVERSOES','BATISMOS','DISCIPULADO_CONCLUIDO','VISITAS','CONTATOS','TAREFAS_CONCLUIDAS','REINTEGRACOES'));

ALTER TABLE usuarios ADD COLUMN IF NOT EXISTS sessao_versao INTEGER NOT NULL DEFAULT 0;
CREATE TABLE IF NOT EXISTS fornecedor_recuperacao (
 usuario_id BIGINT PRIMARY KEY REFERENCES usuarios(id) ON DELETE CASCADE,
 codigo_hash TEXT NOT NULL, solicitado_em TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 expira_em TIMESTAMPTZ NOT NULL, tentativas INTEGER NOT NULL DEFAULT 0, usado BOOLEAN NOT NULL DEFAULT FALSE
);

-- Auditoria comercial: somente operações autenticadas do fornecedor.
CREATE TABLE IF NOT EXISTS fornecedor_auditoria (
 id BIGSERIAL PRIMARY KEY, criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 usuario_id BIGINT NOT NULL, usuario_nome TEXT NOT NULL,
 entidade TEXT NOT NULL, entidade_id BIGINT NOT NULL, acao TEXT NOT NULL,
 antes JSONB, depois JSONB
);
CREATE INDEX IF NOT EXISTS fornecedor_auditoria_data_idx ON fornecedor_auditoria(criado_em DESC,id DESC);
CREATE INDEX IF NOT EXISTS fornecedor_auditoria_entidade_idx ON fornecedor_auditoria(entidade,entidade_id,id DESC);
CREATE OR REPLACE FUNCTION fornecedor_auditar() RETURNS trigger LANGUAGE plpgsql AS $audit$
DECLARE
 ator TEXT := NULLIF(current_setting('ide.fornecedor_id',true),'');
 nome TEXT := current_setting('ide.fornecedor_nome',true);
 a JSONB; d JSONB; campos TEXT[]; chave BIGINT; operacao TEXT := TG_OP; entidade TEXT := TG_TABLE_NAME;
BEGIN
 IF ator IS NULL THEN RETURN NULL; END IF;
 IF TG_TABLE_NAME='usuarios' THEN
   IF TG_OP='UPDATE' AND NEW.nivel=1 AND OLD.senha_hash IS DISTINCT FROM NEW.senha_hash THEN
     INSERT INTO fornecedor_auditoria(usuario_id,usuario_nome,entidade,entidade_id,acao)
       VALUES(ator::bigint,COALESCE(nome,''),'denominacoes',NEW.denominacao_id,'REDEFINIR_SENHA');
   END IF;
   RETURN NULL;
 END IF;
 campos := CASE TG_TABLE_NAME
   WHEN 'denominacoes' THEN ARRAY['id','nome','status','plano_id']
   WHEN 'planos' THEN ARRAY['id','nome','preco_mensal','max_congregacoes','ativo']
   WHEN 'cobrancas' THEN ARRAY['id','denominacao_id','competencia','valor','vencimento','status','pago_em']
 END;
 IF TG_OP<>'INSERT' THEN
   SELECT jsonb_object_agg(key,value) INTO a FROM jsonb_each(to_jsonb(OLD)) WHERE key=ANY(campos);
 END IF;
 IF TG_OP<>'DELETE' THEN
   SELECT jsonb_object_agg(key,value) INTO d FROM jsonb_each(to_jsonb(NEW)) WHERE key=ANY(campos);
 END IF;
 IF TG_OP='UPDATE' AND a IS NOT DISTINCT FROM d THEN
   -- Registra alteração de contatos/observações, sem armazenar seu conteúdo.
   IF TG_TABLE_NAME='denominacoes' AND (to_jsonb(OLD)->'contato_nome' IS DISTINCT FROM to_jsonb(NEW)->'contato_nome' OR to_jsonb(OLD)->'contato_telefone' IS DISTINCT FROM to_jsonb(NEW)->'contato_telefone') THEN
     operacao := 'ALTERAR_CONTATO';
   ELSIF TG_TABLE_NAME='cobrancas' AND to_jsonb(OLD)->'observacao' IS DISTINCT FROM to_jsonb(NEW)->'observacao' THEN
     operacao := 'ALTERAR_OBSERVACAO';
   ELSE RETURN NULL; END IF;
 END IF;
 chave := COALESCE(d->>'id',a->>'id')::bigint;
 INSERT INTO fornecedor_auditoria(usuario_id,usuario_nome,entidade,entidade_id,acao,antes,depois)
 VALUES(ator::bigint,COALESCE(nome,''),entidade,chave,operacao,a,d);
 RETURN NULL;
END;
$audit$;
DROP TRIGGER IF EXISTS fornecedor_auditoria_trg ON denominacoes;
CREATE TRIGGER fornecedor_auditoria_trg AFTER INSERT OR UPDATE OR DELETE ON denominacoes FOR EACH ROW EXECUTE FUNCTION fornecedor_auditar();
DROP TRIGGER IF EXISTS fornecedor_auditoria_trg ON planos;
CREATE TRIGGER fornecedor_auditoria_trg AFTER INSERT OR UPDATE OR DELETE ON planos FOR EACH ROW EXECUTE FUNCTION fornecedor_auditar();
DROP TRIGGER IF EXISTS fornecedor_auditoria_trg ON cobrancas;
CREATE TRIGGER fornecedor_auditoria_trg AFTER INSERT OR UPDATE OR DELETE ON cobrancas FOR EACH ROW EXECUTE FUNCTION fornecedor_auditar();
DROP TRIGGER IF EXISTS fornecedor_auditoria_senha_trg ON usuarios;
CREATE TRIGGER fornecedor_auditoria_senha_trg AFTER UPDATE OF senha_hash ON usuarios FOR EACH ROW EXECUTE FUNCTION fornecedor_auditar();

-- Atuação delegada e auditoria de operações administrativas.
CREATE TABLE IF NOT EXISTS ide_delegacoes (
 id UUID PRIMARY KEY, presidente_id BIGINT NOT NULL, gestor_id BIGINT NOT NULL,
 denominacao_id BIGINT NOT NULL, cidade_id BIGINT NOT NULL,
 criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW(), expira_em TIMESTAMPTZ NOT NULL,
 encerrado_em TIMESTAMPTZ
);
CREATE TABLE IF NOT EXISTS ide_delegacao_auditoria (
 id BIGSERIAL PRIMARY KEY, delegacao_id UUID NOT NULL REFERENCES ide_delegacoes(id),
 presidente_id BIGINT NOT NULL, gestor_id BIGINT NOT NULL, cidade_id BIGINT NOT NULL,
 metodo TEXT NOT NULL, rota TEXT NOT NULL, status_http INT,
 criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS ide_delegacao_auditoria_sessao_idx ON ide_delegacao_auditoria(delegacao_id,id);

-- A confirmação de conhecimento é individual, inclusive em outros dispositivos.
CREATE TABLE IF NOT EXISTS ide_novidades_ciencia (
 usuario_id BIGINT NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
 novidade_id VARCHAR(80) NOT NULL,
 ciente_em TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 PRIMARY KEY(usuario_id, novidade_id)
);

-- Limpeza presidencial: prévia de uso único e trilha de auditoria permanente.
CREATE TABLE IF NOT EXISTS ide_limpeza_previa (
 id UUID PRIMARY KEY, denominacao_id BIGINT NOT NULL, usuario_id BIGINT NOT NULL,
 modalidade TEXT NOT NULL CHECK(modalidade IN ('GERAL','PARCIAL')),
 contagem JSONB NOT NULL, expira_em TIMESTAMPTZ NOT NULL, usado_em TIMESTAMPTZ
);
CREATE TABLE IF NOT EXISTS ide_limpeza_auditoria (
 id BIGSERIAL PRIMARY KEY, denominacao_id BIGINT NOT NULL, usuario_id BIGINT NOT NULL,
 modalidade TEXT NOT NULL, contagem JSONB NOT NULL, criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS ide_limpeza_autorizacao (
 denominacao_id BIGINT NOT NULL, cidade_id BIGINT NOT NULL, pastor_id BIGINT NOT NULL, presidente_id BIGINT NOT NULL,
 expira_em TIMESTAMPTZ NOT NULL, usado_em TIMESTAMPTZ,
 PRIMARY KEY(denominacao_id,cidade_id)
);

CREATE INDEX IF NOT EXISTS pessoas_como_chegou_id_idx ON pessoas(como_chegou_id);
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='pessoas'::regclass AND conname='pessoas_como_chegou_id_fkey' AND confdeltype='n') THEN
  ALTER TABLE pessoas DROP CONSTRAINT pessoas_como_chegou_id_fkey;
  ALTER TABLE pessoas ADD CONSTRAINT pessoas_como_chegou_id_fkey FOREIGN KEY (como_chegou_id) REFERENCES config_itens(id) ON DELETE NO ACTION DEFERRABLE INITIALLY DEFERRED;
 END IF;
END $$;

CREATE INDEX IF NOT EXISTS campanhas_tipo_trabalho_id_idx ON campanhas(tipo_trabalho_id);
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='campanhas'::regclass AND conname='campanhas_tipo_trabalho_id_fkey' AND confdeltype='n') THEN
  ALTER TABLE campanhas DROP CONSTRAINT campanhas_tipo_trabalho_id_fkey;
  ALTER TABLE campanhas ADD CONSTRAINT campanhas_tipo_trabalho_id_fkey FOREIGN KEY (tipo_trabalho_id) REFERENCES config_itens(id) ON DELETE NO ACTION DEFERRABLE INITIALLY DEFERRED;
 END IF;
END $$;

CREATE INDEX IF NOT EXISTS agenda_eventos_tipo_evento_id_idx ON agenda_eventos(tipo_evento_id);
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='agenda_eventos'::regclass AND conname='agenda_eventos_tipo_evento_id_fkey' AND confdeltype='n') THEN
  ALTER TABLE agenda_eventos DROP CONSTRAINT agenda_eventos_tipo_evento_id_fkey;
  ALTER TABLE agenda_eventos ADD CONSTRAINT agenda_eventos_tipo_evento_id_fkey FOREIGN KEY (tipo_evento_id) REFERENCES config_itens(id) ON DELETE NO ACTION DEFERRABLE INITIALLY DEFERRED;
 END IF;
END $$;

CREATE INDEX IF NOT EXISTS visitas_tipo_visita_id_idx ON visitas(tipo_visita_id);
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='visitas'::regclass AND conname='visitas_tipo_visita_id_fkey' AND confdeltype='n') THEN
  ALTER TABLE visitas DROP CONSTRAINT visitas_tipo_visita_id_fkey;
  ALTER TABLE visitas ADD CONSTRAINT visitas_tipo_visita_id_fkey FOREIGN KEY (tipo_visita_id) REFERENCES config_itens(id) ON DELETE NO ACTION DEFERRABLE INITIALLY DEFERRED;
 END IF;
END $$;

CREATE TABLE IF NOT EXISTS ide_limpeza_solicitacoes (
 id UUID PRIMARY KEY, denominacao_id BIGINT NOT NULL, cidade_id BIGINT NOT NULL, pastor_id BIGINT NOT NULL,
 motivo TEXT NOT NULL, contagem JSONB NOT NULL, estado TEXT NOT NULL DEFAULT 'PENDENTE' CHECK(estado IN ('PENDENTE','AUTORIZADA','RECUSADA')),
 presidente_id BIGINT, criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW(), decidido_em TIMESTAMPTZ
);
CREATE UNIQUE INDEX IF NOT EXISTS ide_limpeza_solicitacao_pendente ON ide_limpeza_solicitacoes(denominacao_id,cidade_id,pastor_id) WHERE estado='PENDENTE';
ALTER TABLE ide_limpeza_autorizacao ADD COLUMN IF NOT EXISTS solicitacao_id UUID;

-- Autorizações antecipadas não são válidas no fluxo por solicitação.
ALTER TABLE ide_limpeza_previa ADD COLUMN IF NOT EXISTS solicitacao_id UUID;
UPDATE ide_limpeza_autorizacao SET expira_em=NOW() WHERE solicitacao_id IS NULL AND usado_em IS NULL AND expira_em>NOW();

ALTER TABLE ide_limpeza_solicitacoes ADD COLUMN IF NOT EXISTS visualizado_em TIMESTAMPTZ;
ALTER TABLE ide_limpeza_solicitacoes ADD COLUMN IF NOT EXISTS ciente_em TIMESTAMPTZ;
ALTER TABLE ide_limpeza_solicitacoes ADD COLUMN IF NOT EXISTS desistido_em TIMESTAMPTZ;
ALTER TABLE ide_limpeza_solicitacoes ADD COLUMN IF NOT EXISTS executado_em TIMESTAMPTZ;
UPDATE ide_limpeza_solicitacoes s SET executado_em=a.usado_em FROM ide_limpeza_autorizacao a WHERE a.solicitacao_id=s.id AND a.usado_em IS NOT NULL AND s.executado_em IS NULL;
DROP INDEX IF EXISTS ide_limpeza_solicitacao_pendente;
CREATE UNIQUE INDEX ide_limpeza_solicitacao_pendente ON ide_limpeza_solicitacoes(denominacao_id,cidade_id,pastor_id) WHERE estado='PENDENTE' AND desistido_em IS NULL;

ALTER TABLE pessoas ADD COLUMN IF NOT EXISTS local_conversao VARCHAR(200);

ALTER TABLE usuarios ADD COLUMN IF NOT EXISTS nascimento DATE;
CREATE INDEX IF NOT EXISTS usuarios_denominacao_idx ON usuarios (denominacao_id);

-- Preparação pastoral para o batismo. O estado civil/eclesiástico da pessoa continua em pessoas.status.
ALTER TABLE pessoas ADD COLUMN IF NOT EXISTS batismo_autorizado_em TIMESTAMPTZ;
ALTER TABLE pessoas ADD COLUMN IF NOT EXISTS batismo_autorizado_por BIGINT;
ALTER TABLE pessoas ADD COLUMN IF NOT EXISTS batismo_previsto DATE;
ALTER TABLE pessoas ADD COLUMN IF NOT EXISTS batismo_local VARCHAR(200);
ALTER TABLE pessoas ADD COLUMN IF NOT EXISTS batismo_inscricao_id BIGINT;

ALTER TABLE licoes ADD COLUMN IF NOT EXISTS tarefa TEXT;
ALTER TABLE presenca_aulas ADD COLUMN IF NOT EXISTS tarefa_concluida BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE denominacoes ADD COLUMN IF NOT EXISTS aulas_iniciais_importadas BOOLEAN NOT NULL DEFAULT FALSE;

-- Recibos de cadastro offline: preservados mesmo se a pessoa for excluída, para não recriá-la em uma repetição de envio.
CREATE TABLE IF NOT EXISTS pessoa_cadastro_offline_recibos (
  denominacao_id BIGINT NOT NULL REFERENCES denominacoes(id) ON DELETE CASCADE,
  usuario_id BIGINT NOT NULL,
  chave UUID NOT NULL,
  pessoa_id BIGINT NOT NULL,
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY(denominacao_id,usuario_id,chave)
);


-- Autocadastro presidencial: somente a confirmação cria a denominação.
CREATE TABLE IF NOT EXISTS ide_adesao_pendente (
  email VARCHAR(180) PRIMARY KEY,
  nome VARCHAR(160) NOT NULL,
  denominacao VARCHAR(160) NOT NULL,
  plano_id BIGINT NOT NULL REFERENCES planos(id) ON DELETE CASCADE,
  senha_hash VARCHAR(200) NOT NULL,
  codigo_hash CHAR(64) NOT NULL,
  solicitado_em TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  expira_em TIMESTAMPTZ NOT NULL,
  tentativas INTEGER NOT NULL DEFAULT 0 CHECK (tentativas BETWEEN 0 AND 5)
);
CREATE TABLE IF NOT EXISTS ide_adesoes (
  denominacao_id BIGINT PRIMARY KEY REFERENCES denominacoes(id) ON DELETE CASCADE,
  usuario_id BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
  criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Entrega digital separada da chamada oficial.
CREATE TABLE IF NOT EXISTS entregas_aula (
  aula_id BIGINT NOT NULL REFERENCES aulas_ministradas(id) ON DELETE CASCADE,
  inscricao_id BIGINT NOT NULL REFERENCES inscricoes_turma(id) ON DELETE CASCADE,
  resposta TEXT NOT NULL CHECK (length(resposta) BETWEEN 1 AND 10000),
  entregue_em TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY(aula_id,inscricao_id)
);

-- Sessões temporárias de chamada e solicitações de presença.
CREATE TABLE IF NOT EXISTS chamada_sessoes (
 aula_id BIGINT PRIMARY KEY REFERENCES aulas_ministradas(id) ON DELETE CASCADE,
 token VARCHAR(64) NOT NULL UNIQUE,
 expira_em TIMESTAMPTZ NOT NULL
);
CREATE TABLE IF NOT EXISTS chamada_checkins (
 aula_id BIGINT NOT NULL REFERENCES aulas_ministradas(id) ON DELETE CASCADE,
 inscricao_id BIGINT NOT NULL REFERENCES inscricoes_turma(id) ON DELETE CASCADE,
 registrado_em TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 PRIMARY KEY(aula_id,inscricao_id)
);

-- Solicitações de criação de congregação, sem efeito na estrutura até aprovação.
CREATE TABLE IF NOT EXISTS ide_congregacao_solicitacoes (
 id BIGSERIAL PRIMARY KEY,
 denominacao_id BIGINT NOT NULL REFERENCES denominacoes(id) ON DELETE CASCADE,
 cidade_id BIGINT NOT NULL REFERENCES cidades(id) ON DELETE CASCADE,
 pastor_id BIGINT NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
 nome VARCHAR(160) NOT NULL, endereco VARCHAR(200), bairro VARCHAR(100),
 responsavel_id BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
 estado TEXT NOT NULL DEFAULT 'PENDENTE' CHECK (estado IN ('PENDENTE','APROVADA','RECUSADA','CANCELADA')),
 presidente_id BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
 congregacao_id BIGINT REFERENCES congregacoes(id) ON DELETE SET NULL,
 motivo TEXT, criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW(), decidido_em TIMESTAMPTZ, ciente_em TIMESTAMPTZ
);
CREATE UNIQUE INDEX IF NOT EXISTS ide_congregacao_pendente_nome ON ide_congregacao_solicitacoes
 (denominacao_id,cidade_id,lower(btrim(nome))) WHERE estado='PENDENTE';

-- E-mail de contato da pessoa, opcional até habilitar acesso de aluno.
ALTER TABLE pessoas ADD COLUMN IF NOT EXISTS email VARCHAR(180);

CREATE TABLE IF NOT EXISTS convites_acesso (
 id BIGSERIAL PRIMARY KEY,
 usuario_id BIGINT NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
 criado_por BIGINT REFERENCES usuarios(id) ON DELETE SET NULL,
 email VARCHAR(180) NOT NULL,
 codigo_hash CHAR(64) NOT NULL UNIQUE,
 criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 expira_em TIMESTAMPTZ NOT NULL,
 aceito_em TIMESTAMPTZ,
 cancelado_em TIMESTAMPTZ
);
CREATE UNIQUE INDEX IF NOT EXISTS convites_acesso_pendente_idx ON convites_acesso(usuario_id) WHERE aceito_em IS NULL AND cancelado_em IS NULL;

-- Conteúdo planejado pelo professor, específico da aula (sem alterar a biblioteca).
ALTER TABLE aulas_ministradas ADD COLUMN IF NOT EXISTS fonte_conteudo VARCHAR(20) NOT NULL DEFAULT 'BIBLIOTECA';
ALTER TABLE aulas_ministradas ADD COLUMN IF NOT EXISTS conteudo_aula TEXT;
ALTER TABLE presenca_aulas ADD COLUMN IF NOT EXISTS presenca_automatica BOOLEAN NOT NULL DEFAULT FALSE;

-- Atuação do presidente nos perfis de 2 a 5. Sessões antigas mantêm nível 2.
ALTER TABLE ide_delegacoes ADD COLUMN IF NOT EXISTS nivel_alvo SMALLINT NOT NULL DEFAULT 2 CHECK (nivel_alvo BETWEEN 2 AND 5);

-- Cadastro docente independente do nível, sem duplicar a conta de acesso.
CREATE TABLE IF NOT EXISTS professores_cadastro (
 usuario_id BIGINT PRIMARY KEY REFERENCES usuarios(id) ON DELETE CASCADE,
 cadastrado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Exclusão individual: prévia de uso único, com trilha de auditoria sem CPF nem senha.
CREATE TABLE IF NOT EXISTS ide_usuario_exclusao_previa (
 id UUID PRIMARY KEY, denominacao_id BIGINT NOT NULL, ator_id BIGINT NOT NULL,
 gestor_id BIGINT NOT NULL, alvo_id BIGINT NOT NULL, cidade_id BIGINT,
 plano JSONB NOT NULL, expira_em TIMESTAMPTZ NOT NULL, usado_em TIMESTAMPTZ
);
CREATE TABLE IF NOT EXISTS ide_usuario_exclusao_auditoria (
 id BIGSERIAL PRIMARY KEY, denominacao_id BIGINT NOT NULL, ator_id BIGINT NOT NULL,
 gestor_id BIGINT NOT NULL, alvo_id BIGINT NOT NULL, nivel_alvo SMALLINT NOT NULL,
 contagem JSONB NOT NULL, criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Pessoas e contas representam a mesma identidade. O vínculo não muda o nível de acesso.
ALTER TABLE pessoas ADD COLUMN IF NOT EXISTS usuario_id BIGINT REFERENCES usuarios(id) ON DELETE SET NULL;
ALTER TABLE pessoas ALTER COLUMN data_conversao DROP NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS pessoas_usuario_unq ON pessoas(usuario_id) WHERE usuario_id IS NOT NULL;
-- Não mesclar registros ambíguos. Vínculos explícitos de matrícula ou CPF único na
-- mesma denominação e cidade podem ser recuperados sem criar cadastros novos.
WITH candidatos AS (
 SELECT DISTINCT p.id AS pessoa_id,u.id AS usuario_id FROM pessoas p JOIN usuarios u
 ON u.denominacao_id=p.denominacao_id AND (u.cidade_id=p.cidade_id OR u.nivel=1 AND u.cidade_id IS NULL)
 AND u.nivel BETWEEN 1 AND 5
 AND (EXISTS(SELECT 1 FROM inscricoes_turma i WHERE i.pessoa_id=p.id AND i.usuario_aluno_id=u.id) OR
 (u.cpf IS NOT NULL AND regexp_replace(p.cpf,'[^0-9]','','g')=u.cpf))
 WHERE p.usuario_id IS NULL AND NOT EXISTS(SELECT 1 FROM pessoas x WHERE x.usuario_id=u.id)
), unicos AS (
 SELECT c.* FROM candidatos c WHERE
 (SELECT count(*) FROM candidatos x WHERE x.usuario_id=c.usuario_id)=1
 AND (SELECT count(*) FROM candidatos x WHERE x.pessoa_id=c.pessoa_id)=1
)
UPDATE pessoas p SET usuario_id=u.usuario_id FROM unicos u WHERE p.id=u.pessoa_id AND p.usuario_id IS NULL;
-- Usuários sem ficha pastoral passam a ter uma ficha geral, sem registrar conversão.
-- Os casos com possível vínculo histórico não são duplicados nem mesclados automaticamente.
INSERT INTO pessoas(denominacao_id,cidade_id,usuario_id,nome,cpf,email,telefone,foto,nascimento,criado_por,status,data_conversao)
SELECT u.denominacao_id,u.cidade_id,u.id,u.nome,u.cpf,u.email,u.telefone,u.foto,u.nascimento,COALESCE(u.criado_por,u.id),'CADASTRO',NULL
FROM usuarios u JOIN cidades c ON c.id=u.cidade_id AND c.denominacao_id=u.denominacao_id
WHERE u.nivel BETWEEN 1 AND 5 AND NOT EXISTS(
 SELECT 1 FROM pessoas p WHERE p.denominacao_id=u.denominacao_id AND
 (p.usuario_id=u.id OR (u.cpf IS NOT NULL AND regexp_replace(p.cpf,'[^0-9]','','g')=u.cpf)
 OR (u.email IS NOT NULL AND lower(p.email)=lower(u.email))
 OR EXISTS(SELECT 1 FROM inscricoes_turma i WHERE i.pessoa_id=p.id AND i.usuario_aluno_id=u.id))
);
CREATE TABLE IF NOT EXISTS ide_usuario_nivel_auditoria (
 id BIGSERIAL PRIMARY KEY,denominacao_id BIGINT NOT NULL,ator_id BIGINT NOT NULL,usuario_id BIGINT NOT NULL,
 nivel_anterior SMALLINT NOT NULL,nivel_novo SMALLINT NOT NULL,cargo_id BIGINT,
 criado_em TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS acessos_aula (
  aula_id bigint REFERENCES aulas_ministradas(id) ON DELETE CASCADE,
  professor_id bigint REFERENCES usuarios(id) ON DELETE CASCADE,
  tipo text NOT NULL CHECK(tipo IN ('CONVITE','SUBSTITUICAO')),
  concedido_por bigint REFERENCES usuarios(id) ON DELETE SET NULL,
  PRIMARY KEY (aula_id, professor_id)
);
CREATE INDEX IF NOT EXISTS acessos_aula_professor ON acessos_aula(professor_id);

ALTER TABLE aulas_ministradas ADD COLUMN IF NOT EXISTS parte INTEGER NOT NULL DEFAULT 1;
ALTER TABLE aulas_ministradas ADD COLUMN IF NOT EXISTS subtitulo VARCHAR(140);
CREATE INDEX IF NOT EXISTS aulas_turma_licao ON aulas_ministradas(turma_id,licao_id);

ALTER TABLE acessos_aula ADD COLUMN IF NOT EXISTS visto_em TIMESTAMPTZ;
ALTER TABLE acessos_aula ADD COLUMN IF NOT EXISTS atribuido_em TIMESTAMPTZ NOT NULL DEFAULT NOW();

-- Acessos anteriores continuam válidos, sem atribuir um aceite ao professor.
ALTER TABLE acessos_aula ADD COLUMN IF NOT EXISTS situacao TEXT NOT NULL DEFAULT 'ANTERIOR'
  CHECK (situacao IN ('ANTERIOR','PENDENTE','ACEITO','RECUSADO','CANCELADO'));
ALTER TABLE acessos_aula ALTER COLUMN situacao SET DEFAULT 'PENDENTE';
ALTER TABLE acessos_aula ADD COLUMN IF NOT EXISTS justificativa VARCHAR(500);
ALTER TABLE acessos_aula ADD COLUMN IF NOT EXISTS respondido_em TIMESTAMPTZ;

ALTER TABLE turmas ADD COLUMN IF NOT EXISTS modelo TEXT NOT NULL DEFAULT 'CICLO' CHECK(modelo IN ('CICLO','CONTINUO'));
ALTER TABLE turmas ALTER COLUMN modelo SET DEFAULT 'CONTINUO';
ALTER TABLE inscricoes_turma ADD COLUMN IF NOT EXISTS progresso_final JSONB;
ALTER TABLE inscricoes_turma ADD COLUMN IF NOT EXISTS data_diplomacao DATE;

-- Uma posição por lição da programação. Somente presenças confirmadas contam.
CREATE OR REPLACE FUNCTION ide_progresso(matricula bigint) RETURNS jsonb
LANGUAGE sql STABLE AS $$
 SELECT COALESCE(i.progresso_final,(
   SELECT COALESCE(jsonb_agg(jsonb_build_object(
     'id',l.id::text,'titulo',l.titulo,'modulo',m.nome,
     'tarefa',NULLIF(btrim(l.tarefa),'') IS NOT NULL,
     'presente',COALESCE(h.presente,false),
     'concluida',COALESCE(h.presente AND (NULLIF(btrim(l.tarefa),'') IS NULL OR h.validada),false)
   ) ORDER BY m.ordem,m.id,l.ordem,l.id),'[]'::jsonb)
   FROM modulos m JOIN licoes l ON l.modulo_id=m.id
   LEFT JOIN LATERAL (
     SELECT bool_or(pa.presente) AS presente,bool_or(pa.presente AND pa.tarefa_concluida) AS validada
     FROM aulas_ministradas a JOIN presenca_aulas pa ON pa.aula_id=a.id AND pa.inscricao_id=i.id
     WHERE a.turma_id=t.id AND a.licao_id=l.id AND a.professora_confirmou
       AND a.data_aula<=(NOW() AT TIME ZONE 'America/Recife')::date
   ) h ON true WHERE m.curriculo_id=t.curriculo_id AND l.ativo AND l.denominacao_id=t.denominacao_id
 )) FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id WHERE i.id=matricula
$$;

-- Leitura individual de avisos calculados. Não altera tarefas, aulas nem solicitações.
CREATE TABLE IF NOT EXISTS ide_avisos_leituras (
  usuario_id BIGINT NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
  origem TEXT NOT NULL CHECK (origem IN ('OPERACIONAL','ALUNO')),
  chave TEXT NOT NULL CHECK (chave ~ '^[0-9a-f]{64}$'),
  lido_em TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY(usuario_id,origem,chave)
);
