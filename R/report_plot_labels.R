# What the report templates need to label the axes of their plots with the fields that are stored with the
# data. The tables that the templates plot carry the unit of each drug in unit columns
# (convert_se_assay_to_dt(include_units = TRUE)), which the plot functions of gDRplots read. The curve plots
# take the label of the normalization from the experiment type that the templates pass as `experiment_type`.
# This file holds the check of the gDRplots version, the note that tells a reader which units are assumed, and
# the drawing of the plots of drug pairs, where a pair that cannot be drawn is named in the report.

# The lowest version of gDRplots whose plot functions read the unit columns, have the argument
# `experiment_type` and raise the error of a group with several units with the condition class
# `gDRplots_mixed_units`, which .plot_pairs() catches. gDRplots is not a declared dependency (see run_report()),
# so the templates check it.
.GDRPLOTS_MIN_VERSION <- "1.1.11"

#' Check that the installed gDRplots is new enough for the report templates
#'
#' Stops with a message that names the lowest version and says what to install when gDRplots is not installed
#' or older than that. Without this the report would stop later, at the first plot, with the message that an
#' argument is unused.
#'
#' @param min_version string, the lowest version of gDRplots that the report templates work with
#'
#' @return \code{TRUE}, invisibly, when the installed gDRplots has at least that version
#' @keywords internal
.assert_plots_labels <- function(min_version = .GDRPLOTS_MIN_VERSION) {
  checkmate::assert_string(min_version)
  source_url <- "https://github.com/gdrplatform/gDRplots"
  needs <- sprintf(paste0("The report plots label their axes with the unit that is stored with the data, ",
                          "which needs gDRplots %s or later"), min_version)
  installed <- tryCatch(utils::packageVersion("gDRplots"), packageNotFoundError = function(e) NULL)
  if (is.null(installed)) {
    stop(needs, ", and gDRplots is not installed. Install it from ", source_url, ".", call. = FALSE)
  }
  if (installed < min_version) {
    stop(needs, "; the installed version is ", as.character(installed), ". Install a newer version from ",
         source_url, ".", call. = FALSE)
  }
  invisible(TRUE)
}

#' Draw the plots of the drug pairs of a report, leaving out a pair that cannot be drawn
#'
#' Calls \code{draw} once for each pair and collects the plots. A pair whose call stops with an error of class
#' \code{gDRplots_mixed_units} is left out and the message of the error is kept, so that the report names the
#' pair and the reason instead of stopping at the first one. gDRplots raises that error when the drugs of a pair
#' are stored in two units, which cannot be drawn along one concentration axis; its message names the units and
#' asks for a conversion with \code{gDRutils::convert_concentration()}. Any other error of \code{draw} is not
#' caught and stops the report, as a fault of the plot function should. Warnings are not caught. A pair for which
#' \code{draw} returns \code{NULL} has nothing to draw and is left out without a message.
#'
#' @param labels character vector with the name of each pair, as the report shows it
#' @param draw function of the index of a pair that returns its plot, or \code{NULL} when the pair has nothing
#'   to draw
#'
#' @return list with \code{plots}, the named list of the plots that were drawn, and \code{skipped}, the named
#'   character vector with the error message of each pair that was left out because of its units
#' @keywords internal
.plot_pairs <- function(labels, draw) {
  checkmate::assert_character(labels, any.missing = FALSE)
  checkmate::assert_function(draw)
  results <- lapply(seq_along(labels), function(k) {
    tryCatch(
      list(plot = draw(k), error = NA_character_),
      gDRplots_mixed_units = function(e) list(plot = NULL, error = conditionMessage(e))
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
#' templates do not show warnings, so the report states it from the tables. A drug has a unit record per
#' experiment: when the drugs of all experiments lack one, or there is one experiment, a single sentence
#' gives the number of drugs; otherwise each experiment with an assumed unit is named with its drugs.
#'
#' @param dts list of \code{data.table}s made by \code{convert_se_assay_to_dt(include_units = TRUE)}, one per
#'   experiment and named by it; a table without the unit columns says nothing
#'
#' @return string with the markdown of the note, \code{""} when no drug has an assumed unit
#' @keywords internal
.assumed_units_note <- function(dts) {
  checkmate::assert_list(dts, types = "data.table", any.missing = FALSE)
  slots <- list(c(drug = "drug_name", role = "concentration"), c(drug = "drug_name2", role = "concentration2"))
  # per experiment: each drug of both drug slots and whether its unit is assumed
  found <- lapply(dts, function(dt) {
    data.table::rbindlist(lapply(slots, function(slot) {
      drug_col <- gDRutils::get_env_identifiers(slot[["drug"]])
      cols <- gDRutils::get_unit_columns(slot[["role"]])
      if (!all(c(drug_col, cols$unit, cols$unit_source) %in% names(dt))) {
        return(NULL)
      }
      has_unit <- !is.na(dt[[cols$unit]])
      data.table::data.table(drug = as.character(dt[[drug_col]][has_unit]),
                             assumed = dt[[cols$unit_source]][has_unit] == "assumed")
    }))
  })
  names(found) <- if (is.null(names(dts))) sprintf("experiment %d", seq_along(dts)) else names(dts)
  found <- Filter(NROW, found)
  assumed <- lapply(found, function(f) sort(unique(f$drug[f$assumed])))
  if (!any(lengths(assumed))) {
    return("")
  }
  drugs <- lapply(found, function(f) unique(f$drug))
  # "3 of the 8 drugs (a, b, c and 2 more)": the number of drugs and the first five names
  describe <- function(assumed, drugs) {
    more <- length(assumed) - 5L
    sprintf("%d of the %d drugs (%s%s)", length(assumed), length(drugs),
            toString(.escape_md_text(utils::head(assumed, 5L))),
            if (more > 0L) sprintf(" and %d more", more) else "")
  }
  assumed_text <- sprintf(paste0("Their concentrations are assumed to be in %s, and the plots label them so. The unit ",
                                 "source columns of the tables mark them as `assumed`. `gDRutils::set_drug_units()` ",
                                 "stores a unit with the data.\n"),
                          gDRutils::format_unit(gDRutils::get_default_concentration_unit()))
  all_assumed <- all(vapply(names(found), function(e) setequal(assumed[[e]], drugs[[e]]), logical(1)))
  if (length(found) == 1L || all_assumed) {
    return(paste0("**Concentration unit:** no unit is stored with the data for ",
                  describe(sort(unique(unlist(assumed))), unique(unlist(drugs))), ". ", assumed_text))
  }
  listed <- names(assumed)[lengths(assumed) > 0L]
  items <- vapply(listed, function(e) sprintf("* %s: %s", .escape_md_text(e), describe(assumed[[e]], drugs[[e]])),
                  character(1))
  paste0("**Concentration unit:** the experiments below have drugs for which no unit is stored with the data:\n\n",
         paste(items, collapse = "\n"), "\n\n", assumed_text)
}
