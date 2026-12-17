# =============================================================================
# install_packages.R -- INSTALAR PACOTES / INSTALL PACKAGES
# =============================================================================
# PT: Corra este ficheiro UMA vez por computador (no RStudio: "Source").
#     Instala só os pacotes que ainda faltam. Precisa de internet.
# EN: Run this file ONCE per computer (in RStudio: "Source"). It installs only
#     the packages that are missing. Needs an internet connection.
# =============================================================================

if (getRversion() < "4.2.0")
  stop("O pipeline precisa de R 4.2.0 ou mais recente / the pipeline needs R >= 4.2.0. ",
       "Versao actual / current version: ", getRversion(), call. = FALSE)

paquetes <- c(
  # data handling
  "dplyr", "tidyr", "tibble", "purrr", "readxl", "writexl",
  "lubridate", "stringr", "stringi", "zoo",
  # models (negative binomial of the zero test)
  "MASS",
  # figures and tables
  "ggplot2", "scales", "patchwork", "cowplot",
  # maps and Voronoi populations
  "sf", "raster", "exactextractr", "deldir",
  # running the .Rmd scripts
  "rmarkdown", "knitr", "xfun"
)

faltan <- paquetes[!vapply(paquetes, requireNamespace, logical(1), quietly = TRUE)]

if (length(faltan) == 0) {
  cat("Todos os pacotes ja estao instalados / all packages are already installed.\n")
} else {
  cat("A instalar / installing:", paste(faltan, collapse = ", "), "\n")
  install.packages(faltan, repos = "https://cloud.r-project.org")
  ainda <- faltan[!vapply(faltan, requireNamespace, logical(1), quietly = TRUE)]
  if (length(ainda)) {
    cat("\nNAO foi possivel instalar / could NOT install:", paste(ainda, collapse = ", "), "\n")
    if (any(c("sf", "raster", "exactextractr") %in% ainda))
      cat("Os pacotes de mapas precisam de bibliotecas do sistema (GDAL, GEOS, PROJ).",
          "\nNo Windows e macOS instale a versao binaria: install.packages(\"sf\", type = \"binary\").",
          "\nVer / see https://r-spatial.github.io/sf/\n")
  } else {
    cat("\nOK - todos os pacotes instalados / all packages installed.\n")
  }
}
