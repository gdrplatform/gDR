# Subsets of the data that a caller can draw the analysis step on, passed through
# 'extra_render_params'. Each one left out keeps all the data.
.DATA_SELECTIONS <- c(
  "drugs_of_interest",
  "cell_lines_of_interest",
  "codrugs_of_interest",
  "drug_pairs_of_interest",
  "tissues_of_interest",
  "moa_of_interest"
)

# File the analysis step reads when a data selection is set, next to gDR_mae.qs2.
.SELECTED_MAE_FILE <- "gDR_mae_selection.qs2"

#' Resolve the data selections of the analysis step
#'
#' Checks the form of the data selections in \code{extra_render_params}. The names themselves are
#' checked against the data by \code{select_report_data()}.
#'
#' @param extra_render_params Named list of deployment-specific render parameters.
#'
#' @return Named list of the data selections that are set.
#' @keywords internal
resolve_data_selection <- function(extra_render_params) {
  checkmate::assert_list(extra_render_params, names = "unique")
  selection <- extra_render_params[intersect(.DATA_SELECTIONS, names(extra_render_params))]
  selection <- Filter(Negate(is.null), selection)

  for (nm in setdiff(names(selection), "drug_pairs_of_interest")) {
    checkmate::assert_character(selection[[nm]], min.len = 1, any.missing = FALSE, .var.name = nm)
  }
  if (!is.null(selection$drug_pairs_of_interest)) {
    checkmate::assert_list(selection$drug_pairs_of_interest, types = "character", min.len = 1,
                           .var.name = "drug_pairs_of_interest")
    for (pair in selection$drug_pairs_of_interest) {
      checkmate::assert_character(pair, len = 2, any.missing = FALSE, .var.name = "drug_pairs_of_interest")
    }
  }
  selection
}

#' Subset a MultiAssayExperiment to the data selections of the analysis step
#'
#' Drugs are those of \code{drugs_of_interest}, of the mechanisms in \code{moa_of_interest} and
#' the first drug of each pair in \code{drug_pairs_of_interest}; cell lines are those of
#' \code{cell_lines_of_interest} and of the tissues in \code{tissues_of_interest}. Which drug of a
#' combination is the first one depends on how the screen was set up, so a combination is kept
#' when either of its drugs is selected, and when either of them is one of
#' \code{codrugs_of_interest}. With \code{drug_pairs_of_interest}, combinations are restricted to
#' those pairs instead, matched in either order. Experiments left without data are dropped.
#'
#' @param mae MultiAssayExperiment.
#' @param selection Named list returned by \code{resolve_data_selection()}.
#'
#' @return The subset MultiAssayExperiment.
#' @keywords internal
select_report_data <- function(mae, selection) {
  checkmate::assert_class(mae, "MultiAssayExperiment")
  checkmate::assert_list(selection, names = "unique")

  ids <- gDRutils::get_env_identifiers(
    c("drug_name", "drug_name2", "drug_moa", "drug_moa2", "cellline_name", "cellline_tissue"),
    simplify = FALSE
  )
  ses <- MultiAssayExperiment::experiments(mae)
  rows <- lapply(ses, function(se) data.table::as.data.table(SummarizedExperiment::rowData(se)))
  cols <- lapply(ses, function(se) data.table::as.data.table(SummarizedExperiment::colData(se)))
  available <- function(tables, col) unique(unlist(lapply(tables, `[[`, col)))
  combo_rows <- Filter(function(r) ids$drug_name2 %in% names(r), rows)
  drug_cols <- list(c(ids$drug_name, ids$drug_moa), c(ids$drug_name2, ids$drug_moa2))

  .check_found <- function(selected, values, nm) {
    missing <- setdiff(selected, values)
    if (length(missing) > 0) {
      .stop_selection(sprintf("'%s' has value(s) not found in the data: %s.", nm, toString(missing)))
    }
  }

  drugs <- selection$drugs_of_interest
  .check_found(drugs, union(available(rows, ids$drug_name), available(rows, ids$drug_name2)), "drugs_of_interest")
  if (!is.null(selection$moa_of_interest)) {
    moa <- selection$moa_of_interest
    .check_found(moa, union(available(rows, ids$drug_moa), available(rows, ids$drug_moa2)), "moa_of_interest")
    drugs <- union(drugs, unique(unlist(lapply(rows, function(r) {
      lapply(drug_cols, function(cc) if (all(cc %in% names(r))) r[[cc[1]]][r[[cc[2]]] %in% moa])
    }))))
  }
  pairs <- selection$drug_pairs_of_interest
  if (!is.null(pairs)) {
    pairs <- orient_drug_pairs(pairs, combo_rows, ids$drug_name, ids$drug_name2)
    drugs <- union(drugs, vapply(pairs, `[[`, character(1), 1))
  }
  codrugs <- selection$codrugs_of_interest
  .check_found(
    codrugs,
    union(available(combo_rows, ids$drug_name), available(combo_rows, ids$drug_name2)),
    "codrugs_of_interest"
  )

  cell_lines <- selection$cell_lines_of_interest
  .check_found(cell_lines, available(cols, ids$cellline_name), "cell_lines_of_interest")
  if (!is.null(selection$tissues_of_interest)) {
    .check_found(selection$tissues_of_interest, available(cols, ids$cellline_tissue), "tissues_of_interest")
    cell_lines <- union(cell_lines, unique(unlist(lapply(cols, function(cl) {
      cl[[ids$cellline_name]][cl[[ids$cellline_tissue]] %in% selection$tissues_of_interest]
    }))))
  }

  keep_rows <- lapply(rows, function(r) {
    if (!ids$drug_name2 %in% names(r)) {
      return(if (is.null(drugs)) rep(TRUE, NROW(r)) else r[[ids$drug_name]] %in% drugs)
    }
    if (!is.null(pairs)) {
      return(paste(r[[ids$drug_name]], r[[ids$drug_name2]], sep = "\r") %in%
               vapply(pairs, paste, character(1), collapse = "\r"))
    }
    in_either <- function(values) {
      is.null(values) | r[[ids$drug_name]] %in% values | r[[ids$drug_name2]] %in% values
    }
    in_either(drugs) & in_either(codrugs)
  })
  keep_cols <- lapply(cols, function(cl) {
    if (is.null(cell_lines)) rep(TRUE, NROW(cl)) else cl[[ids$cellline_name]] %in% cell_lines
  })

  selected <- MultiAssayExperiment::subsetByColumn(MultiAssayExperiment::subsetByRow(mae, keep_rows), keep_cols)
  non_empty <- names(selected)[vapply(MultiAssayExperiment::experiments(selected), function(se) {
    all(dim(se) > 0)
  }, logical(1))]
  if (!gDRutils::get_supported_experiments("sa") %in% non_empty) {
    .stop_selection("The data selection leaves no single-agent data, which the analysis report needs.")
  }
  if (length(non_empty) == length(selected)) {
    return(selected)
  }
  # an experiment the selection empties is dropped on purpose, along with its sample map rows
  withCallingHandlers(selected[, , non_empty], warning = function(w) {
    if (grepl("'experiments' dropped", conditionMessage(w), fixed = TRUE)) {
      invokeRestart("muffleWarning")
    }
  }, message = function(m) {
    if (startsWith(conditionMessage(m), "harmonizing input")) {
      invokeRestart("muffleMessage")
    }
  })
}

#' Orient drug pairs as the combination data stores them
#'
#' A pair given in the other order than the data stores it is turned around, with a message. A pair
#' that was not tested together stops the run with the pairs that were.
#'
#' @param pairs List of character pairs of \code{drug_pairs_of_interest}.
#' @param combo_rows List of the row data tables of the combination experiments.
#' @param col1,col2 Character strings of the columns of the first and the second drug.
#'
#' @return \code{pairs}, each in the order of the data.
#' @keywords internal
orient_drug_pairs <- function(pairs, combo_rows, col1, col2) {
  tested <- unique(unlist(lapply(combo_rows, function(r) paste(r[[col1]], r[[col2]], sep = " + "))))
  as_given <- vapply(pairs, paste, character(1), collapse = " + ")
  reversed <- vapply(pairs, function(p) paste(rev(p), collapse = " + "), character(1))

  swap <- !as_given %in% tested & reversed %in% tested
  untested <- !as_given %in% tested & !swap
  if (any(untested)) {
    .stop_selection(sprintf(
      "'drug_pairs_of_interest' has pair(s) not tested together in the data: %s. Tested pairs: %s.",
      toString(as_given[untested]), if (length(tested) > 0) toString(sort(tested)) else "none"
    ))
  }
  if (any(swap)) {
    message(sprintf(
      "'drug_pairs_of_interest' pair(s) turned around to the order of the data: %s.",
      toString(sprintf("%s -> %s", as_given[swap], reversed[swap]))
    ))
    pairs[swap] <- lapply(pairs[swap], rev)
  }
  pairs
}

# A selection the data does not have; run_report() keeps the rendered steps for a resume.
.stop_selection <- function(msg) {
  stop(errorCondition(msg, class = "report_selection_error", call = NULL))
}

#' Read the data the analysis step of a run draws
#'
#' @param plan List returned by \code{prepare_report_steps()}.
#' @param output_dir Character string of the versioned output directory.
#'
#' @return The MultiAssayExperiment given to the run, or the one its processing step wrote.
#' @keywords internal
read_report_mae <- function(plan, output_dir) {
  if (inherits(plan$mae, "MultiAssayExperiment")) {
    return(plan$mae)
  }
  path <- file.path(output_dir, "gDR_data", "gDR_mae.qs2")
  if (!file.exists(path)) {
    stop(
      "The data selections of the analysis step need 'gDR_data/gDR_mae.qs2', which rendering the ",
      "processing step writes. Write the analysis step after the processing step has been rendered.",
      call. = FALSE
    )
  }
  qs2::qs_read(path)
}

# Labels of the selections in the note at the top of a selected analysis step.
.SELECTION_LABELS <- c(
  drugs_of_interest = "Drugs",
  codrugs_of_interest = "Co-drugs",
  drug_pairs_of_interest = "Drug pairs",
  moa_of_interest = "Mechanisms of action",
  cell_lines_of_interest = "Cell lines",
  tissues_of_interest = "Tissues",
  norm_types = "Normalization types",
  sa_metrics = "Single-agent metrics",
  combo_score_metrics = "Synergy scores",
  plots_to_generate = "Sections"
)

#' Names of the selections that narrow the report
#'
#' @param analysis_params List returned by \code{resolve_analysis_params()}.
#' @param data_selection List returned by \code{resolve_data_selection()}.
#'
#' @return Character vector of the data selections that are set and of the analysis selections
#'   that leave out some of their choices.
#' @keywords internal
narrowing_selections <- function(analysis_params, data_selection) {
  all_choices <- analysis_choices()
  narrowed <- Filter(function(nm) !setequal(analysis_params[[nm]], all_choices[[nm]]),
                     names(all_choices))
  c(names(data_selection), unlist(narrowed))
}

#' Describe the selections a report is drawn on
#'
#' @inheritParams narrowing_selections
#'
#' @return Character string of one Markdown bullet per narrowing selection, or \code{NULL} when the
#'   report covers the whole dataset.
#' @keywords internal
describe_report_selection <- function(analysis_params, data_selection) {
  narrowed <- narrowing_selections(analysis_params, data_selection)
  if (length(narrowed) == 0) {
    return(NULL)
  }
  values <- c(data_selection, analysis_params)[narrowed]
  if (!is.null(values$drug_pairs_of_interest)) {
    values$drug_pairs_of_interest <- vapply(values$drug_pairs_of_interest, paste, character(1), collapse = " + ")
  }
  narrowed <- .SELECTION_LABELS[intersect(names(.SELECTION_LABELS), narrowed)]
  shown <- vapply(values[names(narrowed)], function(v) toString(.escape_md_text(v)), character(1))
  paste(sprintf("* **%s:** %s", narrowed, shown), collapse = "\n")
}

#' Escape a name for use as markdown text
#'
#' The selected drugs, cell lines and other names are written into the markdown of the analysis
#' step, which knitr renders. A backtick there would run as inline R code and a newline could open
#' a code chunk, so control characters become spaces and the characters with a meaning in
#' markdown, HTML or knitr become HTML entities, which pandoc shows as the original characters.
#' The same escaping as in the gDRplots report helpers.
#'
#' @param x character vector
#'
#' @return character vector of the same length
#' @keywords internal
.escape_md_text <- function(x) {
  x <- gsub("[[:cntrl:]]+", " ", as.character(x))
  chars <- c("&", "<", ">", "\\", "`", "*", "[", "]", "{", "}", "$", "#", "~", "^", "@", "|", "\"", "'")
  # character by character, so the entities inserted are not escaped again
  vapply(strsplit(x, "", fixed = TRUE), function(ch) {
    hit <- ch %in% chars
    ch[hit] <- sprintf("&#%d;", vapply(ch[hit], utf8ToInt, integer(1)))
    paste(ch, collapse = "")
  }, character(1), USE.NAMES = FALSE)
}
