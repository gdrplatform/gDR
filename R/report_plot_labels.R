# What the report templates need to label the axes of their plots with the fields that are stored with
# the data: the concentration unit of each drug and the label of the normalization of the experiment type.
# The plot functions of gDRplots get data.tables, not the object they come from, so the templates read
# the unit table once per experiment and pass it, with the experiment type, as `conc_unit` and
# `experiment_type`.

# The first version of gDRplots whose plot functions have the arguments `conc_unit` and
# `experiment_type`. gDRplots is not a declared dependency (see run_report()), so the version is read
# when a template that passes them runs.
.PLOTS_LABELS_MIN_VERSION <- "1.1.8"

# Stops with a message that says what to install when the installed gDRplots is older than the
# plot functions the templates call, or when there is none. Without this the report would stop later,
# at the first plot, with the message that an argument is unused.
#' @keywords internal
.assert_plots_labels <- function(min_version = .PLOTS_LABELS_MIN_VERSION) {
  checkmate::assert_string(min_version)
  installed <- tryCatch(utils::packageVersion("gDRplots"), error = function(e) NULL)
  if (is.null(installed) || installed < min_version) {
    stop(sprintf(
      paste0("The report plots label their axes with the stored concentration unit, which needs ",
             "gDRplots >= %s (%s). Install it from https://github.com/gdrplatform/gDRplots."),
      min_version,
      if (is.null(installed)) "it is not installed" else paste("installed:", as.character(installed))
    ), call. = FALSE)
  }
  invisible(installed)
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
