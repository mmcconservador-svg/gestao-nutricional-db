# 🥗 NutriCore — Sistema de Gestão de Dados Nutricionais

## Descrição
O **NutriCore** é o banco de dados relacional de uma clínica de nutrição. Ele organiza todo o ciclo de atendimento nutricional: cadastro do paciente (com consentimento LGPD), agenda de consultas, **anamnese**, **avaliação antropométrica** (com IMC e relação cintura/quadril calculados pelo próprio banco), histórico de **patologias** (CID-10), **planos alimentares** montados refeição por refeição a partir de uma base de composição de alimentos, e o financeiro dos atendimentos.

O objetivo é tirar a clínica das planilhas soltas e dar ao nutricionista dados confiáveis para a conduta: quanto o paciente evoluiu, se o plano bate com a meta calórica, como estão distribuídos os macronutrientes e se algum alimento prescrito entra em conflito com uma restrição clínica (glúten, lactose).

### Objetivos do projeto
- Centralizar o histórico clínico e a evolução física dos pacientes.
- Garantir a integridade referencial entre consultas, avaliações e planos alimentares prescritos.
- Servir de base sólida para futuras integrações com sistemas web/mobile ou painéis de BI.

## Autores
- Madson F. Souza
- Philipe Emanuel de Souza Meireles
- Mateus Ferreira

## Tecnologias Utilizadas
- MySQL 8.0 (script testado no MySQL 8.0.46; requer 8.0.16+ para que as constraints `CHECK` sejam aplicadas)
- MySQL Workbench (modelo `.mwb`)
- Graphviz (exportação da imagem do diagrama)

## Estrutura do repositório
```
gestao-nutricional-db/
├── README.md
├── diagrama/
│   ├── diagrama-er.png   # imagem do diagrama ER
│   ├── diagrama-er.pdf   # mesma imagem em PDF (vetorial, para impressão)
│   ├── diagrama-er-animado.html  # diagrama em linha do tempo, passo a passo (abrir no navegador)
│   └── diagrama-er.mwb   # modelo do MySQL Workbench
└── database/
    └── schema.sql        # DDL + DML + consultas + views + controle de acesso
```

## Como executar
```bash
git clone https://github.com/mmcconservador-svg/gestao-nutricional-db.git
cd gestao-nutricional-db
mysql -u root -p < database/schema.sql
```
Ou, no MySQL Workbench: **File → Open SQL Script** → `schema.sql` → executar tudo (⚡).
O script começa com `DROP DATABASE IF EXISTS nutricore_db`, então pode ser executado várias vezes do zero.
A seção 7 (papéis e usuários) precisa de um usuário com privilégio `CREATE ROLE`/`CREATE USER`, como o `root`.

Para abrir o diagrama no Workbench: **File → Open Model** → `diagrama/diagrama-er.mwb`.
Para gerar o modelo de novo a partir do banco: **Database → Reverse Engineer** e selecionar o schema `nutricore_db`.

## Modelo de Dados

![Diagrama ER](diagrama/diagrama-er.png)

Versão animada: abra `diagrama/diagrama-er-animado.html` no navegador. O diagrama é montado em 7 passos (acesso, cadastro, consultas, atendimento, nutrição, auditoria e visão completa). Use ◀ ▶ ou as setas do teclado; clique numa tabela para destacar os relacionamentos dela.

### Entidades Principais
- **usuarios**: contas de acesso ao sistema (administrador, nutricionista, recepção). Guarda só o **hash** da senha.
- **nutricionistas**: profissionais da clínica, identificados pelo CRN, com especialidade e valores de consulta e retorno.
- **pacientes**: dados cadastrais, sexo biológico (usado nos pontos de corte nutricionais), consentimento LGPD e exclusão lógica (`ativo`).
- **patologias**: catálogo de condições clínicas com CID-10, recomendação nutricional e tipo de restrição alimentar (glúten/lactose).
- **pacientes_patologias**: *tabela associativa* que liga pacientes às patologias, com data do diagnóstico.
- **consultas**: agenda e histórico de atendimentos (primeira consulta/retorno, presencial/online, status).
- **anamneses**: entrevista nutricional (objetivo, atividade física, sono, hidratação, função intestinal, álcool, tabagismo, alergias, medicamentos, preferências).
- **avaliacoes_antropometricas**: peso, altura, circunferências e % de gordura; **IMC** e **RCQ** são colunas geradas.
- **alimentos**: composição por 100 g (energia, proteína, carboidrato, lipídio, fibra) com valores aproximados da TACO, mais os marcadores `contem_gluten` e `contem_lactose`.
- **planos_alimentares**: prescrição dietética com objetivo, meta calórica, vigência e orientações.
- **refeicoes**: refeições de cada plano (café da manhã, lanches, almoço, jantar, ceia) e horários.
- **refeicoes_alimentos**: *tabela associativa* com os alimentos de cada refeição, a quantidade em gramas e a medida caseira.
- **pagamentos**: pagamentos das consultas (forma, status, data), incluindo estornos.
- **logs_auditoria**: trilha de alterações em dados de pacientes, preenchida automaticamente por *trigger*.

### Relacionamentos
- **usuarios → nutricionistas**: 1:1. Cada nutricionista tem exatamente uma conta (FK `usuario_id` com `UNIQUE`).
- **pacientes → consultas**: 1:N. Um paciente tem várias consultas; cada consulta é de um paciente.
- **nutricionistas → consultas**: 1:N. Um nutricionista atende várias consultas; `UNIQUE (nutricionista_id, data_hora)` impede marcar dois pacientes no mesmo horário.
- **pacientes ↔ patologias**: N:M, resolvido pela tabela associativa **pacientes_patologias** (PK composta).
- **consultas → anamneses**: 1:1. No máximo uma anamnese por consulta (feita, em geral, na primeira consulta).
- **consultas → avaliacoes_antropometricas**: 1:1. No máximo uma avaliação por consulta.
- **consultas → planos_alimentares**: 1:N. O plano nasce de uma consulta; paciente e nutricionista vêm dela.
- **consultas → pagamentos**: 1:N. Permite registrar um estorno e um novo pagamento para o mesmo atendimento.
- **planos_alimentares → refeicoes**: 1:N. Um plano tem várias refeições, uma de cada tipo.
- **refeicoes ↔ alimentos**: N:M, resolvido pela tabela associativa **refeicoes_alimentos**, que guarda o atributo do relacionamento (porção em gramas e medida caseira).

## Conteúdo do `schema.sql`
| Seção | Conteúdo |
|---|---|
| 1 | Cabeçalho do projeto e convenções |
| 2 | `CREATE DATABASE` / `USE` (utf8mb4) |
| 3 | DDL: 14 tabelas com PK, FK (`ON DELETE`/`ON UPDATE` definidos caso a caso), `NOT NULL`, `UNIQUE`, `CHECK`, `DEFAULT`, colunas geradas, 8 índices secundários e 1 trigger |
| 4 | DML: dados realistas e fictícios, com no mínimo 5 registros por tabela (149 itens em planos alimentares) |
| 5 | 8 consultas `SELECT` |
| 6 | 2 views |
| 7 | Controle de acesso por papéis (`CREATE ROLE`/`GRANT`) |

### Consultas (seção 5)
| # | Pergunta de negócio | Recursos SQL |
|---|---|---|
| C1 | Quais são os próximos atendimentos? | JOIN de 3 tabelas, WHERE, ORDER BY, TIMESTAMPDIFF |
| C2 | Quanto cada nutricionista faturou? | JOIN, COUNT/SUM/AVG, GROUP BY, HAVING |
| C3 | Quanto cada paciente evoluiu entre a primeira e a última avaliação? | Subconsulta agregada, HAVING, auto-JOIN |
| C4 | Quais patologias são mais frequentes na carteira? | LEFT JOIN, COUNT, subconsulta escalar |
| C5 | Quais alimentos aparecem mais nos planos ativos? | JOIN de 4 tabelas, COUNT(DISTINCT), SUM, AVG, HAVING |
| C6 | Qual a taxa de comparecimento de cada profissional? | Agregação condicional (SUM + CASE) |
| C7 | Algum plano tem alimento proibido para a restrição do paciente? | JOIN de 8 tabelas, CASE, deve retornar **0 conflitos** |
| C8 | Qual o risco cardiometabólico atual (IMC e cintura, critérios da OMS)? | CASE, subconsulta correlacionada |

### Views (seção 6)
- **`vw_composicao_planos_ativos`** (view principal): para cada plano ativo, soma energia e macronutrientes de todas as refeições, calcula a distribuição percentual de proteína, carboidrato e lipídio (4/4/9 kcal/g), o desvio em relação à meta calórica e classifica o plano como *Adequado*, *Revisar* ou *Fora da meta*. Usa JOIN de 7 tabelas, SUM, COUNT(DISTINCT), CASE, WHERE, GROUP BY e HAVING.
- **`vw_pacientes_recepcao`** (view de segurança): mostra à recepção só o que ela precisa para agendar, com o **CPF mascarado** (`***.182.765-**`) e sem nenhum dado clínico.

## Decisões de Design

**Normalização (3FN).** Cada fato fica em um só lugar. O plano alimentar não repete paciente nem nutricionista, que são obtidos pela consulta. Os valores nutricionais ficam em `alimentos` e são calculados na view, então corrigir a composição de um alimento corrige todos os planos. Anamnese e antropometria são tabelas 1:1 separadas para não encher `consultas` de colunas vazias nos retornos.

**Tabelas associativas.** Os dois N:M do domínio (paciente × patologia e refeição × alimento) viraram tabelas com PK composta, o que impede duplicidade. A associação também guarda os atributos que pertencem ao relacionamento: data do diagnóstico e porção prescrita.

**Colunas geradas.** `imc` e `relacao_cintura_quadril` são `GENERATED ALWAYS ... STORED`. O banco calcula o valor e recusa qualquer tentativa de gravá-lo à mão, então ele nunca fica inconsistente com o peso e a altura.

**Integridade referencial pensada caso a caso.**
- `RESTRICT` onde apagar algo destruiria prontuário: paciente com consultas, alimento já prescrito, consulta com pagamento.
- `CASCADE` onde o filho não existe sem o pai: refeições de um plano, itens de uma refeição, anamnese de uma consulta.

**Índices.** Além das PKs e UNIQUEs, há índices nos campos mais consultados: nome do paciente (busca na recepção), `data_hora` e `(paciente_id, data_hora)` em consultas (agenda e histórico), status de consultas e pagamentos, grupo de alimentos, planos ativos e `(tabela, registro)` no log.

**Validações com CHECK.** Faixas fisiológicas (peso de 2 a 400 kg, altura de 40 a 250 cm, % de gordura de 2 a 70), energia de no máximo 900 kcal/100 g (limite físico da gordura), soma dos macronutrientes ≤ 100 g, domínios fechados para status/tipo/modalidade, formato do CPF e da UF por `REGEXP`, e regras entre colunas: pagamento quitado exige data, consentimento LGPD exige data, `data_fim > data_inicio`.

**Nomenclatura.** Tabelas no plural e em minúsculas, tudo em `snake_case`, PK `id`, FK `<entidade>_id` e constraints nomeadas com prefixo (`pk_`, `fk_`, `uq_`, `ck_`, `idx_`), para que as mensagens de erro digam exatamente qual regra foi violada.

## Segurança e Boas Práticas
- **Senhas com hash.** Nenhuma senha fica em texto puro: a demonstração grava `SHA2(senha, 256)`. O script documenta que, em produção, o hash seria gerado na aplicação com **bcrypt/Argon2** (com salt), e que a coluna passaria a `VARCHAR(255)`.
- **LGPD aplicada ao modelo.** Dados de saúde são dados pessoais sensíveis (art. 11 da Lei 13.709/2018). Por isso o modelo tem:
  - consentimento obrigatório e datado;
  - exclusão lógica para preservar o prontuário;
  - minimização de dados na view da recepção (CPF mascarado, sem dados clínicos);
  - log de auditoria que não grava CPF.
- **Auditoria automática.** O trigger `trg_pacientes_auditoria_update` grava em JSON o "antes" e o "depois" de cada alteração cadastral, com o usuário do banco. O registro acontece mesmo quando alguém altera os dados direto no SGBD, sem passar pela aplicação.
- **Menor privilégio.** Papéis `nutricore_recepcao`, `nutricore_nutricionista` e `nutricore_auditor`, cada um com só as permissões necessárias. A recepção, por exemplo, não lê a tabela `pacientes`, só a view mascarada.
- **Segurança clínica.** A consulta C7 cruza as restrições do paciente com os marcadores `contem_gluten`/`contem_lactose` dos alimentos do plano ativo. Com isso o banco aponta um plano que poria um celíaco ou um intolerante à lactose em risco.

## Observações
Todos os dados de exemplo (nomes, CPFs, CRNs, telefones e e-mails) são fictícios. Os valores nutricionais são aproximações da Tabela Brasileira de Composição de Alimentos (TACO/NEPA-UNICAMP), usados apenas para fins acadêmicos.
