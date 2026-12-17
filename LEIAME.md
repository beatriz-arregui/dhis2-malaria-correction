# Pipeline de Incidência de Malária — Moçambique (2017–2025)

> Um método de código aberto que remove os registos inconsistentes dos
> relatórios de rotina de malária do DHIS2, ajusta os casos não testados pela
> positividade, interpola as lacunas curtas de notificação e reconstrói as
> interrupções prolongadas a partir da tendência e da sazonalidade do distrito.
>
> *Desenvolvido em estreita colaboração com o Programa Nacional de Controlo da
> Malária de Moçambique (PNCM).*
>
> Para instruções passo a passo, veja o **GUIA_PNCM.docx** (Word).
> Documentação técnica completa em inglês: **[README.md](README.md)**.

---

## O que faz

Este repositório contém o código que calcula a incidência mensal e anual de
malária em Moçambique, de Janeiro de 2017 a Dezembro de 2025, a partir dos
dados de rotina do DHIS2 (SIS-MA). Acompanha o artigo *Routine malaria
surveillance in Mozambique, 2017–2025: data quality and its effect on incidence
estimates* (Arregui-Gallego et al.). Os números das figuras, das tabelas e da
Informação Suplementar no código e nos nomes dos ficheiros são os do artigo.

Os dados de rotina são sempre incompletos: a notificação interrompe-se por
causa de conflitos, deslocações de população, ciclones, falhas de
infra-estrutura ou simples atrasos administrativos. Nesses casos, os casos
notificados subestimam a carga real da doença. O pipeline mede essa
subestimação etapa por etapa, reconstrói o que é possível reconstruir e, tão
importante quanto isso, mostra onde e quando os dados de rotina precisaram de
correcção.

As correcções são feitas em três etapas sucessivas:

| Etapa | Nome | O que corrige |
|---|---|---|
| **N1** | Ajuste pela positividade | Diferenças na cobertura de testagem entre unidades sanitárias: os casos clínicos não testados são contados segundo a positividade da própria US |
| **N2** | Interpolação de lacunas curtas | Meses isolados (menos de 4 seguidos) com zero casos, ou sem testes (TE = 0), que não são plausíveis segundo um teste binomial negativo |
| **N3** | Imputação de lacunas estruturais | Períodos de 4 ou mais meses seguidos sem notificação |

A reconstrução é deliberadamente conservadora: quando não há informação
suficiente para reconstruir uma lacuna, o pipeline deixa-a vazia em vez de
inventar valores.

O repositório contém o código que reproduz o artigo.

---

## Início rápido

0. **Só depois de uma nova descarga do DHIS2:** abra `00a_merge_dhis2_exports.R`,
   indique as pastas e carregue em *Source*. Grava `df_combinado.xlsx`, o
   ficheiro que o 00 lê em `ruta_incidencia_historica`.
1. **Instalar os pacotes** (uma vez por computador): abra `install_packages.R`
   no RStudio e carregue em *Source*.
2. **Pôr todos os scripts e o `functions.R` na mesma pasta.** Todos os
   scripts lêem o `functions.R` com `source("functions.R")`.
3. **Editar os caminhos** no bloco `config`, no início de cada script
   (`ruta_salida` é a mesma pasta em todos):

   | Script | Caminhos a indicar |
   |---|---|
   | 00 | `ruta_salida` e os ficheiros de dados (DHIS2, base do PNCM, populações, GPS, shapefile dos distritos) |
   | 01 | `ruta_salida`, `ruta_00b` (onde está o `00b_voronoi_populations.Rmd`), `ruta_boundary`, `ruta_worldpop` |
   | 02, 03, 03c | `ruta_salida` |
   | 03b | `ruta_salida` e `ruta_ciclones_hdx` (ficheiro dos ciclones do INGD/OCHA; por defeito em `ruta_salida`) |
   | 04 | `ruta_salida`, `ruta_shapefile` |

4. **Correr tudo**: abra `correr_todo.R` e carregue em *Source*. Corre os
   passos indicados em `PASSOS`, no início do ficheiro, por esta ordem: 00, 01
   (que corre o 00b sozinho), 02, 03, 03b, 03c e 04. Pára
   com uma mensagem clara se algum passo falhar e grava o relatório HTML de
   cada passo na pasta `informes/`, ao lado dos scripts. Cada passo corre num
   ambiente próprio; o registo da execução, com as mensagens de erro, fica
   em `informes/registro_<data>.txt`. Para recomeçar a
   partir de um passo, mude a linha `PASSOS` no início do ficheiro.

   Também se podem correr os scripts à mão, pela mesma ordem (*Run All* ou
   *Knit* em cada um): cada script lê o que precisa dos ficheiros que os
   anteriores gravaram em `ruta_salida`.

A primeira execução é a mais demorada: só as populações Voronoi (01, através
do 00b) levam 10 a 20 minutos. Nas execuções seguintes esse resultado é
reutilizado enquanto os dados de entrada não mudarem.

---

## Estrutura do repositório

```
.
├── 00a_merge_dhis2_exports.R         Junta as exportações do DHIS2 em df_combinado.xlsx (só após nova descarga)
├── correr_todo.R                     Corre todos os scripts por ordem (relatórios em informes/)
├── install_packages.R                Instala os pacotes de R que faltam (uma vez)
├── functions.R                       Todas as funções partilhadas: período de estudo
│                                     (secção 2), N1/N2, populações, mapas e, na
│                                     secção 10, o algoritmo N3
├── 00_prepare_databases.Rmd          Limpeza e padronização dos dados brutos
├── 00b_voronoi_populations.Rmd       Populações Voronoi (corrido pelo 01)
├── 01_incidence_pipeline.Rmd         N1 + N2, populações (oficial + Voronoi), tabelas de incidência
├── 02_qc_validation.Rmd              Contagem de US e validação cruzada do N2
├── 03_structural_gap_imputation.Rmd  Imputação das lacunas estruturais (N3)
├── 03b_postimputation_qc.Rmd         Totais nacionais, intervalos da validação e testes das disrupções
├── 03c_robustness_checks.Rmd         N3 contra interpolação linear; peso das populações Voronoi
├── 04_paper_figures_and_tables.Rmd   Todas as figuras e tabelas do artigo
├── README.md                         Documentação técnica (inglês)
├── LEIAME.md                         Este ficheiro
└── GUIA_PNCM.docx                    Guia passo a passo (português, Word)
```

Os passos 00 a 03c **calculam** e gravam os resultados em ficheiros `.xlsx` e
`.rds`; o 04 apenas **lê** esses ficheiros e desenha as figuras.
Por isso, refazer uma figura não obriga a correr o
pipeline outra vez.

---

## Ordem de execução

```
00  preparar os dados
 |
01  N1 + N2 + populações (corre o 00b para as populações Voronoi)
 |
 +---> 02  contagens e validação cruzada do N2
 |
03  N3 (lacunas estruturais)
 |
 +---> 03b totais nacionais e testes das disrupções
 +---> 03c análises de sensibilidade
 |
04  figuras e tabelas do artigo
```

Os scripts podem correr-se um a seguir ao outro na mesma sessão do R.
Além disso, cada um lê o que precisa dos ficheiros gravados pelos
passos anteriores, por isso dá o mesmo resultado se for corrido sozinho com o
botão *Knit*.

---

## O que produz cada passo

| Passo | Resultado principal (em `ruta_salida`) |
|---|---|
| **00** | `df_final_actualizada.xlsx` (casos notificados por US e mês, com os nomes harmonizados), `df_poblaciones_clean.xlsx`, `df_poblaciones_district_clean.xlsx`, `GPS_data.xlsx` e as verificações das populações e do GPS |
| **01** | `01_pipeline/`: casos limpos, N1 e N2, e incidência por 1.000 habitantes, mensal e anual, por US, distrito e província |
| **02** | `02_qc/tables/`: retenção de US, classificação dos meses-US, tendências por província (Figura Suplementar 2), validação cruzada do N2 (Tabela 1, linhas N2, com intervalos de confiança) e validação das populações Voronoi contra os números oficiais do registo (sem os anos projectados) |
| **03** | `03_imputation/tables/`: incidência N3 (a estimativa final), mensal e anual, por US, distrito e província; cobertura da imputação por província (Tabela Suplementar 1); meses em lacuna estrutural identificados, reconstruídos e por preencher, com o motivo, por ano e província (`Table_N3_NotReconstructed_Reasons.xlsx`) |
| **03b** | Totais nacionais por etapa, Tabela 1 (linhas N3, com intervalos de confiança), testes das disrupções candidatas: conflito (controlo positivo), ciclones, crise pós-eleitoral, campanhas, COVID-19 e greves (Tabela Suplementar 4) |
| **03c** | N3 contra interpolação linear e métodos simples (Tabela Suplementar 5) e peso das populações Voronoi por distrito (números citados no texto) |
| **04** | `04_paper/`: todas as figuras (1–4 e suplementares 1–6) e tabelas (1 e suplementares 1–7; a Tabela Suplementar 8 é escrita à mão) do artigo, com a numeração do artigo no nome do ficheiro, e as tabelas dos números citados no texto (`Numbers_*.xlsx`); rastreio de valores anómalos com a lista de verificação para os distritos (`04_paper/anomaly_screening/`); índice `Paper_items_index.xlsx`, com as versões do R e dos pacotes na folha `software` |

**Qual é a estimativa final?** A incidência **N3**, nos ficheiros
`03_imputation/tables/df_incidencia_n3_*.xlsx`. O guia (GUIA_PNCM.docx)
explica cada coluna.

---

## Período de estudo

O período de estudo é **Janeiro de 2017 a Dezembro de 2025**. A extracção do
DHIS2 foi feita em Fevereiro de 2026 e inclui meses posteriores ao período de
estudo.

Todas as tabelas e figuras param em `MAX_ANO`, definido no início do
`functions.R` (secção 2, "STUDY PERIOD") juntamente com `ANO_INICIO` e
`ANO_FIN_DATOS`. Um ano incompleto tem um
denominador pequeno e dá percentagens de mudança enormes que não são
comparáveis com os anos completos. Por isso, nenhum ano incompleto deve entrar
numa tabela ou figura.

Alguns nomes de ficheiros têm "2017-2025" (por exemplo
`df_incidencia_distrito_2017-2025.xlsx`). São nomes fixos que os passos
seguintes procuram; o conteúdo segue sempre o período definido no
`functions.R`.

---

## Actualizar com uma nova extracção do DHIS2

1. Guarde os ficheiros novos e indique os caminhos no bloco `config` do 00.
2. Actualize o período no início do `functions.R` (secção 2, "STUDY PERIOD"):
   `ANO_FIN_DATOS`, `MAX_ANO` e, se a base nova começar noutro mês,
   `INICIO_BASE_NUEVA`.
3. Confirme que existe um raster WorldPop para cada ano até `ANO_FIN_DATOS`
   (`moz_pop_<ano>_CN_100m_R2025A_v1.tif`).
4. Corra os scripts por ordem (00 a 04). As populações Voronoi são
   recalculadas automaticamente porque os dados mudaram.
5. Reveja as listas que precisam de olhos humanos (ver o guia, secção
   "Verificações depois de cada execução").

---

## Decisões metodológicas

| Decisão | Porquê |
|---|---|
| **Valor esperado do teste de zeros só com meses de validade conhecida**: λ é a média do N1 dos meses vizinhos (±3), sem lacunas estruturais, meses fora de funcionamento, outros zeros em avaliação nem meses com TE = 0 | λ é o nível contra o qual se julga um zero, por isso mede-se só com meses cujo valor não está em causa; de outro modo, uma série de dois ou três zeros baixaria o seu próprio λ e seria julgada com mais indulgência do que um zero isolado |
| **Sem limite ao rácio distrital** | Um limite automático altera valores sem que ninguém veja |
| **Comparador distrital fraco**: com menos de 3 US a notificar no distrito (no ano de referência, no ano da lacuna ou em algum mês desse ano), não se imputa | Com uma ou duas US, a "tendência do distrito" é só o ruído dessas US; e um distrito que deixou de notificar costuma ter perdido a sua população |
| **Silêncio de todo o distrito fica vazio**: um mês em que nenhuma US do distrito em funcionamento notificou não é reconstruído (por grupo de idade), e a lacuna inteira que o contém fica vazia | O que cala todo um distrito costuma ser o mesmo que desloca a população; quem adoece é tratado, e registado, noutras US. Imputar esses meses contaria os mesmos casos duas vezes. Imputá-los não acrescenta casos, nem pode: um mês em que todo o distrito está em silêncio deixa esse ano sem nenhuma US a notificar nos doze meses, logo sem padrão sazonal do distrito, e a lacuna fica vazia por essa regra. A regra mantém-se explícita para que o motivo registado nesses meses seja o silêncio |
| **Lacuna inteira ou nada**: uma lacuna interna só é reconstruída se todos os seus meses puderem ser reconstruídos | Uma lacuna demasiado longa indica que a US deixou mesmo de funcionar e que a população procurou outra US; reconstruí-la contaria os mesmos casos duas vezes |
| **Procura do ano de referência nos dois sentidos** | US que fecharam cedo e reabriram tarde só têm anos de referência depois da lacuna |
| **Nível anual ponderado pela sazonalidade** | A média simples de um ano incompleto depende de quais meses estão presentes |
| **Sazonalidade do distrito no próprio ano da lacuna**, e não um perfil típico; a US precisa de pelo menos 24 meses válidos | Usar o padrão desse ano segue estações tardias ou fortes e os meses depois de um ciclone. O padrão calcula-se só com as US do distrito activas nos doze meses do ano da lacuna, para que cada mês seja a média das mesmas US |
| **Rácio distrital calculado com as mesmas US nos dois anos**: a própria US fica de fora e só entram as US que notificaram pelo menos 3 meses no ano de referência e no ano da lacuna | Com os meses da própria US no comparador, uma US grande está na média do distrito do ano de referência mas não na do ano da lacuna, e o distrito parece ter descido; o mesmo acontece com US que abrem ou fecham entre os dois anos. A validação cruzada faz o mesmo, por isso produção e validação ficam iguais |
| **Populações das US projectadas com o crescimento do distrito segundo o INE** (`POP_FILL_METHOD <- "district_growth"` no 00) | O ficheiro de populações das US cobre 2017-2024, com menos de quatro anos para um quarto das US. Copiar o ano oficial mais próximo deixaria a população plana nos anos em falta, enquanto as projecções do INE crescem cerca de 22% no período; com o crescimento do distrito, a soma das US acompanha o INE e o desvio dos Voronoi fica estável de ano para ano. |
| **O N3 aprende com a série N2**, e o comparador do distrito calcula-se separadamente para cada grupo de idade | Um zero curto que o N2 já classificou como falta de notificação não deve entrar no perfil nem no nível como se fosse um zero real; as lacunas detectam-se por grupo de idade, por isso o comparador também |

A regra do comparador distrital fraco avalia-se **por ano** (a tendência do
distrito é fiável?); a regra do silêncio de todo o distrito avalia-se **por
mês** (este mês deve ser reconstruído?). `Table_N3_DistrictSilence.xlsx` (passo
03) lista esses meses.

---

## Validação

O método é validado escondendo dados reais e medindo o que o método
reconstrói, em dois níveis: o N1+N2 com lacunas simuladas de 1 a 3 meses
(Tabela 1, linhas N2) e o N3 com lacunas simuladas de 4 e 6 meses (Tabela 1,
linhas N3). Nas duas validações, as lacunas simuladas só se colocam em meses cujo
valor notificado não foi alterado pelo pipeline (nem lacuna estrutural, nem
zero interpolado pelo N2), por isso o valor escondido é sempre um dado
observado. Na validação do N3, a tendência do distrito é calculada com todas
as outras US do distrito, tal como na produção. Cada US validada recebe dez
lacunas simuladas de cada duração, em posições diferentes, e as métricas
calculam-se com todas, porque o sítio onde cai a lacuna muda as métricas; a
variação entre posições está em `Table_N3_CV_ByPlacement.xlsx`. Os intervalos
de confiança das duas validações vêm do mesmo bootstrap (`boot_cluster_ci()`
em `functions.R`): 2.000 réplicas que reamostram US inteiras, cada uma com
todas as suas lacunas, dentro de cada província, tal como as amostras foram
sorteadas.

---

## Testes de disrupções (03b)

O 03b testa se o conflito em Cabo Delgado (controlo positivo), os ciclones, a
crise pós-eleitoral de 2024–25, as campanhas de malária, o início da COVID-19
e as greves de 2023 e 2024 aumentaram as lacunas de notificação. Para cada
distrito mede-se a mudança, em relação aos mesmos meses de anos anteriores, da
percentagem de meses-US em lacunas estruturais e da percentagem corrigida por
interpolação; os distritos afectados comparam-se com os não afectados das
mesmas províncias, com 2.000 reatribuições aleatórias. Os distritos dos
ciclones vêm dos registos do INGD compilados pela OCHA (`ruta_ciclones_hdx`);
as campanhas do inventário do PNCM testam-se juntas; a COVID-19, as greves e
a crise pós-eleitoral, que afectaram todo o país, comparam-se com as outras
janelas da série. Os sete
distritos centrais do conflito ficam fora de todos os testes excepto o do
conflito. Como controlo negativo, os testes dos ciclones e das campanhas repetem-se com as janelas um ano
antes.

---

## Requisitos

- R 4.2.0 ou mais recente e RStudio.
- Os pacotes listados em `install_packages.R`.
- Os dados de entrada (não incluídos neste repositório): exportação do DHIS2,
  base nova do PNCM, populações por US e por distrito, coordenadas GPS,
  shapefiles administrativos (ADM2 e ADM0) e rasters WorldPop.

> Os dados agregados e anonimizados estão disponíveis no Programa Nacional de
> Controlo da Malária, mediante pedido, para investigadores que cumpram os
> critérios de acesso a dados confidenciais (ver a declaração de
> disponibilidade de dados do artigo). Os dados por unidade sanitária não são
> públicos.

---

## Uso dos dados e contacto

Os dados derivados dos sistemas de vigilância do PNCM estão sujeitos ao acordo
de partilha de dados com o Programa Nacional de Controlo da Malária de
Moçambique.

Dúvidas sobre o pipeline: beatriz.arregui@isglobal.org.
Acesso aos dados: Programa Nacional de Controlo da Malária de Moçambique.
