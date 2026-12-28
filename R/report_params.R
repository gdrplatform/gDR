# Selections of the analysis step that a caller can pass through 'extra_render_params'. Each
# lists its allowed values in the order the report draws them; leaving one out keeps all of them,
# which is the report as it was before the selections existed. 'norm_types' lists the
# normalizations the templates have sections for; the choices of a report are the ones of them that
# the reported types declare (analysis_choices()).
.ANALYSIS_CHOICES <- list(
  norm_types = c("GR", "RV"),
  sa_metrics = c("xc50", "x_max", "x_mean", "x_AOC", "x_AOC_range"),
  combo_score_metrics = c("hsa_score", "bliss_score"),
  plots_to_generate = c(
    "sa_drc_by_drug", "sa_drc_by_cl", "sa_heatmap", "sa_boxplot_cl", "sa_boxplot_drug", "sa_boxplot_tissue",
    "combo_drc", "combo_metrics_panel", "combo_isoref", "combo_layouts", "combo_codilution", "combo_cotreatment",
    "combo_heatmap",
    "combo_boxplot_cl", "combo_boxplot_drug", "combo_boxplot_tissue"
  )
)

#' Experiment types the analysis report covers
#'
#' The types whose record in the experiment-type registry has \code{report = TRUE}, in the order of
#' the registry: single-agent and combination among the built-in types.
#'
#' @return Character vector of experiment type names.
#' @keywords internal
report_experiment_types <- function() {
  records <- gDRutils::get_experiment_types()
  names(records)[vapply(records, function(record) isTRUE(record[["report"]]), logical(1))]
}

#' Experiments of an MAE that the analysis report covers
#'
#' The experiments of \code{mae} whose type the report covers (\code{report_experiment_types()}), in
#' the order of the registry (single-agent first). When none is left, it stops with a message that
#' names each experiment and the reason: a type that is not registered, or a record with
#' \code{report = FALSE}, and then also the normalizations the templates have no sections for.
#'
#' @param mae A MultiAssayExperiment object.
#'
#' @return Character vector of experiment names, at least one.
#' @keywords internal
report_mae_experiments <- function(mae) {
  checkmate::assert_class(mae, "MultiAssayExperiment")
  covered <- intersect(report_experiment_types(), names(mae))
  if (length(covered) > 0) {
    return(covered)
  }
  records <- gDRutils::get_experiment_types()
  drawn <- .ANALYSIS_CHOICES$norm_types
  reasons <- vapply(names(mae), function(experiment) {
    if (!experiment %in% names(records)) {
      return(sprintf("'%s' is not a registered experiment type", experiment))
    }
    reason <- sprintf("the record of the experiment type '%s' has report = FALSE", experiment)
    undrawn <- setdiff(gDRutils::get_experiment_normalizations(experiment), drawn)
    if (length(undrawn) > 0) {
      reason <- sprintf("%s, and the report templates have no sections for its normalization %s",
                        reason, toString(undrawn))
    }
    reason
  }, character(1))
  stop(sprintf(paste("The analysis report covers none of the experiments of the MAE: %s.",
                     "It covers the experiment types %s, with sections for the normalizations %s."),
               paste(reasons, collapse = "; "), toString(report_experiment_types()), toString(drawn)),
       call. = FALSE)
}

#' Normalizations the analysis report draws
#'
#' The normalizations that the experiment types of the report (\code{report_experiment_types()})
#' declare in the registry, in the order the report draws them. The templates have sections for GR
#' and RV only, so a reported type that declares another normalization is an error that names the
#' type and the normalization, rather than a report without its sections.
#'
#' @return Character vector of normalization ids.
#' @keywords internal
report_normalizations <- function() {
  types <- report_experiment_types()
  drawn <- .ANALYSIS_CHOICES$norm_types
  declared <- lapply(stats::setNames(nm = types), gDRutils::get_experiment_normalizations)
  for (type in types) {
    undrawn <- setdiff(declared[[type]], drawn)
    if (length(undrawn) > 0) {
      stop(sprintf(paste("The experiment type '%s' is in the report but declares %s, which the report",
                         "templates have no sections for (they draw %s). Set report = FALSE in its",
                         "record or leave the normalization out."),
                   type, toString(undrawn), toString(drawn)), call. = FALSE)
    }
  }
  intersect(drawn, unlist(declared, use.names = FALSE))
}

#' Choices of the analysis selections
#'
#' \code{.ANALYSIS_CHOICES} with \code{norm_types} narrowed to \code{report_normalizations()}.
#'
#' @return Named list with the allowed values of every analysis selection.
#' @keywords internal
analysis_choices <- function() {
  choices <- .ANALYSIS_CHOICES
  choices$norm_types <- report_normalizations()
  choices
}

# Effect level of the isobolograms when none is selected.
.DEFAULT_ISO_LEVELS <- "0.5"

# Formats the assay tables can be written in; the workbook alone when none is selected.
.TABLE_FORMATS <- c("xlsx", "csv")
.DEFAULT_TABLE_FORMAT <- "xlsx"

#' Resolve the selections of the analysis step
#'
#' Validates the analysis selections in \code{extra_render_params} and fills in the ones left out.
#'
#' @param extra_render_params Named list of deployment-specific render parameters.
#'
#' @return Named list with one character vector per selection.
#' @keywords internal
resolve_analysis_params <- function(extra_render_params) {
  checkmate::assert_list(extra_render_params, names = "unique")

  all_choices <- analysis_choices()
  params <- lapply(stats::setNames(nm = names(all_choices)), function(nm) {
    choices <- all_choices[[nm]]
    value <- extra_render_params[[nm]]
    if (is.null(value)) {
      return(choices)
    }
    checkmate::assert_character(value, min.len = 1, any.missing = FALSE, .var.name = nm)
    checkmate::assert_subset(value, choices, .var.name = nm)
    intersect(choices, value)
  })

  iso_levels <- extra_render_params$iso_levels
  if (is.null(iso_levels)) {
    iso_levels <- .DEFAULT_ISO_LEVELS
  }
  checkmate::assert_atomic_vector(iso_levels, min.len = 1, any.missing = FALSE, .var.name = "iso_levels")
  levels <- suppressWarnings(as.numeric(iso_levels))
  # gDRcore computes the levels on a 0.05 grid up to 0.8, below 0 for GR
  checkmate::assert_numeric(levels, lower = -1, upper = 0.8, any.missing = FALSE, .var.name = "iso_levels")
  # stored as text in the isobolograms, "0.5" rather than "0.50"
  params$iso_levels <- unique(as.character(levels))

  table_format <- extra_render_params$table_format
  if (is.null(table_format)) {
    table_format <- .DEFAULT_TABLE_FORMAT
  }
  checkmate::assert_character(table_format, min.len = 1, any.missing = FALSE, .var.name = "table_format")
  checkmate::assert_subset(table_format, .TABLE_FORMATS, .var.name = "table_format")
  params$table_format <- intersect(.TABLE_FORMATS, table_format)

  # the GR sections of the template reuse objects that its RV sections create
  if (!"RV" %in% params$norm_types) {
    stop("'norm_types' must include \"RV\"; the report can leave out GR, not RV.", call. = FALSE)
  }

  params
}

#' Section flags of the analysis step
#'
#' @param analysis_params List returned by \code{resolve_analysis_params()}.
#' @param plot_GR_values Logical or NULL; whether the data has GR values.
#'
#' @return Named list of logical flags: \code{show_<section>} for every section of
#'   \code{plots_to_generate}, \code{show_sa_fitted_metrics} and \code{show_combo_fitted_metrics}
#'   for the headings over them, \code{plot_GR}, and \code{table_<format>} for every format of
#'   \code{table_format}.
#' @keywords internal
analysis_section_flags <- function(analysis_params, plot_GR_values) {
  sections <- .ANALYSIS_CHOICES$plots_to_generate
  shown <- sections %in% analysis_params$plots_to_generate
  flags <- as.list(stats::setNames(shown, paste0("show_", sections)))
  flags$show_sa_fitted_metrics <- any(shown[grepl("^sa_(heatmap|boxplot)", sections)])
  flags$show_combo_fitted_metrics <- any(shown[grepl("^combo_(heatmap|boxplot)", sections)])
  flags$plot_GR <- isTRUE(plot_GR_values) && "GR" %in% analysis_params$norm_types
  flags[paste0("table_", .TABLE_FORMATS)] <- as.list(.TABLE_FORMATS %in% analysis_params$table_format)
  flags
}

#' Warn about requested isobologram levels the data does not have
#'
#' gDRplots draws the isolines whose level is one of \code{iso_levels}; a level the data does not
#' have draws nothing, without a word.
#'
#' @param mae MultiAssayExperiment the analysis step draws.
#' @param analysis_params List returned by \code{resolve_analysis_params()}.
#'
#' @return \code{NULL}, invisibly.
#' @keywords internal
warn_missing_iso_levels <- function(mae, analysis_params) {
  combo <- gDRutils::get_supported_experiments("combo")
  if (!combo %in% names(mae) || !"isobolograms" %in% SummarizedExperiment::assayNames(mae[[combo]])) {
    return(invisible(NULL))
  }
  iso <- gDRutils::convert_se_assay_to_dt(mae[[combo]], "isobolograms")
  norm_col <- gDRutils::get_env_identifiers("normalization_type")
  missing <- vapply(intersect(analysis_params$norm_types, unique(iso[[norm_col]])), function(norm) {
    toString(setdiff(analysis_params$iso_levels, iso[iso[[norm_col]] == norm, ][["iso_level"]]))
  }, character(1))
  missing <- missing[nzchar(missing)]
  if (length(missing) > 0) {
    warning(sprintf(
      "'iso_levels' not in the isobolograms of the data, so no isoline is drawn for them: %s.",
      toString(sprintf("%s for %s", missing, names(missing)))
    ), call. = FALSE)
  }
  invisible(NULL)
}
