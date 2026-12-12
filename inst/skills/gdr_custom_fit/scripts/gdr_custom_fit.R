# =============================================================================
# gDR — fit an existing dataset with a model other than the pipeline's own
# =============================================================================
#
# A processed MultiAssayExperiment in, the same object out with one assay
# added: the result of applying a fit function to one of its experiments.
# The pipeline's own Metrics assay is left alone unless you say otherwise.
#
# The fit is recorded in the object's provenance, so it can be replayed with
# gDRutils::refit_from_provenance().
#
# Deliverable: the path of the new .qs2, which gdr_generate_plots_and_tables
# takes as mae_file.
#
# Edit only the USER CONFIGURATION block. Everything below it is the run.
#
# =============================================================================


# -----------------------------------------------------------------------------
# 1. USER CONFIGURATION
# -----------------------------------------------------------------------------

# -- Required: the object and the experiment to fit ---------------------------
# experiment must be one of names(mae). The script checks it resolves to a
# registered fit profile and stops with the list of profiles if it does not.
mae_file     <- ""
experiment   <- ""

# -- Required: the fit function, one way or the other -------------------------
# fit_fn_name is an entry from the catalogue the script prints, e.g.
# "bliss_fit_fn". fit_fn_file is a path to a file you wrote that defines
# fit_fn(). Set exactly one; the script stops if both or neither are set.
#
# A supplied file must define fit_fn, taking one data.table and returning a
# named list, and must wrap it in gDRutils::set_fit_fn_info() so the recipe
# records a model name rather than an anonymous closure.
fit_fn_name  <- ""
fit_fn_file  <- NULL

# -- Required: where the results go -------------------------------------------
# output_assay is a new name unless the user asked for an existing one.
# fit_source names the analysis and is half the upsert key: running twice with
# the same fit_source updates those rows rather than adding duplicates.
output_assay <- ""
fit_source   <- ""
output_file  <- ""

# -- Optional: a second pass over each drug x cell line -----------------------
# summary_fn is called once per cell on everything fit_fn produced for it,
# which is where a metric that aggregates across normalization types belongs.
# Give it as a name, e.g. "musyc_summary_fn". Needs summary_assay.
summary_fn    <- NULL
summary_assay <- NULL

# -- Optional: arguments and merge behaviour ----------------------------------
# fit_args reaches fit_fn after the data and is recorded in the provenance,
# which a closure would not be. merge = "merge" upserts on fit_source;
# "replace" overwrites the whole assay and is refused on Metrics unless
# allow_metrics_replace is TRUE.
fit_args              <- list()
merge                 <- "merge"
allow_metrics_replace <- FALSE

# -- Optional: the solver, for a fit function that takes one ------------------
# A fit function with a `solver` argument hands the curve to a solver, the
# optimiser that finds its parameters. NULL keeps the function's own default.
# Otherwise give a name from the solver list the script prints, which is read
# from gDRutils::get_solver_info(). Refused for a function that takes none.
solver                <- NULL

# -- Optional: a solver of your own -------------------------------------------
# Only when the user has asked to write one. solver_file is a path to a file
# that defines solver_fn(conc, x, model, control), with the contract of
# gDRutils::solver_drc(): it returns list(params = c(h =, x_inf =, x_0 =,
# ec50 =), rss =, converged =, message =). It is checked against a known
# curve, then registered for this run only as solver_name, with
# solver_description, and used as the solver. Leave solver as NULL.
solver_file           <- NULL
solver_name           <- NULL
solver_description    <- NULL


# -----------------------------------------------------------------------------
# 2. SETUP
# -----------------------------------------------------------------------------

suppressPackageStartupMessages({
  library(gDRutils)
  library(MultiAssayExperiment)
  library(SummarizedExperiment)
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
.report_loaded(c("gDRutils", "gDRcore"))

# gDRcore provides the combination fits and registers them. A fit function is
# only in the catalogue once the package providing it has been loaded, so load
# it here rather than leaving the menu short for a reason nobody can see.
.have_gdrcore <- requireNamespace("gDRcore", quietly = TRUE)

# Name the stage that failed and a likely cause. A fit that dies three
# experiments deep otherwise reports an error about assay dimnames.
.try_step <- function(label, hint, expr) {
  tryCatch(expr, error = function(e) {
    message("\n[FAIL] ", label)
    message("  Original error : ", conditionMessage(e))
    message("  Likely cause   : ", hint)
    stop(e)
  })
}

.assay_dt <- function(se, assay_name) {
  if (!assay_name %in% SummarizedExperiment::assayNames(se)) {
    return(NULL)
  }
  data.table::as.data.table(
    BumpyMatrix::unsplitAsDataFrame(
      SummarizedExperiment::assay(se, assay_name),
      row.field = "row", column.field = "column"
    )
  )
}


# -----------------------------------------------------------------------------
# 3. PRE-FLIGHT
# -----------------------------------------------------------------------------

# Each of these catches, in seconds, something that would otherwise fail many
# minutes in with an error pointing at the wrong thing.

for (nm in c("mae_file", "experiment", "output_assay", "fit_source",
             "output_file")) {
  if (!nzchar(get(nm))) {
    stop(nm, " must be set in the USER CONFIGURATION block.", call. = FALSE)
  }
}

checkmate::assert_file_exists(mae_file)
if (tolower(tools::file_ext(mae_file)) != "qs2") {
  stop("mae_file must be a .qs2. Got: '", mae_file, "'", call. = FALSE)
}
if (normalizePath(mae_file) == normalizePath(output_file, mustWork = FALSE)) {
  stop("output_file is the input. Write the result somewhere else.",
       call. = FALSE)
}

# Exactly one source for the function. Both set is ambiguous rather than
# harmless: one of them would be silently ignored.
# Both guarded against NULL, not just the file one: setting fit_fn_name to
# NULL is the obvious way to turn it off when you switch to a file, and
# nzchar(NULL) is logical(0), which makes the test below fail with
# "argument is of length zero" instead of saying what is wrong.
.named <- !is.null(fit_fn_name) && nzchar(fit_fn_name)
.filed <- !is.null(fit_fn_file) && nzchar(fit_fn_file)
if (.named == .filed) {
  stop("Set exactly one of fit_fn_name and fit_fn_file.", call. = FALSE)
}

if (!is.null(summary_fn) && is.null(summary_assay)) {
  stop("summary_fn needs summary_assay.", call. = FALSE)
}

checkmate::assert_choice(merge, c("merge", "replace"))
if (output_assay == "Metrics" && merge == "replace" &&
    !isTRUE(allow_metrics_replace)) {
  stop("merge = \"replace\" on the Metrics assay discards the pipeline's own ",
       "fit. It is recoverable through refit_from_provenance(), but only as ",
       "well as the recipe stored, and anything reading Metrics changes with ",
       "it. Set allow_metrics_replace <- TRUE if that is what was asked for.",
       call. = FALSE)
}

mae <- .try_step(
  label = "read the MultiAssayExperiment",
  hint  = "the file is not a .qs2 written by the gDR pipeline",
  expr  = qs2::qs_read(mae_file)
)
if (!methods::is(mae, "MultiAssayExperiment")) {
  stop("'", mae_file, "' does not contain a MultiAssayExperiment.",
       call. = FALSE)
}
checkmate::assert_choice(experiment, names(mae))

# data_type is a registered profile, and an experiment name is not guaranteed
# to be one: an object from an older registered dataset can carry an
# experiment this release has no profile for. apply_fit() would say so, less
# usefully and later.
profiles <- gDRutils::get_fit_profiles()
if (!experiment %in% names(profiles)) {
  stop("No fit profile for experiment '", experiment, "'. Registered: ",
       toString(names(profiles)),
       ". A profile defines how the experiment is sliced; registering one is ",
       "a decision for the gDR platform, not for this run.", call. = FALSE)
}
profile <- profiles[[experiment]]

se <- mae[[experiment]]
if (!profile$input_assay %in% SummarizedExperiment::assayNames(se)) {
  stop("Experiment '", experiment, "' has no '", profile$input_assay,
       "' assay, which its profile fits from. Present: ",
       toString(SummarizedExperiment::assayNames(se)), call. = FALSE)
}


# -----------------------------------------------------------------------------
# 4. RUN
# -----------------------------------------------------------------------------

catalogue <- gDRutils::get_fit_fns(data_type = experiment)
message("Fit functions for '", experiment, "': ",
        if (is.null(catalogue) || NROW(catalogue) == 0L) "none" else
          toString(paste0(catalogue$name,
                          ifelse(catalogue$available, "", " (unavailable)"))))

if (.named) {
  fit_fn <- .try_step(
    label = paste0("resolve fit function '", fit_fn_name, "'"),
    hint  = "the name is not exported here; check the catalogue printed above",
    expr  = gDRutils::get_fit_fn(fit_fn_name)
  )
  if (fit_fn_name %in% catalogue$name &&
      !isTRUE(catalogue$available[catalogue$name == fit_fn_name])) {
    stop("'", fit_fn_name, "' is registered but cannot run here.", call. = FALSE)
  }
} else {
  # Sourced into its own environment: the file is the user's, they have seen
  # it, and keeping it out of the global environment means a name in it cannot
  # quietly replace something this script relies on.
  fit_env <- new.env(parent = globalenv())
  .try_step(
    label = paste0("source ", fit_fn_file),
    hint  = "the file does not parse, or it errors while being read",
    expr  = sys.source(normalizePath(fit_fn_file), envir = fit_env)
  )
  if (!exists("fit_fn", envir = fit_env, inherits = FALSE) ||
      !is.function(get("fit_fn", envir = fit_env))) {
    stop("'", fit_fn_file, "' must define a function called fit_fn.",
         call. = FALSE)
  }
  fit_fn <- get("fit_fn", envir = fit_env)
  if (is.null(attr(fit_fn, "fit_fn_info"))) {
    stop("fit_fn carries no description. Wrap it in ",
         "gDRutils::set_fit_fn_info(fn, model = , description = ) so the ",
         "provenance records a model instead of an anonymous closure.",
         call. = FALSE)
  }
}

summary_fn_obj <- NULL
if (!is.null(summary_fn)) {
  summary_fn_obj <- .try_step(
    label = paste0("resolve summary function '", summary_fn, "'"),
    hint  = "the name is not exported by gDRutils or gDRcore",
    expr  = if (summary_fn %in% catalogue$name) {
      gDRutils::get_fit_fn(summary_fn)
    } else if (.have_gdrcore && summary_fn %in% getNamespaceExports("gDRcore")) {
      getExportedValue("gDRcore", summary_fn)
    } else {
      getExportedValue("gDRutils", summary_fn)
    }
  )
}

# The solver. Only a function with a `solver` argument has one. For it, say
# which solver runs when none is chosen, and list what else is registered, so
# the choice is offered from the environment rather than from memory.
.takes_solver <- "solver" %in% names(formals(fit_fn))
solver_used <- "not applicable: this fit function takes no solver"

# A supplied solver is the user's file, so it is sourced into its own
# environment and checked before anything is fitted with it. The check is a
# known answer: a noiseless Hill curve the solver has to give back. A solver
# that returns the wrong shape, or plausible numbers for the wrong curve,
# stops here instead of filling an assay.
solver_check <- NULL
if (!is.null(solver_file)) {
  if (!.takes_solver) {
    stop("The fit function takes no solver, so a solver_file cannot apply ",
         "to it.", call. = FALSE)
  }
  if (!is.null(solver)) {
    stop("Set solver_file or solver, not both.", call. = FALSE)
  }
  if (is.null(solver_name) || !nzchar(solver_name) ||
      is.null(solver_description) || !nzchar(solver_description)) {
    stop("A solver_file needs a solver_name and a solver_description, so ",
         "the solver list and the report can say what ran.", call. = FALSE)
  }
  if (solver_name %in% gDRutils::get_solver_info()$name) {
    stop("'", solver_name, "' is already a registered solver. Choose ",
         "another name.", call. = FALSE)
  }
  solver_env <- new.env(parent = globalenv())
  .try_step(
    label = paste0("source ", solver_file),
    hint  = "the file does not parse, or it errors while being read",
    expr  = sys.source(normalizePath(solver_file), envir = solver_env)
  )
  if (!exists("solver_fn", envir = solver_env, inherits = FALSE) ||
      !is.function(get("solver_fn", envir = solver_env))) {
    stop("'", solver_file, "' must define a function called solver_fn.",
         call. = FALSE)
  }
  solver_fn <- get("solver_fn", envir = solver_env)
  if (!all(c("conc", "x", "model") %in% names(formals(solver_fn)))) {
    stop("solver_fn must take conc, x and model (and control), as ",
         "gDRutils::solver_drc() does.", call. = FALSE)
  }

  # Known curve: x_0 fixed at 1, as the pipeline's 3-parameter fit has it.
  truth <- c(h = 2, x_inf = 0.2, x_0 = 1, ec50 = 0.5)
  conc_k <- 10 ^ seq(-3, 1, length.out = 9)
  x_k <- truth[["x_inf"]] + (truth[["x_0"]] - truth[["x_inf"]]) /
    (1 + (conc_k / truth[["ec50"]]) ^ truth[["h"]])
  model_k <- list(
    free  = c("h", "x_inf", "ec50"),
    fixed = list(x_0 = truth[["x_0"]]),
    start = c(h = 1, x_inf = 0.5, ec50 = stats::median(conc_k)),
    lower = c(h = 0.1, x_inf = -1, ec50 = min(conc_k) / 100),
    upper = c(h = 5, x_inf = 1, ec50 = max(conc_k) * 100)
  )
  sol <- tryCatch(solver_fn(conc_k, x_k, model_k, list()),
                  error = function(e) e)
  if (inherits(sol, "error")) {
    stop("solver_fn errored on a known curve: ", conditionMessage(sol),
         call. = FALSE)
  }
  shape_ok <- is.list(sol) &&
    all(c("params", "rss", "converged") %in% names(sol)) &&
    all(names(truth) %in% names(sol$params)) &&
    is.numeric(sol$rss) && length(sol$rss) == 1L &&
    is.logical(sol$converged) && length(sol$converged) == 1L
  if (!shape_ok) {
    stop("solver_fn does not return the solver contract: list(params = ",
         "c(h, x_inf, x_0, ec50), rss, converged, message).", call. = FALSE)
  }
  got <- unlist(sol$params[names(truth)])
  rel <- abs(got - truth) / pmax(abs(truth), 1e-12)
  solver_check <- sprintf(
    "known curve h=2, x_inf=0.2, ec50=0.5: converged=%s, max relative error %s",
    isTRUE(sol$converged), signif(max(rel), 3))
  message("Solver check: ", solver_check, ".")
  if (!isTRUE(sol$converged) || !all(is.finite(got)) || max(rel) > 1e-2) {
    stop("solver_fn did not recover a noiseless known curve (", solver_check,
         "). Stop and work out why before fitting data with it.",
         call. = FALSE)
  }

  gDRutils::register_solver(solver_name, solver_fn, solver_description)
  solver <- solver_name
}

if (.takes_solver) {
  default_fn <- tryCatch(eval(formals(fit_fn)$solver, environment(fit_fn)),
                         error = function(e) NULL)
  default_name <- "the fit function's own default"
  solvers <- gDRutils::get_solver_info()
  menu <- gDRutils::get_solvers(available_only = FALSE)
  hit <- names(Filter(function(f) identical(f, default_fn), menu))
  if (length(hit)) default_name <- hit[1]
  message("Solvers: ", paste0(
    solvers$name,
    ifelse(solvers$name == default_name, " (default)", ""),
    ifelse(solvers$available, "", " (unavailable)"),
    " - ", solvers$description, collapse = "; "))
  if ("solver" %in% names(fit_args)) {
    stop("Set the solver in 'solver', by name, not in fit_args.", call. = FALSE)
  }
  if (is.null(solver)) {
    solver_used <- paste0(default_name, " (default)")
  } else {
    if (!solver %in% solvers$name) {
      stop("'", solver, "' is not a registered solver. Registered: ",
           toString(solvers$name), ".", call. = FALSE)
    }
    if (!isTRUE(solvers$available[solvers$name == solver])) {
      stop("Solver '", solver, "' is registered but cannot run here.", call. = FALSE)
    }
    fit_args$solver <- menu[[solver]]
    solver_used <- if (identical(solver, default_name)) {
      paste0(solver, " (default)")
    } else {
      solver
    }
  }
} else if (!is.null(solver)) {
  stop("The fit function takes no solver, so 'solver' cannot apply to it. ",
       "Leave solver as NULL.", call. = FALSE)
}

# The gate. A wrong fit_fn does not raise: it returns plausible numbers. So
# before trusting one that has not been reviewed, reproduce an answer that is
# already known through the same machinery, and compare.
if (.filed) {
  reference <- switch(
    experiment,
    "single-agent" = list(fn = "fit_drug_response_metrics", pkg = "gDRutils",
                          against = "Metrics", col = "xc50"),
    "combination"  = list(fn = "bliss_fit_fn", pkg = "gDRcore",
                          against = "scores", col = NULL),
    NULL
  )
  if (is.null(reference) || !requireNamespace(reference$pkg, quietly = TRUE)) {
    message("NOTE: no reference fit for '", experiment,
            "', so the supplied function was not checked against a known ",
            "answer. Treat its output as unverified.")
  } else {
    ref_se <- .try_step(
      label = "validation gate: reference fit",
      hint  = paste("the reference fit itself failed, so the problem is the",
                    "object or the framework, not the function you supplied"),
      expr  = gDRutils::apply_fit(
        se           = se,
        fit_fn       = getExportedValue(reference$pkg, reference$fn),
        data_type    = experiment,
        output_assay = ".validation_reference",
        merge        = "replace",
        on_error     = "warn",
        fit_source   = "validation_reference"
      )
    )
    ref_dt  <- .assay_dt(ref_se, ".validation_reference")
    orig_dt <- .assay_dt(se, reference$against)
    message("Validation gate: reference '", reference$fn, "' wrote ",
            NROW(ref_dt), " rows; the pipeline's '", reference$against,
            "' has ", if (is.null(orig_dt)) 0L else NROW(orig_dt), ".")
    if (is.null(orig_dt) || NROW(ref_dt) == 0L) {
      stop("The validation gate could not compare: one side is empty. Stop ",
           "and work out why before trusting a custom fit on this object.",
           call. = FALSE)
    }
    if (is.null(reference$col)) {
      message("NOTE: no column to compare against '", reference$against,
              "', so only the row counts were checked.")
    } else {
      # Equal row counts say nothing about the numbers, so compare the values:
      # the same +/-Inf pattern, and finite values within 1e-6 relative.
      if ("fit_source" %in% names(orig_dt)) {
        orig_dt <- orig_dt[orig_dt$fit_source == "gDR", ]
      }
      key <- intersect(c("row", "column", profile$slicing_cols), names(ref_dt))
      cols <- c(key, reference$col)
      both <- merge(orig_dt[, cols, with = FALSE], ref_dt[, cols, with = FALSE],
                    by = key, suffixes = c(".pipeline", ".reference"))
      a <- both[[paste0(reference$col, ".pipeline")]]
      b <- both[[paste0(reference$col, ".reference")]]
      same_inf <- identical(is.finite(a), is.finite(b)) &&
        isTRUE(all(a[is.infinite(a)] == b[is.infinite(a)]))
      fin <- is.finite(a) & is.finite(b)
      rel <- abs(a[fin] - b[fin]) / pmax(abs(a[fin]), 1e-12)
      max_rel <- if (length(rel)) max(rel) else 0
      message("Validation gate: ", reference$col, " on ", NROW(both),
              " matched rows, max relative difference ", signif(max_rel, 3), ".")
      if (NROW(both) == 0L || !same_inf || max_rel > 1e-6) {
        stop("The validation gate failed: the reference fit does not reproduce ",
             "the pipeline's ", reference$col, ". Stop and work out why before ",
             "trusting a custom fit on this object.", call. = FALSE)
      }
    }
  }
}

se_out <- .try_step(
  label = paste0("apply_fit into '", output_assay, "'"),
  hint  = "fit_fn errored on every cell, or returned something other than a named list",
  expr  = gDRutils::apply_fit(
    se            = se,
    fit_fn        = fit_fn,
    data_type     = experiment,
    output_assay  = output_assay,
    summary_fn    = summary_fn_obj,
    summary_assay = summary_assay,
    merge         = merge,
    on_error      = "warn",
    fit_source    = fit_source,
    fit_args      = fit_args
  )
)


# -----------------------------------------------------------------------------
# 5. SAVE AND REPORT
# -----------------------------------------------------------------------------

# Coverage. on_error = "warn" skips a cell it cannot fit, so an assay can be
# written with whole slices missing and look exactly like a complete one.
out_dt <- .assay_dt(se_out, output_assay)
slice_col <- profile$slicing_cols[1]
# Cells, not rows: a BumpyMatrix is drugs x cell lines, and each cell is what
# fit_fn is handed once per slice. The row count alone would understate it by
# the number of columns.
expected <- prod(dim(SummarizedExperiment::assay(se_out, profile$input_assay)))

# Counted over the profile's slicing values, so a slice that produced nothing
# shows up as 0 instead of being absent from the table.
coverage <- NULL
empty_slices <- character(0)
if (!is.null(out_dt) && slice_col %in% names(out_dt)) {
  slices <- out_dt[[slice_col]]
  if (length(profile$slicing_values)) {
    slices <- factor(slices, levels = union(profile$slicing_values, unique(slices)))
  }
  coverage <- as.data.frame(table(slices), stringsAsFactors = FALSE)
  names(coverage) <- c(slice_col, "rows")
  empty_slices <- coverage[[slice_col]][coverage$rows == 0L]
}

# A row that was written is not a fit that worked. Functions that report a
# converged flag put a refusal in the assay rather than dropping the cell, so
# without this a run of all-failed fits reads as full coverage.
n_failed <- NA_integer_
if (!is.null(out_dt) && "converged" %in% names(out_dt)) {
  n_failed <- sum(!as.logical(out_dt$converged), na.rm = TRUE)
}

# A parameter outside the range the plate covered was extrapolated, not
# measured. The fit can be a good one and the number still unusable as a
# potency, so it is reported separately from a failure.
n_extrap <- NA_integer_
if (!is.null(out_dt) && "ec50_extrapolated" %in% names(out_dt)) {
  n_extrap <- sum(as.logical(out_dt$ec50_extrapolated), na.rm = TRUE)
}

# The Hill fits report a solver that failed as an invalid fit rather than
# dropping the row, so with a non-default solver the outcome per fit_type is
# what says whether it worked.
fit_types <- NULL
if (.takes_solver && !is.null(out_dt) && "fit_type" %in% names(out_dt)) {
  fit_types <- as.data.frame(table(fit_type = out_dt$fit_type),
                             stringsAsFactors = FALSE)
  names(fit_types)[2] <- "rows"
}

mae[[experiment]] <- se_out
.try_step(
  label = "save the result",
  hint  = "the output directory does not exist, or is not writable",
  expr  = qs2::qs_save(mae, output_file)
)

# allow_source is left at FALSE on purpose: re-running a function the recipe
# stored as source means evaluating that code again. For a supplied function
# that makes the check a no-op, which is reported rather than hidden.
repro <- tryCatch(
  gDRutils::check_reproducibility(se_out, output_assay, fit_source),
  error = function(e) paste("not checked:", conditionMessage(e))
)

cat("\n==================== FIT COMPLETE ====================\n")
cat("Saved to     : ", output_file, "\n", sep = "")
cat("Experiment   : ", experiment, "\n", sep = "")
cat("Assay added  : ", output_assay, "\n", sep = "")
cat("Fit function : ", if (.named) fit_fn_name else fit_fn_file, "\n", sep = "")
cat("Solver       : ", solver_used, "\n", sep = "")
cat("fit_source   : ", fit_source, "\n", sep = "")
cat("Rows written : ", if (is.null(out_dt)) 0L else NROW(out_dt), "\n", sep = "")
cat("Metrics      : ",
    if ("Metrics" %in% SummarizedExperiment::assayNames(se_out) &&
        output_assay != "Metrics") "unchanged" else "written to — see above",
    "\n", sep = "")
if (!is.null(coverage)) {
  cat("\nCoverage by ", slice_col, " (", expected,
      " cells in the input assay):\n", sep = "")
  print(coverage, row.names = FALSE)
  if (length(empty_slices)) {
    cat("No rows for: ", toString(empty_slices), "\n", sep = "")
  }
}
if (!is.na(n_failed)) {
  cat("\nDid not converge: ", n_failed, " of ",
      NROW(out_dt), " rows — report these, do not read their parameters.\n",
      sep = "")
}
if (!is.na(n_extrap) && n_extrap > 0L) {
  cat("ec50 extrapolated: ", n_extrap, " of ", NROW(out_dt),
      " rows — outside the concentrations tested, so not a potency.\n",
      sep = "")
}
if (!is.null(fit_types)) {
  cat("\nOutcome by fit_type:\n")
  print(fit_types, row.names = FALSE)
}
if (!is.null(solver_check)) {
  cat("\nSolver check : ", solver_check, "\n", sep = "")
  cat("Registered for this run only. The provenance stores it as source ",
      "code, so the reproducibility check below cannot re-run it.\n", sep = "")
}
cat("\nReproducibility: ")
print(repro)
cat("======================================================\n")
cat("\nNext: pass this path to gdr_generate_plots_and_tables as 'mae_file',\n")
cat("or to gdr_data_manipulation to merge or filter it.\n")
