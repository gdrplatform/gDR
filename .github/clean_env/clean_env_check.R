# Clean-environment check for the agent skills shipped in inst/skills.
#
# Runs inside bioconductor/bioconductor_docker:devel (see run_clean_env.sh). Installs from
# Bioconductor devel and CRAN, as a user with nothing else set up would. Then runs each skill the
# way an agent would (script copied, its USER CONFIGURATION block filled in, run with Rscript)
# on public test data only.
#
# The package source is set by GDR_CLEAN_SOURCE, and each value is one leg of the check:
#   bioconductor (default)  every package from Bioconductor devel. Proves that the skills run on
#                           what a user installs today and that the floors in environment.yml
#                           are met by it.
#   github-main             gDRutils, gDRimport, gDRcore and gDRplots from the main branches of
#                           github.com/gdrplatform, installed ahead of the Bioconductor versions;
#                           every other package as in the first leg. Proves that the skills run
#                           on the current main branches, so a change on a main branch that
#                           breaks a skill fails this leg before it reaches Bioconductor.
#
# Each skill runs against its own library: the gDR stack shared by all of them, plus only the
# extra packages that skill's environment.yml lists. A package a skill needs but does not list
# therefore shows up as a failure of that skill, not hidden by another skill's list.
#
# Usage: Rscript clean_env_check.R <skills_dir> <work_dir>
# Writes <work_dir>/summary.md and one log per step; exits non-zero if any step failed.

args <- commandArgs(trailingOnly = TRUE)
skills_dir <- normalizePath(if (length(args) >= 1) args[[1]] else "/skills", mustWork = TRUE)
work_dir <- if (length(args) >= 2) args[[2]] else "/out"
dir.create(work_dir, showWarnings = FALSE, recursive = TRUE)
work_dir <- normalizePath(work_dir)
options(warn = 1, repos = c(CRAN = "https://cloud.r-project.org"))

# The time-course example is cloned from gDRworkshops and its prepare_inputs.R is sourced, so the
# clone is pinned to a commit: a push to that repository must not change what this run executes.
WORKSHOPS_URL <- "https://github.com/gdrplatform/gDRworkshops.git"
WORKSHOPS_COMMIT <- "9864f5335f174dc725c101db8a38323a19d81672"

SKILLS <- c("gdr_process_input_data", "gdr_generate_plots_and_tables",
            "gdr_data_manipulation", "gdr_custom_fit", "gdr_timecourse_analysis")
# Packages no gDR* package imports; whether a skill has them must come from its own yml.
EXTRAS <- c("summarytools", "svglite", "writexl")

if (!requireNamespace("BiocManager", quietly = TRUE)) install.packages("BiocManager")
if (!requireNamespace("yaml", quietly = TRUE)) install.packages("yaml")

.log <- function(...) cat(format(Sys.time(), "%H:%M:%S"), " ", ..., "\n", sep = "")

SOURCE <- Sys.getenv("GDR_CLEAN_SOURCE", "bioconductor")
if (!SOURCE %in% c("bioconductor", "github-main")) {
  stop("GDR_CLEAN_SOURCE must be 'bioconductor' or 'github-main', not '", SOURCE, "'")
}
GITHUB_MAIN <- c("gDRutils", "gDRimport", "gDRcore", "gDRplots")

# --- Packages present in the image before installation -------------------------------------
preinstalled <- EXTRAS[vapply(EXTRAS, function(p) nzchar(system.file(package = p)), logical(1))]
.log("R ", R.version.string, "; Bioconductor ", as.character(BiocManager::version()))
.log("Extras already in the image: ", if (length(preinstalled)) toString(preinstalled) else "none")

# --- Requirements, read from each environment.yml -------------------------------------------
envs <- lapply(SKILLS, function(s) yaml::read_yaml(file.path(skills_dir, s, "environment.yml")))
names(envs) <- SKILLS
floors <- do.call(rbind, lapply(SKILLS, function(s) {
  rp <- envs[[s]]$r_packages
  data.frame(skill = s, pkg = names(rp), floor = sub("^>=\\s*", "", unlist(rp)),
             stringsAsFactors = FALSE)
}))

lib_root <- file.path(work_dir, "lib")
lib_all <- file.path(lib_root, "all")
lib_fixture <- file.path(lib_root, "fixture")
dir.create(lib_all, recursive = TRUE, showWarnings = FALSE)
dir.create(lib_fixture, recursive = TRUE, showWarnings = FALSE)

.install <- function(pkgs, lib) {
  pkgs <- pkgs[!vapply(pkgs, function(p) nzchar(system.file(package = p, lib.loc = lib)), logical(1))]
  if (length(pkgs)) {
    .log("Installing into ", basename(lib), ": ", toString(pkgs))
    BiocManager::install(pkgs, lib = lib, ask = FALSE, update = FALSE, Ncpus = parallel::detectCores())
  }
}

core <- setdiff(unique(floors$pkg), EXTRAS)
.libPaths(c(lib_all, .libPaths()))
# The github-main leg installs the tip of each main branch first, in dependency order. A package
# found in lib_all is skipped by the installation below, so the Bioconductor versions of these
# packages are never installed in this leg. The commit is resolved once and installed from its
# archive, so the log names the commit that was run.
github_commits <- character(0)
if (identical(SOURCE, "github-main")) {
  if (!requireNamespace("remotes", quietly = TRUE)) install.packages("remotes")
  options(Ncpus = parallel::detectCores())
  for (p in GITHUB_MAIN) {
    url <- paste0("https://github.com/gdrplatform/", p)
    sha <- sub("\\s.*", "", system2("git", c("ls-remote", url, "refs/heads/main"), stdout = TRUE))
    if (length(sha) != 1L || !grepl("^[0-9a-f]{40}$", sha)) stop("cannot resolve the main branch of ", url)
    github_commits[[p]] <- sha
    .log("Installing ", p, " from ", url, " at main (", substr(sha, 1, 7), ")")
    remotes::install_url(paste0(url, "/archive/", sha, ".tar.gz"), lib = lib_all, upgrade = "never",
                         repos = BiocManager::repositories())
  }
}
.install(core, lib_all)
# Test fixtures, never on a skill's library path: the processed MAEs, and writexl for the
# time-course example's own input preparation.
.install(c("gDRtestData", "writexl"), lib_fixture)

skill_libs <- vapply(SKILLS, function(s) {
  lib <- file.path(lib_root, s)
  dir.create(lib, showWarnings = FALSE)
  .install(intersect(names(envs[[s]]$r_packages), EXTRAS), lib)
  lib
}, character(1))

# --- Versions against the floors ------------------------------------------------------------
floors$installed <- vapply(seq_len(nrow(floors)), function(i) {
  tryCatch(as.character(utils::packageVersion(floors$pkg[i], lib.loc = c(skill_libs[[floors$skill[i]]], .libPaths()))),
           error = function(e) NA_character_)
}, character(1))
floors$ok <- mapply(function(installed, floor) {
  !is.na(installed) && (!nzchar(floor) || utils::compareVersion(installed, floor) >= 0)
}, floors$installed, floors$floor, USE.NAMES = FALSE)

# --- Running a skill script as an agent would -----------------------------------------------
.fill <- function(lines, settings) {
  for (nm in names(settings)) {
    i <- grep(sprintf("^%s\\s*<-", nm), lines)[1]
    if (is.na(i)) stop("no top-level assignment of '", nm, "' in the script")
    lines[i] <- paste(nm, "<-", paste(deparse(settings[[nm]]), collapse = " "))
  }
  lines
}

results <- list()
.record <- function(step, skill, status, minutes, log, note = "") {
  missing <- character(0)
  if (file.exists(log)) {
    txt <- readLines(log, warn = FALSE)
    # library() says "there is no package called 'x'"; ggsave() and others 'The package "x" is required'.
    # The name is the first word after the opening quote, whichever quote character R used.
    pattern <- ".*(there is no package called|[Pp]ackage) [^A-Za-z0-9. ]+([A-Za-z0-9.]+).*"
    hits <- grep("there is no package called|[Pp]ackage [^A-Za-z0-9. ]+[A-Za-z0-9.]+[^A-Za-z0-9. ]+ is required",
                 txt, value = TRUE)
    missing <- unique(sub(pattern, "\\2", hits))
  }
  results[[length(results) + 1]] <<- data.frame(
    step = step, skill = skill, status = status, minutes = round(minutes, 1),
    missing = toString(missing), note = note, log = basename(log), stringsAsFactors = FALSE)
  .log(step, ": ", status, if (length(missing)) paste0(" (missing: ", toString(missing), ")"))
}

.run_script <- function(step, skill, script, settings, check = function() TRUE) {
  dir <- file.path(work_dir, "runs", step)
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  settings$output_dir <- dir
  if (!"output_dir" %in% sub("\\s*<-.*", "", readLines(script))) settings$output_dir <- NULL
  filled <- file.path(dir, sub("\\.R$", paste0("_", step, ".R"), basename(script)))
  writeLines(.fill(readLines(script), settings), filled)
  .run(step, skill, filled, dir, check)
}

.run <- function(step, skill, rfile, dir, check = function() TRUE) {
  log <- file.path(work_dir, paste0(step, ".log"))
  t0 <- Sys.time()
  status <- system2("Rscript", rfile, stdout = log, stderr = log, wait = TRUE,
                    env = paste0("R_LIBS=", paste(c(skill_libs[[skill]], lib_all), collapse = ":")))
  ok <- identical(status, 0L) && isTRUE(tryCatch(check(), error = function(e) FALSE))
  .record(step, skill, if (ok) "PASS" else "FAIL",
          as.numeric(difftime(Sys.time(), t0, units = "mins")), log,
          if (identical(status, 0L) && !ok) "script exited 0 but its output is missing" else "")
  invisible(ok)
}

.script <- function(skill) file.path(skills_dir, skill, "scripts", paste0(skill, ".R"))
.testdata <- function(f) {
  p <- system.file("testdata", f, package = "gDRtestData", lib.loc = lib_fixture)
  if (!nzchar(p)) stop("gDRtestData has no ", f)
  p
}
.mae_at <- function(dir, pattern) {
  hits <- list.files(dir, pattern = pattern, recursive = TRUE, full.names = TRUE)
  length(hits) > 0
}

# 1. gdr_process_input_data: gDRimport's example plates; then again rendering report pages 1-2.
td <- gDRimport::get_test_data()
process_settings <- list(
  manifest_file = gDRimport::manifest_path(td),
  template_files = gDRimport::template_path(td),
  results_files = gDRimport::result_path(td)
)
.run_script("process_input_data", "gdr_process_input_data", .script("gdr_process_input_data"),
            c(list(project_name = "clean"), process_settings),
            check = function() .mae_at(file.path(work_dir, "runs", "process_input_data"), "^gDR_mae\\.qs2$"))
.run_script("process_input_data_report", "gdr_process_input_data", .script("gdr_process_input_data"),
            c(list(project_name = "clean_report", report_steps = 1:2), process_settings),
            check = function() .mae_at(file.path(work_dir, "runs", "process_input_data_report"),
                                       "^2-processing_and_QC\\.html$"))

# 2. gdr_generate_plots_and_tables: single-agent and combination objects from gDRtestData.
for (case in list(c("generate_plots_sa", "finalMAE_small.qs2"),
                  c("generate_plots_combo", "finalMAE_combo_matrix_small.qs2"))) {
  step <- case[[1]]
  .run_script(step, "gdr_generate_plots_and_tables", .script("gdr_generate_plots_and_tables"),
              list(project_name = step, mae_file = .testdata(case[[2]]), render = TRUE),
              check = local({
                s <- step
                function() .mae_at(file.path(work_dir, "runs", s), "\\.(svg|png)$")
              }))
}

# 3. gdr_data_manipulation: no script of its own; the merge and filter recipe from its SKILL.md,
# on one gDRtestData object split by drug into two named inputs.
dm_dir <- file.path(work_dir, "runs", "data_manipulation")
dir.create(dm_dir, recursive = TRUE, showWarnings = FALSE)
dm_out <- file.path(dm_dir, "merged.qs2")
writeLines(c(
  "suppressPackageStartupMessages({library(gDRutils); library(MultiAssayExperiment); library(SummarizedExperiment)})",
  sprintf("mae <- qs2::qs_read(%s)", deparse(.testdata("finalMAE_small.qs2"))),
  "idfs <- gDRutils::get_env_identifiers()",
  "e <- 'single-agent'",
  "se <- mae[[e]]",
  "drugs <- sort(unique(rowData(se)[[idfs$drug_name]]))",
  "half <- function(d) { m <- mae[, , e]; m[[e]] <- se[rowData(se)[[idfs$drug_name]] %in% d, ]; m }",
  "maes <- list(part_a = half(drugs[c(TRUE, FALSE)]), part_b = half(drugs[c(FALSE, TRUE)]))",
  "print(gDRutils::merge_compatibility(lapply(maes, function(m) m[[e]])))",
  "merged <- gDRutils::merge_MAE(maes)",
  "got <- sort(unique(rowData(merged[[e]])[[idfs$drug_name]]))",
  "stopifnot(identical(got, drugs))",
  "keep <- drugs[1:2]",
  "sub <- merged; sub[[e]] <- merged[[e]][rowData(merged[[e]])[[idfs$drug_name]] %in% keep, ]",
  "gDRutils::validate_MAE(sub)",
  sprintf("qs2::qs_save(sub, %s)", deparse(dm_out)),
  "cat('Merged drugs:', length(got), '; kept after filter:', length(keep), '\\n')"
), file.path(dm_dir, "data_manipulation.R"))
.run("data_manipulation", "gdr_data_manipulation", file.path(dm_dir, "data_manipulation.R"), dm_dir,
     check = function() file.exists(dm_out))

# 4. gdr_custom_fit: a ready-made single-agent fit and a ready-made synergy fit.
for (case in list(
  list(step = "custom_fit_sa", mae = "finalMAE_small.qs2", experiment = "single-agent",
       fn = "fit_drug_response_metrics_4p", assay = "Metrics_4p"),
  list(step = "custom_fit_combo", mae = "finalMAE_combo_matrix_small.qs2", experiment = "combination",
       fn = "bliss_fit_fn", assay = "bliss_clean_env")
)) {
  out <- file.path(work_dir, "runs", case$step, "fitted.qs2")
  .run_script(case$step, "gdr_custom_fit", .script("gdr_custom_fit"),
              list(mae_file = .testdata(case$mae), experiment = case$experiment,
                   fit_fn_name = case$fn, output_assay = case$assay,
                   fit_source = paste0("clean_env_", case$step), output_file = out),
              check = local({
                o <- out
                function() file.exists(o)
              }))
}

# 5. gdr_timecourse_analysis: the public Niepel et al. example from gDRworkshops, with its own input
# preparation, then the skill's draft phase and its analysis phase with the example's config.
tc_src <- file.path(work_dir, "gDRworkshops")
.git <- function(...) system2("git", c(...), stdout = FALSE, stderr = FALSE)
tc_pinned <- FALSE
if (!dir.exists(tc_src)) {
  tc_pinned <- identical(.git("clone", "-q", "--filter=blob:none", "--sparse", WORKSHOPS_URL, tc_src), 0L) &&
    identical(.git("-C", tc_src, "sparse-checkout", "set", "examples/TimeCourse_Niepel_CellSyst_2019"), 0L) &&
    identical(.git("-C", tc_src, "checkout", "-q", WORKSHOPS_COMMIT), 0L)
} else {
  head <- suppressWarnings(system2("git", c("-C", tc_src, "rev-parse", "HEAD"), stdout = TRUE, stderr = FALSE))
  tc_pinned <- identical(head, WORKSHOPS_COMMIT)
}
tc_ex <- file.path(tc_src, "examples", "TimeCourse_Niepel_CellSyst_2019")
prep_log <- file.path(work_dir, "timecourse_prepare_inputs.log")
prep_status <- NA_integer_
if (tc_pinned) {
  prep_status <- system2("Rscript", c("-e", shQuote(sprintf("setwd(%s); source('prepare_inputs.R')", deparse(tc_ex)))),
                         stdout = prep_log, stderr = prep_log,
                         env = paste0("R_LIBS=", paste(c(lib_fixture, lib_all), collapse = ":")))
}
prepared <- file.path(tc_ex, "prepared")
if (!tc_pinned) {
  .record("timecourse_prepare_inputs", "(fixture)", "FAIL", 0, prep_log,
          paste("gDRworkshops is not at the pinned commit", substr(WORKSHOPS_COMMIT, 1, 7), "; nothing was run"))
} else if (!identical(prep_status, 0L)) {
  .record("timecourse_prepare_inputs", "(fixture)", "FAIL", 0, prep_log,
          "the example's own prepare_inputs.R failed; the skill was not run")
} else {
  tc_inputs <- list(
    project_name = "niepel",
    manifest_file = list.files(prepared, "^manifest.*\\.xlsx$", full.names = TRUE),
    template_files = list.files(prepared, "^Template.*\\.xlsx$", full.names = TRUE),
    results_files = list.files(prepared, "total\\.xlsx$", full.names = TRUE)
  )
  tc_dir <- file.path(work_dir, "runs", "timecourse")
  dir.create(tc_dir, recursive = TRUE, showWarnings = FALSE)
  tc_script <- .script("gdr_timecourse_analysis")
  # Both phases share one output folder, so they share one run directory.
  .tc <- function(step, settings, check) {
    settings$output_dir <- tc_dir
    filled <- file.path(tc_dir, paste0("gdr_timecourse_analysis_", step, ".R"))
    writeLines(.fill(readLines(tc_script), settings), filled)
    .run(step, "gdr_timecourse_analysis", filled, tc_dir, check)
  }
  draft_ok <- .tc("timecourse_draft", c(list(phase = "draft"), tc_inputs),
                  check = function() .mae_at(tc_dir, "^2-processing_and_QC\\.html$"))
  if (draft_ok) {
    config <- file.path(tc_dir, "agreed_config.yml")
    file.copy(file.path(tc_ex, "raw_data", "time_course_plot_params.yml"), config, overwrite = TRUE)
    .tc("timecourse_analysis", c(list(phase = "analysis", config_file = config), tc_inputs),
        check = function() .mae_at(tc_dir, "^3-analysis\\.html$"))
  }
}

# --- Summary --------------------------------------------------------------------------------
res <- do.call(rbind, results)
.md_table <- function(df) {
  c(paste0("| ", paste(names(df), collapse = " | "), " |"),
    paste0("|", paste(rep("---", ncol(df)), collapse = "|"), "|"),
    apply(df, 1, function(r) paste0("| ", paste(r, collapse = " | "), " |")))
}
summary <- c(
  "# Clean-environment check",
  "",
  sprintf("%s. %s, Bioconductor %s. %s.",
          format(Sys.time(), "%Y-%m-%d %H:%M %Z"), R.version.string, as.character(BiocManager::version()),
          if (identical(SOURCE, "github-main")) {
            paste0("Installed from Bioconductor and CRAN, with ",
                   paste0(names(github_commits), " ", substr(github_commits, 1, 7), collapse = ", "),
                   " from the main branches of github.com/gdrplatform")
          } else {
            "Installed from Bioconductor and CRAN only"
          }),
  sprintf("Image: %s. gDRworkshops: %s.", Sys.getenv("GDR_CLEAN_IMAGE_DIGEST", "digest not recorded"),
          substr(WORKSHOPS_COMMIT, 1, 12)),
  sprintf("Extras already in the image before install: %s.",
          if (length(preinstalled)) toString(preinstalled) else "none"),
  "",
  "## Steps", "", .md_table(res), "",
  "## Versions against the environment.yml floors", "",
  .md_table(floors[, c("skill", "pkg", "floor", "installed", "ok")])
)
writeLines(summary, file.path(work_dir, "summary.md"))
cat(summary, sep = "\n")
quit(status = if (all(res$status == "PASS") && all(floors$ok)) 0L else 1L)
