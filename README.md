# Malaria Incidence Pipeline — Mozambique (2017–2025)

> An open-source framework that removes inconsistent records from routine
> DHIS2 malaria reports, adjusts untested cases by test positivity,
> interpolates short reporting gaps and reconstructs prolonged interruptions
> from district trends and seasonality.
>
> *Developed in close collaboration with the National Malaria Control
> Programme of Mozambique (Programa Nacional de Controlo da Malária, PNCM).*
>
> Documentação em português: **[LEIAME.md](LEIAME.md)** (visão geral) e
> **GUIA_PNCM.docx** (guia passo a passo, em Word).

---

## Overview

This repository contains the analytical pipeline used to reconstruct monthly
and annual malaria incidence estimates from routine DHIS2 surveillance data in
Mozambique, January 2017 to December 2025. It accompanies the article
*Routine malaria surveillance in Mozambique, 2017–2025: data quality and its
effect on incidence estimates* (Arregui-Gallego et al.). Figure, table and
Supplementary Information numbers in the code and in the output file names
are those of the article.

Routine health information systems produce data that is systematically
incomplete: reporting is interrupted by conflict, displacement, extreme
weather, infrastructure failure and ordinary administrative lapses. Reported case
counts therefore understate burden wherever continuity breaks down. This
framework quantifies that understatement stage by stage, reconstructs what can
be reconstructed, and — just as importantly — produces a map of where and when
the routine data needed help.

The pipeline corrects in three sequential stages:

| Stage | Name | What it corrects |
|---|---|---|
| **N1** | Positivity adjustment | Variable diagnostic testing coverage across facilities |
| **N2** | Short-gap interpolation | Anomalous short reporting lapses (fewer than 4 consecutive months) |
| **N3** | Structural gap imputation | Prolonged facility silence (4 or more consecutive months) |

Two baselines are used throughout, as in the article: **reported** cases, C +
NC as recorded in DHIS2, and **cleaned** cases, C + NC after the logical
consistency checks of Step 01 (records with more confirmed cases than tests
are set to zero). Inside the code the cleaned cases keep the column name
`Raw`; the tables of Step 04 call them `Cleaned`.

Reconstruction is deliberately conservative. Where the evidence needed to
reconstruct a gap is not there, the pipeline leaves the gap empty rather than
extrapolating into it. The rules that implement that principle are named
switches in `functions.R` (Section 10.B).

Alongside the estimates, Step 03b tests which candidate disruptions (armed
conflict in Cabo Delgado, tropical cyclones, post-electoral unrest, mass
malaria campaigns, the onset of COVID-19 and health worker strikes) were
followed by changes in reporting gaps. The repository holds the code that
reproduces the manuscript.

---

## Quick start

0. **Only after a new DHIS2 download:** open `00a_merge_dhis2_exports.R`, set
   its folders and press *Source*. It writes `df_combinado.xlsx`, the input that
   00 reads as `ruta_incidencia_historica`.
1. **Install the packages** (once per computer): open `install_packages.R` in
   RStudio and press *Source*.
2. **Put every script and `functions.R` in the same folder.** `functions.R` is
   read by every script with `source("functions.R")`.
3. **Edit the paths** in the `config` chunk at the top of each script
   (`ruta_salida` is the same folder in all of them):

   | Script | Paths to set |
   |---|---|
   | 00 | `ruta_salida` and the raw files (DHIS2, PNCM base, populations, GPS, district shapefile) |
   | 01 | `ruta_salida`, `ruta_00b` (where `00b_voronoi_populations.Rmd` is), `ruta_boundary`, `ruta_worldpop` |
   | 02, 03, 03c | `ruta_salida` |
   | 03b | `ruta_salida` and `ruta_ciclones_hdx` (the INGD/OCHA cyclone file; by default in `ruta_salida`) |
   | 04 | `ruta_salida`, `ruta_shapefile` |

4. **Run everything**: open `correr_todo.R` and press *Source*. It runs the
   steps listed in `PASSOS` at its top, in this order: 00, 01 (which runs 00b
   itself), 02, 03, 03b, 03c and 04. It stops with a
   clear message if a step fails, and writes the HTML report of every step to
   `informes/` next to the scripts. Each step runs in its own environment,
   and the run log, with any error message, is saved as
   `informes/registro_<date>.txt`. To
   restart from a step, edit the `PASSOS`
   line at its top (e.g. `PASSOS <- c("03c", "04")`).

   The scripts can also be run by hand, in that order: one after another in
   the same RStudio session (*Run All* in each), or each with the *Knit*
   button. Every script reads what it needs from the files the earlier ones
   wrote to `ruta_salida`.

The first run is the longest: the Voronoi populations (01, via 00b) alone take
10–20 minutes, and the cross-validations (02, 03, 03c) and the permutation
tests (03b) take several minutes each. The Voronoi result is reused on later
runs as long as its inputs have not changed.

---

## Repository structure

```
.
├── 00a_merge_dhis2_exports.R         Merges the raw DHIS2 Excel exports into df_combinado.xlsx (only after a new download)
├── correr_todo.R                     Runs every script in order (HTML reports in informes/)
├── install_packages.R                Installs the missing R packages (run once)
├── functions.R                       All shared code: study period (Section 2),
│                                     N1/N2 algorithm, populations, dates, maps,
│                                     palette, themes, and (Section 10) the N3
│                                     algorithm and its parameters
├── 00_prepare_databases.Rmd          Data cleaning and standardisation
├── 00b_voronoi_populations.Rmd       Voronoi catchment populations (run by 01)
├── 01_incidence_pipeline.Rmd         N1 + N2, populations (official + Voronoi), incidence tables
├── 02_qc_validation.Rmd              Facility counts and N2 cross-validation
├── 03_structural_gap_imputation.Rmd  N3 structural gap imputation
├── 03b_postimputation_qc.Rmd         National totals, CV intervals and tests of candidate disruptions
├── 03c_robustness_checks.Rmd         N3 against linear interpolation; Voronoi footprint
├── 04_paper_figures_and_tables.Rmd   Every manuscript figure and table
├── README.md                         This file
├── LEIAME.md                         Overview in Portuguese
└── GUIA_PNCM.docx                    Step-by-step user guide in Portuguese (Word)
```

The repository separates **computing results** from **drawing them**. Scripts
00 to 03c compute and write every result to `.xlsx` or `.rds`; script 04 reads
those files and produces the figures and tables. It does not recompute any
estimate, so restyling a figure or regenerating the
paper's table set costs minutes rather than a full re-run.

---

## Execution order

```
00_prepare_databases
        |
01_incidence_pipeline          (sources 00b_voronoi_populations for the
        |                       Voronoi populations)
        |
        +----> 02_qc_validation
        |
03_structural_gap_imputation
        |
        +----> 03b_postimputation_qc
        +----> 03c_robustness_checks
        |
04_paper_figures_and_tables    (reads 02, 03, 03b and 03c outputs)
```

The scripts can be run one after another in the same R session. Each of them
also reads its inputs from the files the earlier steps wrote to `ruta_salida`,
so it gives the same result when knitted on its own. The objects passed
between steps (`df_processed` and the population table of 01) are saved in
`intermediates/` (see below).

02, 03b and 03c are independent of each other. 04 depends only on files
on disk, so it can be run on a machine that never ran the pipeline, given
the output folder.

---

## Step-by-step

### `00_prepare_databases.Rmd` — data preparation

Cleans and standardises the raw input files: facility, district and province
names are harmonised across every source with one set of dictionaries; the
historical DHIS2 export and the new PNCM base are combined (where both cover
the same facility-month, the source reporting more cases is kept); official
facility populations (PNCM, `US_Mozambique_clean.xlsx`) cover 2017-2024,
mostly 2020-2024 (three quarters of the facilities have at least four years),
so each missing year is projected from the
nearest official year with the change in the INE population of the facility's
district (`POP_FILL_METHOD <- "district_growth"`;
national change where the district has no INE figure); GPS coordinates (one file, `GPS_US_Mozambique.xlsx`: one row per facility, under the names of the case data, with the source of each coordinate) are
validated against the district polygons.

Period names are parsed with `resolver_mes_pt()`, which accepts accents,
capitalisation and three-letter abbreviations ("Março", "MARCO", "Mar"). A
period name that cannot be read stops the script and lists the offending
values; no row is ever dropped silently. The month is written as its full
Portuguese name in every `Mes` column.

GPS validation: a facility whose coordinates fall in a district other than
its declared one is kept if it lies within 100 km of it (border and precision
noise) and loses its coordinates otherwise. Points that fall outside every
district polygon (at sea, outside the country) are accepted; the comment at `coincide` in Section 12 shows the
one-line change that would send them to the distance check. Facilities are
identified by their full key (`US + Distrito + Provincia`) throughout, since
facility names repeat across districts: a rejected coordinate removes only
that facility's GPS, never that of a namesake in another district.

**Inputs:** the raw files whose paths are set in its `config` chunk.

**Outputs:** `df_final_actualizada.xlsx`, `df_poblaciones_clean.xlsx`,
`df_poblaciones_district_clean.xlsx`, `GPS_data.xlsx`, and, for review
by hand, `df_poblaciones_us_reales.xlsx`, `GPS_fuera_de_poligonos.xlsx`
and `Table_GPS_Distance_Validation.xlsx`.

### `01_incidence_pipeline.Rmd` — N1, N2 and populations

*N1, positivity adjustment.* Computes each facility's test positivity rate
(confirmed / tested) and uses it to adjust unconfirmed suspected cases. The
treatment count that enters the formula is limited to TE + NC (every treated
patient was either tested or diagnosed clinically); months with treatments
but no recorded case keep their counts as reported. When nobody was tested
(TE = 0) there is no positivity to apply: N1 = 0 and the month goes through
the N2 zero test like a zero-reporting month.

*N2, short-gap interpolation.* Detects structural gaps (4 or more consecutive
zero months) and flags them; flags edge gaps, where a facility had not yet
opened or had already closed, which are never imputed; applies a negative
binomial plausibility test (the "zero test" of the code), with a dispersion k estimated for each facility
and age group, to short zero runs and linearly interpolates the ones that
fail it, retaining genuine absences. The expected count λ of each zero is
the mean N1 of the neighbouring months (±3) whose value is not itself in
question: months in structural gaps or outside operation, the other zeros
under evaluation and months with TE = 0 are left out, and a zero with no such
neighbour is retained.

*Populations.* Facility denominators are the official figure for the year
where the facility has one (for the years without it, the nearest official
year projected by 00), and otherwise a Voronoi catchment estimate computed by
`00b_voronoi_populations.Rmd` (see below). District and province denominators
are always the census figures.

**Outputs:** monthly and annual incidence at facility, district and province
level, in `01_pipeline/`; `intermediates/df_processed.rds` (the facility-month
panel with N1, N2 and every flag) and `intermediates/poblacion_us_anual.rds`.

### `00b_voronoi_populations.Rmd` — catchment populations

Run automatically by 01 (Section 6), which writes its input
`intermediates/df_cases_anual_GPS.xlsx` from the official facility
populations (with the years projected by 00) and then calls
`run_voronoi_pipeline()`. For each year it builds a Voronoi tessellation of
the facility GPS coordinates, clipped to the national boundary, sums WorldPop
gridded population within each cell, and applies a provincial bias correction
towards those facility populations, the denominators of the other facilities
(projected years included, as 2025 has no register figure).

The Voronoi step takes 10–20 minutes. Its result is saved with a fingerprint
of its input and reused as long as the input is identical; new data triggers a
recomputation automatically. `RECALCULAR_VORONOI <- TRUE` in the `config`
chunk of 01 forces one. 00b is not run on its own.

**Output:** `intermediates/voronoi_data_2017_2025_completo.xlsx`.

### `02_qc_validation.Rmd` — quality control and validation

Facility retention, the classification of facility-months, provincial trends
in short-gap interpolation and structural gaps (Supplementary Fig. 2), the cross-validation of the
short-gap interpolation (N2) and the validation of the Voronoi denominators
against the official PNCM register figures (projected years excluded).

**Outputs:** tables in `02_qc/tables/`, including the N2 rows of manuscript
Table 1 with their 95% intervals (`Table_N2_CV_Bootstrap_CI.xlsx`). The Voronoi validation and the N2 cross-validation by province and
by season, quoted in the Results, are copied by 04.

### `03_structural_gap_imputation.Rmd` — N3

Imputes internal structural gaps in two stages. The code lives in
`functions.R`, Section 10; this script explains each function and runs it.

*Input series.* Everything the imputation learns from — the facility's
yearly levels, the district's seasonal patterns, the district annual means and
the comparator counts — is computed on the **N2** series of active
months. N2 is N1 with Step 01's implausible short zeros already interpolated,
so a zero the pipeline has classified as missing never enters a profile, a
level or a district ratio as a real zero. District comparators are built
separately for each age group from that group's own gap flags, its own N2 and
its own facility count (`build_district_comparators()`), matching the
age-specific gap detection.

*Level estimation.* The facility's level in a reference year is scaled by the
year-on-year change of the other facilities in its district (the district
ratio). The ratio leaves the facility itself out and uses only the
facilities that reported at least `MIN_MONTHS_FOR_LEVEL` (3) months in
**both** years, so it compares the same facilities: a large facility that is
in the reference year but not in the gap year (its own gap) does not make the
district look as if it fell, and facilities opening or closing between the
two years do not move it. The cross-validation builds the comparator the same
way, so production and validation match. Reference years are searched in both
directions, nearest first, ties resolved in favour of the past. The level of
an observed year is estimated as `sum(v) / sum(weights)` over the months
reported, with the district's seasonal pattern of that year as weights (the
district's typical profile when that pattern cannot be computed), which stays
unbiased when the year is incomplete. There is no estimate from the
facility's own history alone: if no reference year has at least three other
facilities of the district reporting in both years, the gap is not imputed. A
facility needs at least 24 valid months of history
(`MIN_VALID_MONTHS_FOR_PROFILE`) before anything is imputed.

*Seasonal reconstruction.* The level of the gap year is distributed across months with
the seasonal pattern of the district **in that same year**: the district's
mean count per reporting facility-month in each month of the year, divided by
its mean over the twelve months. Imputed months therefore follow the season as
it happened, including late or unusually strong seasons and the months after a
cyclone. The pattern is used only when the district had at least
`MIN_COMPARATOR_FACILITIES` reporting facilities in **every** month of the gap
year; otherwise the month is not imputed (`gap_fail = "no_district_season"`)
and the whole-gap rule empties the gap, so no estimate is made where the
district itself stopped reporting. The pattern is built only from the
district's facilities active in all twelve months of the gap year, so every
month is the mean of the same facilities. The district series is built by
`build_district_comparators()` (`$monthly`), excluding the facility itself,
as in the cross-validation.

**Key parameters** (`functions.R`, Section 10.B, printed in the report of
Step 03):

```r
MIN_VALID_MONTHS_FOR_PROFILE    <- 24   # minimum history before imputation
MIN_VALID_MONTHS_FOR_DISTRICT_PROFILE <- 36 # district typical profile: facility-months
MIN_CALENDAR_MONTHS_FOR_PROFILE <- 12   # district typical profile: all 12 months observed
MIN_MONTHS_FOR_LEVEL            <- 3    # minimum months for a ratio
LEVEL_BORROW_YEARS              <- 2    # years searched for a reference level
MIN_COMPARATOR_FACILITIES       <- 3    # minimum district comparator size

CV_MIN_VALID_MONTHS             <- 24   # validation eligibility
CV_COMPLETENESS_OVER_LIFESPAN   <- TRUE # completeness over operational lifespan
CV_N_PLACEMENTS                 <- 10   # simulated gaps per facility and gap length

APPLY_THIN_COMPARATOR_RULE      <- TRUE # thin comparator: no district ratio
SYMMETRIC_METHOD1               <- TRUE # search reference years both directions
SEASON_WEIGHTED_LEVEL           <- TRUE # seasonality-unbiased level estimator
APPLY_GAP_CONTIGUITY_RULE       <- TRUE # whole gap or nothing
LEAVE_DISTRICT_SILENCE_UNFILLED <- TRUE # months with no facility of the district reporting stay empty
SILENCE_EMPTIES_WHOLE_GAP       <- TRUE # ... and the whole gap containing them is left unfilled
```

These are methodological choices, not settings for a routine run.

Every count, coverage figure and total reported by this script is taken on the
study period (`Ano <= MAX_ANO`), while the imputation itself runs on the whole
panel: the extract carries months past the study period, and those months are
legitimate history for a facility even though nothing analysed is reported
from them.

**Outputs:** N3 incidence at facility, district and province level, monthly and
annual, in `03_imputation/tables/`; `QC_Gap_Imputation_By_Province.xlsx`
(Supplementary Table 1); `Table_N3_NotReconstructed_Reasons.xlsx` (gap-months
left unfilled and why, by year and province), `Table_N3_CV_ByPlacement.xlsx`
(cross-validation by placement of the simulated gaps),
`Table_N3_DistrictSilence.xlsx` (months of whole-district silence); `intermediates/df_n3.rds` (the full
facility-month panel with every pipeline flag) and
`intermediates/cv_results.rds` (the cross-validation results, as RDS because
they carry the evaluation sample as an attribute).

### `03b_postimputation_qc.Rmd` — national totals, CV intervals and disruptions

National totals by stage and year (`Table_N3_QC_Summary.xlsx`, Fig. 3a) and
over the study period (`Table_National_Reconciliation_CleanedN1N2N3.xlsx`, the
cases added at each stage quoted in the Results); bootstrap
confidence intervals of the N3 cross-validation (the N3 rows of Table 1); and
the tests of candidate disruptions (Supplementary Table 4).

Section E tests the candidate disruptions with one permutation engine: armed
conflict in Cabo Delgado (positive control), tropical cyclones, the 2024–25
post-electoral unrest, mass malaria campaigns, the onset of COVID-19 and the
health worker strikes of 2023 and 2024; national peaks of structural gaps and
the seasonality of gap onsets are reported as context. For each district the
outcome is the change, from the same calendar months of earlier years, in the
percentage of facility-months in structural gaps and in the percentage
corrected by short-gap interpolation. Affected districts are compared with the
unaffected districts of the same provinces over 2,000 random reassignments of
the affected-district label.

- *Cyclones:* districts with people affected in the INGD records compiled by
  OCHA (`ruta_ciclones_hdx`).
- *Campaigns:* the waves of the PNCM intervention inventory are pooled in one
  test, with the campaign label shuffled within each wave.
- *COVID-19, strikes and post-electoral unrest:* they affected the whole country, so each window is
  compared with the other windows of the same length in the series, and the p
  value is adjusted for the two outcomes with the permutation minimum-p method
  of Westfall and Young.
- The seven core conflict districts are excluded from every test except the
  conflict test, because their reporting follows the conflict.
- *Negative control:* the cyclone and campaign tests are repeated with their
  windows moved one year earlier.

Tests with fewer than three districts on either side are reported as not
evaluable. Every window is written with `ini` as the first month and `fin` as
the last month included; a cyclone window is the month of landfall and the
following month.

**Outputs:** the tables above and the detail tables of each test
(`Table_Triangulation_*.xlsx`), in `03_imputation/tables/`.

### `03c_robustness_checks.Rmd` — sensitivity analyses

Two analyses quoted in the manuscript that are not part of the estimation: N3
against linear interpolation, carry-forward and mean substitution at every gap
length from one to six months (Supplementary Table 5, Supplementary Note
3), and the Voronoi fallback footprint by district (Results, copied by 04).
It uses the same functions (`functions.R`, Section 10) as Step 03, so it
measures the production algorithm, not a copy. Nothing here feeds back into
the pipeline.

### `04_paper_figures_and_tables.Rmd` — the manuscript

Every figure and table of the manuscript, with its number in the file
name (Figs. 1–4, Supplementary Figs. 1–6; Table 1 and Supplementary Tables
1–7; Supplementary Table 8 is written by hand). It draws the figures,
computes the items that need only the facility-month panel (the screening of
anomalous values, Supplementary Table 7 and Supplementary Fig. 6; the impact
on incidence and the WHO strata, Supplementary Tables 2 and 3; the standard
completeness adjustment, Supplementary Table 6; the sensitivity of the zero
test, quoted in Results (Classification of facility-month observations) and
Supplementary Note 1, `Numbers_ZeroTest_Sensitivity.xlsx`; the C > TE numbers
of Results (Cumulative impact of the correction stages),
`Numbers_C_greater_than_TE.xlsx`), and copies the tables computed by 03, 03b
and 03c (Supplementary Tables 1, 4 and 5) under their manuscript names, together with the tables behind
numbers quoted in the Results (`Numbers_*.xlsx`: Voronoi validation and
footprint, N2 cross-validation by province and by season).
`Paper_items_index.xlsx` lists every item with its file, the script that
produces it and whether it was found.

**Outputs:** `04_paper/figures/`, `04_paper/tables/`,
`04_paper/anomaly_screening/` (verification list)
and `04_paper/Paper_items_index.xlsx`.

---

## Study period and the year cap

The study period is **January 2017 to December 2025**. The DHIS2 extract was
taken in February 2026 and runs past the end of the study period.

Every table and figure caps at `MAX_ANO`, set once in `functions.R` (Section
2, "STUDY PERIOD") together with
`ANO_INICIO` (first year of data) and `ANO_FIN_DATOS` (last year present in
the extract, even if incomplete). This matters more than it looks: a partial
year has a small denominator, so percentage changes computed on it are large
and not comparable with the complete years around it. In a ranking table
sorted by percentage change, an uncapped partial year will dominate the top of
the table across many districts at once. Any new analysis added to this
repository should apply the same cap.

Some output file names carry "2017-2025" (for example
`df_incidencia_distrito_2017-2025.xlsx`). They are fixed names that the later
steps look for, not a statement of the years inside: the content follows
the study period in `functions.R`.

---

## Updating with a new DHIS2 extract

1. Save the new files and point the `config` chunk of 00 at them.
2. Update the study period at the top of `functions.R` (Section 2, "STUDY
   PERIOD"): `ANO_FIN_DATOS`, `MAX_ANO`, and `INICIO_BASE_NUEVA` if the new
   base starts on another month.
3. Make sure a WorldPop raster exists for every year up to `ANO_FIN_DATOS`
   (named `moz_pop_<year>_CN_100m_R2025A_v1.tif`). A missing year produces a
   warning and no Voronoi population for that year.
4. Run the scripts in order (00 to 04). The Voronoi populations are
   recomputed automatically because their input has changed.
5. Review the GPS checks of 00, the verification list of anomalous values of 04,
   the cyclone names that 03b could not match
   (printed in its report), and the console lines of 03b that start with
   `[!] no district name matched` (a campaign district whose spelling does not
   match the data). New facility or district spellings are added to the
   dictionaries in Section 3 of `00_prepare_databases.Rmd`.

---

## Conventions

**Paths live only in the `config` chunk at the top of each script.** Nothing
else in any script, nor in `functions.R`, is machine-specific.

**Object and column names are in Portuguese/Spanish** (`Provincia`,
`Distrito`, `Ano`, `df_incidencia_mensual_distrito`, `fuera_operacion_m`).
They mirror the column names of the source DHIS2 data and are the contract
between the scripts and the `.xlsx` files on disk, so they are deliberately
left as they are. Comments, messages, documentation and figure labels are in
English; `install_packages.R` is commented in Portuguese and English.

**Suffixes:** `m` = under 5 years, `M` = 5 years and over (`N1m`, `N3M`,
`fuera_operacion_m`). A facility is identified by `US + Distrito + Provincia`;
`US` alone is not unique nationally, and every join uses the full key.

**All shared code lives in `functions.R`** — the study period, the N1/N2
and N3 algorithms, the population helpers, the colour palette
(`PAL`), the figure theme (`theme_malaria()`), province ordering and colours,
month parsing (`resolver_mes_pt()`, `anadir_fecha()`), the gap-splitting
helper used by every line chart, the geographic recode tables, and the monthly
series of the figures (`preparar_series_mensuales()`). Nothing in that list
should be redefined inside an individual script.

**Figures are drawn only in 04.** Scripts 00 to 03c write data.

---

## Installation

R 4.2.0 or later, and RStudio (which also provides Pandoc for the HTML
reports). `install_packages.R` installs whatever is missing:

```r
install.packages(c(
  "dplyr", "tidyr", "tibble", "readxl", "writexl",
  "lubridate", "stringr", "stringi", "zoo",
  "ggplot2", "scales", "patchwork", "cowplot",
  "sf", "raster", "exactextractr", "deldir",
  "rmarkdown", "knitr", "xfun"
))
```

The Voronoi step needs `sf`, `raster` and `exactextractr`. On some systems
`sf` requires system-level GDAL, GEOS and PROJ libraries; on Windows and macOS
the binary packages from CRAN include them. See
[r-spatial.github.io/sf](https://r-spatial.github.io/sf/).

---

## Data requirements

None of the input data is included in this repository.

| File | Source | Description | Variable (script) |
|---|---|---|---|
| DHIS2 export (historical) | PNCM / SIS-MA | Monthly malaria case data by facility, from 2017 | `ruta_incidencia_historica` (00) |
| New PNCM base (3 sheets) | PNCM | Same indicators, used from `INICIO_BASE_NUEVA` | `ruta_nueva_base` (00) |
| Facility population file | PNCM / INE | Official catchment populations by facility, 2017-2024 (all PNCM provincial files; values assigned to the wrong facility corrected and figures inconsistent with the district's INE projection removed; the sheet `cambios` logs each change) | `ruta_poblaciones_us` (00) |
| District population file | PNCM / INE | Official population projections by district (sheet `population_long`) | `ruta_poblaciones_distrito` (00) |
| GPS coordinates | Facility database; Google Maps | One row per facility (sheet `gps`, column `Fonte`; sheet `cambios` lists the rows merged or dropped) | `ruta_gps` (00) |
| Administrative shapefiles | OCHA / INE | Mozambique ADM2 (districts) and ADM0 (country) boundaries | `ruta_shapefile` (00, 04), `ruta_boundary` (01) |
| Cyclone impact | INGD, compiled by OCHA ([HDX](https://data.humdata.org/dataset/impact-of-cyclones)) | People affected by district, one sheet per storm | `ruta_ciclones_hdx` (03b) |
| WorldPop rasters | [WorldPop](https://www.worldpop.org/) | Annual 100 m gridded population, Mozambique | `ruta_worldpop` |

The external event data used in the tests of 03b — the conflict chronology,
the cyclone windows, the strike dates and the mass-campaign inventory — is
embedded in Step 03b with its sources named inline. The conflict chronology is
compiled from public reports (ACLED Cabo Ligado, OCHA/ReliefWeb, ACAPS and
press), **not** ACLED microdata; most entries are month-level rather than
day-level, and that is recorded per event.

> Anonymised, aggregated surveillance data are available from the National
> Malaria Control Programme of Mozambique for researchers who meet the criteria
> for access to confidential data, on request (see the Data Availability
> statement of the article). Facility-level data are not publicly available.

---

## Output directory structure

```
<ruta_salida>/
├── df_final_actualizada.xlsx, GPS_data.xlsx, df_poblaciones_*.xlsx   (Step 00)
├── GPS_fuera_de_poligonos.xlsx, Table_GPS_Distance_Validation.xlsx    GPS checks
├── intermediates/          files passed between steps (see below)
├── 01_pipeline/            monthly and annual incidence, all three levels (N1, N2)
├── 02_qc/tables/           retention, N2 cross-validation, Voronoi metrics
├── 03_imputation/tables/   N3 incidence, coverage, tests of disruptions, paper tables
└── 04_paper/
    ├── figures/            manuscript figures
    ├── tables/             manuscript tables, under their manuscript names
    └── anomaly_screening/  verification list of anomalous values
```

Files in `intermediates/`:

| File | Written by | Read by |
|---|---|---|
| `df_processed.rds` | 01 | 02, 03, 03c |
| `poblacion_us_anual.rds` | 01 | 03 |
| `df_cases_anual_GPS.xlsx` | 01 | input of the Voronoi step |
| `voronoi_data_2017_2025_completo.xlsx` (+ `voronoi_input_fingerprint.txt`) | 00b (run by 01) | 01, 02, 03c |
| `df_n3.rds` | 03 | 03b, 04 |
| `cv_results.rds` | 03 | 03b |

---

## Methodological decisions

These decisions shape the reconstruction. Most are set and explained in
`functions.R` (those of N3 in Section 10.B); the switches and parameters among
them can be changed and the effect measured.

| Decision | Rationale |
|---|---|
| **Expected count of the zero test from months of known validity** — λ is the mean N1 of the neighbouring months (±3), leaving out structural gaps, months outside operation, the other zeros under evaluation and months with TE = 0 | λ is the level a zero is judged against, so it is measured only on months whose value is not itself in question; otherwise a run of two or three zeros would lower its own λ and be judged more leniently than a single zero. Keeping the other zeros in λ is one of the sensitivity specifications of 04 |
| **No cap on the district ratio** | A cap silently rewrites the values it touches |
| **Thin comparator: no imputation** — fewer than three reporting facilities in the district, in either the reference or the gap year, or in any month of the gap year; no estimate from the facility's own history alone (`APPLY_THIN_COMPARATOR_RULE`) | With one or two comparators the "district trend" is those units' noise; and a district that stopped reporting has usually lost its population, so an estimate would count people treated elsewhere |
| **Whole-district silence is left empty** — a month in which no facility of the district that was in operation reported is not reconstructed, for any facility (per age group), and the whole gap containing it is left unfilled (`SILENCE_EMPTIES_WHOLE_GAP`) | The events that silence a whole district network are usually the same ones displacing its population, and those who fall ill are treated, and recorded, at facilities elsewhere. Imputing an expected caseload would count them twice. Raised by PNCM staff. Imputing these months adds no cases, and cannot: a month in which the whole district is silent leaves no facility of the district reporting all twelve months of that year, so the year has no district seasonal pattern and the gap is left empty by that rule anyway. The rule is kept explicit so that the reason recorded for these months is the silence |
| **Whole gap or nothing** — an internal gap keeps its reconstruction only if every month of it was reconstructed (months of whole-district silence count as not reconstructed) | A gap too long to close means the facility genuinely stopped operating and its catchment sought care elsewhere; reconstructing it as well would double-count |
| **Symmetric reference-year search** | Facilities that closed early and reopened late have their only usable reference years *after* the gap. Declared limitation: this assumes the post-gap level represents the gap period, which may not hold where a displaced population did not return |
| **Seasonality-weighted level estimator** | A plain mean over an incomplete reference year is biased by which months are present; the weighted estimator is not, and is identical for complete years |
| **Seasonal pattern of the district in the gap year**, not a typical profile | Using the pattern of the gap year itself follows late or strong seasons and the months after cyclones. The pattern is built only from the district's facilities active in all twelve months of the gap year, so a facility in a structural gap, opening or closing during the year cannot make some months look high or low |
| **District ratio from the same facilities in both years** — the facility itself is left out, and only facilities reporting at least three months in both the reference year and the gap year enter the ratio | With the facility's own months in the comparator, a large facility is in the district mean of the reference year but not of the gap year, so the district looks as if it fell and the imputation comes out too low; facilities opening or closing between the two years have the same effect. The cross-validation leaves the facility out in the same way, so production and validation match |
| **Facility populations projected with the district's INE growth** (`POP_FILL_METHOD <- "district_growth"` in 00) | The facility population file covers 2017-2024, with fewer than four years for a quarter of the facilities. Copying the nearest official year would leave a facility's population flat over the missing years, while the INE projections grow by about 22% over the period; with the district's growth the summed facility populations follow the INE and the bias of the Voronoi estimates stays stable across years. |

The thin-comparator rule and the whole-district silence rule answer different
questions. The first is evaluated **per year** and asks whether the district
trend is reliable enough to scale a facility's level (at least three reporting
facilities in the gap year and the reference year). The second is evaluated
**per month** and asks whether the month should be reconstructed at all.
`Table_N3_DistrictSilence.xlsx` (Step 03) lists every district-month in which
no facility of the district reported.

---

## Validation

The framework is validated by withholding real data and measuring what the
method reconstructs, at two layers:

- **N1+N2 end to end** — gaps of 1 to 3 months simulated at interior positions
  in a 30% stratified sample of high-completeness facilities, measured by rank
  correlation, mean absolute error and aggregate bias, with 95% intervals
  (Table 1, N2 rows; by province and by season in 02, copied by 04).
- **N3** — gaps of 4 and 6 months simulated in a 20% stratified sample, with
  the same metrics and intervals (Table 1, N3 rows). Simulated gaps (in both layers) are placed only over months
  whose reported value was used unmodified (not a structural gap, not a short
  zero interpolated by N2), so the withheld truth is an observation; the
  district comparators of
  each validated facility are rebuilt from **all other facilities in its
  district** (the full panel), exactly as production sees them.
  Each validated facility receives ten simulated gaps
  of each length, in different positions (`CV_N_PLACEMENTS`), and the metrics
  are computed over all of them, because where a gap falls moves the metrics;
  the spread across placements is in `Table_N3_CV_ByPlacement.xlsx`.

The 95% intervals of both layers come from the same bootstrap,
`boot_cluster_ci()` in `functions.R`: 2,000 replicates that redraw whole
facilities, each with all its simulated gaps, within each province, as the
validation samples were drawn (a fixed share of each province).

N3 facility eligibility is defined once, by `select_cv_facilities()` in
`functions.R`, and the gap simulation, the leave-one-out imputation and the
accuracy metrics are shared functions in the same file (Section 10.C7). Step 03's
cross-validation and the comparison of Step 03c call them, so they cannot
drift apart. Completeness is measured over each facility's operational
lifespan, never over panel rows: the panel is rectangular and extends past
`MAX_ANO`, so a row-count denominator would charge every facility for months
it did not exist. Step 02 validates N1+N2 with its own, lighter rule (at least
95% of the operational months within the study period reported, and at least
12 of them), because a 1–3 month gap needs less surrounding history than a
4–6 month one.

Validation and production use the same history requirement: 24 valid months
(`CV_MIN_VALID_MONTHS` and `MIN_VALID_MONTHS_FOR_PROFILE`, both 24).

Step 03c additionally benchmarks N3 against carry-forward, mean substitution
and linear interpolation. Linear
interpolation is better for gaps of one to three months. For four to six
months N3 ranks the withheld values slightly better, with similar absolute
errors, and it is kept for those gaps because only it follows the seasonal
pattern within the gap (Supplementary Note 3, Supplementary Table 5).

---

## Troubleshooting

| Message | Cause and fix |
|---|---|
| `cannot open file 'functions.R'` | R is not in the scripts folder, or `functions.R` is not there. In RStudio: *Session > Set Working Directory > To Source File Location*, or open the folder as an RStudio project. |
| `File not found: ... What to do: set ... in the config chunk` | A path in the `config` chunk of that script is wrong. Copy the path from the file explorer and replace `\` with `/`. |
| `Missing input: ... Re-run the pipeline step that writes it` | A step was run before the one that produces its input, or `ruta_salida` differs between scripts. Run the pipeline from the step named in the message. |
| `Period names in ... could not be read as month + year` | The DHIS2 period column has an unexpected format; the message lists the values. |
| `... facilities have more than one row in GPS_data.xlsx` | `GPS_data.xlsx` was not written by Step 00. Run Step 00. |
| `Package '...' is needed` / `there is no package called ...` | Run `install_packages.R`. |
| `[!] no district name matched -- check the token list` (console of 03b) | A district named in the campaign lists of 03b (Section E1) is spelled differently in the data; that wave is not tested until the spelling is corrected there. |

---

## Data use and contact

Data derived from PNCM surveillance systems is subject to the data sharing
agreement with the National Malaria Control Programme of Mozambique.

For questions about the pipeline, open an issue on this repository or contact
the corresponding author at beatriz.arregui@isglobal.org.

For questions about data access, contact the National Malaria Control
Programme of Mozambique.
