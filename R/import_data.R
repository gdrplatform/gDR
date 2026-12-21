#' Import raw data
#'
#' The one import of the gDR report and of every other caller: it reads any of the
#' supported inputs, cleans the metadata, and annotates drugs and cell lines, returning
#' the raw data that \code{gDRcore::runDrugResponseProcessingPipeline()} processes.
#' \code{run_report()} calls it for step 1, so a caller who imports with it gets the
#' same table as the report.
#'
#' The input type is decided as in \code{run_report()}: a long table if
#' \code{long_table} is given, PRISM level 6 if \code{prism_data_path},
#' \code{cell_line_data_path} and \code{treatment_data_path} are, PRISM level 5 if only
#' \code{prism_data_path} is, and otherwise bench data from the manifest, templates and
#' raw files.
#' \itemize{
#'   \item bench: \code{gDRimport::load_data()} and \code{gDRcore::merge_data()}, which
#'     annotates from \code{cell_line_annotation} and \code{drug_annotation} when given.
#'   \item long table: \code{gDRimport::load_long_table()} and
#'     \code{gDRimport::resolve_concentration_units()}, then \code{gDRcore::cleanup_metadata()}.
#'   \item PRISM level 5 or 6: \code{gDRimport::convert_LEVEL5_prism_to_gDR_input()} or
#'     \code{convert_LEVEL6_prism_to_gDR_input()}, then \code{gDRcore::cleanup_metadata()}.
#' }
#' Bench input given as file paths is first checked with
#' \code{gDRimport::validate_gdr_input()}: a FAIL stops the import with the findings,
#' WARN and INFO findings are reported as messages.
#'
#' The concentration unit that the input declares is carried into the import record with
#' \code{gDRcore::set_import_units()}: the columns \code{Unit} and \code{Unit_2} of the
#' templates (or of the long table) or the column \code{Unit} of the manifest give the unit of
#' each drug, and \code{gDRcore::runDrugResponseProcessingPipeline()} stores it in each
#' experiment. A table whose input declares no unit carries no unit record, and
#' \code{gDRutils::get_drug_units()} reads its concentrations as uM, assumed, with a warning.
#' PRISM data carries no unit record.
#' Then, with \code{annotate = TRUE}, drugs and cell lines are annotated with
#' \code{gDRcore::annotate_dt_with_drug()} and \code{annotate_dt_with_cell_line()}, from
#' the annotation given or, without it, from the annotation the data already carries.
#'
#' @param manifest_file character, file path(s) to manifest(s)
#' @param template_file character, with datapaths and names of results file(s)
#' or character with file path of templates file(s)
#' @param results_file character, with datapaths and names of results file(s)
#' or character with file path of results file(s)
#' @param instrument string with type of instrument used. \code{NULL} (default) detects
#'   it from the first results file with \code{gDRimport::detect_file_format()}.
#' @param cell_line_annotation optional cell line annotation, a \code{data.table} or the
#'   path of a CSV. If \code{NULL} (default), bench data is annotated from the annotation
#'   package set in the option \code{gDRcore.annotation_package} (for example gDRtestData)
#'   or, without it, from the default annotation package if one is installed (see
#'   \code{gDRcore::get_cell_line_annotation()}), and the annotation pass uses the
#'   annotation already in the data.
#' @param drug_annotation optional drug annotation, as \code{cell_line_annotation}.
#' @param long_table character, file path(s) of a long table (\code{load_long_table()}).
#' @param prism_data_path,meta_data_path character, the PRISM data and metadata files.
#' @param cell_line_data_path,treatment_data_path character, the PRISM level 6 cell line
#'   and treatment files.
#' @param annotate logical, whether to run the annotation pass. Default \code{TRUE}.
#' @param annotation_dir optional directory in which to write the annotation used, as
#'   \code{drug_annotation.csv} and \code{cell_line_annotation.csv}.
#' @param validate_input logical, whether to check bench input with
#'   \code{gDRimport::validate_gdr_input()} before loading it. Default \code{TRUE}.
#'
#' @examples
#' td <- get_test_data()
#' i_df <- import_data(manifest_path(td), template_path(td), result_path(td))
#'
#' @return a \code{data.table}, carrying the import record of gDRimport in its
#'   \code{gDR_import} attribute, with the element \code{units} when the input declares a unit.
#'
#' @keywords import
#' @export
#'
import_data <- function(manifest_file = NULL,
                        template_file = NULL,
                        results_file = NULL,
                        instrument = NULL,
                        cell_line_annotation = NULL,
                        drug_annotation = NULL,
                        long_table = NULL,
                        prism_data_path = NULL,
                        meta_data_path = NULL,
                        cell_line_data_path = NULL,
                        treatment_data_path = NULL,
                        annotate = TRUE,
                        annotation_dir = NULL,
                        validate_input = TRUE) {
  checkmate::assert_string(instrument, null.ok = TRUE)
  checkmate::assert_flag(annotate)
  checkmate::assert_flag(validate_input)
  checkmate::assert_string(annotation_dir, null.ok = TRUE)
  cell_line_annotation <- .read_annotation(cell_line_annotation, "cell_line_annotation")
  drug_annotation <- .read_annotation(drug_annotation, "drug_annotation")

  type <- determine_data_type(list(
    long_table = long_table,
    prism_data_path = prism_data_path,
    cell_line_data_path = cell_line_data_path,
    treatment_data_path = treatment_data_path,
    manifest = manifest_file
  ), output_dir = NULL)

  dt <- switch(
    type,
    bench = {
      if (is.null(instrument)) {
        instrument <- gDRimport::detect_file_format(results_file[1])
      }
      if (validate_input) {
        .validate_bench_input(manifest_file, template_file, results_file, instrument)
      }
      loaded_data <- load_data(manifest_file = manifest_file,
                               df_template_files = template_file,
                               results_file = results_file,
                               instrument = instrument)
      merged <- merge_data(manifest = loaded_data$manifest,
                           treatments = loaded_data$treatments,
                           data = loaded_data$data,
                           cell_line_annotation = cell_line_annotation,
                           drug_annotation = drug_annotation)
      .carry_units(merged, loaded_data$units)
    },
    long_table = {
      resolved <- gDRimport::resolve_concentration_units(
        long_table = gDRimport::load_long_table(long_table, keep_units = TRUE)
      )
      .carry_units(.cleanup_keeping_record(resolved$long_table), resolved$units)
    },
    prism_5 = .cleanup_keeping_record(gDRimport::convert_LEVEL5_prism_to_gDR_input(
      prism_data_path = prism_data_path, meta_data_path = meta_data_path
    )),
    prism_6 = .cleanup_keeping_record(gDRimport::convert_LEVEL6_prism_to_gDR_input(
      prism_data_path = prism_data_path,
      cell_line_data_path = cell_line_data_path,
      treatment_data_path = treatment_data_path,
      meta_data_path = meta_data_path
    )),
    stop(sprintf("import_data() does not import '%s' input.", type), call. = FALSE)
  )

  if (annotate) {
    dt <- .annotate_imported(dt, drug_annotation, cell_line_annotation, annotation_dir)
  }
  dt
}


# Stops on the FAIL findings of validate_gdr_input() and reports the WARN and INFO ones. Files
# uploaded in the app come as tables of temporary paths and names, which the validator cannot
# match against the manifest, so only input given as file paths is checked.
#' @keywords internal
.validate_bench_input <- function(manifest_file, template_file, results_file, instrument) {
  if (!all(vapply(list(manifest_file, template_file, results_file), is.character, logical(1)))) {
    return(invisible(NULL))
  }
  res <- gDRimport::validate_gdr_input(c(manifest_file, template_file, results_file),
                                       type = "bench", instrument = instrument)
  f <- res$findings
  lines <- sprintf("%s %s: %s", f$severity, f$check, f$detail)
  noted <- f$severity %in% c("WARN", "INFO")
  if (any(noted)) {
    message(paste(c("Input validation:", lines[noted]), collapse = "\n"))
  }
  # a check that errors may be a fault of the validator, so it warns and load_data() decides
  internal <- f$severity == "FAIL" & f$check == "internal"
  if (any(internal)) {
    warning(paste(c("Input validation could not finish:", lines[internal]), collapse = "\n"), call. = FALSE)
  }
  failed <- f$severity == "FAIL" & !internal
  if (any(failed)) {
    stop(paste(c("The input failed validation (gDRimport::validate_gdr_input()):", lines[failed],
                 "Fix the input, or set validate_input = FALSE to import it unchecked."),
               collapse = "\n"), call. = FALSE)
  }
  invisible(res)
}


# An annotation given as the path of a CSV is read; a data.frame is used as it is.
#' @keywords internal
.read_annotation <- function(x, what) {
  if (is.null(x) || data.table::is.data.table(x)) {
    return(x)
  }
  if (is.data.frame(x)) {
    return(data.table::as.data.table(x))
  }
  checkmate::assert_string(x, .var.name = what)
  checkmate::assert_file_exists(x, .var.name = what)
  data.table::fread(x)
}


# The units of an import go into its record only when the input declares one: a table whose units
# are all assumed carries none, as one that was imported without units does.
#' @keywords internal
.carry_units <- function(dt, units) {
  if (is.null(units) || !any(units[["source"]] != "assumed")) {
    return(dt)
  }
  gDRcore::set_import_units(dt, units)
}


# cleanup_metadata() returns a new table, which drops the import record.
#' @keywords internal
.cleanup_keeping_record <- function(dt) {
  record <- attr(dt, "gDR_import", exact = TRUE)
  dt <- gDRcore::cleanup_metadata(dt)
  data.table::setattr(dt, "gDR_import", record)
  dt
}


# The annotation pass of the report's import: the annotation given, or the one the data
# already carries, applied to drugs and cell lines, and optionally written out.
#' @keywords internal
.annotate_imported <- function(dt, drug_annotation, cell_line_annotation, annotation_dir) {
  record <- attr(dt, "gDR_import", exact = TRUE)
  if (is.null(drug_annotation)) {
    drug_annotation <- gDRcore::get_drug_annotation_from_dt(dt)
  }
  dt <- gDRcore::annotate_dt_with_drug(dt, drug_annotation)
  if (is.null(cell_line_annotation)) {
    cell_line_annotation <- gDRcore::get_cellline_annotation_from_dt(dt)
  }
  dt <- gDRcore::annotate_dt_with_cell_line(dt, cell_line_annotation)
  if (!is.null(annotation_dir)) {
    dir.create(annotation_dir, recursive = TRUE, showWarnings = FALSE)
    data.table::fwrite(drug_annotation, file.path(annotation_dir, "drug_annotation.csv"))
    data.table::fwrite(cell_line_annotation, file.path(annotation_dir, "cell_line_annotation.csv"))
  }
  # the joins in the annotation return new tables; older gDRcore dropped the record there
  data.table::setattr(dt, "gDR_import", record)
  dt
}
