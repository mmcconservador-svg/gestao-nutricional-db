-- =============================================
-- Projeto: NutriCore — Sistema de Gestão de Dados Nutricionais
-- Descrição: Modelagem e implementação de banco de dados relacional para
--            gestão de pacientes, consultas, anamnese e planos alimentares
--            de uma clínica nutricional.
-- Autores: Madson F. Souza, Philipe Emanuel de Souza Meireles, Mateus Ferreira
-- Data: 27/11/2026
-- SGBD alvo: MySQL 8.0.16+ (CHECK constraints são aplicadas a partir dessa versão)
-- =============================================
--
-- Convenções adotadas neste script
--   * Tabelas no plural e em minúsculas, nomes em snake_case.
--   * Chave primária técnica chamada "id" (INT UNSIGNED AUTO_INCREMENT).
--   * Chave estrangeira nomeada como <entidade_no_singular>_id.
--   * Constraints nomeadas com prefixos: pk_, fk_, uq_, ck_, idx_.
--   * Todos os dados de exemplo são FICTÍCIOS (nomes, CPFs, CRNs, contatos).
--   * Valores nutricionais por 100 g são aproximações baseadas na
--     Tabela Brasileira de Composição de Alimentos (TACO/UNICAMP).
--
-- Ordem do arquivo
--   1. Comentários iniciais
--   2. Criação do banco
--   3. DDL (tabelas, índices, gatilho de auditoria)
--   4. DML (dados de exemplo)
--   5. Consultas (SELECT)
--   6. Views
--   7. Controle de acesso (boas práticas de segurança)
-- =============================================


-- =============================================
-- 2. CRIAÇÃO DO BANCO DE DADOS
-- =============================================
-- utf8mb4 garante acentuação correta em nomes e textos clínicos.
DROP DATABASE IF EXISTS nutricore_db;   -- permite reexecutar o script do zero
CREATE DATABASE IF NOT EXISTS nutricore_db
    DEFAULT CHARACTER SET utf8mb4
    DEFAULT COLLATE utf8mb4_unicode_ci;
USE nutricore_db;
SET NAMES utf8mb4;   -- garante a leitura correta dos acentos do script


-- =============================================
-- 3. CRIAÇÃO DAS TABELAS (DDL)
-- =============================================
-- As tabelas são criadas das "independentes" para as "dependentes",
-- para que toda FK aponte para uma tabela que já existe.

-- ---------------------------------------------
-- 3.1 usuarios — credenciais de acesso ao sistema
-- ---------------------------------------------
-- SEGURANÇA: a senha NUNCA é armazenada em texto puro. Guardamos apenas o hash.
-- Neste script de demonstração usamos SHA2(senha, 256), que gera 64 caracteres
-- hexadecimais, por isso CHAR(64).
-- Em produção, usar: senha_hash = SHA2(CONCAT(salt_aleatorio, 'senha'), 256)
-- ou, preferencialmente, gerar o hash na aplicação com bcrypt/Argon2
-- (algoritmos lentos e com salt embutido). Nesse caso a coluna passaria a
-- VARCHAR(255), pois o hash bcrypt tem 60 caracteres e o Argon2 é variável.
CREATE TABLE usuarios (
    id              INT UNSIGNED  NOT NULL AUTO_INCREMENT,
    nome_usuario    VARCHAR(40)   NOT NULL,
    email           VARCHAR(120)  NOT NULL,
    senha_hash      CHAR(64)      NOT NULL,
    perfil          VARCHAR(20)   NOT NULL DEFAULT 'recepcao',
    ativo           TINYINT(1)    NOT NULL DEFAULT 1,
    ultimo_acesso   DATETIME      NULL,
    criado_em       TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_usuarios PRIMARY KEY (id),
    CONSTRAINT uq_usuarios_nome_usuario UNIQUE (nome_usuario),
    CONSTRAINT uq_usuarios_email UNIQUE (email),
    CONSTRAINT ck_usuarios_perfil CHECK (perfil IN ('administrador', 'nutricionista', 'recepcao')),
    CONSTRAINT ck_usuarios_ativo CHECK (ativo IN (0, 1)),
    CONSTRAINT ck_usuarios_email CHECK (email LIKE '%_@_%._%')
) ENGINE=InnoDB COMMENT='Contas de acesso; senha guardada somente como hash';

-- ---------------------------------------------
-- 3.2 nutricionistas — profissionais da clínica
-- ---------------------------------------------
-- Relação 1:1 com usuarios: cada nutricionista tem exatamente uma conta,
-- garantida pela UNIQUE em usuario_id.
-- O CRN (Conselho Regional de Nutricionistas) identifica o profissional.
CREATE TABLE nutricionistas (
    id               INT UNSIGNED  NOT NULL AUTO_INCREMENT,
    usuario_id       INT UNSIGNED  NOT NULL,
    nome_completo    VARCHAR(120)  NOT NULL,
    crn              VARCHAR(15)   NOT NULL,
    especialidade    VARCHAR(80)   NOT NULL,
    telefone         VARCHAR(15)   NOT NULL,
    valor_consulta   DECIMAL(8,2)  NOT NULL,
    valor_retorno    DECIMAL(8,2)  NOT NULL,
    ativo            TINYINT(1)    NOT NULL DEFAULT 1,
    CONSTRAINT pk_nutricionistas PRIMARY KEY (id),
    CONSTRAINT uq_nutricionistas_usuario UNIQUE (usuario_id),
    CONSTRAINT uq_nutricionistas_crn UNIQUE (crn),
    CONSTRAINT fk_nutricionistas_usuarios FOREIGN KEY (usuario_id)
        REFERENCES usuarios (id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT ck_nutricionistas_valores CHECK (valor_consulta > 0 AND valor_retorno > 0
                                                 AND valor_retorno <= valor_consulta),
    CONSTRAINT ck_nutricionistas_ativo CHECK (ativo IN (0, 1))
) ENGINE=InnoDB COMMENT='Profissionais habilitados (CRN) vinculados a um usuário';

-- ---------------------------------------------
-- 3.3 pacientes — dados cadastrais
-- ---------------------------------------------
-- LGPD: dados de saúde são "dados pessoais sensíveis" (art. 11 da Lei 13.709/2018).
-- Por isso registramos o consentimento explícito e a data em que foi dado.
-- Exclusão lógica (ativo = 0) preserva o histórico clínico do prontuário.
-- O sexo biológico é usado em fórmulas nutricionais (ex.: gasto energético,
-- pontos de corte de circunferência da cintura), por isso só aceita F/M.
CREATE TABLE pacientes (
    id                   INT UNSIGNED  NOT NULL AUTO_INCREMENT,
    nome_completo        VARCHAR(120)  NOT NULL,
    cpf                  CHAR(11)      NOT NULL,
    data_nascimento      DATE          NOT NULL,
    sexo                 CHAR(1)       NOT NULL,
    email                VARCHAR(120)  NULL,
    telefone             VARCHAR(15)   NOT NULL,
    cidade               VARCHAR(80)   NOT NULL,
    uf                   CHAR(2)       NOT NULL DEFAULT 'SP',
    profissao            VARCHAR(80)   NULL,
    consentimento_lgpd   TINYINT(1)    NOT NULL DEFAULT 0,
    consentimento_em     DATETIME      NULL,
    ativo                TINYINT(1)    NOT NULL DEFAULT 1,
    criado_em            TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_pacientes PRIMARY KEY (id),
    CONSTRAINT uq_pacientes_cpf UNIQUE (cpf),
    CONSTRAINT uq_pacientes_email UNIQUE (email),
    CONSTRAINT ck_pacientes_cpf CHECK (cpf REGEXP '^[0-9]{11}$'),
    CONSTRAINT ck_pacientes_sexo CHECK (sexo IN ('F', 'M')),
    -- CURDATE() não é permitido em CHECK no MySQL; a regra "não pode ser data
    -- futura" fica na aplicação. Aqui barramos datas claramente inválidas.
    CONSTRAINT ck_pacientes_nascimento CHECK (data_nascimento >= '1900-01-01'),
    CONSTRAINT ck_pacientes_uf CHECK (uf REGEXP '^[A-Z]{2}$'),
    CONSTRAINT ck_pacientes_lgpd CHECK (consentimento_lgpd IN (0, 1)
        AND (consentimento_lgpd = 0 OR consentimento_em IS NOT NULL)),
    CONSTRAINT ck_pacientes_ativo CHECK (ativo IN (0, 1))
) ENGINE=InnoDB COMMENT='Cadastro de pacientes (dados sensíveis — LGPD art. 11)';

-- Busca por nome é a operação mais comum na recepção.
CREATE INDEX idx_pacientes_nome ON pacientes (nome_completo);

-- ---------------------------------------------
-- 3.4 patologias — catálogo de condições clínicas (CID-10)
-- ---------------------------------------------
CREATE TABLE patologias (
    id                         INT UNSIGNED  NOT NULL AUTO_INCREMENT,
    nome                       VARCHAR(80)   NOT NULL,
    cid10                      VARCHAR(6)    NOT NULL,
    restricao_alimentar        VARCHAR(20)   NOT NULL DEFAULT 'nenhuma',
    recomendacao_nutricional   VARCHAR(255)  NOT NULL,
    CONSTRAINT pk_patologias PRIMARY KEY (id),
    CONSTRAINT uq_patologias_nome UNIQUE (nome),
    CONSTRAINT uq_patologias_cid10 UNIQUE (cid10),
    -- restricao_alimentar liga a patologia aos marcadores dos alimentos e
    -- permite a checagem automática de segurança (consulta C7).
    CONSTRAINT ck_patologias_restricao CHECK (restricao_alimentar IN ('nenhuma', 'gluten', 'lactose'))
) ENGINE=InnoDB COMMENT='Condições clínicas relevantes para a conduta nutricional';

-- ---------------------------------------------
-- 3.5 pacientes_patologias — tabela associativa (N:M)
-- ---------------------------------------------
-- Um paciente pode ter várias patologias e uma patologia acomete vários
-- pacientes. A PK composta impede registrar a mesma patologia duas vezes.
CREATE TABLE pacientes_patologias (
    paciente_id        INT UNSIGNED  NOT NULL,
    patologia_id       INT UNSIGNED  NOT NULL,
    data_diagnostico   DATE          NULL,
    observacao         VARCHAR(255)  NULL,
    CONSTRAINT pk_pacientes_patologias PRIMARY KEY (paciente_id, patologia_id),
    CONSTRAINT fk_pacpat_pacientes FOREIGN KEY (paciente_id)
        REFERENCES pacientes (id) ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT fk_pacpat_patologias FOREIGN KEY (patologia_id)
        REFERENCES patologias (id) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB COMMENT='Associação N:M entre pacientes e patologias';

-- ---------------------------------------------
-- 3.6 consultas — atendimentos agendados/realizados
-- ---------------------------------------------
-- ON DELETE RESTRICT em pacientes e nutricionistas: um atendimento faz parte
-- do prontuário e não pode sumir porque um cadastro foi removido.
-- A UNIQUE (nutricionista_id, data_hora) impede agendamento duplo no mesmo horário.
CREATE TABLE consultas (
    id                 INT UNSIGNED  NOT NULL AUTO_INCREMENT,
    paciente_id        INT UNSIGNED  NOT NULL,
    nutricionista_id   INT UNSIGNED  NOT NULL,
    data_hora          DATETIME      NOT NULL,
    tipo               VARCHAR(20)   NOT NULL DEFAULT 'primeira_consulta',
    modalidade         VARCHAR(12)   NOT NULL DEFAULT 'presencial',
    status             VARCHAR(12)   NOT NULL DEFAULT 'agendada',
    observacoes        VARCHAR(255)  NULL,
    criado_em          TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_consultas PRIMARY KEY (id),
    CONSTRAINT uq_consultas_agenda UNIQUE (nutricionista_id, data_hora),
    CONSTRAINT fk_consultas_pacientes FOREIGN KEY (paciente_id)
        REFERENCES pacientes (id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_consultas_nutricionistas FOREIGN KEY (nutricionista_id)
        REFERENCES nutricionistas (id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT ck_consultas_tipo CHECK (tipo IN ('primeira_consulta', 'retorno')),
    CONSTRAINT ck_consultas_modalidade CHECK (modalidade IN ('presencial', 'online')),
    CONSTRAINT ck_consultas_status CHECK (status IN ('agendada', 'realizada', 'cancelada', 'faltou'))
) ENGINE=InnoDB COMMENT='Agenda e histórico de atendimentos';

-- Agenda do dia e histórico do paciente são as consultas mais frequentes.
CREATE INDEX idx_consultas_data_hora ON consultas (data_hora);
CREATE INDEX idx_consultas_paciente_data ON consultas (paciente_id, data_hora);
CREATE INDEX idx_consultas_status ON consultas (status);

-- ---------------------------------------------
-- 3.7 anamneses — entrevista clínico-nutricional
-- ---------------------------------------------
-- 1:1 com consultas (UNIQUE em consulta_id). Normalmente feita na primeira
-- consulta; separar em tabela própria evita dezenas de colunas nulas em
-- "consultas" de retorno.
CREATE TABLE anamneses (
    id                       INT UNSIGNED  NOT NULL AUTO_INCREMENT,
    consulta_id              INT UNSIGNED  NOT NULL,
    objetivo                 VARCHAR(150)  NOT NULL,
    queixa_principal         VARCHAR(255)  NULL,
    nivel_atividade_fisica   VARCHAR(15)   NOT NULL DEFAULT 'sedentario',
    horas_sono               DECIMAL(3,1)  NULL,
    ingestao_agua_litros     DECIMAL(3,1)  NULL,
    funcao_intestinal        VARCHAR(12)   NOT NULL DEFAULT 'regular',
    consumo_alcool           VARCHAR(10)   NOT NULL DEFAULT 'nao',
    tabagista                TINYINT(1)    NOT NULL DEFAULT 0,
    alergias_intolerancias   VARCHAR(255)  NULL,
    medicamentos_em_uso      VARCHAR(255)  NULL,
    preferencias_aversoes    VARCHAR(255)  NULL,
    CONSTRAINT pk_anamneses PRIMARY KEY (id),
    CONSTRAINT uq_anamneses_consulta UNIQUE (consulta_id),
    CONSTRAINT fk_anamneses_consultas FOREIGN KEY (consulta_id)
        REFERENCES consultas (id) ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT ck_anamneses_atividade CHECK (nivel_atividade_fisica IN
        ('sedentario', 'leve', 'moderado', 'intenso', 'muito_intenso')),
    CONSTRAINT ck_anamneses_sono CHECK (horas_sono BETWEEN 0 AND 24),
    CONSTRAINT ck_anamneses_agua CHECK (ingestao_agua_litros BETWEEN 0 AND 10),
    CONSTRAINT ck_anamneses_intestino CHECK (funcao_intestinal IN
        ('regular', 'constipado', 'diarreico', 'irregular')),
    CONSTRAINT ck_anamneses_alcool CHECK (consumo_alcool IN ('nao', 'social', 'frequente')),
    CONSTRAINT ck_anamneses_tabagista CHECK (tabagista IN (0, 1))
) ENGINE=InnoDB COMMENT='Anamnese nutricional (1:1 com a consulta)';

-- ---------------------------------------------
-- 3.8 avaliacoes_antropometricas — medidas corporais
-- ---------------------------------------------
-- 1:1 com consultas. IMC e relação cintura/quadril (RCQ) são COLUNAS GERADAS:
-- o banco calcula a partir de peso, altura e circunferências, então o valor
-- nunca fica inconsistente com as medidas digitadas.
CREATE TABLE avaliacoes_antropometricas (
    id                          INT UNSIGNED  NOT NULL AUTO_INCREMENT,
    consulta_id                 INT UNSIGNED  NOT NULL,
    peso_kg                     DECIMAL(5,2)  NOT NULL,
    altura_cm                   DECIMAL(4,1)  NOT NULL,
    circunferencia_cintura_cm   DECIMAL(4,1)  NULL,
    circunferencia_quadril_cm   DECIMAL(4,1)  NULL,
    percentual_gordura          DECIMAL(4,1)  NULL,
    imc                         DECIMAL(5,2)
        GENERATED ALWAYS AS (ROUND(peso_kg / POW(altura_cm / 100, 2), 2)) STORED,
    relacao_cintura_quadril     DECIMAL(4,2)
        GENERATED ALWAYS AS (ROUND(circunferencia_cintura_cm / circunferencia_quadril_cm, 2)) STORED,
    CONSTRAINT pk_avaliacoes_antropometricas PRIMARY KEY (id),
    CONSTRAINT uq_avaliacoes_consulta UNIQUE (consulta_id),
    CONSTRAINT fk_avaliacoes_consultas FOREIGN KEY (consulta_id)
        REFERENCES consultas (id) ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT ck_avaliacoes_peso CHECK (peso_kg BETWEEN 2 AND 400),
    CONSTRAINT ck_avaliacoes_altura CHECK (altura_cm BETWEEN 40 AND 250),
    CONSTRAINT ck_avaliacoes_cintura CHECK (circunferencia_cintura_cm BETWEEN 30 AND 250),
    CONSTRAINT ck_avaliacoes_quadril CHECK (circunferencia_quadril_cm BETWEEN 30 AND 250),
    CONSTRAINT ck_avaliacoes_gordura CHECK (percentual_gordura BETWEEN 2 AND 70)
) ENGINE=InnoDB COMMENT='Antropometria; IMC e RCQ calculados pelo próprio banco';

-- ---------------------------------------------
-- 3.9 alimentos — base de composição nutricional (por 100 g)
-- ---------------------------------------------
-- contem_gluten / contem_lactose são marcadores de segurança usados para
-- cruzar o plano alimentar com as restrições clínicas do paciente.
CREATE TABLE alimentos (
    id               INT UNSIGNED  NOT NULL AUTO_INCREMENT,
    nome             VARCHAR(80)   NOT NULL,
    grupo            VARCHAR(20)   NOT NULL,
    energia_kcal     DECIMAL(5,1)  NOT NULL,
    proteina_g       DECIMAL(4,1)  NOT NULL DEFAULT 0,
    carboidrato_g    DECIMAL(4,1)  NOT NULL DEFAULT 0,
    lipidio_g        DECIMAL(4,1)  NOT NULL DEFAULT 0,
    fibra_g          DECIMAL(4,1)  NOT NULL DEFAULT 0,
    contem_gluten    TINYINT(1)    NOT NULL DEFAULT 0,
    contem_lactose   TINYINT(1)    NOT NULL DEFAULT 0,
    fonte_dados      VARCHAR(40)   NOT NULL DEFAULT 'TACO 4a ed. (aproximado)',
    CONSTRAINT pk_alimentos PRIMARY KEY (id),
    CONSTRAINT uq_alimentos_nome UNIQUE (nome),
    CONSTRAINT ck_alimentos_grupo CHECK (grupo IN ('cereais', 'tuberculos', 'leguminosas',
        'carnes_ovos', 'laticinios', 'frutas', 'hortalicas', 'oleaginosas', 'oleos_gorduras')),
    -- 1 g de gordura = 9 kcal, logo nenhum alimento passa de ~900 kcal/100 g.
    CONSTRAINT ck_alimentos_energia CHECK (energia_kcal BETWEEN 0 AND 900),
    CONSTRAINT ck_alimentos_macros CHECK (proteina_g >= 0 AND carboidrato_g >= 0
        AND lipidio_g >= 0 AND fibra_g >= 0
        AND proteina_g + carboidrato_g + lipidio_g <= 100),
    CONSTRAINT ck_alimentos_flags CHECK (contem_gluten IN (0, 1) AND contem_lactose IN (0, 1))
) ENGINE=InnoDB COMMENT='Composição centesimal dos alimentos';

CREATE INDEX idx_alimentos_grupo ON alimentos (grupo);

-- ---------------------------------------------
-- 3.10 planos_alimentares — prescrição dietética
-- ---------------------------------------------
-- Cada plano nasce de uma consulta (1:N: uma consulta pode gerar um plano,
-- e o paciente acumula planos ao longo do acompanhamento). Paciente e
-- nutricionista são obtidos pela consulta, evitando dados redundantes (3FN).
CREATE TABLE planos_alimentares (
    id              INT UNSIGNED  NOT NULL AUTO_INCREMENT,
    consulta_id     INT UNSIGNED  NOT NULL,
    objetivo        VARCHAR(120)  NOT NULL,
    meta_kcal       SMALLINT UNSIGNED NOT NULL,
    data_inicio     DATE          NOT NULL,
    data_fim        DATE          NULL,
    orientacoes     VARCHAR(500)  NULL,
    ativo           TINYINT(1)    NOT NULL DEFAULT 1,
    CONSTRAINT pk_planos_alimentares PRIMARY KEY (id),
    CONSTRAINT fk_planos_consultas FOREIGN KEY (consulta_id)
        REFERENCES consultas (id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT ck_planos_meta CHECK (meta_kcal BETWEEN 800 AND 6000),
    CONSTRAINT ck_planos_periodo CHECK (data_fim IS NULL OR data_fim > data_inicio),
    CONSTRAINT ck_planos_ativo CHECK (ativo IN (0, 1))
) ENGINE=InnoDB COMMENT='Planos alimentares prescritos';

CREATE INDEX idx_planos_ativo ON planos_alimentares (ativo);

-- ---------------------------------------------
-- 3.11 refeicoes — refeições que compõem um plano
-- ---------------------------------------------
-- UNIQUE (plano_alimentar_id, tipo_refeicao): um plano tem no máximo um
-- "almoço", um "jantar" etc.
CREATE TABLE refeicoes (
    id                   INT UNSIGNED  NOT NULL AUTO_INCREMENT,
    plano_alimentar_id   INT UNSIGNED  NOT NULL,
    tipo_refeicao        VARCHAR(20)   NOT NULL,
    horario              TIME          NOT NULL,
    CONSTRAINT pk_refeicoes PRIMARY KEY (id),
    CONSTRAINT uq_refeicoes_plano_tipo UNIQUE (plano_alimentar_id, tipo_refeicao),
    CONSTRAINT fk_refeicoes_planos FOREIGN KEY (plano_alimentar_id)
        REFERENCES planos_alimentares (id) ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT ck_refeicoes_tipo CHECK (tipo_refeicao IN ('cafe_da_manha', 'lanche_da_manha',
        'almoco', 'lanche_da_tarde', 'jantar', 'ceia'))
) ENGINE=InnoDB COMMENT='Refeições de cada plano alimentar';

-- ---------------------------------------------
-- 3.12 refeicoes_alimentos — tabela associativa (N:M)
-- ---------------------------------------------
-- Uma refeição contém vários alimentos e um alimento aparece em várias
-- refeições. A associação guarda o atributo do relacionamento: a porção.
CREATE TABLE refeicoes_alimentos (
    refeicao_id      INT UNSIGNED  NOT NULL,
    alimento_id      INT UNSIGNED  NOT NULL,
    quantidade_g     DECIMAL(6,1)  NOT NULL,
    medida_caseira   VARCHAR(40)   NOT NULL,
    CONSTRAINT pk_refeicoes_alimentos PRIMARY KEY (refeicao_id, alimento_id),
    CONSTRAINT fk_refali_refeicoes FOREIGN KEY (refeicao_id)
        REFERENCES refeicoes (id) ON DELETE CASCADE ON UPDATE CASCADE,
    -- RESTRICT: não se apaga um alimento que está prescrito em algum plano.
    CONSTRAINT fk_refali_alimentos FOREIGN KEY (alimento_id)
        REFERENCES alimentos (id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT ck_refali_quantidade CHECK (quantidade_g > 0 AND quantidade_g <= 2000)
) ENGINE=InnoDB COMMENT='Alimentos e porções de cada refeição (N:M)';

-- ---------------------------------------------
-- 3.13 pagamentos — financeiro dos atendimentos
-- ---------------------------------------------
-- 1:N com consultas (permite, por exemplo, um estorno seguido de novo pagamento).
CREATE TABLE pagamentos (
    id                INT UNSIGNED  NOT NULL AUTO_INCREMENT,
    consulta_id       INT UNSIGNED  NOT NULL,
    valor             DECIMAL(8,2)  NOT NULL,
    forma_pagamento   VARCHAR(15)   NOT NULL,
    status            VARCHAR(10)   NOT NULL DEFAULT 'pendente',
    pago_em           DATETIME      NULL,
    CONSTRAINT pk_pagamentos PRIMARY KEY (id),
    CONSTRAINT fk_pagamentos_consultas FOREIGN KEY (consulta_id)
        REFERENCES consultas (id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT ck_pagamentos_valor CHECK (valor > 0),
    CONSTRAINT ck_pagamentos_forma CHECK (forma_pagamento IN
        ('pix', 'cartao_credito', 'cartao_debito', 'dinheiro', 'convenio')),
    CONSTRAINT ck_pagamentos_status CHECK (status IN ('pendente', 'pago', 'estornado')),
    -- coerência: pagamento quitado precisa ter data; pendente não pode ter.
    CONSTRAINT ck_pagamentos_data CHECK ((status = 'pendente' AND pago_em IS NULL)
                                      OR (status <> 'pendente' AND pago_em IS NOT NULL))
) ENGINE=InnoDB COMMENT='Pagamentos das consultas';

CREATE INDEX idx_pagamentos_status ON pagamentos (status);

-- ---------------------------------------------
-- 3.14 logs_auditoria — trilha de alterações em dados sensíveis
-- ---------------------------------------------
-- Preenchida AUTOMATICAMENTE pelo gatilho abaixo (não pela aplicação), o que
-- garante rastreabilidade mesmo se alguém alterar dados direto no banco.
-- Atende ao princípio de responsabilização e prestação de contas da LGPD.
CREATE TABLE logs_auditoria (
    id                 BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    tabela_afetada     VARCHAR(64)   NOT NULL,
    registro_id        INT UNSIGNED  NOT NULL,
    operacao           VARCHAR(6)    NOT NULL,
    dados_anteriores   JSON          NULL,
    dados_novos        JSON          NULL,
    usuario_banco      VARCHAR(100)  NOT NULL,
    registrado_em      TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_logs_auditoria PRIMARY KEY (id),
    CONSTRAINT ck_logs_operacao CHECK (operacao IN ('INSERT', 'UPDATE', 'DELETE'))
) ENGINE=InnoDB COMMENT='Auditoria automática de alterações cadastrais';

CREATE INDEX idx_logs_tabela_registro ON logs_auditoria (tabela_afetada, registro_id);

-- Gatilho: toda alteração em pacientes grava o "antes" e o "depois" dos
-- campos de contato/status. Não grava CPF nem dados clínicos no log
-- (minimização de dados).
DELIMITER $$
CREATE TRIGGER trg_pacientes_auditoria_update
AFTER UPDATE ON pacientes
FOR EACH ROW
BEGIN
    INSERT INTO logs_auditoria (tabela_afetada, registro_id, operacao,
                                dados_anteriores, dados_novos, usuario_banco)
    VALUES ('pacientes', OLD.id, 'UPDATE',
            JSON_OBJECT('email', OLD.email, 'telefone', OLD.telefone,
                        'cidade', OLD.cidade, 'ativo', OLD.ativo),
            JSON_OBJECT('email', NEW.email, 'telefone', NEW.telefone,
                        'cidade', NEW.cidade, 'ativo', NEW.ativo),
            CURRENT_USER());
END$$
DELIMITER ;


-- =============================================
-- 4. INSERÇÃO DE DADOS DE EXEMPLO (DML)
-- =============================================
-- Inseridos na ordem das dependências para respeitar a integridade referencial.
-- IDs explícitos deixam as FKs legíveis no próprio script.

-- 4.1 usuarios
-- Demonstração: SHA2 aplicado no INSERT para que nenhuma senha fique em texto
-- puro na tabela. Em produção, usar: senha_hash = SHA2(CONCAT(salt, 'senha'), 256)
-- ou bcrypt gerado pela aplicação — e a senha nunca apareceria no script.
INSERT INTO usuarios (id, nome_usuario, email, senha_hash, perfil, ultimo_acesso) VALUES
(1, 'admin.clinica',   'admin@nutricore.com.br',           SHA2('Adm#NutriCore2026', 256), 'administrador', '2026-11-26 18:02:00'),
(2, 'recepcao.marta',  'recepcao@nutricore.com.br',        SHA2('Rcp!Agenda#77', 256),     'recepcao',      '2026-11-26 17:45:00'),
(3, 'helena.duarte',   'helena.duarte@nutricore.com.br',   SHA2('Hd@Clinica#41', 256),     'nutricionista', '2026-11-26 16:30:00'),
(4, 'rafael.siqueira', 'rafael.siqueira@nutricore.com.br', SHA2('Rs$Esporte#52', 256),     'nutricionista', '2026-11-25 19:10:00'),
(5, 'camila.rocha',    'camila.rocha@nutricore.com.br',    SHA2('Cr&Materno#38', 256),     'nutricionista', '2026-11-24 12:05:00'),
(6, 'thiago.nunes',    'thiago.nunes@nutricore.com.br',    SHA2('Tn%Comport#60', 256),     'nutricionista', '2026-11-26 20:15:00'),
(7, 'juliana.prado',   'juliana.prado@nutricore.com.br',   SHA2('Jp*Funcional#47', 256),   'nutricionista', '2026-11-23 10:40:00');

-- 4.2 nutricionistas (CRNs fictícios)
INSERT INTO nutricionistas (id, usuario_id, nome_completo, crn, especialidade, telefone, valor_consulta, valor_retorno) VALUES
(1, 3, 'Helena Duarte Vasconcelos', 'CRN-3 41235', 'Nutrição Clínica e Doenças Crônicas', '11987650101', 220.00, 150.00),
(2, 4, 'Rafael Monteiro Siqueira',  'CRN-3 52871', 'Nutrição Esportiva',                  '11987650202', 250.00, 170.00),
(3, 5, 'Camila Rocha Bittencourt',  'CRN-3 38904', 'Nutrição Materno-Infantil',           '11987650303', 230.00, 160.00),
(4, 6, 'Thiago Albuquerque Nunes',  'CRN-3 60142', 'Nutrição Comportamental',             '11987650404', 200.00, 140.00),
(5, 7, 'Juliana Prado Menezes',     'CRN-3 47719', 'Nutrição Funcional e Oncológica',     '11987650505', 260.00, 180.00);

-- 4.3 pacientes (CPFs fictícios, apenas para demonstração)
INSERT INTO pacientes (id, nome_completo, cpf, data_nascimento, sexo, email, telefone, cidade, uf, profissao, consentimento_lgpd, consentimento_em) VALUES
(1, 'Ana Beatriz Lopes Carvalho', '30418276501', '1991-03-14', 'F', 'ana.lopes@email.com',      '11991230001', 'São Paulo',             'SP', 'Analista de sistemas', 1, '2026-08-04 08:50:00'),
(2, 'Bruno Henrique Teixeira',    '41529387602', '1986-07-22', 'M', 'bruno.teixeira@email.com', '19992340002', 'Campinas',              'SP', 'Motorista',            1, '2026-08-11 09:52:00'),
(3, 'Carla Fernanda Oliveira',    '52630498703', '1998-11-05', 'F', 'carla.oliveira@email.com', '11993450003', 'São Paulo',             'SP', 'Estudante',            1, '2026-08-18 13:55:00'),
(4, 'Diego Martins Ribeiro',      '63741509804', '2000-01-30', 'M', 'diego.ribeiro@email.com',  '11994560004', 'Santo André',           'SP', 'Personal trainer',     1, '2026-08-20 17:50:00'),
(5, 'Eduarda Sampaio Freitas',    '74852610905', '1994-06-18', 'F', 'eduarda.freitas@email.com','11995670005', 'Guarulhos',             'SP', 'Professora',           1, '2026-09-01 08:20:00'),
(6, 'Fernando Augusto Pires',     '85963721006', '1972-09-09', 'M', 'fernando.pires@email.com', '11996780006', 'São Paulo',             'SP', 'Contador',             1, '2026-09-03 15:48:00'),
(7, 'Gabriela Nogueira Costa',    '96074832107', '1989-04-27', 'F', 'gabi.costa@email.com',     '11997890007', 'Osasco',                'SP', 'Designer',             1, '2026-09-10 18:55:00'),
(8, 'Henrique Batista Moura',     '17185943208', '1965-12-02', 'M', NULL,                       '11998900008', 'São Bernardo do Campo', 'SP', 'Aposentado',           1, '2026-10-06 10:45:00');

-- 4.4 patologias
INSERT INTO patologias (id, nome, cid10, restricao_alimentar, recomendacao_nutricional) VALUES
(1, 'Diabetes mellitus tipo 2',          'E11',   'nenhuma', 'Priorizar carboidratos de baixo índice glicêmico, fibras e fracionamento das refeições.'),
(2, 'Hipertensão arterial essencial',    'I10',   'nenhuma', 'Padrão DASH: reduzir sódio, aumentar potássio (frutas, hortaliças e leguminosas).'),
(3, 'Doença celíaca',                    'K90.0', 'gluten',  'Exclusão total de glúten (trigo, centeio, cevada e aveia sem certificação).'),
(4, 'Dislipidemia',                      'E78.5', 'nenhuma', 'Reduzir gordura saturada e trans; aumentar fibras solúveis e gorduras insaturadas.'),
(5, 'Obesidade',                         'E66.9', 'nenhuma', 'Déficit calórico moderado com preservação de massa magra e reeducação alimentar.'),
(6, 'Síndrome dos ovários policísticos', 'E28.2', 'nenhuma', 'Controle da resistência à insulina: baixa carga glicêmica e proteína em todas as refeições.'),
(7, 'Intolerância à lactose',            'E73.9', 'lactose', 'Substituir laticínios por versões sem lactose e garantir aporte de cálcio.'),
(8, 'Esteatose hepática não alcoólica',  'K76.0', 'nenhuma', 'Perda de peso gradual, redução de açúcares simples e abstenção de álcool.'),
(9, 'Anemia ferropriva',                 'D50.9', 'nenhuma', 'Aumentar ferro heme e não heme, associando fontes de vitamina C nas refeições.');

-- 4.5 pacientes_patologias (N:M)
INSERT INTO pacientes_patologias (paciente_id, patologia_id, data_diagnostico, observacao) VALUES
(1, 6, '2023-05-10', 'Acompanhamento ginecológico regular'),
(1, 5, '2026-08-04', 'IMC inicial de 30,3 kg/m²'),
(2, 1, '2021-02-18', 'Uso de metformina'),
(2, 2, '2020-09-30', 'Uso de losartana'),
(2, 5, '2026-08-11', 'IMC inicial de 36,3 kg/m²'),
(3, 3, '2019-07-12', 'Diagnóstico por biópsia; sensibilidade a traços'),
(5, 9, '2026-08-20', 'Gestante, 2º trimestre; suplementação prescrita pelo obstetra'),
(5, 7, '2015-03-02', 'Desconforto com leite e derivados'),
(6, 4, '2024-11-05', 'LDL elevado'),
(6, 8, '2025-06-21', 'Achado em ultrassonografia abdominal'),
(7, 7, '2018-10-14', NULL),
(8, 2, '2016-04-08', 'Pós-tratamento oncológico concluído em 2026');

-- 4.6 consultas (realizadas, canceladas, faltas e agendamentos futuros)
INSERT INTO consultas (id, paciente_id, nutricionista_id, data_hora, tipo, modalidade, status, observacoes) VALUES
(1,  1, 1, '2026-08-04 09:00:00', 'primeira_consulta', 'presencial', 'realizada', 'Encaminhada pela ginecologista'),
(2,  2, 1, '2026-08-11 10:00:00', 'primeira_consulta', 'presencial', 'realizada', 'Glicemia de jejum 148 mg/dL no último exame'),
(3,  3, 5, '2026-08-18 14:00:00', 'primeira_consulta', 'online',     'realizada', 'Peso e altura autorreferidos'),
(4,  4, 2, '2026-08-20 18:00:00', 'primeira_consulta', 'presencial', 'realizada', 'Foco em hipertrofia'),
(5,  5, 3, '2026-09-01 08:30:00', 'primeira_consulta', 'presencial', 'realizada', 'Gestação de 18 semanas'),
(6,  6, 1, '2026-09-03 16:00:00', 'primeira_consulta', 'presencial', 'realizada', NULL),
(7,  1, 1, '2026-09-08 09:00:00', 'retorno',           'presencial', 'realizada', 'Boa adesão; ajuste de lanches'),
(8,  7, 4, '2026-09-10 19:00:00', 'primeira_consulta', 'online',     'realizada', 'Relato de episódios de compulsão noturna'),
(9,  2, 1, '2026-09-15 10:00:00', 'retorno',           'presencial', 'realizada', NULL),
(10, 4, 2, '2026-09-24 18:00:00', 'retorno',           'presencial', 'realizada', 'Ganho de 2,1 kg'),
(11, 5, 3, '2026-10-06 08:30:00', 'retorno',           'presencial', 'realizada', 'Ganho de peso gestacional adequado'),
(12, 8, 5, '2026-10-06 11:00:00', 'primeira_consulta', 'presencial', 'realizada', 'Recuperação ponderal pós-quimioterapia'),
(13, 1, 1, '2026-10-13 09:00:00', 'retorno',           'presencial', 'realizada', NULL),
(14, 7, 4, '2026-10-15 19:00:00', 'retorno',           'online',     'faltou',    'Sem aviso prévio'),
(15, 2, 1, '2026-10-20 10:00:00', 'retorno',           'presencial', 'realizada', 'HbA1c caiu de 7,9% para 7,1%'),
(16, 6, 1, '2026-10-22 16:00:00', 'retorno',           'presencial', 'realizada', NULL),
(17, 3, 5, '2026-11-10 14:00:00', 'retorno',           'online',     'cancelada', 'Paciente em viagem'),
(18, 8, 5, '2026-12-01 11:00:00', 'retorno',           'presencial', 'agendada',  NULL),
(19, 7, 4, '2026-12-02 19:00:00', 'retorno',           'online',     'agendada',  'Reagendamento da falta de outubro'),
(20, 4, 2, '2026-12-03 18:00:00', 'retorno',           'presencial', 'agendada',  NULL),
(21, 1, 1, '2026-12-08 09:00:00', 'retorno',           'presencial', 'agendada',  NULL);

-- 4.7 anamneses (realizadas nas primeiras consultas)
INSERT INTO anamneses (id, consulta_id, objetivo, queixa_principal, nivel_atividade_fisica, horas_sono, ingestao_agua_litros, funcao_intestinal, consumo_alcool, tabagista, alergias_intolerancias, medicamentos_em_uso, preferencias_aversoes) VALUES
(1, 1,  'Emagrecimento e controle da SOP',       'Ganho de peso nos últimos 2 anos e ciclos irregulares', 'leve',          6.0, 1.2, 'constipado', 'social',    0, NULL,                          'Anticoncepcional oral',        'Não gosta de peixe cru; prefere refeições práticas'),
(2, 2,  'Controle glicêmico e perda de peso',    'Cansaço e sede excessiva',                              'sedentario',    5.5, 1.0, 'regular',    'social',    1, NULL,                          'Metformina 850 mg; losartana', 'Come fora 4x por semana'),
(3, 3,  'Dieta sem glúten equilibrada',          'Distensão abdominal após refeições fora de casa',       'moderado',      7.5, 2.0, 'irregular',  'nao',       0, 'Glúten (doença celíaca)',     NULL,                           'Gosta de tapioca e frutas'),
(4, 4,  'Hipertrofia muscular',                  'Dificuldade em ganhar peso',                            'muito_intenso', 7.0, 3.5, 'regular',    'nao',       0, NULL,                          'Creatina 5 g/dia',             'Treina às 6h; prefere pré-treino com aveia'),
(5, 5,  'Alimentação adequada na gestação',      'Náuseas matinais e cansaço',                            'leve',          8.0, 2.0, 'constipado', 'nao',       0, 'Lactose',                     'Sulfato ferroso; ácido fólico','Aversão a cheiro de café'),
(6, 6,  'Redução do LDL e da gordura hepática',  'Exames alterados no check-up',                          'leve',          6.5, 1.5, 'regular',    'frequente', 0, NULL,                          'Rosuvastatina 10 mg',          'Gosta de peixe; almoça no trabalho'),
(7, 8,  'Melhorar relação com a comida',         'Compulsão alimentar à noite',                           'moderado',      5.0, 1.8, 'irregular',  'social',    0, 'Lactose',                     NULL,                           'Evita dietas restritivas'),
(8, 12, 'Recuperar peso e massa muscular',       'Perda de 9 kg durante o tratamento',                    'sedentario',    7.0, 1.5, 'constipado', 'nao',       0, NULL,                          'Losartana 50 mg',              'Apetite reduzido; prefere preparações macias');

-- 4.8 avaliacoes_antropometricas (IMC e RCQ são calculados pelo banco)
-- Consultas online (3 e 8) usam medidas autorreferidas, sem % de gordura;
-- na gestante (consultas 5 e 11) as circunferências não se aplicam.
INSERT INTO avaliacoes_antropometricas (id, consulta_id, peso_kg, altura_cm, circunferencia_cintura_cm, circunferencia_quadril_cm, percentual_gordura) VALUES
(1,  1,   82.40, 165.0,  92.0, 108.0, 36.5),
(2,  2,  112.30, 176.0, 118.0, 112.0, 34.0),
(3,  3,   51.20, 160.0,  68.0,  92.0, NULL),
(4,  4,   74.00, 181.0,  78.0,  95.0, 12.8),
(5,  5,   64.50, 163.0,  NULL,  NULL, NULL),
(6,  6,   91.70, 172.0, 104.0, 103.0, 29.4),
(7,  7,   79.90, 165.0,  89.0, 106.5, 35.0),
(8,  8,   70.30, 168.0,  82.0, 102.0, NULL),
(9,  9,  108.90, 176.0, 115.0, 110.5, 32.8),
(10, 10,  76.10, 181.0,  78.5,  96.0, 12.5),
(11, 11,  67.20, 163.0,  NULL,  NULL, NULL),
(12, 12,  61.80, 174.0,  84.0,  93.0, 18.9),
(13, 13,  77.60, 165.0,  86.5, 105.0, 33.4),
(14, 15, 105.20, 176.0, 111.5, 109.0, 31.5),
(15, 16,  88.30, 172.0, 100.0, 101.5, 27.9);

-- 4.9 alimentos (valores por 100 g; aproximados da TACO)
-- Aveia marcada com glúten por risco de contaminação cruzada (conduta usual
-- para celíacos quando não há certificação "sem glúten").
INSERT INTO alimentos (id, nome, grupo, energia_kcal, proteina_g, carboidrato_g, lipidio_g, fibra_g, contem_gluten, contem_lactose) VALUES
(1,  'Arroz integral cozido',        'cereais',        124.0,  2.6, 25.8,   1.0, 2.7, 0, 0),
(2,  'Arroz branco cozido',          'cereais',        128.0,  2.5, 28.1,   0.2, 1.6, 0, 0),
(3,  'Feijão carioca cozido',        'leguminosas',     76.0,  4.8, 13.6,   0.5, 8.5, 0, 0),
(4,  'Peito de frango grelhado',     'carnes_ovos',    159.0, 32.0,  0.0,   2.5, 0.0, 0, 0),
(5,  'Ovo de galinha cozido',        'carnes_ovos',    146.0, 13.3,  0.6,   9.5, 0.0, 0, 0),
(6,  'Aveia em flocos',              'cereais',        394.0, 13.9, 66.6,   8.5, 9.1, 1, 0),
(7,  'Banana prata',                 'frutas',          98.0,  1.3, 26.0,   0.1, 2.0, 0, 0),
(8,  'Maçã fuji com casca',          'frutas',          56.0,  0.3, 15.2,   0.0, 1.3, 0, 0),
(9,  'Iogurte natural desnatado',    'laticinios',      41.0,  3.8,  5.8,   0.3, 0.0, 0, 1),
(10, 'Batata-doce cozida',           'tuberculos',      77.0,  0.6, 18.4,   0.1, 2.2, 0, 0),
(11, 'Brócolis cozido',              'hortalicas',      25.0,  2.1,  4.4,   0.5, 3.4, 0, 0),
(12, 'Alface crespa',                'hortalicas',      11.0,  1.3,  1.7,   0.2, 1.8, 0, 0),
(13, 'Azeite de oliva extravirgem',  'oleos_gorduras', 884.0,  0.0,  0.0, 100.0, 0.0, 0, 0),
(14, 'Pão de forma integral',        'cereais',        253.0,  9.4, 49.9,   3.7, 6.9, 1, 0),
(15, 'Filé de tilápia grelhado',     'carnes_ovos',    128.0, 26.2,  0.0,   2.7, 0.0, 0, 0),
(16, 'Castanha-do-pará',             'oleaginosas',    643.0, 14.5, 15.1,  63.5, 7.9, 0, 0),
(17, 'Mamão papaia',                 'frutas',          40.0,  0.5, 10.4,   0.1, 1.0, 0, 0),
(18, 'Queijo minas frescal',         'laticinios',     264.0, 17.4,  3.2,  20.2, 0.0, 0, 1),
(19, 'Patinho moído grelhado',       'carnes_ovos',    219.0, 35.9,  0.0,   7.3, 0.0, 0, 0),
(20, 'Cenoura crua',                 'hortalicas',      34.0,  1.3,  7.7,   0.2, 3.2, 0, 0),
(21, 'Leite desnatado sem lactose',  'laticinios',      35.0,  3.4,  5.0,   0.1, 0.0, 0, 0),
(22, 'Grão-de-bico cozido',          'leguminosas',    164.0,  8.9, 27.4,   2.6, 7.6, 0, 0),
(23, 'Goma de tapioca hidratada',    'tuberculos',     240.0,  0.0, 59.0,   0.1, 0.6, 0, 0);

-- 4.10 planos_alimentares
-- O plano 1 foi substituído pelo plano 2 no retorno (histórico preservado com ativo = 0).
-- A paciente 7 (nutrição comportamental) segue sem plano prescritivo, por conduta.
INSERT INTO planos_alimentares (id, consulta_id, objetivo, meta_kcal, data_inicio, data_fim, orientacoes, ativo) VALUES
(1, 1,  'Emagrecimento com baixa carga glicêmica', 1500, '2026-08-05', '2026-09-07', 'Mastigar devagar; incluir proteína em todas as refeições.', 0),
(2, 7,  'Emagrecimento — ajuste de lanches',       1450, '2026-09-09', '2026-12-08', 'Manter fracionamento; trocar doces por frutas com oleaginosas.', 1),
(3, 2,  'Controle glicêmico e perda de peso',      1800, '2026-08-12', '2026-11-30', 'Evitar sucos e açúcar; preferir carboidratos integrais.', 1),
(4, 3,  'Dieta isenta de glúten',                  1900, '2026-08-19', '2026-12-19', 'Conferir rótulos; utensílios separados para evitar contaminação.', 1),
(5, 4,  'Hipertrofia — superávit calórico',        3000, '2026-08-21', '2026-12-03', 'Refeição pós-treino em até 1 h; hidratação de 3,5 L/dia.', 1),
(6, 5,  'Gestação — 2º trimestre, sem lactose',    2200, '2026-09-02', '2027-01-31', 'Fonte de vitamina C junto às refeições ricas em ferro.', 1),
(7, 6,  'Cardioprotetor e redução de esteatose',   1900, '2026-09-04', '2026-12-22', 'Suspender bebida alcoólica; peixe ao menos 3x por semana.', 1),
(8, 12, 'Recuperação ponderal e de massa magra',   2300, '2026-10-07', '2027-01-07', 'Fracionar em volumes menores; preparações úmidas e macias.', 1);

-- 4.11 refeicoes e 4.12 refeicoes_alimentos
-- Porções calibradas para que cada plano fique a no máximo 5% da meta calórica.
INSERT INTO refeicoes (id, plano_alimentar_id, tipo_refeicao, horario) VALUES
(1, 1, 'cafe_da_manha', '07:00:00'),
(2, 1, 'lanche_da_manha', '10:00:00'),
(3, 1, 'almoco', '12:30:00'),
(4, 1, 'lanche_da_tarde', '16:00:00'),
(5, 1, 'jantar', '19:30:00'),
(6, 2, 'cafe_da_manha', '07:00:00'),
(7, 2, 'lanche_da_manha', '10:00:00'),
(8, 2, 'almoco', '12:30:00'),
(9, 2, 'lanche_da_tarde', '16:00:00'),
(10, 2, 'jantar', '19:30:00'),
(11, 3, 'cafe_da_manha', '07:00:00'),
(12, 3, 'lanche_da_manha', '10:00:00'),
(13, 3, 'almoco', '12:30:00'),
(14, 3, 'lanche_da_tarde', '16:00:00'),
(15, 3, 'jantar', '19:30:00'),
(16, 4, 'cafe_da_manha', '07:30:00'),
(17, 4, 'lanche_da_manha', '10:00:00'),
(18, 4, 'almoco', '12:30:00'),
(19, 4, 'lanche_da_tarde', '16:00:00'),
(20, 4, 'jantar', '19:30:00'),
(21, 5, 'cafe_da_manha', '06:30:00'),
(22, 5, 'lanche_da_manha', '09:30:00'),
(23, 5, 'almoco', '12:30:00'),
(24, 5, 'lanche_da_tarde', '16:00:00'),
(25, 5, 'jantar', '19:30:00'),
(26, 5, 'ceia', '22:00:00'),
(27, 6, 'cafe_da_manha', '07:00:00'),
(28, 6, 'lanche_da_manha', '10:00:00'),
(29, 6, 'almoco', '12:30:00'),
(30, 6, 'lanche_da_tarde', '16:00:00'),
(31, 6, 'jantar', '19:30:00'),
(32, 6, 'ceia', '21:30:00'),
(33, 7, 'cafe_da_manha', '07:00:00'),
(34, 7, 'lanche_da_manha', '10:00:00'),
(35, 7, 'almoco', '12:30:00'),
(36, 7, 'lanche_da_tarde', '16:00:00'),
(37, 7, 'jantar', '19:30:00'),
(38, 8, 'cafe_da_manha', '07:30:00'),
(39, 8, 'lanche_da_manha', '10:00:00'),
(40, 8, 'almoco', '12:30:00'),
(41, 8, 'lanche_da_tarde', '16:00:00'),
(42, 8, 'jantar', '19:30:00'),
(43, 8, 'ceia', '21:30:00');

INSERT INTO refeicoes_alimentos (refeicao_id, alimento_id, quantidade_g, medida_caseira) VALUES
(1, 14, 50.0, '2 fatias'),
(1, 18, 30.0, '1 fatia média'),
(1, 17, 150.0, '1 fatia média'),
(2, 7, 80.0, '1 unidade média'),
(2, 16, 10.0, '2 unidades'),
(3, 1, 120.0, '5 colheres de sopa'),
(3, 3, 80.0, '1 concha pequena'),
(3, 4, 120.0, '1 filé médio'),
(3, 12, 40.0, '5 folhas'),
(3, 13, 8.0, '2 colheres de chá'),
(4, 9, 170.0, '1 pote'),
(4, 6, 20.0, '2 colheres de sopa'),
(4, 8, 130.0, '1 unidade média'),
(5, 15, 130.0, '1 filé médio'),
(5, 10, 150.0, '1 unidade média'),
(5, 11, 80.0, '3 ramos'),
(5, 13, 8.0, '2 colheres de chá'),
(6, 5, 100.0, '2 unidades'),
(6, 14, 50.0, '2 fatias'),
(6, 17, 150.0, '1 fatia média'),
(7, 8, 130.0, '1 unidade média'),
(7, 16, 8.0, '2 unidades'),
(8, 1, 110.0, '4 colheres de sopa'),
(8, 3, 80.0, '1 concha pequena'),
(8, 4, 110.0, '1 filé pequeno'),
(8, 12, 40.0, '5 folhas'),
(8, 20, 50.0, '1/2 unidade ralada'),
(8, 13, 8.0, '2 colheres de chá'),
(9, 9, 170.0, '1 pote'),
(9, 6, 15.0, '1 1/2 colher de sopa'),
(9, 7, 60.0, '1 unidade pequena'),
(10, 15, 120.0, '1 filé médio'),
(10, 11, 100.0, '4 ramos'),
(10, 10, 100.0, '1 unidade pequena'),
(10, 13, 8.0, '2 colheres de chá'),
(11, 6, 30.0, '3 colheres de sopa'),
(11, 9, 170.0, '1 pote'),
(11, 7, 60.0, '1 unidade pequena'),
(11, 16, 8.0, '2 unidades'),
(12, 5, 100.0, '2 unidades'),
(12, 8, 130.0, '1 unidade média'),
(13, 1, 140.0, '5 colheres de sopa'),
(13, 3, 140.0, '1 concha média'),
(13, 19, 100.0, '4 colheres de sopa'),
(13, 11, 100.0, '4 ramos'),
(13, 13, 8.0, '2 colheres de chá'),
(14, 14, 50.0, '2 fatias'),
(14, 18, 30.0, '1 fatia média'),
(15, 4, 120.0, '1 filé médio'),
(15, 22, 80.0, '3 colheres de sopa'),
(15, 12, 50.0, '6 folhas'),
(15, 20, 50.0, '1/2 unidade ralada'),
(15, 13, 8.0, '2 colheres de chá'),
(16, 23, 80.0, '1 disco grande'),
(16, 5, 100.0, '2 unidades'),
(16, 17, 150.0, '1 fatia média'),
(17, 7, 80.0, '1 unidade média'),
(17, 16, 10.0, '2 unidades'),
(18, 2, 180.0, '7 colheres de sopa'),
(18, 3, 140.0, '1 concha média'),
(18, 4, 150.0, '1 filé grande'),
(18, 20, 60.0, '1/2 unidade ralada'),
(18, 13, 8.0, '2 colheres de chá'),
(19, 9, 170.0, '1 pote'),
(19, 8, 130.0, '1 unidade média'),
(19, 16, 10.0, '2 unidades'),
(20, 15, 150.0, '1 filé grande'),
(20, 10, 220.0, '1 unidade grande'),
(20, 11, 100.0, '4 ramos'),
(20, 13, 8.0, '2 colheres de chá'),
(21, 6, 60.0, '6 colheres de sopa'),
(21, 21, 300.0, '1 copo grande'),
(21, 7, 120.0, '2 unidades pequenas'),
(21, 5, 150.0, '3 unidades'),
(22, 14, 75.0, '3 fatias'),
(22, 18, 40.0, '1 fatia grande'),
(22, 16, 15.0, '3 unidades'),
(23, 1, 200.0, '8 colheres de sopa'),
(23, 3, 160.0, '1 concha grande'),
(23, 4, 180.0, '1 filé grande'),
(23, 11, 100.0, '4 ramos'),
(23, 13, 10.0, '1 colher de sopa'),
(24, 10, 200.0, '1 unidade grande'),
(24, 4, 100.0, '1 filé pequeno'),
(25, 2, 180.0, '7 colheres de sopa'),
(25, 19, 150.0, '6 colheres de sopa'),
(25, 12, 50.0, '6 folhas'),
(25, 13, 10.0, '1 colher de sopa'),
(26, 9, 170.0, '1 pote'),
(26, 6, 20.0, '2 colheres de sopa'),
(27, 21, 250.0, '1 copo'),
(27, 6, 40.0, '4 colheres de sopa'),
(27, 17, 150.0, '1 fatia média'),
(27, 5, 50.0, '1 unidade'),
(28, 7, 80.0, '1 unidade média'),
(28, 16, 10.0, '2 unidades'),
(29, 2, 170.0, '6 colheres de sopa'),
(29, 3, 160.0, '1 concha grande'),
(29, 19, 120.0, '5 colheres de sopa'),
(29, 11, 80.0, '3 ramos'),
(29, 13, 8.0, '2 colheres de chá'),
(30, 14, 50.0, '2 fatias'),
(30, 5, 50.0, '1 unidade'),
(30, 8, 130.0, '1 unidade média'),
(31, 22, 120.0, '4 colheres de sopa'),
(31, 4, 100.0, '1 filé pequeno'),
(31, 10, 150.0, '1 unidade média'),
(31, 20, 50.0, '1/2 unidade'),
(31, 13, 8.0, '2 colheres de chá'),
(32, 21, 200.0, '1 copo'),
(32, 6, 20.0, '2 colheres de sopa'),
(33, 6, 40.0, '4 colheres de sopa'),
(33, 9, 170.0, '1 pote'),
(33, 8, 130.0, '1 unidade média'),
(34, 16, 15.0, '3 unidades'),
(34, 17, 150.0, '1 fatia média'),
(35, 1, 180.0, '7 colheres de sopa'),
(35, 3, 140.0, '1 concha média'),
(35, 15, 170.0, '1 filé grande'),
(35, 11, 100.0, '4 ramos'),
(35, 13, 10.0, '1 colher de sopa'),
(36, 14, 50.0, '2 fatias'),
(36, 18, 30.0, '1 fatia média'),
(36, 7, 80.0, '1 unidade média'),
(37, 22, 130.0, '5 colheres de sopa'),
(37, 4, 100.0, '1 filé pequeno'),
(37, 12, 50.0, '6 folhas'),
(37, 20, 50.0, '1/2 unidade'),
(37, 13, 10.0, '1 colher de sopa'),
(38, 14, 75.0, '3 fatias'),
(38, 5, 100.0, '2 unidades'),
(38, 21, 200.0, '1 copo'),
(38, 7, 80.0, '1 unidade média'),
(39, 9, 170.0, '1 pote'),
(39, 6, 30.0, '3 colheres de sopa'),
(39, 16, 10.0, '2 unidades'),
(40, 2, 150.0, '6 colheres de sopa'),
(40, 3, 140.0, '1 concha média'),
(40, 19, 140.0, '5 colheres de sopa'),
(40, 20, 60.0, '1/2 unidade'),
(40, 13, 10.0, '1 colher de sopa'),
(41, 10, 150.0, '1 unidade média'),
(41, 18, 40.0, '1 fatia grande'),
(42, 1, 150.0, '6 colheres de sopa'),
(42, 15, 130.0, '1 filé médio'),
(42, 11, 100.0, '4 ramos'),
(42, 13, 10.0, '1 colher de sopa'),
(43, 9, 170.0, '1 pote'),
(43, 7, 80.0, '1 unidade média');

-- 4.13 pagamentos
INSERT INTO pagamentos (id, consulta_id, valor, forma_pagamento, status, pago_em) VALUES
(1,  1,  220.00, 'pix',            'pago',      '2026-08-04 09:55:00'),
(2,  2,  220.00, 'cartao_credito', 'pago',      '2026-08-11 10:58:00'),
(3,  3,  260.00, 'pix',            'pago',      '2026-08-17 20:10:00'),
(4,  4,  250.00, 'cartao_debito',  'pago',      '2026-08-20 18:57:00'),
(5,  5,  230.00, 'convenio',       'pago',      '2026-09-30 12:00:00'),
(6,  6,  220.00, 'pix',            'pago',      '2026-09-03 16:52:00'),
(7,  7,  150.00, 'pix',            'pago',      '2026-09-08 09:40:00'),
(8,  8,  200.00, 'cartao_credito', 'estornado', '2026-09-10 18:30:00'),
(9,  8,  200.00, 'pix',            'pago',      '2026-09-11 08:15:00'),
(10, 9,  150.00, 'dinheiro',       'pago',      '2026-09-15 10:45:00'),
(11, 10, 170.00, 'pix',            'pago',      '2026-09-24 18:50:00'),
(12, 11, 160.00, 'convenio',       'pago',      '2026-10-30 12:00:00'),
(13, 12, 260.00, 'cartao_credito', 'pago',      '2026-10-06 11:58:00'),
(14, 13, 150.00, 'pix',            'pendente',  NULL),
(15, 15, 150.00, 'cartao_debito',  'pago',      '2026-10-20 10:50:00'),
(16, 16, 150.00, 'pix',            'pago',      '2026-10-22 16:45:00');

-- 4.14 logs_auditoria
-- Não há INSERT manual: as atualizações cadastrais abaixo disparam o gatilho
-- trg_pacientes_auditoria_update, que gera os registros de auditoria.
UPDATE pacientes SET telefone = '19992341122'               WHERE id = 2;
UPDATE pacientes SET email    = 'carla.f.oliveira@email.com' WHERE id = 3;
UPDATE pacientes SET cidade   = 'São Paulo'                  WHERE id = 5;
UPDATE pacientes SET email    = 'fernando.a.pires@email.com' WHERE id = 6;
UPDATE pacientes SET telefone = '11997893344'               WHERE id = 7;


-- =============================================
-- 5. CONSULTAS (SELECT)
-- =============================================

-- C1. Agenda dos próximos atendimentos
-- JOIN de 3 tabelas + WHERE + ORDER BY. Usada pela recepção para confirmar
-- presença; TIMESTAMPDIFF calcula a idade do paciente na data da consulta.
SELECT c.data_hora,
       p.nome_completo                                         AS paciente,
       TIMESTAMPDIFF(YEAR, p.data_nascimento, c.data_hora)     AS idade,
       p.telefone,
       n.nome_completo                                         AS nutricionista,
       c.modalidade,
       c.tipo
FROM consultas c
JOIN pacientes p      ON p.id = c.paciente_id
JOIN nutricionistas n ON n.id = c.nutricionista_id
WHERE c.status = 'agendada'
ORDER BY c.data_hora;

-- C2. Faturamento por nutricionista (somente pagamentos quitados)
-- JOIN + COUNT/SUM/AVG + GROUP BY + HAVING + ORDER BY.
-- O HAVING mostra apenas quem faturou pelo menos R$ 500 no período.
SELECT n.nome_completo                 AS nutricionista,
       n.especialidade,
       COUNT(pg.id)                    AS pagamentos_recebidos,
       SUM(pg.valor)                   AS total_recebido,
       ROUND(AVG(pg.valor), 2)         AS ticket_medio
FROM nutricionistas n
JOIN consultas c   ON c.nutricionista_id = n.id
JOIN pagamentos pg ON pg.consulta_id = c.id
WHERE pg.status = 'pago'
GROUP BY n.id, n.nome_completo, n.especialidade
HAVING SUM(pg.valor) >= 500
ORDER BY total_recebido DESC;

-- C3. Evolução antropométrica (primeira x última avaliação)
-- Subconsulta agregada com HAVING (pacientes com 2+ avaliações) e JOINs para
-- recuperar as medidas da primeira e da última consulta de cada paciente.
SELECT p.nome_completo                                        AS paciente,
       ext.total_avaliacoes,
       DATE(ext.data_inicial)                                 AS data_inicial,
       DATE(ext.data_final)                                   AS data_final,
       ai.peso_kg                                             AS peso_inicial,
       af.peso_kg                                             AS peso_atual,
       af.peso_kg - ai.peso_kg                                AS variacao_kg,
       ROUND((af.peso_kg - ai.peso_kg) / ai.peso_kg * 100, 1) AS variacao_percentual,
       ai.imc                                                 AS imc_inicial,
       af.imc                                                 AS imc_atual
FROM (
        SELECT c.paciente_id,
               COUNT(*)         AS total_avaliacoes,
               MIN(c.data_hora) AS data_inicial,
               MAX(c.data_hora) AS data_final
        FROM avaliacoes_antropometricas a
        JOIN consultas c ON c.id = a.consulta_id
        GROUP BY c.paciente_id
        HAVING COUNT(*) >= 2
     ) AS ext
JOIN pacientes p                    ON p.id = ext.paciente_id
JOIN consultas ci                   ON ci.paciente_id = ext.paciente_id AND ci.data_hora = ext.data_inicial
JOIN avaliacoes_antropometricas ai  ON ai.consulta_id = ci.id
JOIN consultas cf                   ON cf.paciente_id = ext.paciente_id AND cf.data_hora = ext.data_final
JOIN avaliacoes_antropometricas af  ON af.consulta_id = cf.id
ORDER BY variacao_percentual;

-- C4. Prevalência de patologias na carteira de pacientes
-- LEFT JOIN (mantém patologias sem pacientes) + COUNT + GROUP BY + ORDER BY.
SELECT pt.nome                                   AS patologia,
       pt.cid10,
       COUNT(pp.paciente_id)                     AS total_pacientes,
       ROUND(COUNT(pp.paciente_id) * 100.0
             / (SELECT COUNT(*) FROM pacientes WHERE ativo = 1), 1) AS percentual_carteira
FROM patologias pt
LEFT JOIN pacientes_patologias pp ON pp.patologia_id = pt.id
GROUP BY pt.id, pt.nome, pt.cid10
ORDER BY total_pacientes DESC, pt.nome;

-- C5. Alimentos mais prescritos nos planos ativos
-- JOIN de 4 tabelas + WHERE + COUNT(DISTINCT)/SUM + GROUP BY + HAVING + ORDER BY.
SELECT al.nome                              AS alimento,
       al.grupo,
       COUNT(DISTINCT pa.id)                AS planos_que_usam,
       COUNT(*)                             AS vezes_prescrito,
       SUM(ra.quantidade_g)                 AS gramas_por_dia_somadas,
       ROUND(AVG(ra.quantidade_g), 1)       AS porcao_media_g
FROM refeicoes_alimentos ra
JOIN alimentos al          ON al.id = ra.alimento_id
JOIN refeicoes r           ON r.id = ra.refeicao_id
JOIN planos_alimentares pa ON pa.id = r.plano_alimentar_id
WHERE pa.ativo = 1
GROUP BY al.id, al.nome, al.grupo
HAVING COUNT(DISTINCT pa.id) >= 6
ORDER BY planos_que_usam DESC, vezes_prescrito DESC;

-- C6. Taxa de comparecimento por nutricionista
-- Agregação condicional (SUM com CASE) para indicadores de gestão da agenda.
-- Consultas apenas agendadas (futuras) não entram no cálculo.
SELECT n.nome_completo                                                    AS nutricionista,
       COUNT(*)                                                           AS consultas_encerradas,
       SUM(CASE WHEN c.status = 'realizada' THEN 1 ELSE 0 END)            AS realizadas,
       SUM(CASE WHEN c.status = 'faltou'    THEN 1 ELSE 0 END)            AS faltas,
       SUM(CASE WHEN c.status = 'cancelada' THEN 1 ELSE 0 END)            AS canceladas,
       ROUND(SUM(CASE WHEN c.status = 'realizada' THEN 1 ELSE 0 END)
             * 100.0 / COUNT(*), 1)                                       AS taxa_comparecimento
FROM nutricionistas n
JOIN consultas c ON c.nutricionista_id = n.id
WHERE c.status <> 'agendada'
GROUP BY n.id, n.nome_completo
ORDER BY taxa_comparecimento, consultas_encerradas DESC;

-- C7. Checagem de segurança alimentar: restrições x plano ativo
-- Para cada paciente com doença celíaca ou intolerância à lactose, conta
-- quantos itens do plano ativo violam a restrição. O resultado esperado é
-- ZERO conflitos — se aparecer qualquer valor > 0, o plano precisa de revisão.
SELECT p.nome_completo                                   AS paciente,
       pt.nome                                           AS restricao_clinica,
       pa.id                                             AS plano_ativo,
       COUNT(ra.alimento_id)                             AS itens_no_plano,
       SUM(CASE WHEN (pt.restricao_alimentar = 'gluten'  AND al.contem_gluten  = 1)
                  OR (pt.restricao_alimentar = 'lactose' AND al.contem_lactose = 1)
                THEN 1 ELSE 0 END)                       AS itens_em_conflito
FROM pacientes p
JOIN pacientes_patologias pp ON pp.paciente_id = p.id
JOIN patologias pt           ON pt.id = pp.patologia_id
JOIN consultas c             ON c.paciente_id = p.id
JOIN planos_alimentares pa   ON pa.consulta_id = c.id AND pa.ativo = 1
JOIN refeicoes r             ON r.plano_alimentar_id = pa.id
JOIN refeicoes_alimentos ra  ON ra.refeicao_id = r.id
JOIN alimentos al            ON al.id = ra.alimento_id
WHERE pt.restricao_alimentar <> 'nenhuma'
GROUP BY p.id, p.nome_completo, pt.nome, pa.id
ORDER BY itens_em_conflito DESC, p.nome_completo;

-- C8. Risco cardiometabólico na última avaliação
-- Classificação do IMC (OMS) e da circunferência da cintura (pontos de corte
-- da OMS para risco muito aumentado: >= 88 cm em mulheres, >= 102 cm em homens).
SELECT p.nome_completo                                  AS paciente,
       p.sexo,
       a.imc,
       CASE
           WHEN a.imc < 18.5 THEN 'Baixo peso'
           WHEN a.imc < 25   THEN 'Eutrofia'
           WHEN a.imc < 30   THEN 'Sobrepeso'
           WHEN a.imc < 35   THEN 'Obesidade grau I'
           WHEN a.imc < 40   THEN 'Obesidade grau II'
           ELSE                   'Obesidade grau III'
       END                                              AS classificacao_imc,
       a.circunferencia_cintura_cm,
       CASE
           WHEN a.circunferencia_cintura_cm IS NULL THEN 'Não avaliada'
           WHEN (p.sexo = 'F' AND a.circunferencia_cintura_cm >= 88)
             OR (p.sexo = 'M' AND a.circunferencia_cintura_cm >= 102) THEN 'Muito aumentado'
           WHEN (p.sexo = 'F' AND a.circunferencia_cintura_cm >= 80)
             OR (p.sexo = 'M' AND a.circunferencia_cintura_cm >= 94)  THEN 'Aumentado'
           ELSE 'Baixo'
       END                                              AS risco_cintura
FROM pacientes p
JOIN consultas c ON c.paciente_id = p.id
JOIN avaliacoes_antropometricas a ON a.consulta_id = c.id
WHERE c.data_hora = (SELECT MAX(c2.data_hora)
                     FROM consultas c2
                     JOIN avaliacoes_antropometricas a2 ON a2.consulta_id = c2.id
                     WHERE c2.paciente_id = p.id)
ORDER BY a.imc DESC;


-- =============================================
-- 6. CRIAÇÃO DE VIEWS
-- =============================================

-- 6.1 vw_composicao_planos_ativos  (VIEW principal)
-- Painel clínico de cada plano alimentar ativo: soma a energia e os
-- macronutrientes de todas as refeições, calcula a distribuição percentual
-- dos macros, compara com a meta calórica e classifica a adequação.
-- Cláusulas usadas: JOIN de 7 tabelas, SUM/COUNT(DISTINCT), expressões
-- aritméticas, CASE, WHERE, GROUP BY e HAVING. Consulta diferente de C1–C8.
CREATE OR REPLACE VIEW vw_composicao_planos_ativos AS
SELECT pa.id                                                         AS plano_id,
       p.nome_completo                                               AS paciente,
       n.nome_completo                                               AS nutricionista,
       pa.objetivo,
       pa.meta_kcal,
       COUNT(DISTINCT r.id)                                          AS refeicoes_por_dia,
       ROUND(SUM(ra.quantidade_g * al.energia_kcal  / 100), 0)       AS kcal_prescritas,
       ROUND(SUM(ra.quantidade_g * al.proteina_g    / 100), 1)       AS proteina_g,
       ROUND(SUM(ra.quantidade_g * al.carboidrato_g / 100), 1)       AS carboidrato_g,
       ROUND(SUM(ra.quantidade_g * al.lipidio_g     / 100), 1)       AS lipidio_g,
       ROUND(SUM(ra.quantidade_g * al.fibra_g       / 100), 1)       AS fibra_g,
       -- distribuição energética: proteína e carboidrato = 4 kcal/g, lipídio = 9 kcal/g
       ROUND(SUM(ra.quantidade_g * al.proteina_g    / 100) * 4 * 100
             / SUM(ra.quantidade_g * al.energia_kcal / 100), 1)      AS pct_proteina,
       ROUND(SUM(ra.quantidade_g * al.carboidrato_g / 100) * 4 * 100
             / SUM(ra.quantidade_g * al.energia_kcal / 100), 1)      AS pct_carboidrato,
       ROUND(SUM(ra.quantidade_g * al.lipidio_g     / 100) * 9 * 100
             / SUM(ra.quantidade_g * al.energia_kcal / 100), 1)      AS pct_lipidio,
       ROUND((SUM(ra.quantidade_g * al.energia_kcal / 100) - pa.meta_kcal)
             * 100 / pa.meta_kcal, 1)                                AS desvio_meta_pct,
       CASE
           WHEN ABS(SUM(ra.quantidade_g * al.energia_kcal / 100) - pa.meta_kcal)
                <= pa.meta_kcal * 0.05 THEN 'Adequado (até 5%)'
           WHEN ABS(SUM(ra.quantidade_g * al.energia_kcal / 100) - pa.meta_kcal)
                <= pa.meta_kcal * 0.10 THEN 'Revisar (5% a 10%)'
           ELSE 'Fora da meta (acima de 10%)'
       END                                                           AS situacao_meta
FROM planos_alimentares pa
JOIN consultas c            ON c.id = pa.consulta_id
JOIN pacientes p            ON p.id = c.paciente_id
JOIN nutricionistas n       ON n.id = c.nutricionista_id
JOIN refeicoes r            ON r.plano_alimentar_id = pa.id
JOIN refeicoes_alimentos ra ON ra.refeicao_id = r.id
JOIN alimentos al           ON al.id = ra.alimento_id
WHERE pa.ativo = 1
  AND p.ativo = 1
GROUP BY pa.id, p.nome_completo, n.nome_completo, pa.objetivo, pa.meta_kcal
HAVING COUNT(DISTINCT r.id) >= 3;   -- só planos com estrutura mínima de 3 refeições

-- Exemplo de uso da view
SELECT plano_id, paciente, meta_kcal, kcal_prescritas, pct_proteina,
       pct_carboidrato, pct_lipidio, desvio_meta_pct, situacao_meta
FROM vw_composicao_planos_ativos
ORDER BY ABS(desvio_meta_pct) DESC;

-- 6.2 vw_pacientes_recepcao  (VIEW de segurança)
-- A recepção precisa agendar, mas não precisa ver dados clínicos nem o CPF
-- completo. Esta view expõe só o necessário e mascara o CPF (minimização — LGPD).
CREATE OR REPLACE VIEW vw_pacientes_recepcao AS
SELECT p.id,
       p.nome_completo,
       CONCAT('***.', SUBSTRING(p.cpf, 4, 3), '.', SUBSTRING(p.cpf, 7, 3), '-**') AS cpf_mascarado,
       p.telefone,
       p.email,
       (SELECT MAX(c.data_hora) FROM consultas c
         WHERE c.paciente_id = p.id AND c.status = 'realizada')                  AS ultima_consulta,
       (SELECT MIN(c.data_hora) FROM consultas c
         WHERE c.paciente_id = p.id AND c.status = 'agendada')                   AS proxima_consulta
FROM pacientes p
WHERE p.ativo = 1;

SELECT * FROM vw_pacientes_recepcao ORDER BY nome_completo;


-- =============================================
-- 7. CONTROLE DE ACESSO (PRINCÍPIO DO MENOR PRIVILÉGIO)
-- =============================================
-- Cada perfil do sistema recebe só as permissões de que precisa.
-- Requer um usuário com privilégio de CREATE ROLE / CREATE USER.
-- As senhas abaixo são placeholders: em produção viriam de um cofre de
-- segredos (variáveis de ambiente / secret manager), nunca do script versionado.

CREATE ROLE IF NOT EXISTS 'nutricore_recepcao', 'nutricore_nutricionista', 'nutricore_auditor';

-- Recepção: agenda e financeiro; cadastro só pela view mascarada.
GRANT SELECT ON nutricore_db.vw_pacientes_recepcao TO 'nutricore_recepcao';
GRANT SELECT, INSERT, UPDATE ON nutricore_db.consultas  TO 'nutricore_recepcao';
GRANT SELECT, INSERT, UPDATE ON nutricore_db.pagamentos TO 'nutricore_recepcao';

-- Nutricionista: prontuário clínico completo, sem acesso a usuários/senhas.
GRANT SELECT, INSERT, UPDATE ON nutricore_db.pacientes                  TO 'nutricore_nutricionista';
GRANT SELECT, INSERT, UPDATE ON nutricore_db.pacientes_patologias       TO 'nutricore_nutricionista';
GRANT SELECT, INSERT, UPDATE ON nutricore_db.anamneses                  TO 'nutricore_nutricionista';
GRANT SELECT, INSERT, UPDATE ON nutricore_db.avaliacoes_antropometricas TO 'nutricore_nutricionista';
GRANT SELECT, INSERT, UPDATE, DELETE ON nutricore_db.planos_alimentares  TO 'nutricore_nutricionista';
GRANT SELECT, INSERT, UPDATE, DELETE ON nutricore_db.refeicoes           TO 'nutricore_nutricionista';
GRANT SELECT, INSERT, UPDATE, DELETE ON nutricore_db.refeicoes_alimentos TO 'nutricore_nutricionista';
GRANT SELECT ON nutricore_db.consultas                  TO 'nutricore_nutricionista';
GRANT SELECT ON nutricore_db.alimentos                  TO 'nutricore_nutricionista';
GRANT SELECT ON nutricore_db.patologias                 TO 'nutricore_nutricionista';
GRANT SELECT ON nutricore_db.vw_composicao_planos_ativos TO 'nutricore_nutricionista';

-- Auditor (encarregado de dados/DPO): somente leitura do log.
GRANT SELECT ON nutricore_db.logs_auditoria TO 'nutricore_auditor';

-- Exemplo de conta de aplicação vinculada a um papel.
CREATE USER IF NOT EXISTS 'app_recepcao'@'localhost' IDENTIFIED BY 'TroqueEstaSenha#2026';
GRANT 'nutricore_recepcao' TO 'app_recepcao'@'localhost';
SET DEFAULT ROLE 'nutricore_recepcao' TO 'app_recepcao'@'localhost';

-- Fim do script.
