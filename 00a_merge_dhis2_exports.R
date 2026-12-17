# =============================================================================
# 00a_merge_dhis2_exports.R -- JUNTAR AS EXPORTACOES DO DHIS2 / MERGE THE DHIS2 EXPORTS
# =============================================================================
#
# PT: Junta, num unico ficheiro (df_combinado.xlsx), as exportacoes do DHIS2 em
#     Excel: a pasta MAL (indicadores de malaria) e a pasta SMI_INTER
#     (internamento e SMI). O 00_prepare_databases.Rmd le esse ficheiro
#     (ruta_incidencia_historica). So e preciso correr quando houver uma nova
#     descarga do DHIS2; nao faz parte do correr_todo.R.
#     1. Edite os caminhos do bloco CONFIGURACAO.
#     2. Carregue em "Source".
#     3. Reveja a tabela de colunas em falta (ver abaixo).
#     4. No 00, ponha ruta_incidencia_historica = o ficheiro gravado aqui.
#
# EN: Merges the DHIS2 Excel exports into one file (df_combinado.xlsx): the MAL
#     folder (malaria indicators) and the SMI_INTER folder (admissions and
#     maternal health). 00_prepare_databases.Rmd reads that file
#     (ruta_incidencia_historica). Only needed after a new DHIS2 download; it is
#     not part of correr_todo.R.
#
# Columns missing from a file are filled with 0, not NA, on purpose: it keeps
# every facility on the same columns and avoids breaking the formulas
# downstream. The table printed by columnas_faltantes() shows which file lacks
# which column; it should be empty or nearly so, because a file without, for
# example, the community health worker (APE) columns loses those cases for all
# of its facility-months without warning.
# =============================================================================

library(readxl)
library(dplyr)
library(purrr)
library(writexl)

# =============================================================================
# CONFIGURACAO / CONFIGURATION -- EDIT THE PATHS BELOW
# =============================================================================
carpeta_principal <- "C:/Users/barregui/Downloads/MAL-20251110T071031Z-1-001/MAL"
carpeta_extra     <- "C:/Users/barregui/Downloads/SMI_INTER-20251110T071031Z-1-001/SMI_INTER"
# Folder where df_combinado.xlsx (and .csv) is written.
carpeta_salida    <- "C:/Users/barregui/Desktop/Proyecto/Incidencia/Data Analysis"
# =============================================================================
# END OF CONFIGURATION
# =============================================================================

for (d in c(carpeta_principal, carpeta_extra))
  if (!dir.exists(d)) stop("Pasta nao encontrada / folder not found: ", d,
                           ". Edite o bloco CONFIGURACAO.", call. = FALSE)

# Read and stack every Excel file of a folder.
leer_y_unir_excels <- function(carpeta) {
  archivos <- list.files(path = carpeta, pattern = "\\.xls[x]?$", full.names = TRUE)
  if (length(archivos) == 0) stop("Sem ficheiros Excel em / no Excel files in: ", carpeta, call. = FALSE)

  lista_excels <- map(archivos, function(archivo) {
    tryCatch({
      read_excel(archivo) %>% mutate(origen = basename(archivo))
    }, error = function(e) {
      message("Erro ao ler / error reading: ", archivo); NULL
    })
  }) %>% compact()

  todas_columnas <- Reduce(union, lapply(lista_excels, names))
  map(lista_excels, function(df) {
    faltantes <- setdiff(todas_columnas, names(df))
    if (length(faltantes) > 0) df[faltantes] <- 0
    df %>% select(all_of(todas_columnas))
  }) %>% bind_rows()
}

# Which columns each file lacks. Review this table: it should be empty or
# nearly so.
columnas_faltantes <- function(carpeta) {
  archivos <- list.files(path = carpeta, pattern = "\\.xls[x]?$", full.names = TRUE)
  todas <- lapply(archivos, function(a) names(read_excel(a, n_max = 0)))
  universo <- Reduce(union, todas)
  bind_rows(lapply(seq_along(archivos), function(i)
    tibble(fichero = basename(archivos[i]), falta = setdiff(universo, todas[[i]]))))
}

print(columnas_faltantes(carpeta_principal), n = 100)
print(columnas_faltantes(carpeta_extra), n = 100)

df_principal <- leer_y_unir_excels(carpeta_principal)
df_extra     <- leer_y_unir_excels(carpeta_extra)

# Join by period and organisation unit.
claves <- c("periodname", "organisationunitname",
            "orgunitlevel4", "orgunitlevel3", "orgunitlevel2", "orgunitlevel1")

df_combinado <- df_principal %>%
  left_join(df_extra, by = claves, suffix = c("", "_extra"))

glimpse(df_combinado)

write_xlsx(df_combinado, file.path(carpeta_salida, "df_combinado.xlsx"))
write.csv(df_combinado, file.path(carpeta_salida, "df_combinado.csv"),
          row.names = FALSE, fileEncoding = "UTF-8")
cat("OK df_combinado.xlsx ->", carpeta_salida, "\n",
    "Ponha este ficheiro em ruta_incidencia_historica no 00 /",
    "set ruta_incidencia_historica in 00 to this file.\n")
