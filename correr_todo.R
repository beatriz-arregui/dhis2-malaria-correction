# =============================================================================
# correr_todo.R -- CORRER O PIPELINE COMPLETO / RUN THE WHOLE PIPELINE
# =============================================================================
#
# PT: Corre os scripts por ordem (00, 01 [que corre o 00b], 02, 03, 03b, 03c
#     e 04), um a seguir ao outro, como se carregasse em "Knit" em cada um.
#     Antes da primeira vez:
#       1. Corra install_packages.R (uma vez por computador).
#       2. Edite os caminhos do bloco `config` no início de cada script
#          (ruta_salida igual em todos). Este ficheiro não tem caminhos.
#     Depois: abra este ficheiro no RStudio e carregue em "Source"
#     (Ctrl+Shift+S). Os relatórios HTML de cada passo ficam na pasta
#     informes/, ao lado dos scripts.
#
# EN: Runs the scripts in order (00, 01 [which runs 00b], 02, 03, 03b, 03c
#     and 04), one after the other, as if pressing "Knit" in each.
#     Before the first run:
#       1. Run install_packages.R (once per computer).
#       2. Edit the paths in the `config` chunk at the top of each script
#          (same ruta_salida in all of them). This file has no paths.
#     Then open this file in RStudio and press "Source" (Ctrl+Shift+S). The
#     HTML report of every step goes to the informes/ folder next to the
#     scripts.
# =============================================================================

# -----------------------------------------------------------------------------
# PT: Que passos correr (todos, por defeito). Para recomeçar a partir de um
#     passo que falhou, apague os anteriores; por ex.
#     PASSOS <- c("03", "03b", "03c", "04").
#     O 04 produz todas as figuras e tabelas do artigo (incluindo o rastreio
#     de valores anómalos) e só lê ficheiros: PASSOS <- c("04").
#     O 05 é OPCIONAL: um relatório interno de qualidade dos dados para o PNCM,
#     que não faz parte do artigo nem está neste repositório. Se o ficheiro
#     05_relatorio_pncm.Rmd não estiver na pasta, o passo é saltado; não falta
#     nada para reproduzir o artigo.
# EN: Which steps to run (all of them by default). To restart from a step that
#     failed, delete the ones before it; e.g.
#     PASSOS <- c("03", "03b", "03c", "04").
#     04 produces every manuscript figure and table (including the screening
#     of anomalous values) and only reads files: PASSOS <- c("04").
#     05 is OPTIONAL: an internal data-quality report for the PNCM, which is not
#     part of the manuscript and is not in this repository. If the file
#     05_relatorio_pncm.Rmd is not in the folder, the step is skipped; nothing
#     is missing to reproduce the manuscript.
# -----------------------------------------------------------------------------
PASSOS <- c("00", "01", "02", "03", "03b", "03c", "04", "05")

# ---- Nada abaixo precisa de ser editado / Nothing below needs editing --------

SCRIPTS <- c(
  "00"  = "00_prepare_databases.Rmd",
  "01"  = "01_incidence_pipeline.Rmd",
  "02"  = "02_qc_validation.Rmd",
  "03"  = "03_structural_gap_imputation.Rmd",
  "03b" = "03b_postimputation_qc.Rmd",
  "03c" = "03c_robustness_checks.Rmd",
  "04"  = "04_paper_figures_and_tables.Rmd",
  "05"  = "05_relatorio_pncm.Rmd"   # optional, not in the public repository
)

# Work from the folder that holds this file (RStudio "Source" or Rscript).
local({
  aqui <- tryCatch(dirname(normalizePath(sys.frame(1)$ofile)), error = function(e) NULL)
  if (is.null(aqui)) {
    arg <- grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)
    if (length(arg)) aqui <- dirname(normalizePath(sub("^--file=", "", arg[1])))
  }
  if (!is.null(aqui)) setwd(aqui)
})

# Step 05 is optional: skipped when its file is not in the folder.
if ("05" %in% PASSOS && length(PASSOS) > 1 && !file.exists(SCRIPTS[["05"]])) {
  PASSOS <- setdiff(PASSOS, "05")
  cat("Passo 05 (relatorio interno para o PNCM, opcional) saltado: nao esta nesta pasta /",
      "step 05 (internal PNCM report, optional) skipped: not in this folder.\n")
}

faltan <- c(SCRIPTS[PASSOS], "functions.R", "00b_voronoi_populations.Rmd")
faltan <- faltan[!file.exists(faltan)]
if (length(faltan))
  stop("Nao encontro / not found in ", getwd(), ": ", paste(faltan, collapse = ", "),
       ". Este ficheiro tem de estar na pasta dos scripts / this file must sit in the scripts folder.",
       call. = FALSE)

desconocidos <- setdiff(PASSOS, names(SCRIPTS))
if (length(desconocidos))
  stop("Passo(s) desconhecido(s) / unknown step(s): ", paste(desconocidos, collapse = ", "),
       ". Validos / valid: ", paste(names(SCRIPTS), collapse = ", "), call. = FALSE)

for (p in c("rmarkdown", "knitr"))
  if (!requireNamespace(p, quietly = TRUE))
    stop("Falta o pacote / package missing: ", p, ". Corra / run install_packages.R.",
         call. = FALSE)

dir_informes <- file.path(getwd(), "informes")
dir.create(dir_informes, showWarnings = FALSE)
registro <- file.path(dir_informes, paste0("registro_", format(Sys.time(), "%Y-%m-%d_%H%M"), ".txt"))
anotar <- function(...) {
  linha <- paste0(...)
  cat(linha, "\n")
  cat(linha, "\n", file = registro, append = TRUE)
}

con_pandoc <- rmarkdown::pandoc_available()
if (!con_pandoc)
  anotar("Pandoc nao disponivel: os relatorios serao .md em vez de .html ",
         "(Pandoc not available: reports will be .md; running from RStudio fixes this).")

correr_paso <- function(rmd) {
  entorno <- new.env(parent = globalenv())   # each step starts clean, like Knit
  if (con_pandoc) {
    rmarkdown::render(rmd, output_dir = dir_informes, envir = entorno, quiet = TRUE)
  } else {
    knitr::knit(rmd, output = file.path(dir_informes, sub("\\.Rmd$", ".md", rmd)),
                envir = entorno, quiet = TRUE)
  }
  invisible(TRUE)
}

anotar("Pipeline: ", paste(PASSOS, collapse = " -> "), "  (", format(Sys.time()), ")")
anotar("Scripts: ", getwd())
inicio <- Sys.time()
for (id in PASSOS) {
  rmd <- SCRIPTS[[id]]
  t0 <- Sys.time()
  anotar(sprintf("[%s] %s ...", format(t0, "%H:%M:%S"), rmd))
  ok <- tryCatch(correr_paso(rmd), error = function(e) {
    anotar("*** ERRO / ERROR em/in ", rmd, " ***")
    anotar(conditionMessage(e))
    FALSE
  })
  if (!isTRUE(ok)) {
    stop("O pipeline parou no passo ", id, " (", rmd, "). Leia a mensagem acima. ",
         "Os passos anteriores ja estao gravados; depois de corrigir, recomece a ",
         "partir deste passo com PASSOS <- c(\"", id, "\", ...).\n",
         "(The pipeline stopped at step ", id, ". Read the message above; earlier ",
         "steps are saved. After fixing, restart from this step.)", call. = FALSE)
  }
  anotar(sprintf("    OK (%.1f min)", as.numeric(difftime(Sys.time(), t0, units = "mins"))))
}
anotar(sprintf("Pipeline completo / complete em/in %.1f min. Relatorios / reports: %s",
               as.numeric(difftime(Sys.time(), inicio, units = "mins")), dir_informes))

