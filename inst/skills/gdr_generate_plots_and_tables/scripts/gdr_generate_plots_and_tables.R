# =============================================================================
# gDR — plots and tables for a processed MultiAssayExperiment
# =============================================================================
#
# A processed MAE in; gDR's own analysis report out: the HTML report, every
# plot as a file, and the assay tables as workbooks and CSVs.
#
# The report is gDR's, not this script's. gDR::build_report_rmd() writes the
# parameterised analysis .Rmd from the templates gDR ships, and this script
# renders it. Everything the report can be asked to draw is a selection passed
# through `extra_render_params`; ?gDR::run_report lists them and their values,
# and gDR stops on a value it does not know.
#
# Deliverable: the run directory printed at the end. It holds the
# parameterised .Rmd (re-runnable with rmarkdown::render()), the rendered
# .html, plots/, tables/ and gDR_data/.
#
# Edit only the USER CONFIGURATION block. Everything below it is the run.
#
# =============================================================================

# -----------------------------------------------------------------------------
# 1. USER CONFIGURATION
# -----------------------------------------------------------------------------

# -- Required ------------------------------------------------------------------
# project_name labels the output folder gDR_analysis_<project_name>. Non-empty,
# no whitespace or path separators. Ask the user for it.
project_name <- ""
mae_file     <- ""    # a processed MAE saved as .qs2, e.g. "/path/to/gDR_mae.qs2"

# -- Optional: where the output goes ------------------------------------------
output_dir   <- "."   # where gDR_analysis_<project_name>/ is created

# -- Optional: restrict the data the report draws ------------------------------
# Names exactly as they appear in the data; leave empty to keep everything. A
# combination is kept when either of its drugs is selected, and a pair matches
# in either order.
drugs_of_interest      <- c()     # e.g. c("DrugA", "DrugB")
cell_lines_of_interest <- c()     # e.g. c("CellLine1", "CellLine2")
codrugs_of_interest    <- c()     # e.g. c("CoDrugA")
drug_pairs_of_interest <- list()  # e.g. list(c("DrugA", "CoDrugB"))
tissues_of_interest    <- c()     # e.g. c("Breast", "Lung")
moa_of_interest        <- c()     # e.g. c("MEK inhibitor")

# -- Optional: what the report draws -------------------------------------------
# NULL leaves the choice to gDR, which draws everything the data supports: every
# section, every metric and score, GR as well as RV when the data has GR
# values, and isobolograms at the 0.5 level.
plots_to_generate   <- NULL   # sections, e.g. c("sa_heatmap", "combo_heatmap")
sa_metrics          <- NULL   # e.g. c("xc50", "x_mean")
combo_score_metrics <- NULL   # e.g. c("hsa_score", "bliss_score")
norm_types          <- NULL   # "RV" leaves out GR; GR without RV is not supported
iso_levels          <- NULL   # e.g. c("0.5", "0.75")

# TRUE draws a dose-response curve set per drug and per cell line, and a synergy
# panel per cell line and drug pair. FALSE replaces the curves with heatmap
# summaries and leaves out the per-cell-line sections. NULL decides from the
# selections above: TRUE when any *_of_interest is set, FALSE otherwise.
verbose_mode <- NULL

# -- Optional: output ----------------------------------------------------------
viz_format   <- "svg"              # "svg" or "png"
table_format <- c("xlsx", "csv")   # "xlsx", "csv", or both

# FALSE writes the parameterised .Rmd and stops, so it can be read or rendered
# elsewhere. TRUE renders it as well.
render <- TRUE

# =============================================================================
# Nothing below this line needs editing.
# =============================================================================

options(warn = 1)  # gDR warns about selections the data does not have; show them as they happen

# -----------------------------------------------------------------------------
# 2. Checks — all before anything is written
# -----------------------------------------------------------------------------

# Which copies were loaded, and from where. An Rscript started outside the R session in
# which packages were installed or checked can find older copies elsewhere on the
# library path; compare this line with the versions you expect before trusting a run.
.report_loaded <- function(pkgs) {
  pkgs <- pkgs[nzchar(vapply(pkgs, function(p) system.file(package = p), character(1)))]
  message("Loaded: ", paste(vapply(pkgs, function(p) {
    sprintf("%s %s (%s)", p, utils::packageVersion(p), dirname(system.file(package = p)))
  }, character(1)), collapse = "; "))
}
.report_loaded(c("gDR", "gDRutils", "gDRcore", "gDRplots"))
if (render && !rmarkdown::pandoc_available()) {
  stop("pandoc is not available, so the report cannot be rendered. ",
       "Set render <- FALSE to write the .Rmd only.", call. = FALSE)
}

if (!nzchar(project_name) || grepl("[/\\\\[:space:]]", project_name)) {
  stop("project_name must be non-empty and contain no whitespace or path ",
       "separators. Got: '", project_name, "'", call. = FALSE)
}
if (!nzchar(mae_file) || !file.exists(mae_file)) {
  stop("mae_file is missing or unreadable: '", mae_file, "'", call. = FALSE)
}
if (!identical(tolower(tools::file_ext(mae_file)), "qs2")) {
  stop("mae_file must be a MultiAssayExperiment saved as .qs2. Got: '",
       mae_file, "'", call. = FALSE)
}
if (!is.null(verbose_mode) && !isTRUE(verbose_mode) && !isFALSE(verbose_mode)) {
  stop("verbose_mode must be TRUE, FALSE or NULL.", call. = FALSE)
}

# -----------------------------------------------------------------------------
# 3. Selections, in the names gDR reads
# -----------------------------------------------------------------------------

# An empty selection means "keep everything", which gDR spells as leaving the
# entry out — there is no "all" value.
data_selection <- Filter(length, list(
  drugs_of_interest      = drugs_of_interest,
  cell_lines_of_interest = cell_lines_of_interest,
  codrugs_of_interest    = codrugs_of_interest,
  drug_pairs_of_interest = drug_pairs_of_interest,
  tissues_of_interest    = tissues_of_interest,
  moa_of_interest        = moa_of_interest
))
report_choices <- Filter(Negate(is.null), list(
  plots_to_generate   = plots_to_generate,
  sa_metrics          = sa_metrics,
  combo_score_metrics = combo_score_metrics,
  norm_types          = norm_types,
  iso_levels          = iso_levels
))
if (is.null(verbose_mode)) {
  verbose_mode <- length(data_selection) > 0
  message("verbose_mode = ", verbose_mode, ", decided from the selections (",
          if (verbose_mode) "a subset was selected" else "no subset selected", ").")
}
extra_render_params <- c(data_selection, report_choices, list(table_format = table_format))

# -----------------------------------------------------------------------------
# 4. Write the report
# -----------------------------------------------------------------------------

analysis_dir <- file.path(output_dir, paste0("gDR_analysis_", project_name))
dir.create(analysis_dir, showWarnings = FALSE, recursive = TRUE)

# A new versioned run directory inside analysis_dir: v1, v2, ... with a
# "_verbose" suffix in verbose mode, as for every gDR report. gDR makes the
# path absolute itself without resolving links, so a symlinked parent is kept.
rmd_files <- gDR::build_report_rmd(
  mae                 = normalizePath(mae_file),
  output_dir          = analysis_dir,
  steps               = 3,
  viz_format          = viz_format,
  verbose_mode        = verbose_mode,
  extra_render_params = extra_render_params
)
run_dir <- dirname(rmd_files[[1]])

# -----------------------------------------------------------------------------
# 5. Render it
# -----------------------------------------------------------------------------

# Render every .Rmd gDR returned, in its order, as run_report() does.
html_files <- character(0)
if (render) {
  for (rmd in rmd_files) {
    message("Rendering ", basename(rmd), " — long and quiet; do not stop it on silence alone.")
    html <- sub("\\.Rmd$", ".html", rmd)
    rmarkdown::render(rmd, output_file = html, quiet = TRUE,
                      envir = new.env(parent = globalenv()))
    html_files <- c(html_files, html)
  }
  # Point current (or current_verbose) at this run, as run_report() does.
  gDR::create_symlink_to_current(analysis_dir, run_dir, verbose_mode)
}

# -----------------------------------------------------------------------------
# 6. Report what was produced — paths and counts only
# -----------------------------------------------------------------------------

.files <- function(dir) {
  if (dir.exists(dir)) list.files(dir, recursive = TRUE, full.names = TRUE) else character(0)
}
plot_files  <- .files(file.path(run_dir, "plots"))
table_files <- .files(file.path(run_dir, "tables"))
selection_mae <- file.path(run_dir, "gDR_data", "gDR_mae_selection.qs2")

cat("\n==================== gDR analysis report ====================\n")
cat("Run directory : ", run_dir, "\n", sep = "")
cat("verbose_mode  : ", verbose_mode, "\n", sep = "")
cat("Selections    : ",
    if (length(extra_render_params) == 1) "none (everything the data supports)"
    else toString(setdiff(names(extra_render_params), "table_format")), "\n", sep = "")
cat("Report .Rmd   : ", paste(rmd_files, collapse = "\n                "), "\n", sep = "")
if (render) {
  cat("Report .html  : ", paste(html_files, collapse = "\n                "), "\n", sep = "")
  cat("Plots         : ", length(plot_files), " file(s) in ", file.path(run_dir, "plots"), "\n", sep = "")
  cat("Tables        : ", length(table_files), " file(s) in ", file.path(run_dir, "tables"), "\n", sep = "")
  for (f in table_files) cat("                ", basename(f), "\n", sep = "")
  if (file.exists(selection_mae)) {
    cat("Subset drawn  : ", selection_mae, "\n", sep = "")
  }
} else {
  cat("Not rendered (render = FALSE). Render with:\n")
  for (rmd in rmd_files) {
    cat(sprintf("  rmarkdown::render(\"%s\", output_file = \"%s\")\n",
                rmd, sub("\\.Rmd$", ".html", rmd)))
  }
}
cat("==============================================================\n")
