# ============================================================================
# Malaria Incidence Pipeline -- Shared Functions
# ============================================================================
# File: functions.R
#
# Sourced at the top of every script (00 to 04) with
#   source("functions.R")
# so this file must sit in the same folder as the .Rmd scripts.
#
# Nothing in this file is machine-specific. The paths are set in the config
# chunk at the top of each script. The only thing that may need editing here
# is the STUDY PERIOD (Section 2), when a new DHIS2 extract arrives.
#
# Contents
#   1. Packages
#   2. Constants (study period, province order, palette, recode tables)
#   3. Output folders and input loading
#   4. Text, date and geography helpers
#   5. N1 / N2 core algorithm (gap detection, zero test with negative
#      binomial, interpolation)
#   6. Case and population tables
#   7. Voronoi population file (the Voronoi algorithm is in 00b)
#   8. Shapefile and plotting helpers
#   9. Monthly series for the figures (04)
#  10. N3 structural gap imputation: parameters and algorithm (03, 03c)
#  11. Confidence intervals of the cross-validation (02, 03b)
# ============================================================================


# ============================================================================
# 1. PACKAGES
# ============================================================================
# PROVINCE_COLORS and the plot themes are built when this file is sourced, so
# ggplot2 and scales have to be attached here rather than left to the caller.
suppressPackageStartupMessages({
  library(dplyr)
  library(tidyr)
  library(zoo)
  library(ggplot2)
  library(scales)
  library(stringr)
  library(stringi)
})



# ============================================================================
# 2. CONSTANTS
# ============================================================================

# -- STUDY PERIOD --------------------------------------------------------------
# When a new DHIS2 extract arrives, these four values are usually the only
# thing in the whole pipeline that needs changing (besides the paths in each
# script's config chunk).
ANO_INICIO        <- 2017   # first year of data
ANO_FIN_DATOS     <- 2026   # last year present in the extract, even if partial
# Last COMPLETE year analysed. The DHIS2 extract runs past this date, so every
# table and figure caps at MAX_ANO: a partial year has a small denominator and
# produces percentage changes that are not comparable with the complete years
# around it.
MAX_ANO           <- 2025
# First month taken from the new PNCM base (earlier months come from the
# historical DHIS2 export).
INICIO_BASE_NUEVA <- as.Date("2025-01-01")

# Provinces in geographic order, north to south, in the English spellings the
# manuscript uses. Facet order and legend order in every figure.
PROVINCE_ORDER_EN <- c(
  "Cabo Delgado", "Niassa", "Nampula",
  "Zambezia", "Tete", "Manica", "Sofala",
  "Inhambane", "Gaza", "Maputo Province", "Maputo City"
)

# -- Colour palette. Import via source("functions.R"); do NOT redefine it in
#    individual scripts. Usage: fill = unname(PAL["n1"]).
PAL <- c(
  # Pipeline steps (N1/N2/N3 lines and bars, consistent across ALL scripts)
  n1        = "#6BAED6",   # N1: positivity-adjusted, light blue
  n2        = "#2171B5",   # N2: + short-gap interpolation, mid blue
  n3        = "#08306B",   # N3: + structural gap imputation, dark blue
  raw       = "#D73027",   # cleaned cases, before any correction, red
  adj       = "#1A9850",   # adjusted (alias for n2 context), green
  # Imputation status
  imputed   = "#F16913",   # successfully imputed months, orange
  unimputed = "#D1D5DB",   # left as NA, light grey
  # Time series point types
  observed  = "grey50",
  gap_na    = "#DC2626",
  edge      = "#9CA3AF",
  # QC metric colours
  qc_gaps   = "#E74C3C",   # structural gaps
  qc_imput  = "#2980B9",   # short zeros interpolated (N2)
  # Neutral
  grey      = "#969696"
)

#' Recode shapefile district names to match the pipeline database spellings.
RECODE_DISTRITOS <- c(
  "cidade da beira"     = "beira",
  "chimbonila"          = "chimbunila",
  "lalaua"              = "lalalua",
  "cidade de lichinga"  = "lichinga",
  "mandlakaze"          = "mandlakazi",
  "cidade da matola"    = "matola",
  "nacala"              = "nacala porto",
  "nacala-a-velha"      = "nacala velha",
  "cidade de nampula"   = "nampula cidade",
  "cidade de quelimane" = "quelimane",
  "vilankulo"           = "vilankulos",
  "cidade de xai-xai"   = "xai-xai",
  "zumbu"               = "zumbo",
  "lago niassa"         = "lago"
)

#' Recode shapefile province names to match the pipeline database spellings.
RECODE_PROVINCIAS <- c(
  "maputo city" = "cidade de maputo",
  "maputo"      = "maputo provincia"
)

#' Sub-districts that belong to Cidade de Maputo (merged into one unit on maps).
DISTRITOS_MAPUTO_IDS <- c(
  "kamavota", "kamaxakeni", "kampfumo", "kanyaka",
  "nhlamakulu", "mamubukwana", "katembe"
)


# ============================================================================
# 3. OUTPUT FOLDERS AND INPUT LOADING
# ============================================================================

#' Create the output directory tree under `base_dir` and return a named list
#' of paths, so every script writes to the same place without repeating the
#' layout.
#'
#'   <base_dir>/
#'     intermediates/          objects passed between scripts (.rds, Voronoi .xlsx)
#'     01_pipeline/            monthly and annual incidence, all three levels
#'     02_qc/tables/           QC, retention and cross-validation tables
#'     03_imputation/tables/   N3 incidence, coverage and triangulation tables
#'     04_paper/figures|tables manuscript figures and tables
make_output_dirs <- function(base_dir) {
  dirs <- list(
    base          = base_dir,
    intermediates = file.path(base_dir, "intermediates"),
    pipeline      = file.path(base_dir, "01_pipeline"),
    qc            = file.path(base_dir, "02_qc"),
    qc_tables     = file.path(base_dir, "02_qc", "tables"),
    imputation    = file.path(base_dir, "03_imputation"),
    imp_tables    = file.path(base_dir, "03_imputation", "tables"),
    paper         = file.path(base_dir, "04_paper"),
    paper_fig     = file.path(base_dir, "04_paper", "figures"),
    paper_tab     = file.path(base_dir, "04_paper", "tables")
  )
  for (d in dirs) dir.create(d, showWarnings = FALSE, recursive = TRUE)
  invisible(dirs)
}

#' Stop with a clear message if an input file does not exist.
#'   que:  what the file is ("the DHIS2 export", "df_n3.rds", ...)
#'   como: what to do about it ("edit the config chunk", "run 03 first", ...)
exigir_fichero <- function(ruta, que, como) {
  if (length(ruta) != 1 || is.na(ruta) || !file.exists(ruta)) {
    stop("\n  File not found: ", que,
         "\n  Expected at:    ", ruta,
         "\n  What to do:     ", como, call. = FALSE)
  }
  invisible(ruta)
}

#' Read an output of an earlier step (.rds or .xlsx), naming what needs it.
#' `obligatorio = FALSE` returns NULL with a note instead of stopping.
leer_salida <- function(ruta, para, obligatorio = TRUE) {
  if (!file.exists(ruta)) {
    msg <- paste0("Missing input: ", basename(ruta),
                  "\n  Needed for: ", para,
                  "\n  Expected at: ", ruta,
                  "\n  Re-run the pipeline step that writes it (see README).")
    if (obligatorio) stop(msg, call. = FALSE)
    cat("SKIPPING -", msg, "\n")
    return(NULL)
  }
  if (grepl("\\.rds$", ruta)) readRDS(ruta) else readxl::read_excel(ruta, guess_max = 1e6)
}

#' Run the R chunks of another .Rmd inside `envir` (used by 01 to load
#' run_voronoi_pipeline() from 00b). Chunks marked `purl=FALSE` are skipped.
#' Does the same job as source(knitr::purl(...)) but without calling knitr, so
#' it also works while 01 itself is being knitted (knitr cannot run inside a
#' knit and stops on the repeated chunk labels).
source_rmd_chunks <- function(ruta, envir) {
  exigir_fichero(ruta, basename(ruta), "check the path in the config chunk")
  lineas <- readLines(ruta, warn = FALSE, encoding = "UTF-8")
  ini <- grep("^\\s*```\\s*\\{r", lineas)
  fin <- grep("^\\s*```\\s*$", lineas)
  codigo <- character(0)
  for (i in ini) {
    f <- fin[fin > i][1]
    if (is.na(f)) stop("Unclosed chunk at line ", i, " of ", basename(ruta), call. = FALSE)
    if (grepl("purl\\s*=\\s*FALSE", lineas[i])) next
    if (f > i + 1) codigo <- c(codigo, lineas[(i + 1):(f - 1)])
  }
  eval(parse(text = codigo, encoding = "UTF-8"), envir = envir)
  invisible(envir)
}


# ============================================================================
# 4. TEXT, DATE AND GEOGRAPHY HELPERS
# ============================================================================

#' Normalise place names: lowercase, no accents, single spaces.
preprocess_text <- function(texto) {
  texto %>%
    stringr::str_to_lower() %>%
    stringi::stri_trans_general("Latin-ASCII") %>%
    stringr::str_squish()
}

#' Sum that returns NA (not 0) when every element is NA.
safe_sum <- function(x) {
  if (all(is.na(x))) NA_real_ else sum(x, na.rm = TRUE)
}

#' Cases of the two age groups added together, each group counted only in the
#' months when THAT group is in operation (fuera_operacion_m / _M FALSE).
#' Used for every national and provincial total. Filtering rows on both flags
#' at once would also throw away the real cases of the other age group
#' whenever only one of the two is out of operation.
suma_edades_operativas <- function(m, M, fuera_m, fuera_M) {
  dplyr::coalesce(ifelse(dplyr::coalesce(fuera_m, FALSE), 0, m), 0) +
    dplyr::coalesce(ifelse(dplyr::coalesce(fuera_M, FALSE), 0, M), 0)
}

# -- Portuguese month names --------------------------------------------------
# Pure-ASCII, lowercase month names in fixed 1-12 order. No accented literal
# appears here, so the lookup cannot be corrupted by a source-encoding
# mismatch on a machine that reads this file as Latin-1.
MESES_PT_ASCII <- c("janeiro", "fevereiro", "marco", "abril", "maio", "junho",
                    "julho", "agosto", "setembro", "outubro", "novembro",
                    "dezembro")

#' Month names as the pipeline writes them in every Mes column. The cedilla is
#' written as an escape so this file stays pure ASCII.
MESES_PT <- c("Janeiro", "Fevereiro", "Mar\u00e7o", "Abril", "Maio", "Junho",
              "Julho", "Agosto", "Setembro", "Outubro", "Novembro", "Dezembro")

#' Strip accents, lowercase and trim a month name so it lines up with
#' MESES_PT_ASCII. The cedilla is the only accent among the twelve month
#' names, so it is handled explicitly before the general transliteration.
normalizar_texto_mes <- function(x) {
  x <- trimws(as.character(x))
  x <- gsub("\u00e7", "c", x)   # c-cedilla (lower) -> c
  x <- gsub("\u00c7", "C", x)   # C-cedilla (upper) -> C
  y <- tryCatch(stringi::stri_trans_general(x, "Latin-ASCII"),
                error = function(e) x)
  tolower(y)
}

#' Resolve a Portuguese month name to 1-12.
#'
#' Two passes. First an exact match against MESES_PT_ASCII after
#' accent/case/whitespace normalisation. If that fails, an unambiguous prefix
#' match: a cleaned value of at least three characters that is a prefix of
#' exactly one of the twelve names resolves to that month. All twelve
#' three-letter abbreviations (jan, fev, mar, abr, mai, jun, jul, ago, set,
#' out, nov, dez) are mutually unique, so the prefix pass recovers a truncated
#' value such as "Mar" with no ambiguity.
#'
#' Returns NA when nothing matches, so an unrecognisable value surfaces as a
#' missing date instead of being silently guessed at.
resolver_mes_pt <- function(mes_texto) {
  chr       <- normalizar_texto_mes(mes_texto)
  resultado <- match(chr, MESES_PT_ASCII)

  necesita_prefijo <- is.na(resultado) & !is.na(chr) & nchar(chr) >= 3
  if (any(necesita_prefijo)) {
    idx      <- which(necesita_prefijo)
    resuelto <- vapply(chr[idx], function(s) {
      candidatos <- which(startsWith(MESES_PT_ASCII, s))
      if (length(candidatos) == 1) candidatos else NA_integer_
    }, integer(1))
    resultado[idx] <- resuelto
  }
  as.numeric(resultado)
}

#' Add a Fecha column (first day of the month) to a table carrying Ano and
#' Mes. A table that already has Fecha is returned with it coerced to Date.
anadir_fecha <- function(df) {
  if ("Fecha" %in% names(df)) {
    return(df %>% dplyr::mutate(Fecha = as.Date(Fecha)))
  }
  df %>%
    dplyr::mutate(
      Mes_num = suppressWarnings(as.numeric(Mes)),
      Mes_num = dplyr::if_else(is.na(Mes_num), resolver_mes_pt(Mes), Mes_num),
      Fecha   = as.Date(sprintf("%d-%02d-01",
                                as.integer(Ano), as.integer(Mes_num)))
    ) %>%
    dplyr::select(-Mes_num)
}

#' Report any row whose Ano/Mes pair failed to parse into a Fecha, and any
#' calendar month missing from the series entirely. A gap in a line chart is
#' almost always one of these two things rather than a plotting problem.
revisar_meses_faltantes <- function(df, nombre) {
  n_na <- sum(is.na(df$Fecha))
  if (n_na > 0) {
    cat("WARNING:", n_na, "rows in", nombre,
        "have Fecha = NA (Ano/Mes did not parse). Combinations involved:\n")
    print(df %>% dplyr::filter(is.na(Fecha)) %>% dplyr::count(Ano, Mes))
    return(invisible(FALSE))
  }
  esperadas <- seq(min(df$Fecha, na.rm = TRUE),
                   max(df$Fecha, na.rm = TRUE), by = "month")
  faltantes <- setdiff(esperadas, unique(df$Fecha))
  if (length(faltantes) > 0) {
    cat("WARNING:", length(faltantes), "calendar month(s) absent from",
        nombre, "(present for zero districts):\n")
    print(as.Date(faltantes, origin = "1970-01-01"))
    return(invisible(FALSE))
  }
  cat("OK:", nombre, "has every calendar month from",
      format(min(df$Fecha)), "to", format(max(df$Fecha)), "\n")
  invisible(TRUE)
}

#' Recode the province column to the English spellings used in the manuscript
#' and order it north to south. Accepts the pipeline's lowercase Portuguese
#' spellings ("maputo provincia", "cidade de maputo") in any capitalisation.
provincia_a_ingles <- function(df, col = "Provincia", factorise = TRUE) {
  v <- stringr::str_to_title(stringr::str_trim(df[[col]]))
  v <- dplyr::case_when(
    stringr::str_detect(tolower(v), "maputo.*pro") ~ "Maputo Province",
    stringr::str_detect(tolower(v), "cidade")      ~ "Maputo City",
    tolower(v) == "maputo city"                    ~ "Maputo City",
    TRUE                                           ~ v
  )
  if (factorise) v <- factor(v, levels = PROVINCE_ORDER_EN)
  df[[col]] <- v
  df
}


# ============================================================================
# 5. N1 / N2 CORE ALGORITHM
# ============================================================================

# ----------------------------------------------------------------------------
# detect_and_flag_gaps
# ----------------------------------------------------------------------------
# Identifies two kinds of zero-reporting runs in a single facility's series:
#
# - Edge runs (fuera_operacion): consecutive zeros that touch the START or END
#   of the series. The facility was not yet open or had closed. NEVER imputed.
#
# - Internal runs (inactive_structural): consecutive INTERIOR zeros of
#   `threshold` months or more. Structural gaps; candidates for N3 imputation
#   in 03_structural_gap_imputation.Rmd if the facility has enough history.
#
# Interior zero runs shorter than `threshold` are left alone here and handled
# by the zero test in process_statistics().
detect_and_flag_gaps <- function(data, threshold = 4) {

  if (nrow(data) == 0) return(data)

  data <- data %>% arrange(Fecha)

  is_virtually_zero <- function(x) abs(as.numeric(x)) < 1e-5

  m_zeros <- with(data,
                  is_virtually_zero(NCm) & is_virtually_zero(Cm) &
                    is_virtually_zero(TRm) & is_virtually_zero(TEm))

  M_zeros <- with(data,
                  is_virtually_zero(NCM) & is_virtually_zero(CM) &
                    is_virtually_zero(TRM) & is_virtually_zero(TEM))

  find_gap_indices <- function(zero_vec) {
    r          <- rle(zero_vec)
    run_starts <- cumsum(c(1, r$lengths[-length(r$lengths)]))
    run_ends   <- run_starts + r$lengths - 1

    internal_idx <- c()
    edge_idx     <- c()

    for (i in seq_along(r$values)) {
      if (r$values[i]) {
        start_idx     <- run_starts[i]
        end_idx       <- run_ends[i]
        is_start_edge <- (start_idx == 1)
        is_end_edge   <- (end_idx   == length(zero_vec))

        if (is_start_edge | is_end_edge) {
          edge_idx <- c(edge_idx, start_idx:end_idx)
        } else if (r$lengths[i] >= threshold) {
          internal_idx <- c(internal_idx, start_idx:end_idx)
        }
      }
    }
    list(internal = unique(internal_idx), edge = unique(edge_idx))
  }

  gaps_m <- find_gap_indices(m_zeros)
  gaps_M <- find_gap_indices(M_zeros)

  data$inactive_structural_m <- FALSE
  data$inactive_structural_M <- FALSE
  data$fuera_operacion_m     <- FALSE
  data$fuera_operacion_M     <- FALSE

  data$inactive_structural_m[gaps_m$internal] <- TRUE
  data$inactive_structural_M[gaps_M$internal] <- TRUE
  data$fuera_operacion_m[gaps_m$edge]          <- TRUE
  data$fuera_operacion_M[gaps_M$edge]          <- TRUE

  data$inactive_structural <- data$inactive_structural_m | data$inactive_structural_M
  data$fuera_operacion      <- data$fuera_operacion_m    | data$fuera_operacion_M

  data
}

# ----------------------------------------------------------------------------
# N2 SETTINGS
# ----------------------------------------------------------------------------
# N2_DISTRIBUCION: distribution used to judge whether a zero is plausible.
#   "nbinom"  (used in the paper): negative binomial, with the dispersion k
#             estimated for each facility and age group from a year +
#             calendar-month model (estimar_k_nb). Malaria counts are
#             overdispersed; Poisson rejects zeros too easily.
#   "poisson" alternative; 04 reports it as a sensitivity analysis.
# N2_EVALUAR_CEROS_CON_ACTIVIDAD: FALSE (used in the paper) = only months with
#   nothing reported, or with no tests (TE = 0), are tested. TRUE would also
#   test months with tests, no positive, but clinical cases or treatments.
N2_DISTRIBUCION                <- "nbinom"
N2_EVALUAR_CEROS_CON_ACTIVIDAD <- FALSE
N2_ALFA                        <- 0.05
N2_K_MAX                       <- 1000   # k above this is practically Poisson

# ----------------------------------------------------------------------------
# es_candidato_poisson
# ----------------------------------------------------------------------------
# Months whose N1 is zero and go through the zero test of N2:
#  - nothing reported at all (NC = C = TR = TE = 0);
#  - nobody tested (TE = 0) although cases or treatments were reported. N1 is
#    set to 0 in 01 because there is no positivity to apply;
#  - only if N2_EVALUAR_CEROS_CON_ACTIVIDAD = TRUE (off): tests done, none
#    positive, but clinical cases or treatments reported.
# Vectorised; used by process_statistics().
es_candidato_poisson <- function(NC, C, TR, TE) {
  sin_nada   <- NC == 0 & C == 0 & TR == 0 & TE == 0
  sin_testar <- TE == 0 & (NC + C + TR) > 0
  out <- sin_nada | sin_testar
  if (isTRUE(N2_EVALUAR_CEROS_CON_ACTIVIDAD))
    out <- out | (TE > 0 & C == 0 & (NC + TR) > 0)
  out
}

# ----------------------------------------------------------------------------
# n1_cero_sin_test
# ----------------------------------------------------------------------------
# Months with reported activity (C, NC or TR) but no tests (TE = 0). Their N1
# is zero only because there is no positivity to apply, not because no cases
# were seen. They are tested themselves (es_candidato_poisson), one month at a
# time, and they never form part of a zero-reporting run (detect_and_flag_gaps).
# Production leaves them, like every evaluated zero, out of lambda
# (process_statistics). This function is used by 04 for the sensitivity
# specification that keeps the other zero months of the window in lambda.
# Vectorised; NA is read as 0, as everywhere in 00/01.
n1_cero_sin_test <- function(NC, C, TR, TE) {
  z <- function(x) dplyr::coalesce(as.numeric(x), 0)
  z(TE) == 0 & (z(NC) + z(C) + z(TR)) > 0
}

# ----------------------------------------------------------------------------
# check_poisson_robust  (zero test)
# ----------------------------------------------------------------------------
# Tests whether an observed count of zero is plausible given the local
# context: P(X = 0 | lambda) < alpha means the zero is anomalous. lambda is the
# mean of the neighbouring months. k = Inf gives the Poisson test; a finite k
# gives the negative binomial with mean lambda and dispersion k,
# P(0) = (k / (k + lambda))^k.
check_poisson_robust <- function(observed, local_values, alpha = N2_ALFA, k = Inf) {
  local_values <- local_values[!is.na(local_values)]
  if (length(local_values) == 0) return(TRUE)

  lambda <- mean(local_values)
  if (lambda == 0) return(TRUE)

  p_value <- if (is.finite(k)) stats::pnbinom(observed, size = k, mu = lambda)
             else ppois(observed, lambda = lambda)
  p_value >= alpha
}

# k of one facility x age group as process_statistics() uses it: the estimated
# one under "nbinom", Inf (Poisson) otherwise or when 01 did not estimate it.
k_de_serie <- function(d, sfx) {
  col <- paste0("k_nb_", sfx)
  if (N2_DISTRIBUCION != "nbinom") return(Inf)
  if (!col %in% names(d)) {
    warning("N2_DISTRIBUCION = \"nbinom\" but column ", col,
            " is missing (run 01 again); using Poisson.", call. = FALSE)
    return(Inf)
  }
  k <- suppressWarnings(as.numeric(d[[col]][1]))
  if (is.na(k)) Inf else k
}

# ----------------------------------------------------------------------------
# estimar_k_nb  (01, before process_statistics)
# ----------------------------------------------------------------------------
# Dispersion k of the negative binomial for every facility and age group, from
# a model of the monthly counts with year and calendar month as factors:
#   MASS::glm.nb(round(N1) ~ factor(year) + factor(month)),
# i.e. the variability left after removing the yearly level and the seasonal
# pattern (the same decomposition as the N3 seasonal profile).
# Only months in operation, outside structural gaps and with reported content
# (not candidate zeros) are used, so missing reports do not inflate k.
# A series gets its own k if it has at least K_MIN_MESES such months, at least
# K_MIN_MESES_CON_CASOS of them with N1 > 0, and all 12 calendar months (as the
# N3 seasonal profile); otherwise, or if the model fails, it gets the median k
# of the facilities of its district with their own k (if there are at least
# K_MIN_CENTROS_RESPALDO), else of its province, else of all facilities.
# Adds k_nb_m / k_nb_M (one value per facility) and returns the table of k as
# attribute "k_nb".
K_MIN_MESES            <- 36   # three seasonal cycles: with fewer, k is inflated (too few data for the parameters)
K_MIN_MESES_CON_CASOS  <- 12
K_MIN_CENTROS_RESPALDO <- 3

estimar_k_nb <- function(df) {
  if (!requireNamespace("MASS", quietly = TRUE))
    stop("Package MASS is needed for the negative binomial (it comes with R).", call. = FALSE)
  f <- as.Date(df$Fecha)
  tablas <- list()
  mediana_propia <- function(k) {
    k <- k[!is.na(k) & k <= N2_K_MAX]
    if (length(k) >= K_MIN_CENTROS_RESPALDO) stats::median(k) else NA_real_
  }
  for (s in c("m", "M")) {
    d <- tibble::tibble(
      Provincia = df$Provincia, Distrito = df$Distrito, US = df$US,
      ano = as.integer(format(f, "%Y")), mes = as.integer(format(f, "%m")),
      N1 = as.numeric(df[[paste0("N1", s)]]),
      usar = !df[[paste0("inactive_structural_", s)]] & !df[[paste0("fuera_operacion_", s)]] &
        !es_candidato_poisson(df[[paste0("NC", s)]], df[[paste0("C", s)]],
                              df[[paste0("TR", s)]], df[[paste0("TE", s)]]))
    tab <- d %>% dplyr::filter(usar, !is.na(N1)) %>%
      dplyr::group_by(Provincia, Distrito, US) %>%
      dplyr::group_modify(function(g, key) {
        kk <- NA_real_
        if (nrow(g) >= K_MIN_MESES && sum(g$N1 > 0) >= K_MIN_MESES_CON_CASOS &&
            dplyr::n_distinct(g$mes) == 12) {
          fit <- tryCatch(suppressWarnings(
            MASS::glm.nb(round(N1) ~ factor(ano) + factor(mes), data = g)),
            error = function(e) NULL)
          if (!is.null(fit) && is.finite(fit$theta)) kk <- fit$theta
        }
        tibble::tibble(k_propio = kk, meses = nrow(g))
      }) %>% dplyr::ungroup()
    # facilities with no usable month at all also need a k
    tab <- d %>% dplyr::distinct(Provincia, Distrito, US) %>%
      dplyr::left_join(tab, by = c("Provincia", "Distrito", "US")) %>%
      dplyr::mutate(meses = dplyr::coalesce(meses, 0L))
    k_nac <- stats::median(tab$k_propio[!is.na(tab$k_propio) & tab$k_propio <= N2_K_MAX])
    tab <- tab %>%
      dplyr::group_by(Provincia, Distrito) %>%
      dplyr::mutate(k_dist = mediana_propia(k_propio)) %>%
      dplyr::group_by(Provincia) %>%
      dplyr::mutate(k_prov = mediana_propia(k_propio)) %>%
      dplyr::ungroup() %>%
      dplyr::mutate(edad   = ifelse(s == "m", "<5", "5+"),
                    origen = dplyr::case_when(!is.na(k_propio) ~ "own",
                                              !is.na(k_dist)   ~ "district median",
                                              !is.na(k_prov)   ~ "province median",
                                              TRUE             ~ "national median"),
                    k = pmin(dplyr::coalesce(k_propio, k_dist, k_prov, k_nac), N2_K_MAX),
                    k_estimado = origen == "own")
    col <- paste0("k_nb_", s)
    df[[col]] <- NULL
    df <- df %>% dplyr::left_join(tab %>% dplyr::select(Provincia, Distrito, US, !!col := k),
                                  by = c("Provincia", "Distrito", "US"))
    df[[col]] <- dplyr::coalesce(df[[col]], min(k_nac, N2_K_MAX))
    cat(sprintf("k (%s): own k in %d of %d series (median %.1f, IQR %.1f-%.1f); district median %d, province median %d, national median %d\n",
                ifelse(s == "m", "<5", "5+"), sum(tab$origen == "own"), nrow(tab), k_nac,
                stats::quantile(tab$k[tab$k_estimado], .25), stats::quantile(tab$k[tab$k_estimado], .75),
                sum(tab$origen == "district median"), sum(tab$origen == "province median"),
                sum(tab$origen == "national median")))
    tablas[[s]] <- tab
  }
  attr(df, "k_nb") <- dplyr::bind_rows(tablas)
  df
}

# ----------------------------------------------------------------------------
# process_statistics  (N1 -> N2)
# ----------------------------------------------------------------------------
# For each facility:
# 1. Anomalous-zero detection with check_poisson_robust() over a +/-3-month
#    window (negative binomial with the facility's k, or Poisson; see N2
#    SETTINGS). Zeros that fail the test are set to NA and flagged Fixed.
#    Neighbours in structural gaps or outside operation do not enter lambda.
#    Neither does any neighbour that is itself an evaluated zero
#    (es_candidato_poisson): the other zeros of the same short run and the
#    months with no tests but other activity. The level a zero is judged
#    against is measured only on months known to be valid, not on months whose
#    own status is what the test is deciding; otherwise a run of two or three
#    zeros would lower its own lambda. Where this leaves no neighbour,
#    check_poisson_robust() keeps the zero. 04 reports, as a sensitivity
#    specification, the test with the other zero months kept in lambda.
# 2. Linear interpolation (zoo::na.approx) of NA values within active periods.
#    Structural-gap and edge months are restored to NA afterwards, so they are
#    never interpolated across.
process_statistics <- function(data) {

  if (is.null(data) || nrow(data) == 0) return(data)

  processed <- data %>%
    group_by(Provincia, Distrito, US) %>%
    arrange(Fecha) %>%
    group_modify(~ {

      .x <- .x %>%
        mutate(
          N1m     = coalesce(N1m, 0),
          N1M     = coalesce(N1M, 0),
          N2m     = N1m,
          N2M     = N1M,
          Fixed_m = FALSE,
          Fixed_M = FALSE
        )

      n <- nrow(.x)
      k_m <- k_de_serie(.x, "m")   # Inf = Poisson (see N2 SETTINGS)
      k_M <- k_de_serie(.x, "M")

      for (i in 1:n) {

        # --- Under-5 ---
        if (.x$inactive_structural_m[i] | .x$fuera_operacion_m[i]) {
          .x$N2m[i] <- NA
        } else {
          is_zero_m <- es_candidato_poisson(.x$NCm[i], .x$Cm[i], .x$TRm[i], .x$TEm[i])
          if (is_zero_m) {
            idx <- max(1, i - 3):min(n, i + 3)
            idx <- idx[idx != i]
            idx <- idx[!(.x$inactive_structural_m[idx] | .x$fuera_operacion_m[idx])]
            idx <- idx[!es_candidato_poisson(.x$NCm[idx], .x$Cm[idx], .x$TRm[idx], .x$TEm[idx])]
            if (!check_poisson_robust(0, .x$N1m[idx], k = k_m)) {
              .x$N2m[i]     <- NA
              .x$Fixed_m[i] <- TRUE
            }
          }
        }

        # --- Over-5 ---
        if (.x$inactive_structural_M[i] | .x$fuera_operacion_M[i]) {
          .x$N2M[i] <- NA
        } else {
          is_zero_M <- es_candidato_poisson(.x$NCM[i], .x$CM[i], .x$TRM[i], .x$TEM[i])
          if (is_zero_M) {
            idx <- max(1, i - 3):min(n, i + 3)
            idx <- idx[idx != i]
            idx <- idx[!(.x$inactive_structural_M[idx] | .x$fuera_operacion_M[idx])]
            idx <- idx[!es_candidato_poisson(.x$NCM[idx], .x$CM[idx], .x$TRM[idx], .x$TEM[idx])]
            if (!check_poisson_robust(0, .x$N1M[idx], k = k_M)) {
              .x$N2M[i]     <- NA
              .x$Fixed_M[i] <- TRUE
            }
          }
        }
      }

      # Interpolate ONLY within fully active periods.
      active_m <- !.x$inactive_structural_m & !.x$fuera_operacion_m
      active_M <- !.x$inactive_structural_M & !.x$fuera_operacion_M

      if (any(is.na(.x$N2m[active_m]))) {
        tmp            <- .x$N2m
        tmp[!active_m] <- NA
        tmp            <- zoo::na.approx(tmp, na.rm = FALSE, rule = 2)
        tmp[!active_m] <- NA
        .x$N2m         <- tmp
      }

      if (any(is.na(.x$N2M[active_M]))) {
        tmp            <- .x$N2M
        tmp[!active_M] <- NA
        tmp            <- zoo::na.approx(tmp, na.rm = FALSE, rule = 2)
        tmp[!active_M] <- NA
        .x$N2M         <- tmp
      }

      .x
    }) %>%
    ungroup()

  processed
}


# ============================================================================
# 6. CASE AND POPULATION TABLES
# ============================================================================

#' Facility-month case table from the N1/N2 panel. Built by 01 and rebuilt
#' identically by 02, so the two can never disagree.
construir_casos_us <- function(df_processed) {
  df_processed %>%
    mutate(
      Casos = Cm + CM + NCm + NCM,
      N1 = if_else(is.na(N1m) & is.na(N1M), NA_real_,
                   rowSums(cbind(N1m, N1M), na.rm = TRUE)),
      N2 = if_else(is.na(N2m) & is.na(N2M), NA_real_,
                   rowSums(cbind(N2m, N2M), na.rm = TRUE))
    ) %>%
    dplyr::select(US, Distrito, Provincia, Fecha, Ano, Mes, Mes_num,
                  Casos, N1, N2, N1m, N1M, N2m, N2M)
}

#' Year columns of a wide population table ("2017", ..., or "pop_2017", ...)
#' turned into one row per unit and year: `claves` + Ano_pop + Population.
poblacion_larga <- function(tabla, claves, prefijo = "") {
  cols <- grep(paste0("^", prefijo, "\\d{4}$"), names(tabla), value = TRUE)
  if (length(cols) == 0)
    stop("No year columns found in the population table (expected ",
         prefijo, "2017, ", prefijo, "2018, ...).", call. = FALSE)
  tabla %>%
    dplyr::select(dplyr::all_of(c(claves, cols))) %>%
    tidyr::pivot_longer(dplyr::all_of(cols), names_to = "Ano_pop",
                        values_to = "Population") %>%
    dplyr::mutate(Ano_pop = as.numeric(substring(Ano_pop, nchar(prefijo) + 1)),
                  Population = as.numeric(Population))
}

#' Attach the population of each row's year. A year after the last year in the
#' population table takes the last year's figure; a year before the first one
#' gets NA. `by` names the join keys as c(<data column> = <population column>).
unir_poblacion_anual <- function(df, pob_larga, by) {
  ultimo <- max(pob_larga$Ano_pop, na.rm = TRUE)
  df %>%
    dplyr::mutate(Ano_pop = dplyr::if_else(as.numeric(Ano) >= ultimo, ultimo,
                                           as.numeric(Ano))) %>%
    dplyr::left_join(pob_larga, by = c(by, "Ano_pop" = "Ano_pop")) %>%
    dplyr::select(-Ano_pop)
}


#' Official facility populations for every year of `years`, from the years in
#' which the PNCM file has a real figure (`pop_real`: US, Distrito, Provincia,
#' Data_Year, pop; no NA, no zeros). Each target year starts from the NEAREST
#' real year (ties: the earlier one) and then:
#'   metodo = "nearest"         keeps that figure (alternative)
#'   metodo = "district_growth" (used, see 00) scales it by the change of the district's INE
#'                              population between the two years (national INE
#'                              change when the district is not in the table)
#'   metodo = "flat"            scales it by (1 + tasa) per year of distance (alternative)
#' `pob_distrito` is df_poblaciones_district_clean (Province, District, one
#' column per year). Returns one row per facility and year: US, Distrito,
#' Provincia, Year, pop, Data_Year (the real year it comes from), growth.
rellenar_poblacion_us <- function(pop_real, years, metodo = "nearest",
                                  pob_distrito = NULL, tasa = 0.045) {
  base <- pop_real %>%
    dplyr::distinct(US, Distrito, Provincia) %>%
    tidyr::crossing(Year = years) %>%
    dplyr::left_join(pop_real, by = c("US", "Distrito", "Provincia"),
                     relationship = "many-to-many") %>%
    dplyr::mutate(distance = abs(Data_Year - Year)) %>%
    dplyr::arrange(Provincia, Distrito, US, Year, distance, Data_Year) %>%
    dplyr::group_by(Provincia, Distrito, US, Year) %>%
    dplyr::slice_head(n = 1) %>%
    dplyr::ungroup()

  base$growth <- 1
  if (metodo == "district_growth") {
    if (is.null(pob_distrito)) stop("district_growth needs pob_distrito", call. = FALSE)
    dl  <- poblacion_larga(pob_distrito, claves = c("Province", "District"))
    nat <- dl %>% dplyr::group_by(Ano_pop) %>%
      dplyr::summarise(P = sum(Population, na.rm = TRUE), .groups = "drop")
    base <- base %>%
      dplyr::left_join(dplyr::rename(dl, D_T = Population),
                       by = c("Provincia" = "Province", "Distrito" = "District", "Year" = "Ano_pop")) %>%
      dplyr::left_join(dplyr::rename(dl, D_k = Population),
                       by = c("Provincia" = "Province", "Distrito" = "District", "Data_Year" = "Ano_pop")) %>%
      dplyr::left_join(dplyr::rename(nat, N_T = P), by = c("Year" = "Ano_pop")) %>%
      dplyr::left_join(dplyr::rename(nat, N_k = P), by = c("Data_Year" = "Ano_pop")) %>%
      dplyr::mutate(growth = dplyr::case_when(
        Year == Data_Year                          ~ 1,
        !is.na(D_T) & !is.na(D_k) & D_k > 0 & D_T > 0 ~ D_T / D_k,
        !is.na(N_T) & !is.na(N_k) & N_k > 0        ~ N_T / N_k,
        TRUE                                       ~ 1)) %>%
      dplyr::select(-D_T, -D_k, -N_T, -N_k)
  } else if (metodo == "flat") {
    base$growth <- (1 + tasa)^(base$Year - base$Data_Year)
  } else if (metodo != "nearest") {
    stop("metodo must be nearest, district_growth or flat", call. = FALSE)
  }
  base %>%
    dplyr::mutate(pop = pop * growth) %>%
    dplyr::select(US, Distrito, Provincia, Year, pop, Data_Year, growth)
}


# ============================================================================
# 7. VORONOI POPULATION FILE
# ============================================================================
# The Voronoi catchment populations are computed by run_voronoi_pipeline(),
# defined in 00b_voronoi_populations.Rmd and called from 01. This helper only
# reads the file it writes.

#' The Voronoi population file written by run_voronoi_pipeline(), with its
#' numeric columns typed. Read by 02 (Voronoi validation, Section E) and 03c (Section B).
leer_voronoi <- function(DIRS) {
  ruta <- file.path(DIRS$intermediates, "voronoi_data_2017_2025_completo.xlsx")
  exigir_fichero(ruta, "Voronoi population file", "run 01_incidence_pipeline.Rmd first")
  readxl::read_xlsx(ruta) %>%
    dplyr::mutate(Ano                = as.integer(Ano),
                  Population         = as.numeric(Population),
                  population_voronoi = as.numeric(population_voronoi))
}


# ============================================================================
# 8. SHAPEFILE AND PLOTTING HELPERS
# ============================================================================

#' Standardise district and province name fields and merge the Maputo City
#' sub-districts into a single polygon. Used wherever pipeline output is
#' joined to the shapefile, so the recode is applied identically everywhere.
preprocess_shp <- function(shp) {
  shp <- shp %>%
    dplyr::mutate(
      ADM2_PT = stringi::stri_trans_general(
                  stringr::str_to_lower(stringr::str_trim(ADM2_PT)),
                  "Latin-ASCII"),
      ADM1_PT = stringi::stri_trans_general(
                  stringr::str_to_lower(stringr::str_trim(ADM1_PT)),
                  "Latin-ASCII"),
      ADM2_PT = dplyr::recode(ADM2_PT, !!!RECODE_DISTRITOS, .default = ADM2_PT),
      ADM1_PT = dplyr::recode(ADM1_PT, !!!RECODE_PROVINCIAS, .default = ADM1_PT)
    )

  shp_resto        <- shp %>% dplyr::filter(!ADM2_PT %in% DISTRITOS_MAPUTO_IDS)
  shp_maputo_union <- shp %>%
    dplyr::filter(ADM2_PT %in% DISTRITOS_MAPUTO_IDS) %>%
    dplyr::summarise(
      ADM2_PT  = "cidade de maputo",
      ADM1_PT  = "cidade de maputo",
      geometry = sf::st_union(geometry)
    )

  dplyr::bind_rows(shp_resto, shp_maputo_union) %>%
    dplyr::group_by(ADM1_PT, ADM2_PT) %>%
    dplyr::summarise(geometry = sf::st_union(geometry), .groups = "drop") %>%
    # Unions of adjacent polygons can leave degenerate edges that the s2
    # geometry engine rejects in later unions; repairing them here costs
    # nothing on valid geometries.
    sf::st_make_valid()
}

#' District, province and country layers for the maps in 04.
cargar_shapefile <- function(ruta) {
  exigir_fichero(ruta, "district shapefile (ADM2)", "set ruta_shapefile in the config chunk of this script")
  distritos  <- sf::st_read(ruta, quiet = TRUE) %>% preprocess_shp()
  provincias <- distritos %>%
    dplyr::group_by(ADM1_PT) %>%
    dplyr::summarise(geometry = sf::st_union(geometry), .groups = "drop")
  pais <- distritos %>% dplyr::summarise(geometry = sf::st_union(geometry))
  norm <- distritos %>%
    dplyr::mutate(ADM1_PT = tolower(stringr::str_trim(ADM1_PT)),
                  ADM2_PT = tolower(stringr::str_trim(ADM2_PT)))
  cat("Shapefile loaded:", nrow(distritos), "districts\n")
  list(distritos = distritos, provincias = provincias, pais = pais, norm = norm)
}

#' Maputo City is split into sub-districts in the pipeline but appears as a
#' single unit on the shapefile. These collapse it for map joins.
agregar_maputo_anual <- function(df) {
  df_outros <- df %>% dplyr::filter(!tolower(Distrito) %in% DISTRITOS_MAPUTO_IDS)
  df_maputo <- df %>%
    dplyr::filter(tolower(Distrito) %in% DISTRITOS_MAPUTO_IDS) %>%
    dplyr::group_by(Ano) %>%
    dplyr::summarise(
      `Annual Cases`        = sum(`Annual Cases`,        na.rm = TRUE),
      Adjusted_Annual_Cases = if (all(is.na(Adjusted_Annual_Cases))) NA_real_
                              else sum(Adjusted_Annual_Cases, na.rm = TRUE),
      Population            = sum(Population,            na.rm = TRUE),
      .groups = "drop"
    ) %>%
    dplyr::mutate(
      Annual_Incidence_per_1000          = (`Annual Cases` / Population) * 1000,
      Adjusted_Annual_Incidence_per_1000 = (Adjusted_Annual_Cases / Population) * 1000,
      Distrito  = "cidade de maputo",
      Provincia = "cidade de maputo"
    )
  dplyr::bind_rows(df_outros, df_maputo)
}

agregar_maputo_mensual <- function(df) {
  df_outros <- df %>% dplyr::filter(!tolower(Distrito) %in% DISTRITOS_MAPUTO_IDS)
  df_maputo <- df %>%
    dplyr::filter(tolower(Distrito) %in% DISTRITOS_MAPUTO_IDS) %>%
    dplyr::group_by(Ano, Mes) %>%
    dplyr::summarise(
      `Monthly Cases`        = sum(`Monthly Cases`,        na.rm = TRUE),
      Adjusted_Monthly_Cases = if (all(is.na(Adjusted_Monthly_Cases))) NA_real_
                               else sum(Adjusted_Monthly_Cases, na.rm = TRUE),
      Population             = sum(Population,             na.rm = TRUE),
      .groups = "drop"
    ) %>%
    dplyr::mutate(
      Monthly_Incidence_per_1000          = (`Monthly Cases` / Population) * 1000,
      Adjusted_Monthly_Incidence_per_1000 = (Adjusted_Monthly_Cases / Population) * 1000,
      Distrito  = "cidade de maputo",
      Provincia = "cidade de maputo"
    )
  dplyr::bind_rows(df_outros, df_maputo)
}

#' Consistent look for all figures.
theme_malaria <- function(base_size = 11) {
  ggplot2::theme_minimal(base_size = base_size) +
    ggplot2::theme(
      strip.text        = ggplot2::element_text(face = "bold", size = base_size - 1,
                                                color = "white"),
      strip.background  = ggplot2::element_rect(fill = "grey30", color = NA),
      panel.border      = ggplot2::element_rect(color = "grey80", fill = NA),
      axis.text.x       = ggplot2::element_text(angle = 45, hjust = 1,
                                                size = base_size - 2),
      panel.grid.minor  = ggplot2::element_blank(),
      legend.position   = "top",
      plot.title        = ggplot2::element_text(face = "bold", size = base_size + 2),
      plot.subtitle     = ggplot2::element_text(size = base_size, color = "grey40"),
      plot.background   = ggplot2::element_rect(fill = "white", color = NA)
    )
}

#' Minimal theme for choropleth and dot maps: no axes, no grid, legend right.

#' One fixed colour per province, so a province is the same colour in every
#' figure whether it is shown alone, faceted, or overlaid with the others.
PROVINCE_COLORS <- stats::setNames(
  scales::hue_pal()(length(PROVINCE_ORDER_EN)),
  PROVINCE_ORDER_EN
)

#' Axis labels for a monthly series: the year alone.
etiqueta_anio <- function(fechas) format(fechas, "%Y")

#' Split a series into separate line segments at every real gap, so that
#' geom_line() breaks at a missing month instead of bridging it with a
#' straight line that reads as a jump.
#'   entidad: column name(s) identifying each independent line, or NULL.
#'   valor:   name of the y-value column to look for gaps in.
partir_por_huecos <- function(df, entidad = NULL, valor) {
  marca <- function(x) {
    cumsum(is.na(x) != dplyr::lag(is.na(x), default = FALSE))
  }
  if (is.null(entidad)) {
    df %>%
      dplyr::arrange(Fecha) %>%
      dplyr::mutate(.segmento = marca(.data[[valor]]))
  } else {
    df %>%
      dplyr::arrange(dplyr::across(dplyr::all_of(entidad)), Fecha) %>%
      dplyr::group_by(dplyr::across(dplyr::all_of(entidad))) %>%
      dplyr::mutate(.segmento = marca(.data[[valor]])) %>%
      dplyr::ungroup()
  }
}


# ============================================================================
# 9. MONTHLY SERIES FOR THE FIGURES (04)
# ============================================================================

#' Cleaned (Raw_*) and N3 monthly district series on a common key, capped at MAX_ANO, plus
#' their province-month and national-month totals, for the figures of 04.
#'
#' Returns a list:
#'   raw_m   district-months, raw side (Raw_Cases, Raw_Incidence, N2 columns)
#'   n3_m    district-months, N3 side (N3_Cases, N3_Incidence)
#'   prov_t  province-months with cases and incidence on both sides
#'   nat_t   national months with cases and incidence on both sides
preparar_series_mensuales <- function(DIRS) {
  df_raw_dist_m <- leer_salida(file.path(DIRS$pipeline, "df_incidencia_distrito_2017-2025.xlsx"),
                               "monthly district series (raw and N2)")
  df_n3_dist_m  <- leer_salida(file.path(DIRS$imp_tables, "df_incidencia_n3_distrito_mensual.xlsx"),
                               "monthly district series (N3)")

  raw_m <- df_raw_dist_m %>%
    mutate(Distrito  = preprocess_text(Distrito),
           Provincia = preprocess_text(Provincia),
           Ano       = as.numeric(Ano)) %>%
    agregar_maputo_mensual() %>%
    anadir_fecha() %>%
    filter(Ano <= MAX_ANO) %>%
    rename(Raw_Cases     = `Monthly Cases`,
           Raw_Incidence = Monthly_Incidence_per_1000)

  n3_m <- df_n3_dist_m %>%
    mutate(Distrito  = preprocess_text(Distrito),
           Provincia = preprocess_text(Provincia),
           Ano       = as.numeric(Ano)) %>%
    anadir_fecha() %>%
    filter(Ano <= MAX_ANO) %>%
    rename(N3_Cases     = N3_Monthly_Cases,
           N3_Incidence = N3_Monthly_Incidence_per_1000)

  prov_t <- raw_m %>%
    provincia_a_ingles(factorise = FALSE) %>%
    filter(Provincia %in% PROVINCE_ORDER_EN) %>%
    group_by(Provincia, Fecha) %>%
    summarise(Raw_Cases  = sum(Raw_Cases,  na.rm = TRUE),
              Population = sum(Population, na.rm = TRUE),
              .groups = "drop") %>%
    mutate(Raw_Incidence = if_else(Population > 0,
                                   Raw_Cases * 1000 / Population, NA_real_)) %>%
    full_join(
      n3_m %>%
        provincia_a_ingles(factorise = FALSE) %>%
        filter(Provincia %in% PROVINCE_ORDER_EN) %>%
        group_by(Provincia, Fecha) %>%
        summarise(N3_Cases      = sum(N3_Cases,   na.rm = TRUE),
                  Population_N3 = sum(Population, na.rm = TRUE),
                  .groups = "drop") %>%
        mutate(N3_Incidence = if_else(Population_N3 > 0,
                                      N3_Cases * 1000 / Population_N3, NA_real_)),
      by = c("Provincia", "Fecha")
    ) %>%
    mutate(
      Provincia = factor(Provincia, levels = PROVINCE_ORDER_EN),
      Pct_Change_Cases = if_else(coalesce(Raw_Cases, 0) > 0,
                                 100 * (N3_Cases - Raw_Cases) / Raw_Cases, NA_real_),
      Pct_Change_Incidence = if_else(coalesce(Raw_Incidence, 0) > 0,
                                     100 * (N3_Incidence - Raw_Incidence) / Raw_Incidence,
                                     NA_real_)
    ) %>%
    arrange(Provincia, Fecha)

  nat_t <- raw_m %>%
    group_by(Fecha) %>%
    summarise(Raw_Cases  = sum(Raw_Cases,  na.rm = TRUE),
              Population = sum(Population, na.rm = TRUE), .groups = "drop") %>%
    full_join(
      n3_m %>%
        group_by(Fecha) %>%
        summarise(N3_Cases      = sum(N3_Cases,   na.rm = TRUE),
                  Population_N3 = sum(Population, na.rm = TRUE), .groups = "drop"),
      by = "Fecha"
    ) %>%
    mutate(
      Pct_Change_Cases_Nat = if_else(coalesce(Raw_Cases, 0) > 0,
                                     100 * (N3_Cases - Raw_Cases) / Raw_Cases, NA_real_),
      Raw_Incidence_Nat = if_else(Population    > 0, Raw_Cases * 1000 / Population,    NA_real_),
      N3_Incidence_Nat  = if_else(Population_N3 > 0, N3_Cases  * 1000 / Population_N3, NA_real_),
      Pct_Change_Incidence_Nat = if_else(coalesce(Raw_Incidence_Nat, 0) > 0,
        100 * (N3_Incidence_Nat - Raw_Incidence_Nat) / Raw_Incidence_Nat, NA_real_)
    ) %>%
    arrange(Fecha)

  list(raw_m = raw_m, n3_m = n3_m, prov_t = prov_t, nat_t = nat_t)
}

# ============================================================================
# 10. N3 STRUCTURAL GAP IMPUTATION (used by 03 and 03c)
# ============================================================================
# The N3 algorithm and its parameters. 03_structural_gap_imputation.Rmd
# explains every function in prose and runs it; 03c_robustness_checks.Rmd
# reuses the same functions for its comparison with linear interpolation, so
# both always use exactly the same algorithm and the same parameters.
#
#   10.B   Parameters and methodological switches
#   10.C1  build_seasonal_profile        seasonal shape (12 monthly indices)
#   10.C2  estimate_level_ratio_scaled   level of the gap year, L(k) x R
#   10.C3  impute_one_group              two-stage imputation, one facility x age
#   10.C3b build_district_comparators    district comparators (leave-one-out), per age
#   10.C4  impute_structural_gaps        orchestration over all facilities
#   10.C5  summarise_gap_imputation      province coverage table
#   10.C5b select_cv_facilities          cross-validation eligibility (one rule)
#   10.C6  cross_validate_gap_imputation leave-out validation
#   10.C7  shared cross-validation building blocks (also used by 03c)
#   10.C8  apply_gap_contiguity_rule     whole-gap-or-nothing post-process

# Null-coalescing operator: base R only exports it from 4.4.0.
if (!exists("%||%")) `%||%` <- function(x, y) if (is.null(x)) y else x


# ============================================================================
# 10.B -- N3 PARAMETERS AND METHODOLOGICAL SWITCHES
# ============================================================================
# These are methodological choices, not settings for a routine run. Change
# them only to reproduce a sensitivity analysis; the published estimates use
# the values below. The rationale for each is in README.md, "Methodological
# decisions".
# -- Core imputation parameters ------------------------------------------------

# Minimum valid (non-gap, non-edge) months a facility needs before any of its
# gaps is imputed; with fewer, the gap is left as NA (reason "short_history").
# Counts observations, not distinct calendar months. 24: the facility's own
# history only gives the level of each year, so two years of valid months are
# required.
MIN_VALID_MONTHS_FOR_PROFILE <- 24

# The district's TYPICAL seasonal profile (build_seasonal_profile on the
# pooled active facility-months of the district's other facilities) needs at
# least MIN_VALID_MONTHS_FOR_DISTRICT_PROFILE valid facility-months covering
# at least MIN_CALENDAR_MONTHS_FOR_PROFILE distinct calendar months. At 12,
# every calendar month must have been observed, so no seasonal index is ever
# extrapolated to a month nobody reported. Without a typical profile the gap
# is left as NA (reason "no_seasonal_profile"). The typical profile weights
# the facility's level in a reference year whose own district season cannot
# be computed (C), and is the base the season of the gap year is computed
# from (ajustar_perfil_ano).
MIN_CALENDAR_MONTHS_FOR_PROFILE       <- 12
MIN_VALID_MONTHS_FOR_DISTRICT_PROFILE <- 36

# Minimum valid months needed in a year to use it for ratio calculation.
MIN_MONTHS_FOR_LEVEL <- 3

# How many years before/after the gap year to borrow the level from.
LEVEL_BORROW_YEARS <- 2

# Minimum reporting facilities the district comparator must have, in both the
# reference year and the gap year.
MIN_COMPARATOR_FACILITIES <- 3

# -- Cross-validation eligibility ---------------------------------------------

# Minimum valid months a facility needs to enter the N3 cross-validation: a
# simulated gap must be carved out of a series that still leaves enough history
# behind to reconstruct it. Equal to MIN_VALID_MONTHS_FOR_PROFILE
# (production), so every facility imputed in production meets the validation
# history requirement.
CV_MIN_VALID_MONTHS <- 24

# Denominator for the completeness criterion. TRUE = valid months / months the
# facility was operational (fuera_operacion months excluded); FALSE = valid
# months / the full span between the facility's first and last panel row. The
# panel is rectangular, so FALSE measures completeness over the whole study
# period and silently excludes every facility that opened late, however well it
# has reported since. TRUE matches the manuscript's definition (Table 1
# footnote), "completeness over their period of operation".
CV_COMPLETENESS_OVER_LIFESPAN <- TRUE

# Placements of the simulated gaps per facility and gap length. Where a
# simulated gap falls changes the metrics noticeably, and the facility
# bootstrap of 03b does not capture that. The metrics are computed over all
# of them, and the spread across placements is reported separately
# (Table_N3_CV_ByPlacement.xlsx).
CV_N_PLACEMENTS <- 10

# -- How N3 reconstructs a gap month ------------------------------------------
# N3(T, m) = L(T) x S_T(m), with L(T) = L(k) x R:
#   L(k)    the facility's level in a nearby reference year k (C below);
#   R       the change between k and T in the district comparator (D below);
#   S_T(m)  the district's seasonal pattern in the gap year T (A, B below).
# Without a usable R or S_T the gap year is left empty: there is no estimate
# from the facility's own history alone. A-D are fixed design choices; the
# switches (1)-(6) further below each turn one rule on or off, so its effect
# can be measured. Rationale and supporting evidence: README.md,
# "Methodological decisions".

# (A) Seasonal pattern of the gap year:
#         S_T(m) = D(T, m) / mean of D(T, .) over the 12 months of T
#     where D(T, m) is the district's mean count per reporting facility-month
#     in month m of year T (the monthly version of the district comparator).
#     Imputed months follow the season as it happened that year, including
#     late or strong seasons and the months after cyclones. A gap month is
#     reconstructed only if S_T can be computed (B); otherwise it is left
#     unfilled (gap_fail = "no_district_season") and the whole-gap rule (4)
#     empties the gap.

# (B) Facilities behind S_T: only the district's facilities active in all
#     twelve months of year T, so every month is the mean of the SAME
#     facilities. Otherwise a large facility that is in a structural gap,
#     opens or closes during the year would enter the mean of some months
#     only, and those months would look high or low although transmission did
#     not change. S_T is computed only if at least MIN_COMPARATOR_FACILITIES
#     such facilities exist. Short gaps interpolated by N2 count as active
#     months.

# (C) Level of the reference year: sum(v) / sum(S_k[months]) over the months
#     the facility reported in year k (SEASON_WEIGHTED_LEVEL), with S_k the
#     district's seasonal pattern of THAT year (A, B), so the level of a
#     partly observed year and the shape of the gap year are estimated the
#     same way. When S_k cannot be computed, the district's typical profile
#     is used instead. For a fully observed year the weights do not matter:
#     the level is the plain mean.

# (D) District comparator: R is computed from the OTHER facilities of the
#     district (the facility with the gap is left out in every year), and
#     only from those with at least MIN_MONTHS_FOR_LEVEL valid months in BOTH
#     years k and T, so facilities opening or closing between the two years
#     do not move the ratio. With the facility itself in the comparator, a
#     large facility would be in the mean of year k but not of year T, and the
#     district would look as if it fell. S_T (A) uses the same leave-one-out
#     monthly series.

# -- Methodological switches ---------------------------------------------------

# (1) A thin district comparator (fewer than MIN_COMPARATOR_FACILITIES
#     reporting facilities, in the gap year or in a reference year) gives no
#     R: with one or two comparators the "district trend" is just those
#     units' noise, not a district signal.
APPLY_THIN_COMPARATOR_RULE <- TRUE

# (2) Reference years are searched in both directions, nearest first, rather
#     than only backwards. The nearest year in either direction is the
#     better comparator; restricting the search to the past discards usable
#     information for gaps early in the series.
SYMMETRIC_METHOD1 <- TRUE

# (3) Annual level = sum(v) / sum(profile[months]) instead of mean(v). The
#     weighted form is unbiased when the reference year is incomplete: a plain
#     mean over, say, only the high-season months overstates the annual level.
SEASON_WEIGHTED_LEVEL <- TRUE

# (4) Whole-gap rule: an internal gap keeps its reconstruction only if EVERY
#     month of it could be reconstructed; otherwise it is emptied in full
#     (Section C8). A partly reconstructed gap mixes reconstructed and missing
#     months inside one episode, which no downstream aggregation can interpret.
APPLY_GAP_CONTIGUITY_RULE <- TRUE

# (5) Whole-district silence: a month in which no facility of the district that
#     was in operation reported (every one of them inside a structural gap, per
#     age group) is not reconstructed. The events that silence a whole district
#     network usually also displace its population, so an imputed caseload
#     would count people who were being treated, and recorded, elsewhere.
#     Whether the rest of each facility's gap is still reconstructed is
#     switch (6). Imputing them would add nothing, by construction (README,
#     "Methodological decisions"). A month of whole-district silence leaves no
#     facility of the district active in all twelve months of that year, so
#     the year has no district seasonal pattern (B) and the gap is left empty
#     by that rule anyway. The switch keeps the reason recorded for these
#     months ("district_silent") explicit.
LEAVE_DISTRICT_SILENCE_UNFILLED <- TRUE

# (6) A gap that includes months of whole-district silence (switch 5) is left
#     unfilled in full. TRUE (used in the paper): the whole-gap rule (4)
#     counts silent months as months that could not be estimated, so a gap
#     from x to y is reconstructed only if every month from x to y can be;
#     a gap is one episode, and filling part of it around a district-wide
#     silence leaves exactly the half-reconstructed episode that rule (4)
#     exists to prevent. FALSE: silent months are left empty but the rest of
#     the gap is still reconstructed.
SILENCE_EMPTIES_WHOLE_GAP <- TRUE

# Console verbosity only, no effect on results. Off by default because what it
# would print live (which gap-years had no usable level estimate) is already in
# gap_fail_m/M and Table_N3_NotReconstructed_Reasons.xlsx. Set TRUE to watch it
# while debugging a single facility.
VERBOSE_LEVEL_WARNINGS <- FALSE


# ============================================================================
# 10.C1 -- build_seasonal_profile
# ============================================================================
build_seasonal_profile <- function(values, months, years = NULL,
                                   min_months          = MIN_VALID_MONTHS_FOR_DISTRICT_PROFILE,
                                   min_calendar_months = MIN_CALENDAR_MONTHS_FOR_PROFILE) {
  v <- as.numeric(values)
  m <- as.integer(months)
  # years is optional, and recycling NA_integer_ would break on a zero-length
  # input (0 rows against 1), which happens whenever a caller passes an empty
  # facility series.
  y <- if (is.null(years)) rep(NA_integer_, length(v)) else as.integer(years)
  stopifnot(length(m) == length(v), length(y) == length(v))
  if (length(v) == 0) return(NULL)

  df <- data.frame(v = v, m = m, y = y) %>%
    filter(!is.na(v), v >= 0, !is.na(m), m >= 1, m <= 12)

  if (nrow(df) < min_months) return(NULL)

  n_cal <- dplyr::n_distinct(df$m)
  if (n_cal < min_calendar_months) return(NULL)

  # Helper: twelve month positions from a vector of values, whatever scale they
  # are on. factor(levels = 1:12) forces a length-12 result whose positions ARE
  # the calendar months; an unobserved month is NA at its own position, which
  # the circular interpolation below then fills from its neighbours.
  monthly_median <- function(value, month) {
    out <- as.numeric(tapply(value, factor(month, levels = 1:12),
                             median, na.rm = TRUE))
    if (any(is.na(out))) {
      x   <- c(out, out, out)                  # December-January adjacency
      x   <- zoo::na.approx(x, na.rm = FALSE, rule = 2)
      out <- x[13:24]
    }
    out
  }

  normalise <- function(x) {
    gm <- mean(x, na.rm = TRUE)
    if (any(is.na(x)) || is.na(gm) || gm == 0) NULL else x / gm
  }

  # -- Pass 1: provisional profile from the raw counts -------------------------
  p0 <- normalise(monthly_median(df$v, df$m))
  if (is.null(p0)) return(NULL)

  # Without years there is nothing to de-trend against, so the provisional
  # profile is the answer.
  if (all(is.na(df$y))) {
    attr(p0, "n_calendar_months") <- n_cal
    attr(p0, "estimator")         <- "count_median"
    return(p0)
  }

  # -- Pass 2: profile from month-to-level ratios ------------------------------
  # Each index is the median, across years, of that month's count divided by
  # its own year's level. Dividing before pooling is what keeps a between-year
  # difference from being read as a seasonal one: a peak month observed only in
  # a quiet year, and a trough month observed only in an epidemic year, would
  # otherwise flatten the profile towards each other.
  #
  # A year's level cannot be read off an incomplete year directly, since the
  # mean of whichever months were reported is biased by which months those are.
  # It is estimated the same way as in estimate_level_ratio_scaled(): the sum of
  # the observed counts over the sum of the provisional seasonal weights for
  # exactly those months.
  lev <- vapply(split(seq_len(nrow(df)), df$y), function(idx) {
    den <- sum(p0[df$m[idx]], na.rm = TRUE)
    if (!is.finite(den) || den <= 0) NA_real_ else sum(df$v[idx]) / den
  }, numeric(1))

  df$lev <- lev[as.character(df$y)]
  usable <- is.finite(df$lev) & df$lev > 0
  if (sum(usable) < min_months ||
      dplyr::n_distinct(df$m[usable]) < min_calendar_months) {
    attr(p0, "n_calendar_months") <- n_cal
    attr(p0, "estimator")         <- "count_median"
    return(p0)
  }

  p1 <- normalise(monthly_median(df$v[usable] / df$lev[usable], df$m[usable]))
  if (is.null(p1)) {
    attr(p0, "n_calendar_months") <- n_cal
    attr(p0, "estimator")         <- "count_median"
    return(p0)
  }

  attr(p1, "n_calendar_months") <- n_cal
  attr(p1, "estimator")         <- "ratio_median"
  p1
}


# ============================================================================
# 10.C2 -- estimate_level_ratio_scaled
# ============================================================================
#' District seasonal pattern of year `ano` (12 indices averaging one) from the
#' monthly comparator (Ano, Mes, v, n_us), or NULL when the year does not have
#' all twelve months with at least `min_us` facilities (A, B, C).
forma_distrito_ano <- function(mensual, ano, min_us = MIN_COMPARATOR_FACILITIES) {
  if (is.null(mensual) || is.na(ano)) return(NULL)
  x <- mensual[mensual$Ano == ano & !is.na(mensual$v), , drop = FALSE]
  x <- x[order(x$Mes), , drop = FALSE]
  if (nrow(x) != 12 || !all(x$Mes == 1:12) || any(x$n_us < min_us)) return(NULL)
  if (!is.finite(mean(x$v)) || mean(x$v) <= 0) return(NULL)
  x$v / mean(x$v)
}

estimate_level_ratio_scaled <- function(fac_values,
                                        fac_years,
                                        target_year,
                                        district_values,
                                        district_years,
                                        fac_months        = NULL,
                                        district_n_us     = NULL,
                                        seasonal_profile  = NULL,
                                        borrow_years      = LEVEL_BORROW_YEARS,
                                        min_months_level  = MIN_MONTHS_FOR_LEVEL,
                                        min_comparator_us = MIN_COMPARATOR_FACILITIES,
                                        symmetric         = SYMMETRIC_METHOD1,
                                        weighted_level    = SEASON_WEIGHTED_LEVEL,
                                        thin_rule         = APPLY_THIN_COMPARATOR_RULE,
                                        district_fac_year = NULL,
                                        district_monthly  = NULL) {

  # Every exit point returns the same field names, so callers can read any of
  # them without checking first.
  empty_result <- function(reason) {
    list(level = NA_real_, method = NA_character_, ratio = NA_real_,
         ref_year = NA_integer_,
         n_us_ref = NA_integer_, n_us_target = NA_integer_,
         n_months_ref = NA_integer_, fail_reason = reason)
  }

  if (is.null(fac_months)) fac_months <- rep(NA_integer_, length(fac_values))

  df_fac <- data.frame(v = as.numeric(fac_values),
                       y = as.integer(fac_years),
                       m = as.integer(fac_months))
  df_fac <- df_fac[!is.na(df_fac$v) & df_fac$v >= 0, , drop = FALSE]

  # The comparator count is optional: when it is absent (e.g. a caller that
  # builds a reduced district frame) the thin-comparator rule cannot be
  # evaluated and is skipped rather than guessed.
  if (is.null(district_n_us)) {
    district_n_us <- rep(NA_integer_, length(district_values))
    thin_rule     <- FALSE
  }

  df_dist <- data.frame(v    = as.numeric(district_values),
                        y    = as.integer(district_years),
                        n_us = as.integer(district_n_us))
  df_dist <- df_dist[!is.na(df_dist$v) & df_dist$v >= 0, , drop = FALSE]

  # Level estimator: seasonality-weighted when a profile is available. The
  # weights are the district's pattern of year `yr` when it can be computed,
  # otherwise the typical profile (C).
  level_from <- function(v, m, yr = NA_integer_) {
    if (length(v) == 0) return(NA_real_)
    prof <- seasonal_profile
    if (!is.null(district_monthly)) {
      fa <- forma_distrito_ano(district_monthly, yr, min_comparator_us)
      if (!is.null(fa)) prof <- fa
    }
    if (!weighted_level || is.null(prof) || any(is.na(m)))
      return(mean(v, na.rm = TRUE))
    den <- sum(prof[m], na.rm = TRUE)
    if (!is.finite(den) || den <= 0) return(mean(v, na.rm = TRUE))
    sum(v, na.rm = TRUE) / den
  }

  # -- L(T) = L(k) x R: district-informed ratio scaling ----------------------
  if (symmetric) {
    cand      <- setdiff(seq(target_year - borrow_years,
                             target_year + borrow_years), target_year)
    ref_years <- cand[order(abs(cand - target_year), cand > target_year)]
  } else {
    ref_years <- rev(seq(target_year - borrow_years, target_year - 1))
  }

  saw_thin <- FALSE
  yr_min <- if (nrow(df_dist)) min(df_dist$y) else NA_integer_
  yr_max <- if (nrow(df_dist)) max(df_dist$y) else NA_integer_

  # The gap year is checked once: without an adequate district comparator for
  # the gap year itself there is no ratio to compute, whatever reference year
  # is chosen. Zero facilities counts as thin, not as missing data.
  if (thin_rule) {
    dist_target0 <- df_dist[df_dist$y == target_year, , drop = FALSE]
    if (nrow(dist_target0) < 1 || dist_target0$n_us[1] < min_comparator_us)
      return(empty_result("thin_comparator"))
  }

  for (ref_year in ref_years) {
    dist_ref    <- df_dist[df_dist$y == ref_year,    , drop = FALSE]
    dist_target <- df_dist[df_dist$y == target_year, , drop = FALSE]

    if (nrow(dist_ref) < 1 || nrow(dist_target) < 1) {
      # No district data for that reference year. That is evidence about
      # comparator size only if the year lies inside the observed period;
      # a year outside the study period is simply unavailable.
      if (thin_rule && !is.na(yr_min) &&
          ref_year >= yr_min && ref_year <= yr_max) saw_thin <- TRUE
      next
    }

    if (thin_rule && dist_ref$n_us[1] < min_comparator_us) {
      saw_thin <- TRUE
      next
    }

    mean_ref    <- mean(dist_ref$v,    na.rm = TRUE)
    mean_target <- mean(dist_target$v, na.rm = TRUE)
    n_us_ref    <- dist_ref$n_us[1]
    n_us_target <- dist_target$n_us[1]

    # Only facilities that reported (>= min_months_level months) in BOTH
    # years; the ratio is the change of that same set (D).
    if (!is.null(district_fac_year) && nrow(district_fac_year) > 0) {
      fy  <- district_fac_year
      us1 <- fy$US[fy$Ano == ref_year    & fy$n >= min_months_level]
      us2 <- fy$US[fy$Ano == target_year & fy$n >= min_months_level]
      com <- intersect(us1, us2)
      if (thin_rule && length(com) < min_comparator_us) {
        saw_thin <- TRUE
        next
      }
      r1 <- fy[fy$Ano == ref_year    & fy$US %in% com, , drop = FALSE]
      r2 <- fy[fy$Ano == target_year & fy$US %in% com, , drop = FALSE]
      mean_ref    <- if (sum(r1$n) > 0) sum(r1$s) / sum(r1$n) else NA_real_
      mean_target <- if (sum(r2$n) > 0) sum(r2$s) / sum(r2$n) else NA_real_
      n_us_ref    <- length(com)
      n_us_target <- length(com)
    }

    # Not a comparator-size problem: the next reference year is tried.
    if (!is.finite(mean_ref) || mean_ref == 0) next

    ratio_used <- mean_target / mean_ref   # not capped

    fac_ref <- df_fac[df_fac$y == ref_year, , drop = FALSE]
    if (nrow(fac_ref) < min_months_level) next   # also not comparator size

    return(list(
      level        = level_from(fac_ref$v, fac_ref$m, ref_year) * ratio_used,
      method       = "district_ratio",
      ratio        = ratio_used,
      ref_year     = ref_year,
      n_us_ref     = n_us_ref,
      n_us_target  = n_us_target,
      n_months_ref = nrow(fac_ref),
      fail_reason  = NA_character_
    ))
  }

  # No reference year gave a ratio: the gap year is left empty. If any
  # candidate year was rejected for comparator size, that is the reason
  # recorded.
  empty_result(if (thin_rule && saw_thin) "thin_comparator" else "no_reference_year")
}


# ============================================================================
# 10.C3 -- impute_one_group
# ============================================================================
impute_one_group <- function(d, age_suffix, district_profiles,
                             district_timeseries, district_monthly = NULL,
                             district_fac_year = NULL) {

  N2_col      <- paste0("N2",                  age_suffix)
  gap_col     <- paste0("inactive_structural_", age_suffix)
  fuera_col   <- paste0("fuera_operacion_",     age_suffix)
  N3_col      <- paste0("N3",                  age_suffix)
  imputed_col <- paste0("gap_imputed_",        age_suffix)
  method_col  <- paste0("gap_method_",         age_suffix)
  ratio_col   <- paste0("gap_ratio_",          age_suffix)
  fail_col    <- paste0("gap_fail_",           age_suffix)

  d[[N3_col]]      <- d[[N2_col]]
  d[[imputed_col]] <- FALSE
  d[[method_col]]  <- NA_character_
  d[[ratio_col]]   <- NA_real_
  d[[fail_col]]    <- NA_character_

  gap_rows <- which(d[[gap_col]] == TRUE & d[[fuera_col]] == FALSE)

  # Switch (5): months of whole-district silence are left empty. They are
  # taken out of gap_rows here, so nothing below can fill them, and their
  # reason is recorded whatever else would have happened to the gap.
  sil_col <- paste0("district_silent_", age_suffix)
  if (LEAVE_DISTRICT_SILENCE_UNFILLED && sil_col %in% names(d)) {
    silent_rows <- gap_rows[dplyr::coalesce(d[[sil_col]][gap_rows], FALSE)]
    d[[fail_col]][silent_rows] <- "district_silent"
    gap_rows <- setdiff(gap_rows, silent_rows)
  }
  if (length(gap_rows) == 0) return(d)

  active_rows   <- which(d[[gap_col]] == FALSE & d[[fuera_col]] == FALSE)
  # N2, not N1: in active months N2 equals N1 except where Step 01 classified a
  # short zero as implausible and interpolated it. Reading N1 here would feed
  # those zeros into the profile and the levels as if they were real counts.
  active_vals   <- d[[N2_col]][active_rows]
  active_months <- as.integer(format(d$Fecha[active_rows], "%m"))
  active_years  <- as.integer(as.character(d$Ano[active_rows]))

  n_valid <- sum(!is.na(active_vals))
  if (n_valid < MIN_VALID_MONTHS_FOR_PROFILE) {
    message(sprintf("  [SKIP] %d valid month(s) < %d required. Gap left as NA.",
                    n_valid, MIN_VALID_MONTHS_FOR_PROFILE))
    d[[fail_col]][gap_rows] <- "short_history"
    return(d)
  }

  # District typical seasonal profile: weights the facility's level in a
  # reference year without a district season of its own (C) and is the base
  # of the season of the gap year (ajustar_perfil_ano).
  profile <- district_profiles[[age_suffix]]
  if (is.null(profile)) {
    message("  [WARN] No district profile available. Gap left as NA.")
    d[[fail_col]][gap_rows] <- "no_seasonal_profile"
    return(d)
  }

  # Contract check. Every caller indexes the profile by calendar month
  # (profile[target_month], seasonal_profile[m]), so a vector that is not
  # length 12 and month-aligned would silently assign the wrong month's
  # seasonal index. build_seasonal_profile() guarantees the contract; this
  # guard makes any breach fail loudly rather than bias imputations silently.
  if (length(profile) != 12 || any(is.na(profile))) {
    message("  [WARN] Malformed seasonal profile (length ",
            length(profile), "). Gap left as NA.")
    d[[fail_col]][gap_rows] <- "no_seasonal_profile"
    return(d)
  }

  dist_suffix_col <- paste0("dist_N2", age_suffix)
  n_us_col        <- paste0("n_us_",   age_suffix)
  if (!is.null(district_timeseries) &&
      dist_suffix_col %in% names(district_timeseries)) {
    dist_vals  <- district_timeseries[[dist_suffix_col]]
    dist_years <- district_timeseries$Ano
    # Comparator size for THIS age stratum, needed by the thin-comparator
    # rule. Absent in the reduced district frames some diagnostics build: the
    # rule is then skipped inside estimate_level_ratio_scaled() rather than
    # silently assumed.
    dist_n_us  <- if (n_us_col %in% names(district_timeseries))
      district_timeseries[[n_us_col]] else NULL
  } else {
    dist_vals  <- numeric(0)
    dist_years <- integer(0)
    dist_n_us  <- NULL
  }

  # Facility-year totals of the comparator, for the same-facilities ratio (D).
  fy_age <- if (is.null(district_fac_year)) NULL else district_fac_year[[age_suffix]]

  # Monthly district comparator of this age stratum (A, C).
  mensual_age <- NULL
  if (!is.null(district_monthly) &&
      paste0("dist_N2", age_suffix) %in% names(district_monthly)) {
    mensual_age <- data.frame(Ano  = district_monthly$Ano,
                              Mes  = district_monthly$Mes,
                              v    = district_monthly[[paste0("dist_N2", age_suffix)]],
                              n_us = district_monthly[[paste0("n_us_",   age_suffix)]])
  }

  # Pre-compute level once per unique gap year
  gap_anos_chr     <- as.character(d$Ano[gap_rows])
  gap_years_unique <- unique(as.integer(gap_anos_chr))

  level_cache  <- vector("list", length(gap_years_unique))
  names(level_cache) <- as.character(gap_years_unique)
  failed_years <- integer(0)

  for (yr in gap_years_unique) {
    res <- estimate_level_ratio_scaled(
      fac_values       = active_vals,
      fac_years        = active_years,
      target_year      = yr,
      district_values  = dist_vals,
      district_years   = dist_years,
      fac_months       = active_months,
      district_n_us    = dist_n_us,
      seasonal_profile = profile,
      district_fac_year = fy_age,
      district_monthly = mensual_age
    )
    level_cache[[as.character(yr)]] <- res
    if (is.na(res$level)) failed_years <- c(failed_years, as.integer(yr))
  }

  # The district's seasonal pattern of each gap year (A; NULL = it cannot be
  # computed and the year is left empty, "no_district_season"). The monthly
  # comparator (mensual_age) is built before the levels, which also use it (C).
  perfil_ano <- lapply(stats::setNames(gap_years_unique, gap_years_unique), function(yr)
    if (is.null(mensual_age)) NULL else
      ajustar_perfil_ano(profile, mensual_age, yr))

  if (length(failed_years) > 0 && VERBOSE_LEVEL_WARNINGS) {
    message(sprintf(
      "  [INFO] No level estimate for year(s): %s - %d month(s) left as NA.",
      paste(sort(unique(failed_years)), collapse = ", "),
      sum(as.integer(gap_anos_chr) %in% failed_years)
    ))
  }

  # Apply imputation
  for (i in gap_rows) {
    if (d[[fuera_col]][i]) next

    target_month <- as.integer(format(d$Fecha[i], "%m"))
    yr_key       <- as.character(as.integer(as.character(d$Ano[i])))

    level_result <- level_cache[[yr_key]]
    if (is.na(level_result$level)) {
      d[[fail_col]][i] <- level_result$fail_reason
      next
    }

    # No district season for that year (A), no estimate.
    if (is.null(perfil_ano[[yr_key]])) {
      d[[fail_col]][i] <- "no_district_season"
      next
    }
    perfil_i <- perfil_ano[[yr_key]]
    d[[N3_col]][i]      <- max(0, level_result$level * perfil_i[target_month])
    d[[imputed_col]][i] <- TRUE
    d[[method_col]][i]  <- paste0("district_profile+", level_result$method)
    d[[ratio_col]][i]   <- level_result$ratio
  }

  d
}


# ============================================================================
# 10.C3b -- build_district_comparators
# ============================================================================
# Everything the imputation borrows from a facility's district: the typical
# seasonal profile, the annual series (mean monthly count per active
# facility-month, and the number of active facilities), the monthly series
# behind the seasonal pattern of each year (A, B), and the facility-year
# totals behind the same-facilities ratio (D).
# Production (impute_structural_gaps) and the cross-validation
# (imputar_loo_distrito, also used by 03c) both build it with these functions,
# so they cannot drift apart.
#
# Each age stratum is built from ITS OWN gap flags and its own N2 values. Gap
# detection in Step 01 is age-specific, so a month can be a structural gap for
# one stratum and active for the other; filtering both strata on the under-5
# flags would let 5+ gap-months into the 5+ comparator and drop 5+ active
# months wherever only the under-5 series had a gap. The comparator count
# (n_us_m / n_us_M) is per stratum too, so the thin-comparator rule counts only
# facilities that actually contribute data to that stratum's mean.

#' Active rows for one age stratum: not an edge period, not a structural gap,
#' and a usable N2 value. NA flags count as not active.
active_rows_age <- function(df, sfx) {
  dplyr::coalesce(!df[[paste0("fuera_operacion_",     sfx)]] &
                  !df[[paste0("inactive_structural_", sfx)]], FALSE) &
    !is.na(df[[paste0("N2", sfx)]])
}

#' Annual comparator for one age stratum, grouped by `por` (always ending in
#' Ano). Columns: por..., dist_N2<sfx>, n_us_<sfx>.
comparador_anual_edad <- function(df, sfx, por = "Ano") {
  act <- active_rows_age(df, sfx)
  d   <- as.data.frame(df[act, setdiff(por, "Ano"), drop = FALSE])
  d$Ano <- as.integer(as.character(df$Ano[act]))
  d$US  <- df$US[act]
  d$v   <- as.numeric(df[[paste0("N2", sfx)]][act])
  out <- d %>%
    dplyr::group_by(dplyr::across(dplyr::all_of(por))) %>%
    dplyr::summarise(dist = mean(v), n_us = dplyr::n_distinct(US),
                     .groups = "drop")
  names(out)[names(out) == "dist"] <- paste0("dist_N2", sfx)
  names(out)[names(out) == "n_us"] <- paste0("n_us_",   sfx)
  out
}

#' Monthly comparator for one age stratum (A, B): the same mean per active
#' facility-month as comparador_anual_edad(), but per year AND calendar month.
#' Only the facilities active in all twelve months of each year enter that
#' year, so n_us is the same in every month of the year.
#' Columns: Ano, Mes, dist_N2<sfx>, n_us_<sfx>.
comparador_mensual_edad <- function(df, sfx) {
  act <- active_rows_age(df, sfx)
  d <- data.frame(Ano = as.integer(as.character(df$Ano[act])),
                  Mes = as.integer(format(df$Fecha[act], "%m")),
                  US  = df$US[act],
                  v   = as.numeric(df[[paste0("N2", sfx)]][act]))
  if (nrow(d) > 0) {
    completos <- d %>%
      dplyr::distinct(US, Ano, Mes) %>%
      dplyr::count(US, Ano, name = "n_mes") %>%
      dplyr::filter(n_mes == 12) %>%
      dplyr::select(US, Ano)
    d <- dplyr::semi_join(d, completos, by = c("US", "Ano"))
  }
  out <- d %>%
    dplyr::group_by(Ano, Mes) %>%
    dplyr::summarise(dist = mean(v), n_us = dplyr::n_distinct(US), .groups = "drop")
  names(out)[names(out) == "dist"] <- paste0("dist_N2", sfx)
  names(out)[names(out) == "n_us"] <- paste0("n_us_",   sfx)
  out
}

#' Facility-year totals of active months for one age stratum (D):
#' US, Ano, s (sum of N2), n (active months).
comparador_us_ano_edad <- function(df, sfx) {
  act <- active_rows_age(df, sfx)
  if (!any(act)) return(data.frame(US = character(0), Ano = integer(0), s = numeric(0), n = integer(0)))
  data.frame(US  = df$US[act],
             Ano = as.integer(as.character(df$Ano[act])),
             v   = as.numeric(df[[paste0("N2", sfx)]][act])) %>%
    dplyr::group_by(US, Ano) %>%
    dplyr::summarise(s = sum(v), n = dplyr::n(), .groups = "drop") %>%
    as.data.frame()
}

#' Comparators for ONE district (the facilities in `df`; in production, the
#' district without the facility being imputed), for each age stratum. Returns
#' list(profiles = list(m, M)   typical seasonal profiles,
#'      annual   = data frame with Ano, dist_N2m, n_us_m, dist_N2M, n_us_M,
#'      monthly  = the same per Ano and Mes (A, B),
#'      fac_year = list(m, M)   facility-year totals (D)).
build_district_comparators <- function(df) {
  months <- as.integer(format(df$Fecha, "%m"))
  years  <- as.integer(as.character(df$Ano))
  perfil <- function(sfx) {
    act <- active_rows_age(df, sfx)
    build_seasonal_profile(df[[paste0("N2", sfx)]][act], months[act], years[act])
  }
  list(profiles = list(m = perfil("m"), M = perfil("M")),
       annual   = dplyr::full_join(comparador_anual_edad(df, "m"),
                                   comparador_anual_edad(df, "M"), by = "Ano"),
       monthly  = dplyr::full_join(comparador_mensual_edad(df, "m"),
                                   comparador_mensual_edad(df, "M"),
                                   by = c("Ano", "Mes")),
       fac_year = list(m = comparador_us_ano_edad(df, "m"),
                       M = comparador_us_ano_edad(df, "M")))
}

#' Seasonal pattern of the district in the gap year `ano` (A), S_T: the
#' district's typical profile times the district's anomaly of that year,
#' renormalised, which is the district's shape of that year. Returns NULL (the
#' gap year is then left empty, "no_district_season") when it cannot be
#' computed: no typical profile, a typical profile with a month at zero, or
#' fewer than `min_us` facilities active in all twelve months of that year (B).
#'   perfil_distrito  district typical profile, length 12
#'   mensual          data frame Ano, Mes, v (district mean), n_us, one age group
ajustar_perfil_ano <- function(perfil_distrito, mensual, ano,
                               min_us = MIN_COMPARATOR_FACILITIES) {
  if (is.null(perfil_distrito) || is.null(mensual)) return(NULL)
  if (length(perfil_distrito) != 12 || any(!is.finite(perfil_distrito)) ||
      any(perfil_distrito <= 0)) return(NULL)
  x <- mensual[mensual$Ano == ano & !is.na(mensual$v), , drop = FALSE]
  x <- x[order(x$Mes), , drop = FALSE]
  if (nrow(x) != 12 || !all(x$Mes == 1:12) || any(x$n_us < min_us)) return(NULL)
  if (!is.finite(mean(x$v)) || mean(x$v) <= 0) return(NULL)
  forma_ano <- x$v / mean(x$v)                 # district's shape in year `ano`
  anomalia  <- forma_ano / perfil_distrito     # A(T, m): 1 = typical month
  ajustado  <- as.numeric(perfil_distrito[1:12]) * anomalia
  if (!is.finite(mean(ajustado)) || mean(ajustado) <= 0) return(NULL)
  ajustado / mean(ajustado)
}

#' Flags the district-months in which no facility of the district that was in
#' operation reported: every operating facility inside a structural gap, per
#' age group. Adds district_silent_m / district_silent_M (switch (5)).
marcar_silencio_distrital <- function(df) {
  for (ag in c("m", "M")) {
    fu  <- paste0("fuera_operacion_", ag)
    ga  <- paste0("inactive_structural_", ag)
    col <- paste0("district_silent_", ag)
    sil <- df %>%
      dplyr::filter(!dplyr::coalesce(.data[[fu]], FALSE)) %>%
      dplyr::group_by(Provincia, Distrito, Fecha) %>%
      dplyr::summarise(.sil = all(dplyr::coalesce(.data[[ga]], FALSE)),
                       .groups = "drop")
    df[[col]] <- NULL
    df <- df %>%
      dplyr::left_join(sil, by = c("Provincia", "Distrito", "Fecha")) %>%
      dplyr::mutate(.sil = dplyr::coalesce(.sil, FALSE))
    names(df)[names(df) == ".sil"] <- col
  }
  df
}


# ============================================================================
# 10.C4 -- impute_structural_gaps
# ============================================================================
impute_structural_gaps <- function(df_processed) {

  cat("\n=== STRUCTURAL GAP IMPUTATION (N2 -> N3) ===\n")
  cat(sprintf("  Min valid months for profile : %d\n",
              MIN_VALID_MONTHS_FOR_PROFILE))
  cat("  Edge gaps (fuera_operacion)  : NEVER imputed\n")
  cat(sprintf("  Whole-district silence       : %s\n",
              if (LEAVE_DISTRICT_SILENCE_UNFILLED) "left empty" else "imputed"))
  cat("  Seasonal pattern of gap year : district season of the gap year\n\n")

  # Months in which no operating facility of the district reported (switch 5).
  df_processed <- marcar_silencio_distrital(df_processed)

  # Each facility with a structural gap gets the comparators of its district
  # (seasonal profiles, annual and monthly series, facility-year totals, per
  # age stratum) built from the OTHER facilities of the district (D).
  # Facilities without a gap need none.
  district_frames <- split(df_processed,
                           paste(df_processed$Provincia, df_processed$Distrito, sep = "___"))

  # Main imputation loop
  cat("Imputing by facility...\n")
  result <- df_processed %>%
    group_by(Provincia, Distrito, US) %>%
    arrange(Fecha) %>%
    group_modify(function(.x, .y) {
      has_gap <- any(dplyr::coalesce(.x$inactive_structural_m & !.x$fuera_operacion_m, FALSE) |
                     dplyr::coalesce(.x$inactive_structural_M & !.x$fuera_operacion_M, FALSE))
      comp <- NULL
      if (has_gap) {
        df_d <- district_frames[[paste(.y$Provincia, .y$Distrito, sep = "___")]]
        comp <- build_district_comparators(df_d[df_d$US != .y$US, , drop = FALSE])
      }
      dist_prof    <- if (is.null(comp)) list(m = NULL, M = NULL) else comp$profiles
      dist_ts      <- if (is.null(comp)) NULL else comp$annual
      dist_mes     <- if (is.null(comp)) NULL else comp$monthly

      dist_fy      <- if (is.null(comp)) NULL else comp$fac_year
      .x <- impute_one_group(.x, "m", dist_prof, dist_ts, dist_mes, dist_fy)
      .x <- impute_one_group(.x, "M", dist_prof, dist_ts, dist_mes, dist_fy)
      .x
    }) %>%
    ungroup()

  # Console summary
  n_edge_m    <- sum(result$fuera_operacion_m,     na.rm = TRUE)
  n_edge_M    <- sum(result$fuera_operacion_M,     na.rm = TRUE)
  n_struct_m  <- sum(result$inactive_structural_m, na.rm = TRUE)
  n_struct_M  <- sum(result$inactive_structural_M, na.rm = TRUE)
  n_imputed_m <- sum(result$gap_imputed_m,         na.rm = TRUE)
  n_imputed_M <- sum(result$gap_imputed_M,         na.rm = TRUE)

  cat(sprintf("\nImputation complete:\n"))
  cat(sprintf("  Edge gaps (never imputed)  : %6d (u5) / %6d (5+)\n",
              n_edge_m, n_edge_M))
  cat(sprintf("  Internal gaps (candidate)  : %6d (u5) / %6d (5+)\n",
              n_struct_m, n_struct_M))
  cat(sprintf("  Successfully imputed       : %6d (u5) / %6d (5+)\n",
              n_imputed_m, n_imputed_M))
  cat(sprintf("  Left as NA                 : %6d (u5) / %6d (5+)\n",
              n_struct_m - n_imputed_m, n_struct_M - n_imputed_M))
  cat("\nWhy gap-months were left as NA (under-5):\n")
  print(result %>% filter(!is.na(gap_fail_m)) %>% count(gap_fail_m, sort = TRUE))

  result
}


# ============================================================================
# 10.C5 -- summarise_gap_imputation
# ============================================================================
summarise_gap_imputation <- function(df_n3) {
  df_n3 %>%
    group_by(Provincia) %>%
    summarise(
      Edge_rows_m       = sum(fuera_operacion_m,      na.rm = TRUE),
      Edge_rows_M       = sum(fuera_operacion_M,      na.rm = TRUE),
      Gap_rows_m        = sum(inactive_structural_m,  na.rm = TRUE),
      Gap_rows_M        = sum(inactive_structural_M,  na.rm = TRUE),
      Imputed_m         = sum(gap_imputed_m,          na.rm = TRUE),
      Imputed_M         = sum(gap_imputed_M,          na.rm = TRUE),
      Pct_covered_m     = round(100 * Imputed_m / pmax(Gap_rows_m, 1), 1),
      Pct_covered_M     = round(100 * Imputed_M / pmax(Gap_rows_M, 1), 1),
      Median_ratio_m    = round(median(gap_ratio_m[!is.na(gap_ratio_m)],
                                       na.rm = TRUE), 2),
      Added_cases_m     = round(sum(N3m - coalesce(N2m, 0), na.rm = TRUE)),
      Added_cases_M     = round(sum(N3M - coalesce(N2M, 0), na.rm = TRUE)),
      .groups = "drop"
    ) %>%
    arrange(desc(Gap_rows_m + Gap_rows_M))
}


# ============================================================================
# 10.C5b -- select_cv_facilities
# ============================================================================
select_cv_facilities <- function(df_processed,
                                 completeness_threshold = 0.95,
                                 min_valid              = CV_MIN_VALID_MONTHS,
                                 over_lifespan          = CV_COMPLETENESS_OVER_LIFESPAN) {
  df_processed %>%
    group_by(US, Distrito, Provincia) %>%
    summarise(
      meses_activos = if (over_lifespan) sum(!fuera_operacion_m) else dplyr::n(),
      n_valid_m     = sum(!is.na(N2m) & !inactive_structural_m &
                            !fuera_operacion_m),
      .groups = "drop"
    ) %>%
    mutate(pct_valid_m = n_valid_m / pmax(meses_activos, 1)) %>%
    filter(pct_valid_m > completeness_threshold,
           n_valid_m   >= min_valid)
}


# Metrics of one age group of the N3 cross-validation, as one-row data frame
# with the suffix given (e.g. "_M": n_obs_M, Spearman_M, ...). Same formulas as
# the under-5 columns of cross_validate_gap_imputation().
columnas_cv_edad <- function(truth, pred, sufijo) {
  n  <- length(truth)
  ok <- n > 1 && isTRUE(stats::sd(truth) > 0) && isTRUE(stats::sd(pred) > 0)
  out <- data.frame(
    n_obs            = n,
    Mean_true        = if (n) round(mean(truth), 1) else NA_real_,
    Spearman         = if (ok) round(stats::cor(truth, pred, method = "spearman"), 3) else NA_real_,
    MAE              = if (n) round(mean(abs(pred - truth)), 1) else NA_real_,
    RMSE             = if (n) round(sqrt(mean((pred - truth)^2)), 1) else NA_real_,
    Bias_pct         = if (n && sum(truth) > 0) round((sum(pred) - sum(truth)) / sum(truth) * 100, 1) else NA_real_,
    Within_10pct     = if (n) round(mean(abs(pred - truth) / (truth + 1) <= 0.10) * 100, 1) else NA_real_,
    Within_25pct     = if (n) round(mean(abs(pred - truth) / (truth + 1) <= 0.25) * 100, 1) else NA_real_)
  names(out) <- paste0(names(out), sufijo)
  out
}

# ============================================================================
# 10.C6 -- cross_validate_gap_imputation
# ============================================================================
cross_validate_gap_imputation <- function(df_processed,
                                          completeness_threshold = 0.95,
                                          gap_lengths = c(4, 6),
                                          seed        = 42,
                                          sample_prop = 0.20,
                                          n_placements = 1) {

  set.seed(seed)
  cat("\n=== CROSS-VALIDATION: STRUCTURAL GAP IMPUTATION ===\n\n")

  # Well-formed "no data" row: used whenever a gap length ends up with zero
  # evaluable observations (no eligible facilities at all, or none of the
  # sampled facilities produced a usable simulated gap). Returning a row with
  # n_obs = 0 and NA metrics -- instead of silently dropping the gap length,
  # or NULL for the whole function -- keeps every downstream consumer working
  # with a data.frame that always has the expected columns, so they never
  # crash on "unknown column"; they just see NA and can/should report that
  # explicitly instead of silently claiming "no bias detected".
  empty_cv_row <- function(gl) {
    cbind(data.frame(
      Gap_Length       = gl,
      n_obs            = 0L,
      Mean_true_m      = NA_real_,
      Spearman_m       = NA_real_,
      MAE_m            = NA_real_,
      RMSE_m           = NA_real_,
      Bias_m_pct       = NA_real_,
      Within_10pct     = NA_real_,
      Within_25pct     = NA_real_
    ), columnas_cv_edad(numeric(0), numeric(0), "_M"),
       columnas_cv_edad(numeric(0), numeric(0), "_both"))
  }

  # -- Eligible facilities and stratified sample (shared with 03c) -----------
  muestra <- seleccionar_muestra_cv(df_processed,
                                    completeness_threshold = completeness_threshold,
                                    sample_prop            = sample_prop)
  hfs_ok  <- muestra$hfs_ok
  hfs_val <- muestra$hfs_val

  if (nrow(hfs_ok) == 0) {
    cat("No high-completeness facilities found.\n")
    results <- dplyr::bind_rows(lapply(gap_lengths, empty_cv_row))
    cat("\n=== Cross-validation summary ===\n")
    print(results)
    return(invisible(results))
  }

  cat("Facilities eligible (>", completeness_threshold * 100,
      "% complete):", nrow(hfs_ok), "\n")
  cat(sprintf("Facilities selected (%.0f%% stratified sample): %d\n\n",
              sample_prop * 100, nrow(hfs_val)))

  # Collector for the per-gap-length evaluation samples (the withheld true
  # values and their reconstructions). Exported as an attribute of the result
  # so 03b can bootstrap confidence intervals for the CV metrics without
  # re-running the imputation. An environment is used rather than a list +
  # `<<-` because complex assignment with `<<-` inside the lapply closure is
  # fragile; an environment is mutated by reference and found by ordinary
  # lexical scoping.
  eval_env <- new.env()
  eval_env_edad <- new.env()   # <5, 5+ and both, long format

  # Leave-one-out district comparators do not depend on the gap length, so
  # each is built once (from the full panel) and reused across gap lengths.
  comp_cache <- new.env()

  results_list <- lapply(gap_lengths, function(gl) {
    cat(sprintf("  Simulating %d-month gaps (%d placement(s))...\n", gl, n_placements))

    # -- Simulated gaps, N2 input and leave-one-out imputation ----------------
    # The same three steps as every benchmark in 03c (functions below), so the
    # validation and the benchmarks always score the same kind of gap. Each
    # placement puts one new simulated gap in every sampled facility; the
    # placements are stacked and told apart by `placement`.
    por_colocacion <- lapply(seq_len(n_placements), function(k) {
      sim <- simular_huecos_cv(df_processed, hfs_val, gl)
      imp <- imputar_loo_distrito(preparar_n2_simulado(sim), df_processed,
                                  edades = c("m", "M"), cache = comp_cache)
      list(sim = dplyr::mutate(sim, placement = k),
           imp = dplyr::mutate(imp, placement = k))
    })
    df_sim     <- dplyr::bind_rows(lapply(por_colocacion, `[[`, "sim"))
    df_imputed <- dplyr::bind_rows(lapply(por_colocacion, `[[`, "imp"))

    # -- Evaluate imputed vs withheld true values --------------------------------
    df_eval <- df_imputed %>%
      filter(simulated_gap == TRUE, gap_imputed_m == TRUE,
             !is.na(N2m_true), !is.na(N3m))

    assign(as.character(gl), dplyr::mutate(df_eval, Gap_Length = gl),
           envir = eval_env)

    # The same simulated gaps scored for >=5 (where the >=5
    # truth is reliable, see simular_huecos_cv) and for both age groups
    # combined (months scored in both, truth and estimate summed), the unit of
    # the N2 rows of Table 1.
    df_eval_M <- df_imputed %>%
      filter(simulated_gap == TRUE, dplyr::coalesce(truth_ok_M, FALSE),
             gap_imputed_M == TRUE, !is.na(N2M_true), !is.na(N3M))
    df_eval_both <- df_eval %>%
      dplyr::semi_join(df_eval_M, by = c("Provincia", "Distrito", "US", "Fecha", "placement"))
    assign(as.character(gl), dplyr::bind_rows(
      df_eval      %>% dplyr::transmute(Provincia, Distrito, US, Fecha, placement, Gap_Length = gl,
                                        age = "<5", truth = N2m_true, pred = N3m),
      df_eval_M    %>% dplyr::transmute(Provincia, Distrito, US, Fecha, placement, Gap_Length = gl,
                                        age = "5+", truth = N2M_true, pred = N3M),
      df_eval_both %>% dplyr::transmute(Provincia, Distrito, US, Fecha, placement, Gap_Length = gl,
                                        age = "Both", truth = N2m_true + N2M_true, pred = N3m + N3M)),
      envir = eval_env_edad)
    cat(sprintf("  Gap %d: >=5 gap-months scored %d, both age groups %d\n",
                gl, nrow(df_eval_M), nrow(df_eval_both)))

    if (nrow(df_eval) == 0) {
      cat(sprintf("  [WARN] No evaluable rows for gap length %d.\n", gl))

      # -- Attrition diagnostic: WHY did every simulated gap fail? ------------
      # Two very different failure points look identical from the outside
      # ("no evaluable rows"), so tell them apart explicitly instead of
      # leaving it a mystery:
      #   (a) the facility never got a simulated gap placed at all (no long
      #       enough clean run of active months for this gap length), or
      #   (b) a gap WAS placed but impute_one_group() could not reconstruct
      #       it (gap_fail_m records why: thin_comparator, short_history,
      #       no_seasonal_profile, no_reference_year, no_district_season).
      us_with_room <- df_sim %>% dplyr::filter(simulated_gap) %>%
        dplyr::pull(US) %>% unique()
      cat(sprintf(
        "    Facilities with room to place a %d-month gap: %d / %d sampled\n",
        gl, length(us_with_room), dplyr::n_distinct(df_sim$US)))

      if (length(us_with_room) > 0) {
        reason_tbl <- df_imputed %>%
          dplyr::filter(simulated_gap == TRUE) %>%
          dplyr::mutate(reason = dplyr::case_when(
            gap_imputed_m & !is.na(N2m_true) & !is.na(N3m) ~ "evaluated",
            gap_imputed_m ~ "reconstructed_but_missing_truth_or_N3",
            TRUE ~ dplyr::coalesce(gap_fail_m, "unknown")
          )) %>%
          dplyr::count(reason, sort = TRUE)
        cat("    Reason breakdown (gap-months, not facilities):\n")
        print(as.data.frame(reason_tbl))
      } else {
        cat(sprintf(
          "    None of the sampled facilities had a clean enough run to place a %d-month gap at all.\n",
          gl))
      }

      return(empty_cv_row(gl))
    }

    cat(sprintf("  Gap %d: %d observations evaluated.\n", gl, nrow(df_eval)))

    # -- Performance metrics -----------------------------------------------------
    data.frame(
      Gap_Length       = gl,
      n_obs            = nrow(df_eval),
      Mean_true_m      = round(mean(df_eval$N2m_true), 1),
      Spearman_m       = if (sd(df_eval$N2m_true) == 0 ||
                             sd(df_eval$N3m)       == 0) NA_real_
                         else round(cor(df_eval$N2m_true, df_eval$N3m,
                                        method = "spearman"), 3),
      MAE_m            = round(mean(abs(df_eval$N3m - df_eval$N2m_true)), 1),
      RMSE_m           = round(sqrt(mean((df_eval$N3m - df_eval$N2m_true)^2)), 1),
      Bias_m_pct       = round((sum(df_eval$N3m) - sum(df_eval$N2m_true)) /
                                 sum(df_eval$N2m_true) * 100, 1),
      Within_10pct     = round(mean(
        abs(df_eval$N3m - df_eval$N2m_true) / (df_eval$N2m_true + 1) <= 0.10
      ) * 100, 1),
      Within_25pct     = round(mean(
        abs(df_eval$N3m - df_eval$N2m_true) / (df_eval$N2m_true + 1) <= 0.25
      ) * 100, 1)
    ) %>% cbind(
      columnas_cv_edad(df_eval_M$N2M_true, df_eval_M$N3M, "_M"),
      columnas_cv_edad(df_eval_both$N2m_true + df_eval_both$N2M_true,
                       df_eval_both$N3m + df_eval_both$N3M, "_both"))
  })

  results <- dplyr::bind_rows(results_list)

  # Attach the evaluation samples. Sorted by gap length so the row order is
  # reproducible between runs (as.list on an environment returns hash order).
  eval_list <- as.list(eval_env)
  if (length(eval_list) > 0)
    eval_list <- eval_list[order(as.numeric(names(eval_list)))]
  attr(results, "eval_data") <- dplyr::bind_rows(eval_list)
  eval_edad <- as.list(eval_env_edad)
  if (length(eval_edad) > 0)
    eval_edad <- eval_edad[order(as.numeric(names(eval_edad)))]
  attr(results, "eval_data_by_age") <- dplyr::bind_rows(eval_edad)

  # Metrics of each placement separately (age group x gap length x placement),
  # to show how much they move with where the simulated gaps fall.
  ev <- attr(results, "eval_data_by_age")
  attr(results, "by_placement") <- if (nrow(ev) == 0) NULL else
    ev %>%
      dplyr::group_by(age, Gap_Length, placement) %>%
      dplyr::group_modify(~ columnas_cv_edad(.x$truth, .x$pred, "")) %>%
      dplyr::ungroup() %>%
      as.data.frame()

  cat("\n=== Cross-validation summary ===\n")
  print(results)
  invisible(results)
}


# ============================================================================
# 10.C7 -- shared cross-validation building blocks (also used by 03c)
# ============================================================================

# ----------------------------------------------------------------------------
# Shared cross-validation building blocks
# ----------------------------------------------------------------------------
# cross_validate_gap_imputation() here and the benchmarks in
# 03c_robustness_checks.Rmd all simulate gaps the same way. These four
# functions are that common procedure, written once, so a given seed produces
# the same simulated gaps in every script.

#' Eligible facilities (select_cv_facilities) and a sample stratified by
#' province. Returns list(hfs_ok, hfs_val).
seleccionar_muestra_cv <- function(df_processed,
                                   completeness_threshold = 0.95,
                                   sample_prop            = 0.20,
                                   min_valid              = CV_MIN_VALID_MONTHS) {
  hfs_ok <- select_cv_facilities(df_processed,
                                 completeness_threshold = completeness_threshold,
                                 min_valid              = min_valid)
  if (nrow(hfs_ok) == 0) return(list(hfs_ok = hfs_ok, hfs_val = hfs_ok))
  hfs_val <- hfs_ok %>%
    group_by(Provincia) %>%
    slice_sample(prop = sample_prop, replace = FALSE) %>%
    ungroup()
  list(hfs_ok = hfs_ok, hfs_val = hfs_val)
}

#' One simulated interior gap of `gl` months per sampled facility, placed only
#' over months whose reported value was used unmodified (see below), so the
#' withheld truth is an observed count: N1 = N2 there. The true values are
#' kept in N2m_true / N2M_true and the gap months are flagged simulated_gap.
#' Facilities with no room for the gap are returned unchanged.
#' semi_join on all three columns, not `US %in% hfs_val$US`: a facility name
#' is NOT unique across districts.
simular_huecos_cv <- function(df_processed, hfs_val, gl) {
  df_processed %>%
    dplyr::semi_join(hfs_val, by = c("US", "Distrito", "Provincia")) %>%
    group_by(US, Distrito, Provincia) %>%
    arrange(Fecha) %>%
    group_modify(function(.x, .y) {
      n <- nrow(.x)
      # The simulated gap is placed only where EVERY month of it holds an
      # observed value that no stage of the pipeline modified: in operation,
      # not a structural gap, and not a short zero that N2 interpolated
      # (Fixed_m). There N1 = N2 = the reported value, so the withheld truth
      # is an observation, not an earlier estimate.
      fiable <- !.x$inactive_structural_m & !.x$fuera_operacion_m &
                !dplyr::coalesce(.x$Fixed_m, FALSE) & !is.na(.x$N1m)
      ok_start <- vapply(seq_len(n), function(s)
        s + gl - 1 <= n && all(fiable[s:(s + gl - 1)]), logical(1))
      candidates <- which(ok_start)
      candidates <- candidates[
        candidates >  (gl + MIN_MONTHS_FOR_LEVEL) &
        candidates <= (n  - gl - MIN_MONTHS_FOR_LEVEL)
      ]
      if (length(candidates) == 0) {
        return(.x %>% mutate(simulated_gap = FALSE,
                             N2m_true = N2m, N2M_true = N2M, truth_ok_M = FALSE))
      }
      start_i <- candidates[sample.int(length(candidates), 1)]
      gap_idx <- start_i:(start_i + gl - 1)

      # The gap is placed where the under-5 value is reliable (above). The >=5
      # value of the same months is scored only where it is reliable too: in
      # operation, outside structural gaps, not interpolated in Stage 2, N1
      # available. No random number is drawn here, so the >=5 scoring does not
      # change where the gaps fall.
      fiable_M <- !.x$inactive_structural_M & !.x$fuera_operacion_M &
                  !dplyr::coalesce(.x$Fixed_M, FALSE) & !is.na(.x$N1M)
      .x$truth_ok_M <- FALSE
      .x$truth_ok_M[gap_idx] <- fiable_M[gap_idx]

      # N1 is masked too, so no column of the simulated gap leaks the answer.
      .x$N2m_true <- .x$N2m
      .x$N2M_true <- .x$N2M
      .x$N1m[gap_idx] <- NA
      .x$N1M[gap_idx] <- NA
      .x$N2m[gap_idx] <- NA
      .x$N2M[gap_idx] <- NA
      .x$inactive_structural_m[gap_idx] <- TRUE
      .x$inactive_structural_M[gap_idx] <- TRUE
      .x$fuera_operacion_m[gap_idx]     <- FALSE
      .x$fuera_operacion_M[gap_idx]     <- FALSE
      .x$simulated_gap                   <- FALSE
      .x$simulated_gap[gap_idx]          <- TRUE
      .x
    }) %>%
    ungroup()
}

#' N2 input for the simulated panel. N2 is kept as produced by Step 01 (short
#' implausible zeros interpolated); only structural gaps, real or simulated,
#' are forced to NA. Rebuilding N2 from N1 here would discard Step 01's
#' interpolation and validate on a different series from the one production
#' imputes from.
preparar_n2_simulado <- function(df_sim) {
  df_sim %>%
    mutate(
      N2m = if_else(inactive_structural_m, NA_real_, N2m),
      N2M = if_else(inactive_structural_M, NA_real_, N2M)
    )
}

#' N3 imputation of the simulated gaps with the same district comparator as
#' production: the comparators (annual and monthly series, seasonal profile,
#' facility-year totals) are built from the other facilities of the district.
#'
#' The comparators come from the FULL panel (`df_panel`, normally
#' df_processed: every other facility of the district), not from df_sim_n2,
#' which holds only the sampled facilities. Built from the sample, the
#' comparator would have 0-2 facilities in most districts and nearly every gap
#' would be left empty by the thin-comparator rule, so the validation would
#' not be testing the method at all.
#'
#' `edades` = c("m", "M") for both age groups, "m" for under-5 only. `cache`
#' is an environment reused across calls (e.g. across gap lengths), so each
#' facility's comparator is built once.
imputar_loo_distrito <- function(df_sim_n2, df_panel, edades = c("m", "M"),
                                 cache = new.env()) {

  # Full-panel frames of the districts that contain a simulated gap only.
  df_val_districts <- df_panel %>%
    dplyr::semi_join(df_sim_n2 %>% dplyr::filter(simulated_gap) %>%
                       dplyr::distinct(Provincia, Distrito),
                     by = c("Provincia", "Distrito"))
  district_frames <- split(
    df_val_districts,
    paste(df_val_districts$Provincia, df_val_districts$Distrito, sep = "___")
  )

  df_sim_n2 %>%
    group_by(Provincia, Distrito, US) %>%
    group_modify(function(.x, .y) {

      # Facilities with no simulated gap are returned with N3 = N2.
      if (!any(.x$simulated_gap, na.rm = TRUE)) {
        for (ag in edades) {
          n2 <- .x[[paste0("N2", ag)]]
          .x[[paste0("N3", ag)]]          <- n2
          .x[[paste0("gap_imputed_", ag)]] <- FALSE
          .x[[paste0("gap_method_", ag)]]  <- NA_character_
          .x[[paste0("gap_ratio_", ag)]]   <- NA_real_
        }
        return(.x)
      }

      # District comparators excluding the current facility, from the full
      # panel, as in production. If the district has no other facility they
      # are empty and the gap is left as NA.
      district_key <- paste(.y$Provincia, .y$Distrito, sep = "___")
      fac_key      <- paste(district_key, .y$US, sep = "___")
      df_dist <- district_frames[[district_key]]
      df_dist <- if (is.null(df_dist)) df_panel[0, ] else
        df_dist[df_dist$US != .y$US, , drop = FALSE]
      comp <- cache[[fac_key]]
      if (is.null(comp)) {
        comp <- build_district_comparators(df_dist)
        assign(fac_key, comp, envir = cache)
      }

      for (ag in edades)
        .x <- impute_one_group(d = .x, age_suffix = ag,
                               district_profiles   = comp$profiles,
                               district_timeseries = comp$annual,
                               district_monthly    = comp$monthly,
                               district_fac_year   = comp$fac_year)
      .x
    }) %>%
    ungroup()
}

#' Accuracy of one reconstruction column against the withheld truth, on the
#' simulated gap months. `truth_col` = N2m_true (under-5, the default) or a
#' combined column such as N2b_true (both age groups, as in Table 1). Used by
#' every benchmark in 03c.
metricas_metodo <- function(df, pred_col, method_label, gl, truth_col = "N2m_true") {
  d <- df %>%
    filter(simulated_gap == TRUE, !is.na(.data[[truth_col]]), !is.na(.data[[pred_col]]))
  if (nrow(d) == 0) return(NULL)
  pred  <- d[[pred_col]]
  truth <- d[[truth_col]]
  data.frame(
    Method       = method_label,
    Gap_Length   = gl,
    n_obs        = nrow(d),
    Spearman     = if (sd(truth) == 0 || sd(pred) == 0) NA_real_
                   else round(cor(truth, pred, method = "spearman"), 3),
    MAE          = round(mean(abs(pred - truth)), 1),
    RMSE         = round(sqrt(mean((pred - truth)^2)), 1),
    Bias_pct     = round((sum(pred) - sum(truth)) / sum(truth) * 100, 1),
    Within_10pct = round(mean(abs(pred - truth) / (truth + 1) <= 0.10) * 100, 1),
    Within_25pct = round(mean(abs(pred - truth) / (truth + 1) <= 0.25) * 100, 1)
  )
}

#' Three naive reconstructions of the simulated gaps, from N2, for age group
#' `ag` ("m" = under-5, the default; "M" = >=5):
#'   N2<ag>_locf  last valid value before the gap, carried forward
#'   N2<ag>_mMean the facility's own mean for that calendar month
#'   N2<ag>_aMean the facility's own mean over all valid months
baselines_ingenuos <- function(df_sim_n2, ag = "m") {
  n2  <- paste0("N2", ag)
  c_l <- paste0(n2, "_locf"); c_m <- paste0(n2, "_mMean"); c_a <- paste0(n2, "_aMean")
  df_sim_n2 %>%
    group_by(Provincia, Distrito, US) %>%
    arrange(Fecha) %>%
    group_modify(function(.x, .y) {

      v <- .x[[n2]]
      .x[[c_l]] <- v
      .x[[c_m]] <- v
      .x[[c_a]] <- v

      if (!any(.x$simulated_gap, na.rm = TRUE)) return(.x)

      gap_idx <- which(.x$simulated_gap)
      active  <- !.x[[paste0("inactive_structural_", ag)]] &
                 !.x[[paste0("fuera_operacion_", ag)]] & !is.na(v)

      pre_idx  <- which(active & seq_len(nrow(.x)) < min(gap_idx))
      .x[[c_l]][gap_idx] <- if (length(pre_idx) > 0) v[max(pre_idx)] else NA_real_

      target_months <- as.integer(format(.x$Fecha[gap_idx], "%m"))
      all_months    <- as.integer(format(.x$Fecha, "%m"))
      for (k in seq_along(gap_idx)) {
        same_month_vals <- v[active & all_months == target_months[k]]
        .x[[c_m]][gap_idx[k]] <- if (length(same_month_vals) > 0)
          mean(same_month_vals, na.rm = TRUE) else NA_real_
      }

      annual_mean <- mean(v[active], na.rm = TRUE)
      .x[[c_a]][gap_idx] <- if (is.nan(annual_mean)) NA_real_ else annual_mean

      .x
    }) %>%
    ungroup()
}


# ============================================================================
# 10.C8 -- apply_gap_contiguity_rule
# ============================================================================
apply_gap_contiguity_rule <- function(df_n3, age_suffixes = c("m", "M")) {

  d        <- df_n3
  d$.rid   <- seq_len(nrow(d))
  huecos_all <- list()

  for (ag in age_suffixes) {

    ina_col  <- paste0("inactive_structural_", ag)
    fue_col  <- paste0("fuera_operacion_",     ag)
    imp_col  <- paste0("gap_imputed_",         ag)
    N3_col   <- paste0("N3", ag)
    N2_col   <- paste0("N2", ag)
    met_col  <- paste0("gap_method_",  ag)
    rat_col  <- paste0("gap_ratio_",   ag)
    fail_col <- paste0("gap_fail_",    ag)

    if (!all(c(ina_col, fue_col, imp_col, N3_col) %in% names(d))) next

    tmp <- data.frame(
      .rid      = d$.rid,
      Provincia = d$Provincia,
      Distrito  = d$Distrito,
      US        = d$US,
      Fecha_num = as.numeric(as.Date(d$Fecha)),
      need      = dplyr::coalesce(d[[ina_col]], FALSE) &
                  !dplyr::coalesce(d[[fue_col]], FALSE),
      obs       = !dplyr::coalesce(d[[ina_col]], FALSE) &
                  !dplyr::coalesce(d[[fue_col]], FALSE),
      filled    = dplyr::coalesce(d[[imp_col]], FALSE),
      # Months of whole-district silence left empty on purpose (switch 5).
      # With switch (6) they count as not reconstructed, so the whole gap is
      # emptied; without it they do not stop the gap from counting as closed.
      silent    = if (LEAVE_DISTRICT_SILENCE_UNFILLED &&
                      paste0("district_silent_", ag) %in% names(d))
                    dplyr::coalesce(d[[paste0("district_silent_", ag)]], FALSE)
                  else FALSE,
      stringsAsFactors = FALSE
    )

    tmp <- tmp %>%
      dplyr::arrange(Provincia, Distrito, US, Fecha_num) %>%
      dplyr::group_by(Provincia, Distrito, US) %>%
      dplyr::mutate(
        .run     = { r <- rle(need); rep(seq_along(r$lengths), r$lengths) },
        hueco_id = ifelse(need, paste(Provincia, Distrito, US, ag, .run,
                                      sep = "||"), NA_character_),
        obs_min  = suppressWarnings(min(Fecha_num[obs])),
        obs_max  = suppressWarnings(max(Fecha_num[obs]))
      ) %>%
      dplyr::ungroup() %>%
      dplyr::filter(need)

    if (nrow(tmp) == 0) next

    huecos <- tmp %>%
      dplyr::group_by(Provincia, Distrito, US, hueco_id) %>%
      dplyr::summarise(
        inicio     = as.Date(min(Fecha_num), origin = "1970-01-01"),
        fin        = as.Date(max(Fecha_num), origin = "1970-01-01"),
        n_months   = dplyr::n(),
        n_filled   = sum(filled),
        n_silent   = sum(silent),
        # Internal = observed data on BOTH sides of the run.
        is_internal = is.finite(obs_min[1]) && is.finite(obs_max[1]) &&
                      obs_min[1] < min(Fecha_num) && obs_max[1] > max(Fecha_num),
        .groups = "drop"
      ) %>%
      dplyr::mutate(
        closes  = n_filled == n_months - n_silent &
                  (!SILENCE_EMPTIES_WHOLE_GAP | n_silent == 0),
        emptied = !(is_internal & closes),
        reason  = dplyr::case_when(
          !emptied     ~ NA_character_,
          !is_internal ~ "edge_gap_no_data_on_one_side",
          SILENCE_EMPTIES_WHOLE_GAP & n_silent > 0 &
            n_filled == n_months - n_silent ~ "gap_with_district_silence",
          TRUE         ~ "gap_not_fully_closed"),
        age = ifelse(ag == "m", "u5", "5+")
      )

    rid_empty <- tmp %>%
      dplyr::inner_join(huecos %>% dplyr::filter(emptied) %>%
                          dplyr::select(hueco_id), by = "hueco_id") %>%
      dplyr::filter(filled) %>%
      dplyr::pull(.rid)

    if (length(rid_empty) > 0) {
      idx <- match(rid_empty, d$.rid)
      d[[N3_col]][idx]  <- d[[N2_col]][idx]
      d[[imp_col]][idx] <- FALSE
      if (met_col  %in% names(d)) d[[met_col]][idx]  <- NA_character_
      if (rat_col  %in% names(d)) d[[rat_col]][idx]  <- NA_real_
      if (fail_col %in% names(d)) d[[fail_col]][idx] <- "whole_gap_rule"
    }

    huecos_all[[ag]] <- huecos
  }

  d$.rid <- NULL
  huecos_all <- dplyr::bind_rows(huecos_all)

  if (nrow(huecos_all) > 0) {
    cat("\n=== WHOLE-GAP RULE (contiguity) ===\n")
    cat(sprintf("  Gaps examined            : %d (internal: %d | edge: %d)\n",
                nrow(huecos_all), sum(huecos_all$is_internal),
                sum(!huecos_all$is_internal)))
    cat(sprintf("  Kept (internal + closed) : %d\n", sum(!huecos_all$emptied)))
    cat(sprintf("  Emptied                  : %d (not closed: %d | district silence: %d | no data on one side: %d)\n",
                sum(huecos_all$emptied),
                sum(huecos_all$reason == "gap_not_fully_closed", na.rm = TRUE),
                sum(huecos_all$reason == "gap_with_district_silence", na.rm = TRUE),
                sum(huecos_all$reason == "edge_gap_no_data_on_one_side", na.rm = TRUE)))
    cat(sprintf("  Silence empties whole gap: %s (switch 6)\n",
                if (SILENCE_EMPTIES_WHOLE_GAP) "yes" else "no"))
    cat(sprintf("  Facility-months that lose N3: %d\n",
                sum(huecos_all$n_filled[huecos_all$emptied])))
  } else {
    cat("\n=== WHOLE-GAP RULE: no structural gaps found. ===\n")
  }

  list(df = d, gaps = huecos_all)
}

# ============================================================================
# 11. CONFIDENCE INTERVALS OF THE CROSS-VALIDATION (used by 02 and 03b)
# ============================================================================
# boot_cluster_ci() gives the 95% intervals of Table 1 for both halves: the
# short-gap interpolation (N2, script 02) and the structural gap imputation
# (N3, script 03b). Nothing is re-imputed: the evaluation rows already
# computed are resampled to measure how much the metrics depend on which
# facilities happened to be drawn.
#
#   * FACILITIES are resampled, not rows. The months of one simulated gap, and
#     the several gaps placed in one facility, share that facility's level and
#     seasonality, so they are not independent observations. The cluster key
#     is the full facility identity: facility names repeat across districts.
#   * The resampling is STRATIFIED BY PROVINCE, as the validation samples were
#     drawn (a fixed share of the eligible facilities of each province). Each
#     replicate keeps the number of facilities of every province. Without the
#     strata a replicate could, by chance, hold more facilities from provinces
#     where the method does better or worse, and the intervals would widen
#     with a source of variation the design does not have. strata = NULL gives
#     the plain cluster bootstrap.
#   * The caller's random-number stream is left as it was, so adding an
#     interval does not change any later random draw of the calling script.
#
# d: one row per evaluated facility-month, with Provincia, Distrito, US and
# the columns named by `truth` and `pred`. Returns one row per metric (rho,
# mae, bias) with the 2.5%, 50% and 97.5% percentiles of B replicates.
boot_cluster_ci <- function(d, truth, pred, strata = "Provincia",
                            B = 2000, seed = 42) {
  had_seed <- exists(".Random.seed", envir = globalenv(), inherits = FALSE)
  if (had_seed) old_seed <- get(".Random.seed", envir = globalenv())
  on.exit({
    if (had_seed) assign(".Random.seed", old_seed, envir = globalenv())
    else if (exists(".Random.seed", envir = globalenv(), inherits = FALSE))
      rm(".Random.seed", envir = globalenv())
  }, add = TRUE)
  set.seed(seed)

  v_true <- d[[truth]]
  v_pred <- d[[pred]]
  cluster <- paste(d$Provincia, d$Distrito, d$US, sep = "||")
  # Clusters in order of appearance, so a given seed always gives the same draws.
  idx_by_cluster <- split(seq_len(nrow(d)), factor(cluster, levels = unique(cluster)))
  ids <- names(idx_by_cluster)
  clusters_by_stratum <- if (is.null(strata)) {
    list(all = ids)
  } else {
    stratum_of <- vapply(idx_by_cluster,
                         function(ix) as.character(d[[strata]][ix[1]]), character(1))
    split(ids, stratum_of)
  }

  reps <- t(vapply(seq_len(B), function(b) {
    drawn <- unlist(lapply(clusters_by_stratum, function(u)
      u[sample.int(length(u), length(u), replace = TRUE)]), use.names = FALSE)
    rows <- unlist(idx_by_cluster[drawn], use.names = FALSE)
    tb <- v_true[rows]; pb <- v_pred[rows]
    c(rho  = suppressWarnings(stats::cor(tb, pb, method = "spearman")),
      mae  = mean(abs(pb - tb)),
      bias = (sum(pb) - sum(tb)) / sum(tb) * 100)
  }, numeric(3)))

  q <- t(apply(reps, 2, stats::quantile, probs = c(0.025, 0.5, 0.975), na.rm = TRUE))
  data.frame(metric = rownames(q),
             lo  = round(q[, 1], 3), med = round(q[, 2], 3), hi = round(q[, 3], 3),
             row.names = NULL)
}

# ============================================================================
# End of functions.R
# ============================================================================
