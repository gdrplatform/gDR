# What the report templates need to label the axes of their plots with the fields that are stored with
# the data: the concentration unit of each drug and the label of the normalization of the experiment type.
# The plot functions of gDRplots get data.tables, not the object they come from, so the templates read
# the unit table once per experiment and pass it, with the experiment type, as `conc_unit` and
# `experiment_type`.

# The arguments of the plot functions of gDRplots that the templates pass: `conc_unit` to all of them,
# `experiment_type` to those that have a response label. gDRplots is not a declared dependency (see
# run_report()), and the arguments came with a release whose number depends on the order in which gDRplots
# changes are merged, so the templates look for the arguments themselves, not for a version.
.PLOTS_LABELS_ARGS <- list(
  plot_dose_response_sa_qc_panel = c("conc_unit", "experiment_type"),
  plot_dose_response_sa_by_CLs = c("conc_unit", "experiment_type"),
  plot_dose_response_sa_by_drugs = c("conc_unit", "experiment_type"),
  plot_dose_response_combo_panel = c("conc_unit", "experiment_type"),
  plot_dose_response_combo_series = c("conc_unit", "experiment_type"),
  heatmap_combo_metrics_panel = "conc_unit",
  heatmap_combo_with_isoref_panel = "conc_unit"
)

# Whether gDRplots is installed.
.plots_installed <- function() {
  nzchar(system.file(package = "gDRplots"))
}

# The names of the arguments of a function that gDRplots exports; NULL when it does not export it.
.plots_arguments <- function(fn) {
  f <- tryCatch(getExportedValue("gDRplots", fn), error = function(e) NULL)
  if (is.function(f)) names(formals(f)) else NULL
}

# Stops with a message that names what is missing and says what to install when gDRplots is not installed or
# its plot functions do not have the arguments that the templates pass. Without this the report would stop later,
# at the first plot, with the message that an argument is unused.
#' @keywords internal
.assert_plots_labels <- function(required = .PLOTS_LABELS_ARGS) {
  checkmate::assert_list(required, types = "character", names = "unique", min.len = 1L)
  source_url <- "https://github.com/gdrplatform/gDRplots"
  if (!.plots_installed()) {
    stop("The report plots label their axes with the stored concentration unit, which needs gDRplots with the ",
         "arguments conc_unit and experiment_type in its plot functions, and gDRplots is not installed. ",
         "Install it from ", source_url, ".", call. = FALSE)
  }
  lacking <- lapply(names(required), function(fn) setdiff(required[[fn]], .plots_arguments(fn)))
  names(lacking) <- names(required)
  lacking <- lacking[lengths(lacking) > 0L]
  if (length(lacking)) {
    installed <- tryCatch(as.character(utils::packageVersion("gDRplots")), error = function(e) "unknown")
    # by argument: the functions that lack it
    lacks <- vapply(unique(unlist(lacking)), function(arg) {
      sprintf("%s in %s", arg, toString(names(lacking)[vapply(lacking, function(l) arg %in% l, logical(1))]))
    }, character(1))
    stop(sprintf(
      paste0("The report plots label their axes with the stored concentration unit, which needs a gDRplots ",
             "version with the arguments %s in its plot functions; the installed gDRplots (%s) lacks %s. ",
             "Install a gDRplots version that provides them (%s)."),
      toString(unique(unlist(required))), installed, paste(lacks, collapse = "; "), source_url
    ), call. = FALSE)
  }
  invisible(TRUE)
}

# The concentration unit of each drug of an experiment, as the table of gDRutils::get_drug_units(), for
# the argument `conc_unit` of the plot functions. An object without a unit record has every drug in
# micromolar, which is what the plots always printed; get_drug_units() warns about that assumption once
# per session, and the warning is muffled here so that the report has no new warning.
#' @keywords internal
.report_drug_units <- function(se) {
  checkmate::assert_class(se, "SummarizedExperiment")
  withCallingHandlers(
    gDRutils::get_drug_units(se),
    gDR_units_assumed = function(w) invokeRestart("muffleWarning")
  )
}
