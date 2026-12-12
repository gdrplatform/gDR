# =============================================================================
# gDR — Incucyte time-course: raw exports to the gDR growth-rate report
# =============================================================================
#
# Runs gDR's own Incucyte report, `gDR::run_report()` with the templates in
# gDR's `inst/report_templates/incucyte/`, in two phases:
#
#   phase = "draft"    — report steps 1-2: import, processing and QC. Writes
#                        the MAE and a draft analysis config listing every
#                        treatment and cell line found, then stops so the
#                        time windows can be chosen against the data.
#   phase = "analysis" — report step 3: growth rates per time window, the
#                        cell-count curves and the growth-rate tables, from
#                        the config the user agreed to.
#
# The report is the deliverable. It is the same report the gDR team publishes
# for Incucyte requests, so nothing here re-implements an analysis step — this
# script prepares the arguments, checks them, and calls run_report().
#
# Edit only the USER CONFIGURATION block. Everything below it is the run.
#
# =============================================================================


# -----------------------------------------------------------------------------
# 1. USER CONFIGURATION
# -----------------------------------------------------------------------------

# -- Required: which phase ----------------------------------------------------
# "draft" first, always. "analysis" only after the user has agreed the config.
phase <- "draft"

# -- Required: output label ---------------------------------------------------
# Short label for the output folder (gDR_timecourse_<project_name>). Non-empty,
# no whitespace or path separators. The same value in both phases — it is how
# the analysis phase finds the report the draft phase started.
project_name <- ""

# -- Required in the draft phase: the three input roles -----------------------
# Confirm each role with the user; do not infer it from a filename.
#
#   manifest_file  : one manifest (.xlsx) with Barcode, Template, clid and a
#                    Duration column — it may be empty, the time points come
#                    from the exports
#   template_files : treatment templates (.xlsx), one or more
#   results_files  : Incucyte exports (.xlsx, .csv or .tsv), one per plate,
#                    each with a "Barcode" row in its preamble
manifest_file <- ""
template_files <- c()
results_files <- c()

# -- Optional: annotation tables ----------------------------------------------
# CSVs with drug and cell-line annotations. Without them the labels stay as
# Gnumbers and clids, unless an annotation package is set with the
# gDRcore.annotation_package option.
drug_annotation_file <- NULL
cell_line_annotation_file <- NULL

# -- Required in the analysis phase: the agreed config ------------------------
# A copy of the draft config, edited with the user. Never the draft itself:
# the draft is regenerated on every draft run.
config_file <- NULL

# -- Optional: where the output folder is created -----------------------------
output_dir <- "."


# -----------------------------------------------------------------------------
# 2. SETUP
# -----------------------------------------------------------------------------

suppressPackageStartupMessages({
  library(gDR)
  library(gDRutils)
  library(data.table)
  library(qs2)
})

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

col_cellline <- get_env_identifiers("cellline_name")
col_duration <- get_env_identifiers("duration")

templates <- system.file("report_templates", package = "gDR")
project_dir <- file.path(normalizePath(output_dir, mustWork = TRUE),
                         paste0("gDR_timecourse_", project_name))

# The incucyte directory first, so its steps win over the shared set.
template_dirs <- c(file.path(templates, "incucyte"), templates)

.report_dir <- function() {
  current <- file.path(project_dir, "current")
  if (!dir.exists(current)) {
    stop("No report in ", project_dir, " — run the draft phase first.")
  }
  normalizePath(current)
}

# Normalization anchors on a reading at exactly 0 h.
.stop_no_zero <- function(where) {
  stop("No reading at 0 h ", where, ". Rebase the clock onto the first image after ",
       "treatment, as prepare_inputs.R does in the gDRworkshops example, and rerun the draft.",
       call. = FALSE)
}

# Treatment labels and time points the way step 3 builds them: the
# time-course assay of gDR_mae.qs2 through gDR::add_treatment_column(). The
# draft's own windows are template defaults, not read from the data, and can
# lie outside it. Rates are fitted per well, so coverage is counted per plate,
# in column `plate`.
.step3_data <- function(report_dir) {
  mae <- qs2::qs_read(file.path(report_dir, "gDR_data", "gDR_mae.qs2"))
  se <- mae[[get_supported_experiments("time-course")]]
  input_assay <- get_fit_profile("time-course")$input_assay
  # gDRcore skips the normalization, with only a warning, when no plate has a 0 h reading
  if (!input_assay %in% SummarizedExperiment::assayNames(se)) {
    .stop_no_zero("on any plate")
  }
  dt <- convert_se_assay_to_dt(se, input_assay)
  dt <- gDR::add_treatment_column(data.table::as.data.table(dt))
  col_barcode <- intersect(get_env_identifiers("barcode"), names(dt))[1]
  out <- unique(dt[, c(col_cellline, col_barcode, col_duration, "treatment"), with = FALSE])
  data.table::setnames(out, col_barcode, "plate")
}

.timepoints <- function(step3) {
  unique(step3[, c(col_cellline, "plate", col_duration), with = FALSE])
}

.duration_ranges <- function(timepoints) {
  timepoints[, .(first_h = min(get(col_duration)), last_h = max(get(col_duration)),
                 n_timepoints = .N), by = c(col_cellline, "plate")]
}


# -----------------------------------------------------------------------------
# 3. PRE-FLIGHT
# -----------------------------------------------------------------------------

if (!nzchar(project_name) || grepl("[/\\\\[:space:]]", project_name)) {
  stop("project_name must be non-empty and contain no whitespace or path ",
       "separators. Got: '", project_name, "'")
}
checkmate::assert_choice(phase, c("draft", "analysis"))

if (phase == "draft") {
  for (f in c(manifest_file, template_files, results_files,
              drug_annotation_file, cell_line_annotation_file)) {
    checkmate::assert_file_exists(f)
  }
  if (length(template_files) == 0 || length(results_files) == 0) {
    stop("template_files and results_files must each name at least one file.")
  }
  # gDRimport reads Incucyte .xlsx, .csv and .tsv exports; a .txt export loses
  # its preamble. All of these fail far from the cause, so stop here.
  readable <- c("xlsx", "csv", "tsv")
  bad <- results_files[!tolower(tools::file_ext(results_files)) %in% readable]
  if (length(bad) > 0) {
    stop("Incucyte exports must be ", toString(readable), "; convert these first: ",
         toString(bad))
  }
  # run_report() stages every input into raw_data/ by file name, overwriting,
  # so two exports with the same name from different folders become one plate
  staged <- basename(c(manifest_file, template_files, results_files))
  dup <- unique(staged[duplicated(staged)])
  if (length(dup) > 0) {
    stop("Input files must have distinct names; these would overwrite each other ",
         "in raw_data/: ", toString(dup))
  }
}


# -----------------------------------------------------------------------------
# 4. RUN
# -----------------------------------------------------------------------------

if (phase == "draft") {
  dir.create(project_dir, showWarnings = FALSE, recursive = TRUE)
  gDR::run_report(
    manifest = manifest_file,
    treatment = paste(template_files, collapse = ","),
    raw_data = paste(results_files, collapse = ","),
    drug_annotation_path = drug_annotation_file,
    cell_line_annotation_path = cell_line_annotation_file,
    rmd_template_path = template_dirs,
    output_dir = project_dir,
    steps = 1:2,
    embed = TRUE
  )

  report_dir <- .report_dir()
  draft_path <- file.path(report_dir, "raw_data",
                          "time_course_plot_params_DRAFT.yml")
  step3 <- .step3_data(report_dir)
  ranges <- .duration_ranges(.timepoints(step3))

  cat("\n==================== DRAFT COMPLETE ====================\n")
  cat("Report so far : ", file.path(report_dir, "2-processing_and_QC.html"), "\n", sep = "")
  cat("Draft config  : ", draft_path, "\n", sep = "")
  cat("Treatments    : ", data.table::uniqueN(step3$treatment), "\n", sep = "")
  cat("Time points per plate (Duration in hours, as in the exports):\n")
  print(ranges, row.names = FALSE)

  # A plate without a 0 h reading gets NA LogFoldChange and its rates drop out
  # of the tables without an error.
  no_zero <- ranges[first_h != 0]
  if (NROW(no_zero) > 0) {
    .stop_no_zero(paste("on plate(s)", toString(no_zero$plate)))
  }
  cat("\nNext: copy the draft, agree the windows and normalization with the user,\n",
      "then run this script with phase = \"analysis\" and config_file set.\n", sep = "")
}

if (phase == "analysis") {
  checkmate::assert_file_exists(config_file)
  report_dir <- .report_dir()

  # Rule 6 is a data-loss trap, not a correctness one: the draft is rewritten
  # on every draft run, so editing it in place loses the agreed windows the
  # next time anyone reruns the draft. Refuse the draft itself by path.
  if (normalizePath(config_file) ==
      normalizePath(file.path(report_dir, "raw_data",
                              "time_course_plot_params_DRAFT.yml"),
                    mustWork = FALSE)) {
    stop("config_file is the draft itself. Every draft run regenerates it, ",
         "so edits here are lost. Copy it, edit the copy, and point ",
         "config_file at that.", call. = FALSE)
  }

  config <- yaml::read_yaml(config_file)
  step3 <- .step3_data(report_dir)
  timepoints <- .timepoints(step3)

  # Every check below guards a failure that step 3 does not report: a window
  # outside the data, an unmatched label or an unknown cell line all give a
  # green report with empty or missing plots.
  problems <- character(0)

  # step 3 stops without cell lines, but only after the import and the plots
  target_cl <- if (length(config$cell_lines) > 0) config$cell_lines else config$cell_line
  if (length(target_cl) == 0) {
    problems <- c(problems, "cell_lines is required")
  }

  # step 3 reads early, mid and late only; any other window would be ignored
  periods <- grep("_period$", names(config), value = TRUE)
  unread <- setdiff(periods, c("early_period", "mid_period", "late_period"))
  if (length(unread) > 0) {
    problems <- c(problems, paste("windows step 3 does not read:", toString(unread)))
  }
  periods <- intersect(periods, c("early_period", "mid_period", "late_period"))
  for (p in c("early_period", "late_period")) {
    if (!p %in% periods) {
      problems <- c(problems, sprintf("'%s' is required", p))
    }
  }
  for (p in periods) {
    w <- suppressWarnings(as.numeric(config[[p]]))
    if (length(w) != 2 || anyNA(w) || w[1] >= w[2]) {
      problems <- c(problems, sprintf("%s must be c(start, end) with start < end", p))
      next
    }
    # windows are half-open [start, end), as in gDRcore; a growth rate is a
    # slope fitted per well, so every plate needs at least two time points -
    # a plate with fewer gets NA rates, which the averages then drop silently
    n_in <- timepoints[get(col_cellline) %in% target_cl,
                       .(n = sum(get(col_duration) >= w[1] & get(col_duration) < w[2])),
                       by = c(col_cellline, "plate")]
    short <- n_in[n < 2]
    if (NROW(short) > 0) {
      problems <- c(problems, sprintf(
        paste("%s [%s, %s) holds fewer than 2 time points on plate(s) %s;",
              "choose a window every plate covers, or drop those plates from the inputs"),
        p, w[1], w[2],
        toString(sprintf("%s (%s: %d)", short$plate, short[[col_cellline]], short$n))))
    }
  }

  period_names <- sub("_period$", "", periods)
  nm <- config$normalization_map
  missing_map <- setdiff(period_names, names(nm))
  if (length(missing_map) > 0) {
    problems <- c(problems, paste("normalization_map lacks:", toString(missing_map)))
  }
  bad_ref <- setdiff(unlist(nm), c("None", period_names))
  if (length(bad_ref) > 0) {
    problems <- c(problems, paste("normalization_map refers to unknown periods:",
                                  toString(bad_ref)))
  }

  unknown_cl <- setdiff(target_cl, timepoints[[col_cellline]])
  if (length(unknown_cl) > 0) {
    problems <- c(problems, paste("cell_lines not in the data:", toString(unknown_cl)))
  }

  unknown_trt <- setdiff(unlist(config$treatment_comparisons), step3$treatment)
  if (length(unknown_trt) > 0) {
    problems <- c(problems, paste("treatment labels not in the data:",
                                  toString(unknown_trt)))
  }

  if (length(problems) > 0) {
    stop("The config would give an incomplete report:\n  - ",
         paste(problems, collapse = "\n  - "), call. = FALSE)
  }

  gDR::run_report(
    configuration_file_path = normalizePath(config_file),
    rmd_template_path = template_dirs,
    output_dir = project_dir,
    steps = 3,
    resume = TRUE,
    embed = TRUE
  )

  report_dir <- .report_dir()
  cat("\n==================== ANALYSIS COMPLETE ====================\n")
  cat("Report  : ", file.path(report_dir, "3-analysis.html"), "\n", sep = "")
  cat("Tables  : ", toString(list.files(file.path(report_dir, "tables"), full.names = TRUE)), "\n", sep = "")
  cat("Plots   : ", toString(list.files(file.path(report_dir, "plots"), pattern = "\\.pdf$",
                                        full.names = TRUE)), "\n", sep = "")
  cat("MAE     : ", file.path(report_dir, "gDR_data", "gDR_mae.qs2"), "\n", sep = "")
}
