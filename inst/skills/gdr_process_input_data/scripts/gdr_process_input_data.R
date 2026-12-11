# =============================================================================
# gDR — raw plate files to a processed MultiAssayExperiment
# =============================================================================
#
# Manifest + treatment templates + raw plate readings, through gDR's own
# import and processing (gDR::run_report() steps 1-2, the same route as gDR's
# report), to a MultiAssayExperiment saved as .qs2. No report is rendered
# unless report_steps asks for one; the data is the same either way.
#
# The saved .qs2 path printed at the end is this script's deliverable: it is
# what `gdr_generate_plots_and_tables` takes as `mae_file`, and what
# `gdr_data_manipulation` takes as one of its `mae_files`.
#
# Edit only the USER CONFIGURATION block. Everything below it is the pipeline.
#
# =============================================================================


# -----------------------------------------------------------------------------
# 1. USER CONFIGURATION
# -----------------------------------------------------------------------------

# -- Required: output label ---------------------------------------------------
# Short label for the output folder (gDR_processing_<project_name>). Must be
# non-empty and contain no whitespace or path separators. Ask the user for it;
# do not infer it from a filename.
project_name <- ""

# -- Required: the three input roles ------------------------------------------
# Confirm each role with the user. Do not infer a role from a filename — a
# template read as a manifest fails deep in the pipeline with an error that
# points somewhere else entirely.
#
#   manifest_file  : one manifest file        (.xlsx or .tsv)
#   template_files : treatment templates      (.xlsx), one or more
#   results_files  : raw plate readings       (.xlsx, .tsv or .csv), one or more
#
# All of them are copied into <project_dir>/raw_data/ before loading, so the
# output folder is self-contained and the run can be reproduced from it.
manifest_file  <- ""
template_files <- c()
results_files  <- c()

# -- Optional: a report of the import and processing --------------------------
# integer(0), the default: no report, only the processed object. 1: the import
# page; 2: the processing and quality-control page; 1:2: both. Render one only
# when the user asked for it. The processed object is the same either way.
report_steps <- integer(0)

# -- Optional: where the output folder is created -----------------------------
# Defaults to the working directory.
output_dir <- "."


# -----------------------------------------------------------------------------
# 2. SETUP
# -----------------------------------------------------------------------------

suppressPackageStartupMessages({
  library(gDRimport)
  library(gDRcore)
  library(gDRutils)
  library(data.table)
  library(qs2)
  library(MultiAssayExperiment)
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
.report_loaded(c("gDR", "gDRimport", "gDRcore", "gDRutils"))

# gDR::run_report() runs the import and the processing whether or not it
# renders (render_steps), and that is the route this script takes.
if (!"render_steps" %in% names(formals(gDR::run_report))) {
  stop("This gDR has no run_report(render_steps = ); found gDR ",
       utils::packageVersion("gDR"), ".", call. = FALSE)
}

# Column names are configuration in gDR, not constants. Resolve them rather
# than hardcoding: "Barcode" is right today and that is not a guarantee.

sa_name    <- get_supported_experiments("sa")
combo_name <- get_supported_experiments("combo")

# Run a pipeline stage so that a failure says which stage failed and what
# usually causes it. Without this the user sees a bare R error from four calls
# deep with nothing identifying the step it came from.
.try_step <- function(label, hint, expr) {
  tryCatch(expr, error = function(e) {
    message("\n[FAIL] ", label)
    message("  Original error : ", conditionMessage(e))
    # Two wordings: library() says "there is no package called", ggsave() and others say
    # 'The package "x" is required'.
    not_installed <- "there is no package called|package .[A-Za-z0-9.]+. is required"
    if (grepl(not_installed, conditionMessage(e))) {
      hint <- paste("a package is not installed: install the one named above,",
                    "see environment.yml, then run again")
    }
    message("  Likely cause   : ", hint)
    stop(e)
  })
}

# File extensions the gDR importer accepts, per role.
.gdr_valid_ext <- list(
  manifest = c("xlsx", "tsv"),
  template = c("xlsx"),
  raw      = c("xlsx", "tsv", "csv")
)

# Confirm the assembled MAE is one the downstream skills can actually read.
# Processing can succeed and still leave an experiment that fails validation,
# and finding that out here is much cheaper than finding it out mid-render.
.validate_gDR_MAE <- function(mae) {
  checkmate::assert_class(mae, "MultiAssayExperiment")
  supported_exp <- intersect(names(mae), c(sa_name, combo_name))

  if (NROW(supported_exp) == 0) {
    stop(sprintf("MAE contains no supported experiment(s). Found: %s",
                 toString(names(mae))), call. = FALSE)
  }

  for (exp_name in supported_exp) {
    se <- mae[[exp_name]]
    gDRutils::validate_SE(se, expect_single_agent = (exp_name == sa_name))

    if (exp_name == combo_name) {
      checkmate::assert_subset(c("Metrics", "scores"),
                               SummarizedExperiment::assayNames(se))
      # excess/isobolograms only power the isobologram panels downstream, so
      # their absence is worth saying out loud but is not a failure.
      missing_iso <- setdiff(c("excess", "isobolograms"),
                             SummarizedExperiment::assayNames(se))
      if (NROW(missing_iso) > 0) {
        message("NOTE: combination experiment lacks assay(s): ",
                toString(missing_iso),
                " — isobologram/excess panels will be skipped downstream.")
      }
    }
  }
  invisible(NULL)
}


# -----------------------------------------------------------------------------
# 3. PRE-FLIGHT
# -----------------------------------------------------------------------------
# Each of these catches, in seconds, something that would otherwise fail many
# minutes in with an error pointing at the wrong thing.

if (!nzchar(project_name) || grepl("[/\\\\[:space:]]", project_name)) {
  stop("project_name must be non-empty and contain no whitespace or path ",
       "separators. Got: '", project_name, "'")
}

if (!nzchar(manifest_file))      stop("manifest_file is required.")
if (length(template_files) == 0) stop("template_files is required (one or more).")
if (length(results_files) == 0)  stop("results_files is required (one or more).")

for (f in c(manifest_file, template_files, results_files)) {
  if (!nzchar(f) || !file.exists(f)) {
    stop("Input file missing or unreadable: '", f, "'")
  }
}

# The three roles are copied into one raw_data/ directory, so two files sharing
# a basename would silently clobber each other.
all_basenames <- basename(c(manifest_file, template_files, results_files))
dup_names <- all_basenames[duplicated(all_basenames)]
if (length(dup_names) > 0) {
  stop("Input files share basenames (they would clobber each other when ",
       "copied into raw_data/): ", toString(unique(dup_names)))
}

check_role_ext <- function(paths, role) {
  ext <- tolower(tools::file_ext(paths))
  bad <- paths[!ext %in% .gdr_valid_ext[[role]]]
  if (length(bad) > 0) {
    stop(role, " file(s) have unsupported extension(s): ", toString(bad),
         ". Allowed for ", role, ": ", toString(.gdr_valid_ext[[role]]))
  }
}
if (length(report_steps) > 0 && !all(report_steps %in% 1:2)) {
  stop("report_steps must be integer(0), 1, 2 or 1:2. Got: ", toString(report_steps))
}

check_role_ext(manifest_file,  "manifest")
check_role_ext(template_files, "template")
check_role_ext(results_files,  "raw")

# gDR::run_report() links "current" to the run folder with the path it is given, and a relative
# link target resolves from the link's own folder, so a relative output_dir (the default ".")
# leaves "current" pointing nowhere. Hand it an absolute path.
dir.create(output_dir, showWarnings = FALSE, recursive = TRUE)
output_dir <- normalizePath(output_dir, mustWork = TRUE)
project_dir <- file.path(output_dir, paste0("gDR_processing_", project_name))
dir.create(project_dir, showWarnings = FALSE, recursive = TRUE)


# -----------------------------------------------------------------------------
# 4. PIPELINE
# -----------------------------------------------------------------------------

message("Importing and processing for project '", project_name, "' ...")

# One call, the same import and processing gDR's own report runs: import_data()
# for every input type (with the annotation pass), then
# runDrugResponseProcessingPipeline() on every data type. run_report() stages
# the inputs into <run>/raw_data/ and writes <run>/gDR_data/gDR_input.qs2 and
# gDR_mae.qs2 whether or not it renders; render_steps picks the pages, none by
# default. The plate-reader format is detected from the first raw file, as the
# report does.
.try_step(
  label = sprintf("run_report (steps 1-2, report pages: %s)",
                  if (length(report_steps)) toString(report_steps) else "none"),
  hint  = paste("check that each file has the expected format for its role,",
                "that the manifest Treatment values reference template file",
                "names exactly, and that untreated/vehicle controls are present"),
  expr  = gDR::run_report(
    manifest = manifest_file,
    treatment = paste(template_files, collapse = ","),
    raw_data = paste(results_files, collapse = ","),
    output_dir = project_dir,
    steps = 1:2,
    render_steps = report_steps
  )
)

run_dir  <- normalizePath(file.path(project_dir, "current"), mustWork = TRUE)
mae_path <- file.path(run_dir, "gDR_data", "gDR_mae.qs2")
mae <- qs2::qs_read(mae_path)

if (length(names(MultiAssayExperiment::experiments(mae))) == 0) {
  stop("No supported experiment was identified in the input. Check that the ",
       "treatment templates contain the mandatory Gnumber and Concentration ",
       "tabs, and that at least one manifest row points to a non-'Untreated' ",
       "template.")
}
message("Experiments identified: ",
        toString(names(MultiAssayExperiment::experiments(mae))))

.try_step(
  label = "validate assembled MAE",
  hint  = paste("a pipeline stage produced an incomplete experiment — check",
                "the [FAIL] messages above, if any"),
  expr  = .validate_gDR_MAE(mae)
)


# -----------------------------------------------------------------------------
# 5. SAVE AND REPORT
# -----------------------------------------------------------------------------


# What the user and the next skill need: the path, and enough about the
# contents to choose parameters without opening it.
cat("\n==================== PROCESSING COMPLETE ====================\n")
cat("MAE saved to : ", mae_path, "\n", sep = "")
cat("Experiments  : ", toString(names(mae)), "\n", sep = "")
import_record <- attr(qs2::qs_read(file.path(run_dir, "gDR_data", "gDR_input.qs2")),
                      "gDR_import", exact = TRUE)
if (!is.null(import_record$instrument)) {
  cat("Plate format : ", import_record$instrument, "\n", sep = "")
}

for (e in names(mae)) {
  se <- mae[[e]]
  rd <- SummarizedExperiment::rowData(se)
  cd <- SummarizedExperiment::colData(se)
  dn <- get_env_identifiers("drug_name")
  cn <- get_env_identifiers("cellline_name")
  cat("  ", e, ": ",
      if (dn %in% names(rd)) length(unique(rd[[dn]])) else NROW(rd), " drug(s), ",
      if (cn %in% names(cd)) length(unique(cd[[cn]])) else NROW(cd), " cell line(s), ",
      "assays: ", toString(SummarizedExperiment::assayNames(se)), "\n", sep = "")
}

# Whether GR metrics are available decides what can be plotted downstream, and
# it depends on Day-0 plates being present in the input.
gr_present <- FALSE
for (e in names(mae)) {
  an <- SummarizedExperiment::assayNames(mae[[e]])
  if ("Normalized" %in% an) {
    dt <- try(gDRutils::convert_se_assay_to_dt(mae[[e]], "Normalized"),
              silent = TRUE)
    if (!inherits(dt, "try-error") && "GR" %in% unique(dt$normalization_type)) {
      gr_present <- TRUE
    }
  }
}
cat("GR metrics   : ", if (gr_present) "present" else
    "absent (no Day-0 data — downstream plots are RV only)", "\n", sep = "")
cat("Raw inputs   : ", file.path(run_dir, "raw_data"), "\n", sep = "")
reports <- list.files(run_dir, pattern = "^[12]-.*[.]html$", full.names = TRUE)
cat("Report pages : ", if (length(reports)) toString(reports) else
    "none (report_steps was empty)", "\n", sep = "")
cat("=============================================================\n")
cat("\nNext: pass this path to gdr_generate_plots_and_tables as 'mae_file',\n")
cat("or to gdr_data_manipulation to merge or filter it first.\n")
