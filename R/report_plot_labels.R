# What the report templates need to label the axes of their plots with the fields that are stored with the
# data. The tables that the templates plot carry the unit of each drug in unit columns
# (convert_se_assay_to_dt(include_units = TRUE)), which the plot functions of gDRplots read. The curve plots
# take the label of the normalization from the experiment type that the templates pass as `experiment_type`.
# This file holds the check of that argument, the note that tells a reader which units are assumed, and the
# drawing of the plots of drug pairs, where a pair that cannot be drawn is named in the report.

# The plot functions of gDRplots that the templates call with `experiment_type`, and the argument. gDRplots is
# not a declared dependency (see run_report()), so the templates look for the argument itself.
.PLOTS_LABELS_ARGS <- list(
  plot_dose_response_sa_qc_panel = "experiment_type",
  plot_dose_response_sa_by_CLs = "experiment_type",
  plot_dose_response_sa_by_drugs = "experiment_type",
  plot_dose_response_combo_panel = "experiment_type",
  plot_dose_response_combo_series = "experiment_type"
)

#' Check whether gDRplots is installed
#'
#' @return logical, \code{TRUE} when gDRplots is installed
#' @keywords internal
.plots_installed <- function() {
  nzchar(system.file(package = "gDRplots"))
}

#' Get the arguments of a plot function of gDRplots
#'
#' @param fn string, name of a function that gDRplots exports
#'
#' @return character vector with the names of the arguments of the function, \code{NULL} when gDRplots does
#'   not export it
#' @keywords internal
.plots_arguments <- function(fn) {
  checkmate::assert_string(fn)
  f <- tryCatch(getExportedValue("gDRplots", fn), error = function(e) NULL)
  if (is.function(f)) names(formals(f)) else NULL
}

#' Check that the installed gDRplots has the arguments the report templates pass
#'
#' Stops with a message that names what is missing and says what to install when gDRplots is not installed or
#' its plot functions lack the argument that the templates pass. Without this the report would stop later, at
#' the first plot, with the message that an argument is unused.
#'
#' @param required named list of character vectors, the arguments that each plot function of gDRplots has to
#'   have
#'
#' @return \code{TRUE}, invisibly, when gDRplots has the arguments
#' @keywords internal
.assert_plots_labels <- function(required = .PLOTS_LABELS_ARGS) {
  checkmate::assert_list(required, types = "character", names = "unique", min.len = 1L)
  source_url <- "https://github.com/gdrplatform/gDRplots"
  if (!.plots_installed()) {
    stop("The report plots label their axes with the stored concentration unit, which needs a gDRplots that reads ",
         "the unit columns of the tables and has the argument experiment_type in its plot functions, and gDRplots ",
         "is not installed. Install it from ", source_url, ".", call. = FALSE)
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
             "version with the argument %s in its plot functions; the installed gDRplots (%s) lacks %s. ",
             "Install a gDRplots version that provides it (%s)."),
      toString(unique(unlist(required))), installed, paste(lacks, collapse = "; "), source_url
    ), call. = FALSE)
  }
  invisible(TRUE)
}

#' Draw the plots of the drug pairs of a report, leaving out a pair that cannot be drawn
#'
#' Calls \code{draw} once for each pair and collects the plots. A pair whose call stops with an error is left
#' out and the message of the error is kept, so that the report names the pair and the reason instead of
#' stopping at the first one. A co-dilution pair whose drugs are stored in two units cannot be drawn along one
#' concentration axis and is such a pair; the message of gDRplots names the units and asks for a conversion with
#' \code{gDRutils::convert_concentration()}. Warnings are not caught. A pair for which \code{draw} returns
#' \code{NULL} has nothing to draw and is left out without a message.
#'
#' @param labels character vector with the name of each pair, as the report shows it
#' @param draw function of the index of a pair that returns its plot, or \code{NULL} when the pair has nothing
#'   to draw
#'
#' @return list with \code{plots}, the named list of the plots that were drawn, and \code{skipped}, the named
#'   character vector with the error message of each pair that was left out
#' @keywords internal
.plot_pairs <- function(labels, draw) {
  checkmate::assert_character(labels, any.missing = FALSE)
  checkmate::assert_function(draw)
  results <- lapply(seq_along(labels), function(k) {
    tryCatch(
      list(plot = draw(k), error = NA_character_),
      error = function(e) list(plot = NULL, error = conditionMessage(e))
    )
  })
  plots <- lapply(results, `[[`, "plot")
  names(plots) <- labels
  errors <- vapply(results, `[[`, character(1), "error")
  names(errors) <- labels
  list(plots = Filter(Negate(is.null), plots), skipped = errors[!is.na(errors)])
}

#' Say which pairs a report leaves out
#'
#' @param skipped named character vector with the error message of each pair that was left out, from
#'   \code{.plot_pairs()}
#' @param what string, the plots of the pairs, for example \code{"co-dilution curves"}
#'
#' @return string with the markdown of the note, \code{""} when no pair was left out
#' @keywords internal
.skipped_pairs_note <- function(skipped, what) {
  checkmate::assert_character(skipped, any.missing = FALSE)
  checkmate::assert_string(what)
  if (!length(skipped)) {
    return("")
  }
  checkmate::assert_names(names(skipped), type = "unique")
  paste0(
    sprintf("**Not drawn:** the %s of the following pairs are left out, because the plot function stopped:\n\n",
            what),
    paste(sprintf("* %s: %s", .escape_md_text(names(skipped)), .escape_md_text(skipped)), collapse = "\n"),
    "\n"
  )
}

#' Say which concentration units a report assumes
#'
#' A drug whose unit is not stored with the data is read in the default unit of gDRutils, which the unit
#' source column of the tables marks as \code{assumed}. gDRutils warns about that once per R session and the
#' templates do not show warnings, so the report states it from the tables.
#'
#' @param dts list of \code{data.table}s made by \code{convert_se_assay_to_dt(include_units = TRUE)}; a table
#'   without the unit columns says nothing
#'
#' @return string with the markdown of the note, \code{""} when no drug has an assumed unit
#' @keywords internal
.assumed_units_note <- function(dts) {
  checkmate::assert_list(dts, types = "data.table", any.missing = FALSE)
  slots <- list(c(drug = "drug_name", role = "concentration"), c(drug = "drug_name2", role = "concentration2"))
  found <- unlist(lapply(slots, function(slot) {
    drug_col <- gDRutils::get_env_identifiers(slot[["drug"]])
    cols <- gDRutils::get_unit_columns(slot[["role"]])
    lapply(dts, function(dt) {
      if (!all(c(drug_col, cols$unit, cols$unit_source) %in% names(dt))) {
        return(NULL)
      }
      has_unit <- !is.na(dt[[cols$unit]])
      data.table::data.table(drug = as.character(dt[[drug_col]][has_unit]),
                             assumed = dt[[cols$unit_source]][has_unit] == "assumed")
    })
  }), recursive = FALSE)
  found <- data.table::rbindlist(found)
  assumed <- if (NROW(found)) sort(unique(found$drug[found$assumed])) else character(0)
  if (!length(assumed)) {
    return("")
  }
  shown <- utils::head(assumed, 5L)
  more <- length(assumed) - length(shown)
  sprintf(
    paste0("**Concentration unit:** no unit is stored with the data for %d of the %d drugs (%s%s). Their ",
           "concentrations are assumed to be in %s, and the plots label them so. The unit source columns of the ",
           "tables mark them as `assumed`. `gDRutils::set_drug_units()` stores a unit with the data.\n"),
    length(assumed), data.table::uniqueN(found$drug), toString(.escape_md_text(shown)),
    if (more > 0L) sprintf(" and %d more", more) else "",
    gDRutils::format_unit(gDRutils::get_default_concentration_unit())
  )
}
