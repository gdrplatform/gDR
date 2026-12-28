# Arguments controlling how the run itself is executed, as opposed to which inputs it reads.
# The input-resolution hook is not allowed to touch them, for two different reasons:
#
#  * `output_dir`, `verbose_mode`, `resume` and `remove_on_failure` are already consumed by the
#    time the hook runs (the versioned directory exists and the logs are open), so a rewrite
#    would be silently ignored;
#  * `steps` and `rmd_template_path` are, on the contrary, still live - they travel through
#    stage_and_update_paths() and validate_and_prepare_inputs() and are then written back into
#    this frame by list2env(). A hook rewriting `steps` would therefore really change what gets
#    rendered, and could append step 4, bypassing the publication safety lock implemented by the
#    caller (see run_gDR_with_report()). This check is what keeps that lock effective.
#
# Do not drop this guard on the assumption that it protects against a no-op.
.PROTECTED_RUN_ARGS <- c(
  "output_dir",
  "rmd_template_path",
  "steps",
  "verbose_mode",
  "resume",
  "remove_on_failure"
)

# Template of the publication step. When only this step fails, the rendered report is kept (see
# the clean-up in run_report()), so that publishing alone can be retried in resume mode.
.PUBLICATION_STEP <- "4-publish_results.Rmd"

# Names under which the annotation files are staged in data_annotation/
.ANNOTATION_FILES <- c(
  drug_annotation_path = "drug_annotation.csv",
  cell_line_annotation_path = "cell_line_annotation.csv"
)

# Data a step needs in its `gDR_data` directory before it is written, which the previous step
# writes: step 2 processes and shows gDR_input.qs2, step 3 analyses gDR_mae.qs2. What a step reads
# besides is written by its own data step (see run_report_data_step()). Without it the step loses
# its combination, GR and isobologram sections and still renders (see
# prepare_dynamic_render_params()), so build_report_rmd() does not write such a step.
.STEP_INPUTS <- c(
  "2-processing_and_QC.Rmd" = "gDR_input.qs2",
  "3-analysis.Rmd" = "gDR_mae.qs2"
)

# Data run_report_data_step() writes for a step. qcs input is imported by its step 1 template and
# Incucyte input by all its templates, so for those only rendering writes the data (see
# build_data_step_file()).
.DATA_STEP_OUTPUTS <- c(
  "1-data_import.Rmd" = "gDR_input.qs2",
  "2-processing_and_QC.Rmd" = "gDR_mae.qs2"
)

#' Run a gDR report pipeline
#'
#' Infrastructure-agnostic driver for the gDR reporting pipeline. It stages all input files into
#' a self-contained, versioned output directory, validates them, and renders the requested
#' RMarkdown steps through \code{whisker} and \code{rmarkdown}. The function can process
#' different types of input data, including QCS ID, PRISM data, and a MultiAssayExperiment (MAE)
#' object or a path to a \code{.qs2} file containing an MAE object.
#'
#' Every integration with external infrastructure (dataset registries, notification systems,
#' authentication, service health checks) is delegated to optional hooks, so that the driver
#' itself only depends on \code{checkmate}, \code{qs2}, \code{whisker}, \code{rmarkdown} and the
#' open-source gDR packages. See \code{run_gDR_with_report()} for a wrapper that supplies
#' these hooks for a specific deployment.
#'
#' The report templates shipped in \code{inst/report_templates} additionally attach
#' \code{gDRplots} when they are rendered. That package is deliberately absent from
#' \code{Suggests}: it is not released on CRAN or Bioconductor yet, and an unresolvable soft
#' dependency breaks dependency resolution for everything that installs this package. Install it
#' from \url{https://github.com/gdrplatform/gDRplots} before rendering the bundled templates, or
#' point \code{rmd_template_path} at templates that do not need it. The bundled templates of the
#' processing and analysis steps need gDRplots 1.1.11 or later: its plot functions read the unit of each drug
#' from the unit columns of the tables and have the argument \code{experiment_type}, so that the plots label
#' the concentration axes with the unit stored with the data and the response axes with the label of the
#' normalization of the experiment type, and they raise the error of a drug pair with two units with the class
#' \code{gDRplots_mixed_units}, which the analysis report catches to leave that pair out, while any other error
#' stops the report. The templates check the installed version and stop with a message that
#' names the version they need and the installed one when gDRplots is not installed or older.
#'
#' The tables of the analysis step, written as xlsx or csv files, carry the unit of each drug next to the
#' concentrations: \code{Concentration_unit} and \code{Concentration_unit_source} for the first drug and
#' \code{Concentration_2_unit} and \code{Concentration_2_unit_source} for the second drug of a combination. A
#' drug without a stored unit is read in micromolar and marked \code{assumed}, and the reports say so.
#'
#' **By default, if the pipeline fails at any point, it will automatically clean up by removing the output
#' directory it created for the run. This can be disabled for debugging.**
#'
#' @param qcs_id Character vector. One or more QCS IDs. Provide these if you want to process data using QCS IDs.
#' @param long_table Character. Path to a single CSV/TSV file with a tidy 'long table' of drug-response
#'  data (the same shape as the \code{data_imported} object). Provide this to import tabular data
#'  directly, without going through a screening system. The file must contain the
#'  \code{Gnumber}, \code{clid}, \code{Duration},
#'  \code{Concentration}, and \code{ReadoutValue} columns (plus optional \code{Gnumber_2}/\code{Concentration_2}
#'  for combinations). See \code{\link[gDRimport]{load_long_table}}.
#' @param manifest Character. Path to the manifest file(s). Can be a single path, a comma-separated string of paths,
#'  or a regular expression pattern to match files in a directory (e.g., "/path/to/manifests/*.xlsx").
#'  Required if not using \code{qcs_id} or \code{prism_data_path}.
#' @param treatment Character. Path to the treatment file(s). Can be a single path, a comma-separated string of paths,
#'  or a regular expression pattern. Required if not using \code{qcs_id} or \code{prism_data_path}.
#' @param raw_data Character. Path to the raw data file(s). Can be a single path, a comma-separated string of paths,
#'  or a regular expression pattern. Required if not using \code{qcs_id} or \code{prism_data_path}.
#' @param prism_data_path Character. Path to the PRISM data file. Provide this if you want to process PRISM data.
#' @param prism_drc_path Character or NULL. Path to the PRISM DRC table (the curves PRISM fitted, e.g.
#'  \code{<screen>_DRC_TABLE.csv}) of the data in \code{prism_data_path}. The curves are added to the
#'  \code{Metrics} assay as \code{fit_source = "PRISM"} (\code{gDRcore::add_PRISM_metrics()}), and the
#'  analysis step compares them with the gDR fits. The cell lines are mapped with \code{meta_data_path}.
#' @param cell_line_data_path Character. Path to the cell line data file.
#'  Required if using \code{prism_data_path} and processing PRISM level 6 data.
#' @param treatment_data_path Character. Path to the treatment data file.
#'  Required if using \code{prism_data_path} and processing PRISM level 6 data.
#' @param drug_annotation_path Character. Path to the drug annotation CSV file.
#'  This param can be used for using custom annotations for drugs.
#'  Annotation file for drugs should contain \code{Gnumber}, \code{DrugName}, and \code{drug_moa} columns.
#' @param cell_line_annotation_path Character.  Path to the cell line annotation CSV file.
#'  This param can be used for using custom annotations for cell lines.
#'  Annotation file for cell line should contain \code{clid}, \code{CellLineName}, \code{Tissue},
#'  \code{ReferenceDivisionTime}, \code{subtype}, and \code{parental_identifier} columns.
#' @param meta_data_path Character. Path to metadata file describing all cancer models/cell lines
#'  which are referenced by a dataset contained within the DepMap portal. It is usually a file named \code{Model.csv}.
#'  Required if using \code{prism_data_path}
#' @param feat_data_path Character. Path to the directory containing of the molecular feature set files
#' to load from DepMap.
#' @param feature_sets Character. Vector containing the names of the molecular feature sets to load from DepMap.
#'  These names should also correspond to the file names containing the feature data in \code{feat_data_path}
#'  (without the extension, which is assumed to be \code{csv})
#'  Required if using \code{special_sections} equal \code{"PRISM"}
#' @param metadata_columns Character. Metadata names from file pointed by \code{meta_data_path}
#'  Required if using \code{special_sections} equal \code{"PRISM"}
#' @param output_dir Character. Directory to store reports and output data. This is a required parameter.
#'   A relative path is made absolute from \code{getwd()}, which is the physical working directory.
#' @param viz_format Character. Format for visualizations, \code{"svg"} (the default) or \code{"png"}.
#' @param rmd_template_path Character vector. One or more directories holding the RMarkdown
#'  templates. Directories are searched in order and the first match wins, so a deployment can
#'  both override individual templates and supply steps that the other directories do not carry
#'  (for instance a publication step living outside the open-source template set).
#'  Default is the templates shipped with gDR.
#' @param steps Integer vector. Steps to run in the pipeline:
#'  1: data import, 2: processing and QC, 3: analysis, 4: publish results.
#'  Default is \code{1:3}. Note: If \code{mae} is provided, steps 1 and 2 are automatically skipped.
#' @param mae MultiAssayExperiment or Character. A MultiAssayExperiment object or a path
#'  to a \code{.qs2} file containing a MultiAssayExperiment object.
#' @param special_sections String or NULL. Provide this if you want to process data, type PRISM or
#'  chemical genomics, starting from \code{mae} to see a section specific to them.
#'  One of: "PRISM", "chemical_genomics".
#' @param verbose_mode Logical. Whether to generate a detailed report, including detailed
#'  visualizations by cell line name and drug name. This also affects the output directory naming.
#' @param with_decoding logical whether the feature OmicsArmLevelCNA, OmicsSomaticMutationsMatrixHotspot
#'  and OmicsSomaticMutationsMatrixDamaging should be encoded into a 0-1 scheme
#' @param dpi number, the resolution of the figures in the report pages; the files in \code{plots/} are
#'  saved at 300 dpi
#' @param embed Logical. Whether to generate a self-contained HTML report.
#' @param configuration_file_path Character. Path to the configuration file.
#'  Currently, required only for Incucyte data
#' @param remove_on_failure Logical. Whether to remove the output directory if the
#'   pipeline fails. Default is \code{TRUE}. If set to \code{FALSE}, incomplete
#'   output will be kept for debugging. A failure in the publication step alone
#'   (\code{4-publish_results.Rmd}) never removes the directory when earlier steps were
#'   rendered in the same run: the report is complete, so it is kept and \code{current}
#'   points to it, and publishing can be retried with \code{steps = 4, resume = TRUE}.
#' @param resume Logical. Whether to resume execution in the existing 'current' output directory
#'   instead of creating a new version. Default is \code{FALSE}.
#' @param render_steps Integer vector, the steps whose report is rendered; a subset of
#'   \code{steps}, all of them by default. Steps 1 and 2 write their data
#'   (\code{gDR_data/gDR_input.qs2}, \code{gDR_data/gDR_mae.qs2}) whether or not they render:
#'   \code{run_report()} runs \code{import_data()} and
#'   \code{gDRcore::runDrugResponseProcessingPipeline()} itself, and the templates only read
#'   what it wrote, so the files are the same for any \code{render_steps}. Steps 3 and 4 are
#'   reports and must be rendered. \code{integer(0)} with \code{steps = 1:2} processes the data
#'   without a report.
#' @param validate_input Logical. Whether step 1 checks bench input with
#'   \code{gDRimport::validate_gdr_input()} before importing it: a FAIL stops the run, WARN and
#'   INFO findings are reported as messages. Default \code{TRUE}.
#' @param extra_render_params Named list. Additional parameters injected into every RMarkdown
#'   template alongside the ones derived from the arguments above. Use it to pass values that are
#'   specific to a given deployment (e.g. dataset registry metadata) without adding them to the
#'   signature of this function. Values are also persisted in \code{args.qs2}. Names colliding
#'   with parameters computed by this function are dropped with a warning. One entry is read by
#'   the templates themselves: \code{report_inputs_file}, the path to a qs2 file with a named list
#'   of plain data describing the inputs of the run, which the processing step records as the
#'   \code{"report"} step in the provenance of every experiment. Others select what the analysis
#'   step draws. Leave one out to keep all its choices; there is no \code{"all"} value:
#'   \itemize{
#'     \item \code{sa_metrics}: single-agent metrics of the heatmaps and boxplots, from
#'       \code{"xc50"}, \code{"x_max"}, \code{"x_mean"}, \code{"x_AOC"}, \code{"x_AOC_range"};
#'     \item \code{combo_score_metrics}: combination scores of the heatmaps and boxplots, from
#'       \code{"hsa_score"}, \code{"bliss_score"};
#'     \item \code{iso_levels}: effect levels of the isobolograms, from -1 to 0.8, default
#'       \code{"0.5"}; a level the data does not have draws no isoline and is warned about;
#'     \item \code{norm_types}: normalization types, \code{"RV"} alone leaves out the GR sections;
#'     \item \code{plots_to_generate}: sections of the report, from \code{"sa_drc_by_drug"},
#'       \code{"sa_drc_by_cl"}, \code{"sa_heatmap"}, \code{"sa_boxplot_cl"},
#'       \code{"sa_boxplot_drug"}, \code{"sa_boxplot_tissue"}, \code{"combo_drc"},
#'       \code{"combo_metrics_panel"}, \code{"combo_isoref"}, \code{"combo_layouts"},
#'       \code{"combo_codilution"} (drawn only when the data have co-dilution pairs),
#'       \code{"combo_cotreatment"} (drawn only when the data have co-treatment pairs), \code{"combo_heatmap"},
#'       \code{"combo_boxplot_cl"}, \code{"combo_boxplot_drug"}, \code{"combo_boxplot_tissue"};
#'     \item \code{table_format}: formats of the assay tables, \code{"xlsx"} (a workbook per
#'       experiment type, the default) and \code{"csv"} (a file per experiment type and assay);
#'       \code{c("xlsx", "csv")} writes both, \code{"csv"} alone writes no assay workbook. The data of
#'       the heatmaps is always a workbook, with a CSV of its \code{matrix} sheet for \code{"csv"}.
#'   }
#'   Others restrict the data the analysis step draws, by name: \code{drugs_of_interest},
#'   \code{cell_lines_of_interest}, \code{codrugs_of_interest}, \code{tissues_of_interest},
#'   \code{moa_of_interest}, and \code{drug_pairs_of_interest}, a list of pairs
#'   \code{c(drug, co-drug)}. A combination is kept when either of its drugs is selected, and a
#'   pair matches in either order. The subset is written to
#'   \code{gDR_data/gDR_mae_selection.qs2}, the sections that need data it no longer has are left
#'   out, and the analysis step lists the selections at its top. A run that publishes its results
#'   (step 4) takes no selection.
#'   Default is an empty list.
#' @param on_resolve_inputs Function or NULL. Hook called before the data type is determined,
#'   used to resolve input paths from an external source. It receives \code{args} (the list of
#'   input arguments) and \code{extra_render_params}, and must return a list with exactly these
#'   two elements, which then replace the originals. Only the fields describing the inputs
#'   themselves (e.g. \code{manifest}, \code{treatment}, \code{raw_data}) may be rewritten;
#'   rewriting any of the run-control arguments (\code{output_dir}, \code{rmd_template_path},
#'   \code{steps}, \code{verbose_mode}, \code{resume}, \code{remove_on_failure}) raises an error.
#'   This is a hard boundary rather than a convenience check: rewriting \code{steps} would change
#'   what the run actually renders and could append the publication step behind the back of the
#'   caller that decided which steps to run. Default is \code{NULL} (no resolution).
#' @param on_start Function or NULL. Hook called once the output directory exists but before any
#'   rendering starts, e.g. to notify the user that the run began. It receives \code{output_dir}.
#'   The run directory is passed as an absolute path; symbolic links in it are not resolved.
#'   Errors raised by this hook abort the run. Default is \code{NULL}.
#' @param on_before_render Function or NULL. Hook called after the data type is determined and
#'   before any file is staged, e.g. to verify connectivity to external services. It receives
#'   \code{data_type}. Errors raised by this hook abort the run. Default is \code{NULL}.
#' @param on_success Function or NULL. Hook called after all steps rendered successfully, e.g. to
#'   publish the results or notify the user. It receives \code{output_dir}, as \code{on_start} does.
#'   Errors raised by this hook are caught and reported as a warning, so that a failing
#'   notification cannot discard an otherwise successful run. Default is \code{NULL}.
#' @param on_failure Function or NULL. Hook called when the run fails, before the output directory
#'   is cleaned up, e.g. to notify the user. It receives \code{output_dir}, as \code{on_start}
#'   does, and \code{error_message}. Errors raised by this hook are caught and reported as a
#'   message. Default is \code{NULL}.
#'
#' @return None. The function generates reports and saves them to the specified output directory.
#' @keywords report
#' @export
#' @examples
#'
#' \dontrun{
#' templates <- "path/to/report_templates"
#'
#' # Standard run from bench files (Runs steps 1-3)
#' run_report(
#'   manifest = "path/to/manifest.xlsx",
#'   treatment = "path/to/treatments.xlsx",
#'   raw_data = "path/to/plate1.xlsx,path/to/plate2.xlsx",
#'   output_dir = "~/test_report",
#'   rmd_template_path = templates
#' )
#'
#' # Run from a pre-existing MAE object
#' run_report(
#'   mae = "path/to/mae.qs2",
#'   output_dir = "~/test_report_mae",
#'   rmd_template_path = templates
#' )
#'
#' # Run with a hook notified before rendering starts
#' run_report(
#'   manifest = "path/to/manifest.xlsx",
#'   treatment = "path/to/treatments.xlsx",
#'   raw_data = "path/to/plate1.xlsx",
#'   output_dir = "~/test_report_hooked",
#'   rmd_template_path = templates,
#'   on_before_render = function(data_type) message("About to render ", data_type)
#' )
#'
#' # Assemble the template set from two directories: the first one wins, so it can both
#' # override individual steps and contribute steps the shared set does not carry.
#' run_report(
#'   mae = "path/to/mae.qs2",
#'   output_dir = "~/test_report_layered",
#'   rmd_template_path = c("path/to/deployment_templates", templates),
#'   steps = 3
#' )
#' }
run_report <- function(
    qcs_id = NULL,
    long_table = NULL,
    manifest = NULL,
    treatment = NULL,
    raw_data = NULL,
    prism_data_path = NULL,
    prism_drc_path = NULL,
    cell_line_data_path = NULL,
    treatment_data_path = NULL,
    drug_annotation_path = NULL,
    cell_line_annotation_path = NULL,
    meta_data_path = NULL,
    feat_data_path = NULL,
    feature_sets = c(
      "CRISPRGeneEffect",
      "OmicsExpressionProteinCodingGenesTPMLogp1",
      "OmicsSomaticMutationsMatrixHotspot",
      "OmicsSomaticMutationsMatrixDamaging",
      "OmicsCNGene"
    ),
    metadata_columns = c(
      "OncotreeLineage",
      "PatientRace"
    ),
    output_dir,
    viz_format = "svg",
    rmd_template_path = system.file("report_templates", package = "gDR"),
    steps = seq_len(3),
    mae = NULL,
    special_sections = NULL,
    verbose_mode = FALSE,
    with_decoding = TRUE,
    dpi = 96,
    embed = TRUE,
    configuration_file_path = NULL,
    remove_on_failure = TRUE,
    resume = FALSE,
    extra_render_params = list(),
    render_steps = steps,
    validate_input = TRUE,
    on_resolve_inputs = NULL,
    on_start = NULL,
    on_before_render = NULL,
    on_success = NULL,
    on_failure = NULL
) {
  # --- 1. Initial Assertions ---
  checkmate::assert_flag(remove_on_failure)
  checkmate::assert_integerish(render_steps, lower = 1, any.missing = FALSE)
  if (!all(render_steps %in% steps)) {
    stop("render_steps must be among steps; got render_steps = ", toString(render_steps),
         " for steps = ", toString(steps), ".", call. = FALSE)
  }
  if (any(setdiff(steps, render_steps) > 2)) {
    stop("Only steps 1 and 2 can run without rendering: their data is written either way. ",
         "Steps 3 and 4 are reports; use build_report_rmd() to write them without rendering.",
         call. = FALSE)
  }
  checkmate::assert_list(extra_render_params, names = "unique")
  checkmate::assert_flag(validate_input)
  checkmate::assert_function(on_resolve_inputs, null.ok = TRUE)
  checkmate::assert_function(on_start, null.ok = TRUE)
  checkmate::assert_function(on_before_render, null.ok = TRUE)
  checkmate::assert_function(on_success, null.ok = TRUE)
  checkmate::assert_function(on_failure, null.ok = TRUE)

  # Everything that is not an input argument of the pipeline itself (hooks, deployment-specific
  # render parameters) must not leak into the argument list handed over to the templates.
  args <- as.list(environment())
  args[c(
    "extra_render_params",
    "render_steps",
    "validate_input",
    "on_resolve_inputs",
    "on_start",
    "on_before_render",
    "on_success",
    "on_failure"
  )] <- NULL
  assert_report_args(args)

  # Pass resume flag to setup_run_environment
  env <- setup_run_environment(args$output_dir, args$verbose_mode, args$resume)

  # Set up shared mutable state accessible from closures (error handler, on.exit).
  state <- new.env(parent = emptyenv())
  state$success <- FALSE
  state$error_for_mail <- NULL
  # The step being rendered when the run stopped, and the steps rendered before it.
  state$failed_step <- NULL
  state$rendered_steps <- character(0)
  state$selection_failed <- FALSE
  on.exit({
    if (!state$success) {
      # The failure hook runs before any clean-up, so that it can still read the log files
      # from the output directory.
      if (!is.null(on_failure)) {
        tryCatch({
          on_failure(
            output_dir = env$output_dir,
            error_message = if (!is.null(state$error_for_mail)) state$error_for_mail else "Unknown error"
          )
        }, error = function(e_hook) {
          message(sprintf("Failure hook raised an error: %s", e_hook$message))
        })
      }

      # Only the publication failed: the report itself is complete, and removing it would force
      # a full re-run just to retry the upload.
      publication_failed <- identical(state$failed_step, .PUBLICATION_STEP) &&
        length(state$rendered_steps) > 0
      # The names of a selection are checked against the data once the processing step rendered
      # it; keeping that step lets the analysis be retried alone.
      selection_failed <- state$selection_failed && length(state$rendered_steps) > 0

      # In RESUME mode, we generally do NOT want to delete the directory on failure
      # as it contains valuable data from previous steps.
      if (!resume && !is.null(env$output_dir) && dir.exists(env$output_dir)) {

        if (publication_failed || selection_failed) {
          tryCatch({
            create_symlink_to_current(dirname(env$output_dir), env$output_dir, verbose_mode)
          }, error = function(e_link) {
            message(sprintf("Could not point 'current' at '%s': %s", env$output_dir, e_link$message))
          })
          message(sprintf(
            if (publication_failed) {
              paste("\nPublication failed, but the report was rendered. Keeping '%s' as 'current';",
                    "retry the publication alone with steps = 4 and resume = TRUE.")
            } else {
              paste("\nThe data selection does not match the data, but the steps before the analysis",
                    "were rendered. Keeping '%s' as 'current'; fix the selection and write the analysis",
                    "alone with steps = 3 and resume = TRUE.")
            },
            env$output_dir
          ))
        } else if (remove_on_failure) {
          message(sprintf("\nExecution failed. Removing incomplete output directory: '%s'.", env$output_dir))
          unlink(env$output_dir, recursive = TRUE, force = TRUE)
        } else {
          dmsg <- "\nExecution failed. Keeping incomplete output directory for debugging: '%s'."
          message(sprintf(dmsg, env$output_dir))
        }

      } else if (resume) {
        message("\nExecution failed in RESUME mode. Existing output directory preserved.")
      }
    }
  })

  # The start hook lives inside the tryCatch below so that a failing hook still goes through the
  # regular error path and, above all, still closes the log connections in the `finally` block.
  tryCatch({
    if (!is.null(on_start)) {
      on_start(output_dir = env$output_dir)
    }

    # Log arguments to file
    args_for_logging <- c(args, extra_render_params)
    if (inherits(args_for_logging$mae, "MultiAssayExperiment")) {
      mae_obj <- args_for_logging$mae
      mae_summary <-
        sprintf(
          "MultiAssayExperiment with %d experiments: [%s]",
          length(MultiAssayExperiment::experiments(mae_obj)),
          toString(names(MultiAssayExperiment::experiments(mae_obj)))
        )
      args_for_logging$mae <- mae_summary
    }
    writeLines(c("Function Arguments:", utils::capture.output(print(args_for_logging))), con = env$stdout_con)

    # Capture stdout from main execution block to a file
    utils::capture.output({

      plan <- prepare_report_steps(
        args,
        extra_render_params,
        env$output_dir,
        on_resolve_inputs = on_resolve_inputs,
        on_before_render = on_before_render
      )

      # Names already reported as shadowed, so that each one is warned about exactly once.
      warned_shadowed <- character(0)

      # Each step is written only after the previous one rendered: the parameters of a step are
      # partly read from the data the previous step wrote (see prepare_dynamic_render_params()).
      for (i in seq_along(plan$template_paths)) {
        state$failed_step <- plan$rmd_files[[i]]
        # The step a file belongs to: "3-1-PRISM_analysis.Rmd" is an add-on of step 3. Steps
        # beyond 2 are reports, always rendered (MAE input moves the steps to 3 and 4).
        step_no <- as.integer(sub("^([0-9]+).*", "\\1", plan$rmd_files[[i]]))
        render <- step_no > 2L || step_no %in% render_steps
        # The data of steps 1 and 2 is written here, rendered or not, and only read by
        # their templates; see run_report_data_step().
        run_report_data_step(plan, plan$rmd_files[[i]], env$output_dir, render, validate_input)
        if (render) {
          message(sprintf("Rendering report step: %s", tools::file_path_sans_ext(plan$rmd_files[[i]])))
          warned_shadowed <- write_report_step(plan, i, env$output_dir, warned_shadowed)
          output_path <- plan$output_paths[[i]]
          rmarkdown::render(input = output_path, output_file = gsub(".Rmd$", ".html", output_path))
          state$rendered_steps <- c(state$rendered_steps, plan$rmd_files[[i]])
        }
        state$failed_step <- NULL
      }

    }, file = env$stdout_con)

    # Log session info to file
    writeLines(c("\nSession Info:", utils::capture.output(utils::sessionInfo())), con = env$stdout_con)

    create_symlink_to_current(dirname(env$output_dir), env$output_dir, verbose_mode)

    # Signal that the entire process was successful before running the success hook: everything
    # that produces the report is done, so a failing notification must not trigger the clean-up
    # and discard the results.
    state$success <- TRUE

    # The hook is caught rather than allowed to propagate, and that is a deliberate trade-off.
    # A deployment typically does several things here - publishing, notifying, registering
    # outputs elsewhere - and some of them are, from its point of view, part of the run's
    # contract rather than a courtesy. Letting one of those abort the call would still be
    # misleading: the reports are written, the symlink is in place, and nothing downstream can
    # undo that, so a hard failure would report a run that did not happen. Surfacing it as a
    # warning keeps the failure visible and actionable while the results stay usable.
    #
    # A deployment that needs a step to be able to fail the whole run should do that work
    # before calling run_report(), or check the outcome itself afterwards; the driver cannot
    # tell a broken mail server from a failed registration.
    if (!is.null(on_success)) {
      tryCatch({
        on_success(output_dir = env$output_dir)
      }, error = function(e_hook) {
        warning(sprintf("Success hook raised an error: %s", e_hook$message))
      })
    }

  }, error = function(e) {
    # Log the error and then re-throw it. The stop() call will trigger
    # the on.exit() handler for cleanup.
    full_error_msg <- sprintf("Error during report generation: %s", e$message)
    message(full_error_msg)
    # Attempt to write the error to the log file before it's closed.
    if (exists("env") && !is.null(env$stderr_con) && isOpen(env$stderr_con)) {
      writeLines(c(full_error_msg, utils::capture.output(traceback())), env$stderr_con)
    }
    # Store error message for the on.exit failure email
    state$error_for_mail <- full_error_msg
    state$selection_failed <- inherits(e, "report_selection_error")
    stop(e)

  }, finally = {
    # This block is always executed, ensuring that log file connections are closed
    # whether the main block succeeds or fails.
    if (exists("env")) {
      close(env$stdout_con)
      close(env$stderr_con)
    }
  })
}

#' Write the RMarkdown documents of a gDR report without rendering them
#'
#' Does everything \code{run_report()} does up to the render call: it creates the versioned
#' output directory, stages and validates the inputs, writes the data of steps 1 and 2
#' (\code{gDR_data/gDR_input.qs2}, \code{gDR_data/gDR_mae.qs2}) as \code{run_report()} does, and
#' writes the parameterised \code{.Rmd} of each requested step into that directory. The documents
#' are self-contained, so rendering one with \code{rmarkdown::render()} gives the same report as
#' \code{run_report()}. Use it to inspect or edit a report before rendering it, or to render it
#' elsewhere.
#'
#' Only steps 1 to 3 are written. The publication step publishes when it is rendered, and the
#' checks that guard it belong to the caller that runs it, so it is left to \code{run_report()}.
#'
#' Steps 1 and 2 import and process the data, so a call with them takes as long as these steps of
#' \code{run_report()}; their messages go to the console. If the call fails, the run directory it
#' created is removed, with the data already written in it. With \code{resume = TRUE} the run
#' directory is kept.
#'
#' The parameters of a step are partly read from the data the previous step writes, so a step is
#' written only once that data is in the run directory or written in the same call. An \code{mae}
#' input needs only step 3 and is written in one call, and so are the steps of the other inputs
#' given as arguments, except qcs and Incucyte input. Their data is written by rendering the
#' previous step: write and render one step at a time, passing the run directory with
#' \code{resume = TRUE} for the next one, or use \code{run_report()}.
#'
#' With \code{resume = TRUE} and no input arguments, the data in the run directory is kept: step 1
#' is written only when \code{gDR_input.qs2} is there, and step 2 processes it only when
#' \code{gDR_mae.qs2} is missing.
#'
#' @inheritParams run_report
#' @param output_dir Character. Directory in which a new versioned run directory is created, or
#'   with \code{resume = TRUE} the run directory to write into. A relative path is made absolute from
#'   \code{getwd()}, which is the physical working directory.
#' @param steps Integer vector. Steps to write, within \code{1:3}:
#'  1: data import, 2: processing and QC, 3: analysis. Default is \code{1:3}.
#'  If \code{mae} is provided, steps 1 and 2 are skipped.
#' @param resume Logical. Whether \code{output_dir} is an existing run directory to write into,
#'   e.g. \code{dirname(rmd[[1]])} or the \code{current} link of a \code{run_report()} run.
#'   Default is \code{FALSE}.
#'
#' @return Named character vector of the paths of the written \code{.Rmd} files, in render order,
#'   named after the steps (e.g. \code{"3-analysis"}).
#' @keywords report
#' @export
#' @examples
#'
#' \dontrun{
#' rmd <- build_report_rmd(
#'   mae = "path/to/mae.qs2",
#'   output_dir = "~/test_report_mae"
#' )
#' rmarkdown::render(rmd[["3-analysis"]])
#'
#' # steps 1 to 3, rendered in order
#' rmd <- build_report_rmd(long_table = "path/to/long_table.csv", output_dir = "~/test_report",
#'                         rmd_template_path = "path/to/report_templates")
#' for (f in rmd) rmarkdown::render(f)
#'
#' # one step at a time, as for qcs and Incucyte input
#' templates <- system.file("report_templates", "incucyte", package = "gDR")
#' rmd <- build_report_rmd(manifest = "path/to/manifest.xlsx", treatment = "path/to/treatment.xlsx",
#'                         raw_data = "path/to/raw_data.xlsx", output_dir = "~/test_report_incucyte",
#'                         rmd_template_path = templates, steps = 1)
#' rmarkdown::render(rmd[["1-data_import"]])
#' rmd <- build_report_rmd(output_dir = dirname(rmd[[1]]), rmd_template_path = templates,
#'                         steps = 2, resume = TRUE)
#' rmarkdown::render(rmd[["2-processing_and_QC"]])
#' }
build_report_rmd <- function(
    qcs_id = NULL,
    long_table = NULL,
    manifest = NULL,
    treatment = NULL,
    raw_data = NULL,
    prism_data_path = NULL,
    prism_drc_path = NULL,
    cell_line_data_path = NULL,
    treatment_data_path = NULL,
    drug_annotation_path = NULL,
    cell_line_annotation_path = NULL,
    meta_data_path = NULL,
    feat_data_path = NULL,
    feature_sets = c(
      "CRISPRGeneEffect",
      "OmicsExpressionProteinCodingGenesTPMLogp1",
      "OmicsSomaticMutationsMatrixHotspot",
      "OmicsSomaticMutationsMatrixDamaging",
      "OmicsCNGene"
    ),
    metadata_columns = c(
      "OncotreeLineage",
      "PatientRace"
    ),
    output_dir,
    viz_format = "svg",
    rmd_template_path = system.file("report_templates", package = "gDR"),
    steps = seq_len(3),
    mae = NULL,
    special_sections = NULL,
    verbose_mode = FALSE,
    with_decoding = TRUE,
    dpi = 96,
    embed = TRUE,
    configuration_file_path = NULL,
    resume = FALSE,
    extra_render_params = list(),
    validate_input = TRUE,
    on_resolve_inputs = NULL
) {
  checkmate::assert_list(extra_render_params, names = "unique")
  checkmate::assert_flag(validate_input)
  checkmate::assert_function(on_resolve_inputs, null.ok = TRUE)

  args <- as.list(environment())
  args[c("extra_render_params", "validate_input", "on_resolve_inputs")] <- NULL
  assert_report_args(args)
  if (!all(steps %in% 1:3)) {
    stop(
      "build_report_rmd() writes steps 1 to 3 only. The publication step (4) publishes when it is ",
      "rendered; run it with run_report()."
    )
  }

  # 'current' points to the last rendered run, so the run to resume is named directly
  run_dir <- if (resume) {
    checkmate::assert_directory_exists(output_dir)
    .link_target(output_dir)
  } else {
    env <- setup_run_environment(output_dir, verbose_mode)
    # only rendering is logged; the import and processing messages go to the console
    close(env$stdout_con)
    close(env$stderr_con)
    env$output_dir
  }

  done <- FALSE
  on.exit({
    if (!done && !resume) {
      unlink(run_dir, recursive = TRUE, force = TRUE)
    }
  })

  plan <- prepare_report_steps(args, extra_render_params, run_dir, on_resolve_inputs = on_resolve_inputs)
  data_files <- lapply(plan$rmd_files, build_data_step_file, plan = plan, run_dir = run_dir)
  # a step reads only what an earlier step writes, so only the data steps of this call count
  written <- unlist(data_files)
  inputs <- .STEP_INPUTS[intersect(plan$rmd_files, names(.STEP_INPUTS))]
  if (identical(plan$data_type, "existing") && "1-data_import.Rmd" %in% plan$rmd_files) {
    # without input arguments nothing is imported, so step 1 shows the data imported before
    inputs <- c("1-data_import.Rmd" = "gDR_input.qs2", inputs)
  }
  missing_inputs <- inputs[!file.exists(file.path(run_dir, "gDR_data", inputs)) & !inputs %in% written]
  if (length(missing_inputs) > 0) {
    stop(sprintf(
      paste("%s read(s) %s, which is not in '%s' yet and which this call does not write.",
            "Write the step that writes it first (step 1 imports only with the input arguments; for qcs",
            "or Incucyte input, render that step) and write the next one with resume = TRUE, or use",
            "run_report()."),
      toString(tools::file_path_sans_ext(names(missing_inputs))),
      toString(sprintf("'gDR_data/%s'", unique(missing_inputs))),
      run_dir
    ))
  }

  warned_shadowed <- character(0)
  for (i in seq_along(plan$template_paths)) {
    # the templates of steps 1 and 2 only read the data written here, as in run_report()
    if (!is.null(data_files[[i]])) {
      run_report_data_step(plan, plan$rmd_files[[i]], run_dir, validate_input = validate_input)
    }
    warned_shadowed <- write_report_step(plan, i, run_dir, warned_shadowed)
  }

  done <- TRUE
  stats::setNames(plan$output_paths, tools::file_path_sans_ext(plan$rmd_files))
}

#' Assert the input arguments of a report run
#'
#' @param args Named list of the input arguments of \code{run_report()}.
#'
#' @return \code{args}, invisibly.
#' @keywords internal
assert_report_args <- function(args) {
  checkmate::assert_list(args, names = "unique")
  # evaluated inside the list, so that the messages name the arguments as the caller wrote them
  with(args, {
    checkmate::assert_string(output_dir)
    checkmate::assert_character(rmd_template_path, min.len = 1, any.missing = FALSE)
    checkmate::assert_directory_exists(rmd_template_path)
    checkmate::assert_choice(viz_format, c("svg", "png"))
    checkmate::assert_numeric(steps, lower = 1, upper = 4, any.missing = FALSE)
    checkmate::assert_flag(verbose_mode)
    checkmate::assert_flag(with_decoding)
    checkmate::assert_number(dpi)
    checkmate::assert_flag(embed)
    checkmate::assert_flag(resume)
    checkmate::assert_choice(special_sections, choices = c("PRISM", "chemical_genomics"), null.ok = TRUE)
    checkmate::assert_character(qcs_id, null.ok = TRUE)
    checkmate::assert_character(long_table, null.ok = TRUE)
    checkmate::assert_character(manifest, null.ok = TRUE)
    checkmate::assert_character(treatment, null.ok = TRUE)
    checkmate::assert_character(raw_data, null.ok = TRUE)
    checkmate::assert_character(prism_data_path, null.ok = TRUE)
    checkmate::assert_character(prism_drc_path, null.ok = TRUE)
    checkmate::assert_character(cell_line_data_path, null.ok = TRUE)
    checkmate::assert_character(treatment_data_path, null.ok = TRUE)
    checkmate::assert_character(drug_annotation_path, null.ok = TRUE)
    checkmate::assert_character(cell_line_annotation_path, null.ok = TRUE)
    checkmate::assert_character(meta_data_path, null.ok = TRUE)
    checkmate::assert_character(feat_data_path, null.ok = TRUE)
    checkmate::assert_character(configuration_file_path, null.ok = TRUE)
    checkmate::assert_character(feature_sets, null.ok = TRUE)
    checkmate::assert_character(metadata_columns, null.ok = TRUE)
    checkmate::assert(
      checkmate::check_class(mae, "MultiAssayExperiment"),
      checkmate::check_string(mae),
      null.ok = TRUE,
      .var.name = "mae"
    )
  })
  invisible(args)
}

#' Prepare the steps of a report run
#'
#' Resolves, stages and validates the inputs of a run in its versioned output directory, and
#' locates the templates of the requested steps. Everything \code{run_report()} does before the
#' first step is written.
#'
#' @param args Named list of the input arguments of \code{run_report()}.
#' @param extra_render_params Named list of deployment-specific render parameters.
#' @param output_dir Character string of the versioned output directory.
#' @param on_resolve_inputs,on_before_render Function or NULL, as in \code{run_report()}.
#'
#' @return A list with the validated arguments (\code{args}), the resolved
#'   \code{extra_render_params} without the analysis selections, the resolved
#'   \code{analysis_params} and \code{data_selection}, \code{data_type}, \code{steps}, \code{mae},
#'   \code{mae_path},
#'   \code{is_prism_data}, and the step files in render order (\code{rmd_files}) with their
#'   \code{template_paths} and \code{output_paths}.
#' @keywords internal
prepare_report_steps <- function(args,
                                 extra_render_params,
                                 output_dir,
                                 on_resolve_inputs = NULL,
                                 on_before_render = NULL) {
  if (!is.null(on_resolve_inputs)) {
    resolved <- on_resolve_inputs(args = args, extra_render_params = extra_render_params)
    checkmate::assert_list(resolved)
    checkmate::assert_names(names(resolved), must.include = c("args", "extra_render_params"))
    checkmate::assert_list(resolved$args)
    checkmate::assert_list(resolved$extra_render_params, names = "unique")

    # Resolving inputs must not change how the run is executed - see .PROTECTED_RUN_ARGS.
    tampered <- Filter(
      function(nm) !identical(resolved$args[[nm]], args[[nm]]),
      .PROTECTED_RUN_ARGS
    )
    if (length(tampered) > 0) {
      stop(sprintf(
        "'on_resolve_inputs' must not modify the run-control argument(s): %s.",
        toString(tampered)
      ))
    }

    args <- resolved$args
    extra_render_params <- resolved$extra_render_params
  }

  # Validated before anything is staged; they reach the templates as computed parameters, so
  # they are taken out of the deployment-specific ones
  analysis_params <- resolve_analysis_params(extra_render_params)
  data_selection <- resolve_data_selection(extra_render_params)
  # the publication step uploads the whole dataset, next to a report that would draw part of it
  narrowed <- narrowing_selections(analysis_params, data_selection)
  if (4 %in% args$steps && length(narrowed) > 0) {
    stop(sprintf(
      "A run that publishes its results (step 4) reports the whole dataset; leave out %s, or step 4.",
      toString(sprintf("'%s'", narrowed))
    ), call. = FALSE)
  }

  data_type <- determine_data_type(args, output_dir)

  message("Processing data type: ", data_type)

  # The driver has no importer of its own for screening-system sessions: the import step is
  # supplied as a rendered section through 'extra_render_params'. Without it the step would
  # render empty and the run would fail much later, with nothing pointing at the cause.
  if (data_type == "qcs" && 1 %in% args$steps &&
      is_null_or_empty(extra_render_params$extra_sections_import)) {
    stop(
      "Data type 'qcs' requires the import section to be supplied via ",
      "'extra_render_params$extra_sections_import'; this driver cannot import such data on ",
      "its own. Supply that section from a deployment wrapper."
    )
  }

  if (!is.null(on_before_render)) {
    on_before_render(data_type = data_type)
  }

  # Create subdirectories
  subdirs <- c("tables", "gDR_data", "raw_data", "plots", "data_annotation")
  for (subdir in subdirs) {
    dir.create(file.path(output_dir, subdir), showWarnings = FALSE, recursive = TRUE)
  }

  # Stage all input files into their respective directories and update args
  staged_args <- stage_and_update_paths(args, output_dir, extra = extra_render_params)

  # If the caller asked for a configuration but staging could not resolve it, fail loudly
  # rather than silently falling back to the one the templates generate: the configuration
  # fixes the time windows every normalised number depends on.
  if (!is_null_or_empty(args$configuration_file_path) &&
        is_null_or_empty(staged_args$configuration_file_path)) {
    stop(sprintf(
      paste("'configuration_file_path' was set to '%s', but no file could be resolved and",
            "staged from it. Fix the path, or omit the argument to use the configuration",
            "generated by the data import step."),
      toString(args$configuration_file_path)
    ))
  }
  # A comma-separated list or a multi-match pattern would reach the templates as a vector and
  # interpolate unpredictably; a report reads exactly one configuration.
  checkmate::assert_character(staged_args$configuration_file_path, len = 1, null.ok = TRUE)

  # Validate inputs using the new, staged paths
  processed_args <- validate_and_prepare_inputs(staged_args, data_type)
  # An argument the validation does not return keeps its input value
  run_args <- c(processed_args, args[setdiff(names(args), names(processed_args))])
  steps <- run_args$steps
  mae <- run_args$mae
  special_sections <- run_args$special_sections

  is_prism_data <- grepl("prism", data_type) || (!is.null(special_sections) && special_sections == "PRISM")
  generate_prism_section <- !is.null(special_sections) && special_sections == "PRISM"
  generate_chem_gen_section <- !is.null(special_sections) && special_sections == "chemical_genomics"

  # Define all available steps
  all_step_files <- c(
    "1-data_import.Rmd",
    "2-processing_and_QC.Rmd",
    "3-analysis.Rmd",
    "4-publish_results.Rmd"
  )

  # Select requested steps
  rmd_files <- all_step_files[steps]

  if (3 %in% steps) {
    idx <- which(rmd_files == "3-analysis.Rmd")
    if (length(idx) > 0) {
      if (generate_prism_section) {
        rmd_files <- append(rmd_files, "3-1-PRISM_analysis.Rmd", after = idx)
      }
      if (generate_chem_gen_section) {
        # re-find index in case vector shifted
        idx <- which(rmd_files == "3-analysis.Rmd")
        offset <- if (generate_prism_section) 1 else 0
        rmd_files <- append(rmd_files, "3-1-chemical_genomics_analysis.Rmd", after = idx + offset)
      }
    }
  }

  template_paths <- find_template(rmd_files, run_args$rmd_template_path)

  # Not every directory carries every step (the publication step, for one, only exists where
  # publishing is supported), so report a missing template up front instead of letting
  # readLines() fail with a bare 'cannot open file' halfway through the run.
  missing_templates <- rmd_files[is.na(template_paths)]
  if (length(missing_templates) > 0) {
    stop(sprintf(
      "Template(s) not found in %s: %s. The requested step(s) are not available in this installation.",
      toString(sprintf("'%s'", run_args$rmd_template_path)),
      toString(missing_templates)
    ))
  }

  warn_misspelled_render_params(extra_render_params, template_paths)

  logo_src <- find_template("gdr_logo-01.png", run_args$rmd_template_path)
  if (!is.na(logo_src)) {
    file.copy(logo_src, file.path(output_dir, "gdr_logo-01.png"), overwrite = TRUE)
  } else {
    warning("Warning: 'gdr_logo-01.png' not found in the template directories.
             The logo may be missing from the compiled HTML reports.")
  }

  mae_path <- if (!is.null(mae)) {
    # An MAE input skips steps 1 and 2, so it is saved where steps 3 and 4 read the MAE
    path <- file.path(output_dir, "gDR_data", "gDR_mae.qs2")
    qs2::qs_save(mae, path)
    path
  }

  list(
    args = processed_args,
    extra_render_params = extra_render_params[
      setdiff(names(extra_render_params), c(names(analysis_params), .DATA_SELECTIONS))
    ],
    analysis_params = analysis_params,
    data_selection = data_selection,
    data_type = data_type,
    steps = steps,
    mae = mae,
    mae_path = mae_path,
    is_prism_data = is_prism_data,
    rmd_files = rmd_files,
    template_paths = template_paths,
    output_paths = file.path(output_dir, rmd_files)
  )
}

#' Write one step of a report run
#'
#' Expands the template of step \code{i} of \code{plan} with its render parameters and writes the
#' resulting \code{.Rmd} into the output directory.
#'
#' @param plan List returned by \code{prepare_report_steps()}.
#' @param i Integer index of the step in \code{plan$rmd_files}.
#' @param output_dir Character string of the versioned output directory.
#' @param warned_shadowed Character vector of \code{extra_render_params} names already warned about.
#'
#' @return \code{warned_shadowed} with the names warned about in this step added.
#' @keywords internal
write_report_step <- function(plan, i, output_dir, warned_shadowed = character(0)) {
  processed_args <- plan$args
  data_type <- plan$data_type
  extra_render_params <- plan$extra_render_params

  # Start with processed arguments
  render_params <- processed_args

  # Set the correct versioned output_dir for the template
  render_params$output_dir <- output_dir

  # Format massive lists as multi-line vectors
  render_params$manifest <- format_vector_for_rmd(processed_args$manifest)
  render_params$treatment <- format_vector_for_rmd(processed_args$treatment)
  render_params$raw_data <- format_vector_for_rmd(processed_args$raw_data)
  render_params$long_table <- format_vector_for_rmd(processed_args$long_table)

  # Values the templates put into R code, as R literals (see literal_render_params())
  literal_params <- literal_render_params(processed_args, output_dir)
  render_params[names(literal_params)] <- literal_params

  # Add other dynamic and boolean parameters
  dynamic_params <- prepare_dynamic_render_params(data_type, plan$mae, output_dir, plan$steps)
  analysis_mae_file <- "gDR_mae.qs2"
  if (startsWith(plan$rmd_files[[i]], "3-") && length(plan$data_selection) > 0) {
    analysis_mae_file <- .SELECTED_MAE_FILE
    selected_path <- file.path(output_dir, "gDR_data", analysis_mae_file)
    if (identical(plan$rmd_files[[i]], "3-analysis.Rmd")) {
      selected <- select_report_data(read_report_mae(plan, output_dir), plan$data_selection)
      qs2::qs_save(selected, selected_path)
    } else {
      # an add-on step draws the data its analysis step selected
      selected <- qs2::qs_read(selected_path)
    }
    # the sections drawn follow the selected data, not the whole dataset; plot_GR_values comes from
    # its Normalized assay here, and from the durations and division times of gDR_input.qs2 for a
    # raw-file run without a selection, which agree for data that went through the processing step
    dynamic_params <- prepare_dynamic_render_params("mae", selected, output_dir, 3)
  }
  report_selection <- describe_report_selection(plan$analysis_params, plan$data_selection)
  iso_sections <- c("combo_metrics_panel", "combo_isoref")
  if (identical(plan$rmd_files[[i]], "3-analysis.Rmd") &&
        !identical(plan$analysis_params$iso_levels, .DEFAULT_ISO_LEVELS) &&
        any(iso_sections %in% plan$analysis_params$plots_to_generate)) {
    warn_missing_iso_levels(
      if (length(plan$data_selection) > 0) selected else read_report_mae(plan, output_dir),
      plan$analysis_params
    )
  }
  render_params <- c(
    render_params,
    list(
      mae_path = plan$mae_path,
      LONG_TABLE = (data_type == "long_table"),
      gDRimport = (data_type == "bench"),
      PRISM_level5 = (data_type == "prism_5"),
      PRISM_level6 = (data_type == "prism_6"),
      QCS = (data_type == "qcs"),
      PRISM = plan$is_prism_data,
      PRISM_excluded = !plan$is_prism_data,
      MAE = (data_type == "mae")
    ),
    lapply(plan$analysis_params, format_vector_for_rmd),
    list(
      analysis_mae_file = analysis_mae_file,
      assay_file_types = paste(c(xlsx = "Excel", csv = "CSV")[plan$analysis_params$table_format], collapse = " and "),
      has_report_selection = !is.null(report_selection),
      report_selection = if (is.null(report_selection)) "" else report_selection
    ),
    dynamic_params,
    analysis_section_flags(plan$analysis_params, dynamic_params$plot_GR_values)
  )

  # Deployment-specific parameters never override the ones computed above. Dropping them
  # silently would let a deployment believe its value reached the templates, so warn once
  # per name. The set is recomputed every step because prepare_dynamic_render_params()
  # contributes different fields depending on what the previous steps produced.
  dropped <- setdiff(
    intersect(names(extra_render_params), names(render_params)),
    warned_shadowed
  )
  if (length(dropped) > 0) {
    warning(sprintf(
      "Ignoring 'extra_render_params' entries shadowed by parameters computed by run_report(): %s.",
      toString(dropped)
    ))
    warned_shadowed <- c(warned_shadowed, dropped)
  }
  render_params <- c(
    render_params,
    extra_render_params[setdiff(names(extra_render_params), names(render_params))]
  )

  rendered_content <- whisker::whisker.render(readLines(plan$template_paths[[i]]), render_params)
  writeLines(rendered_content, plan$output_paths[[i]])

  warned_shadowed
}

#' Check if an Object is NULL or Empty
#'
#' This function checks whether a given object is either `NULL` or contains any empty strings.
#'
#' @param x An object to be checked. This can be any R object, but it is typically a vector or list.
#'
#' @return A logical value: `TRUE` if the object is `NULL` or contains any empty strings, `FALSE` otherwise.
#' @keywords internal
is_null_or_empty <- function(x) {
  is.null(x) || any(x == "")
}

#' Split a comma-separated string into a character vector.
#'
#' @param x A single character string or an existing character vector.
#' @return A character vector with trimmed whitespace. If input is not a single string,
#'  it is returned as is.
#' @keywords internal
split_comma_separated_string <- function(x) {
  if (is.character(x) && length(x) == 1 && grepl(",", x)) {
    return(trimws(strsplit(x, ",")[[1]]))
  }
  x
}

#' Resolve a Path Specification
#'
#' Resolves a path specification which can be a single literal path, a comma-separated
#' list of literal paths, or a regular expression pattern matching multiple files.
#'
#' @param path_spec A single character string specifying the path(s).
#' @return A character vector of validated, existing file paths. Returns `NULL` if no
#'   files are found.
#' @keywords internal
resolve_path_spec <- function(path_spec) {
  if (is_null_or_empty(path_spec)) {
    return(NULL)
  }

  checkmate::assert_string(path_spec)

  # Case 1: Comma-separated list of paths
  if (grepl(",", path_spec)) {
    paths <- split_comma_separated_string(path_spec)
    checkmate::assert_file_exists(paths, .var.name = "paths from comma-separated string")
    return(paths)
  }

  # Case 2: Regex pattern
  # A simple check for common regex/glob characters.
  if (grepl("[*?]", path_spec)) {
    dir_path <- dirname(path_spec)
    pattern <- gsub("\\*", "\\.\\*", basename(path_spec))
    checkmate::assert_directory_exists(dir_path)

    files <- list.files(dir_path, pattern = pattern, full.names = TRUE, recursive = FALSE)

    if (length(files) == 0) {
      warning(sprintf("Pattern '%s' did not match any files in directory '%s'.", pattern, dir_path))
      return(NULL)
    }
    return(files)
  }

  # Case 3: A single, literal file path
  checkmate::assert_file_exists(path_spec)
  return(path_spec)
}

#' Set up the run environment
#'
#' Creates a versioned output directory and prepares log files for the pipeline run.
#' The directory name depends on whether the run is in verbose mode.
#'
#' @param output_dir Character string of the base output directory.
#' @param verbose_mode Logical, indicating if the run is for a verbose report.
#' @param resume Logical, indicating if the run should resume in the existing 'current' directory.
#'
#' @return A list containing the path to the versioned output directory (`output_dir`)
#'   and file connections for stdout (`stdout_con`) and stderr (`stderr_con`).
#'   The run directory is an absolute path; symbolic links in it are not resolved.
#'
#' @keywords internal
setup_run_environment <- function(output_dir,
                                  verbose_mode = FALSE,
                                  resume = FALSE) {

  checkmate::assert_string(output_dir)
  checkmate::assert_flag(verbose_mode)
  checkmate::assert_flag(resume)

  # Sys.umask is used to change permissions for the current R process
  Sys.umask("002")

  suffix <- if (verbose_mode) "_verbose" else ""

  if (resume) {
    # RESUME MODE: Try to find the existing directory pointed to by 'current'
    current_link <- file.path(output_dir, paste0("current", suffix))

    if (dir.exists(current_link)) {
      # Follow the link one step (e.g. to .../v1), without resolving a symlinked parent
      versioned_dir <- .link_target(current_link)
      message(sprintf("RESUME MODE: Using existing directory '%s' (via '%s')", versioned_dir, current_link))
    } else {
      stop(sprintf("RESUME MODE FAILED: Could not find '%s'. Cannot resume without a previous run.", current_link))
    }

  } else {
    # STANDARD MODE: Create a new versioned directory
    versioned_dir <- get_next_version_dir(output_dir, verbose_mode)
  }

  log_dir <- file.path(versioned_dir, "logs")

  # Check if the directory exists. If not - it's created.
  # Added showWarnings = TRUE to see system warnings in the bash logs
  msg1a <- "CRITICAL ERROR: Failed to create log directory: '%s'. "
  msg1b <- "Please check write permissions on the parent folder."
  msg1 <- paste0(msg1a, msg1b)
  if (!dir.exists(log_dir)) {
    if (!dir.create(log_dir, showWarnings = TRUE, recursive = TRUE)) {
      stop(sprintf(msg1, log_dir))
    }
  }
  # absolute, as in resume mode: the templates are rendered from another working directory.
  # Links are not resolved, so the current link keeps a symlinked parent, such as a web directory.
  versioned_dir <- .absolute_path(versioned_dir)
  log_dir <- file.path(versioned_dir, "logs")

  # If resuming, append to logs; otherwise overwrite/create new
  log_mode <- if (resume) "at" else "wt"

  list(
    output_dir = versioned_dir,
    stdout_con = file(file.path(log_dir, "stdout.log"), open = log_mode),
    stderr_con = file(file.path(log_dir, "stderr.log"), open = log_mode)
  )
}

#' Stage input files and update paths
#'
#' Copies all specified input data files/directories into their appropriate
#' subdirectories. For feature data, it only copies files specified in `feature_sets`.
#' It updates the argument list to point to these new locations.
#'
#' @param args A list of arguments passed to the main function.
#' @param output_dir The base output directory where subdirectories are located.
#' @param extra A named list of additional values to persist in `args.qs2` next to `args`.
#'  They are only recorded for provenance and are not staged. Default is an empty list.
#' @return A modified list of arguments with updated, local paths.
#' @keywords internal
stage_and_update_paths <- function(args, output_dir, extra = list()) {
  raw_data_dir <- file.path(output_dir, "raw_data")
  data_annotation_dir <- file.path(output_dir, "data_annotation")

  # Handle the special case of feature sets first (as it's a directory)
  if (!is.null(args$feat_data_path)) {
    original_path <- args$feat_data_path
    checkmate::assert_directory_exists(original_path)
    new_feat_dir <- file.path(raw_data_dir, basename(original_path))
    dir.create(new_feat_dir, showWarnings = FALSE)

    args$feature_sets <- split_comma_separated_string(args$feature_sets)

    all_files_in_source <- list.files(original_path, full.names = TRUE, recursive = FALSE)
    available_features <- tools::file_path_sans_ext(basename(all_files_in_source))

    sets_to_stage <- intersect(args$feature_sets, available_features)
    missing_sets <- setdiff(args$feature_sets, sets_to_stage)

    if (length(missing_sets) > 0) {
      warning(sprintf(
        "The following feature sets were not found in '%s' and will be ignored: %s",
        original_path, toString(missing_sets)
      ))
    }

    if (length(sets_to_stage) > 0) {
      files_to_copy <- all_files_in_source[available_features %in% sets_to_stage]
      file.copy(files_to_copy, new_feat_dir, overwrite = TRUE)

      args$feature_sets <- sets_to_stage
      args$feat_data_path <- new_feat_dir
      message(sprintf("Staged %d feature set file(s) to '%s'", length(sets_to_stage), new_feat_dir))
    } else {
      warning("No valid feature source files found. Unsetting 'feature_sets' and 'feat_data_path'.")
      args$feature_sets <- NULL
      args$feat_data_path <- NULL
    }
  }

  # Now, handle all other path arguments which can be file specs
  path_args <- c(
    "manifest", "treatment", "raw_data", "long_table", "prism_data_path", "prism_drc_path",
    "cell_line_data_path", "treatment_data_path", "drug_annotation_path",
    "cell_line_annotation_path", "meta_data_path", "configuration_file_path",
    "mae"
  )

  # Inputs are staged by file name, so two different files with the same name would
  # silently overwrite each other; that is refused instead.
  staged_from <- character(0)
  for (arg_name in path_args) {
    path_spec <- args[[arg_name]]
    # 'mae' may be an in-memory MultiAssayExperiment rather than a file path;
    # only path-like (character) specs are resolved and staged here
    if (!is.character(path_spec)) {
      next
    }
    if (!is_null_or_empty(path_spec)) {
      # NEW: Resolve the path specification to a vector of file paths
      original_paths <- resolve_path_spec(path_spec)

      if (is_null_or_empty(original_paths)) {
        warning(sprintf(
          "'%s' was set to '%s' but resolved to no file; the argument is ignored.",
          arg_name, toString(path_spec)
        ))
        args[[arg_name]] <- NULL # Unset arg if no files were found
        next
      }

      dest_dir <- if (arg_name %in% c(
        "drug_annotation_path",
        "cell_line_annotation_path",
        "cell_line_data_path",
        "treatment_data_path"
      )) {
        data_annotation_dir
      } else {
        raw_data_dir
      }

      # The import and the templates read the annotation by these names, whatever the file is called
      staged_names <- basename(original_paths)
      if (arg_name %in% names(.ANNOTATION_FILES)) {
        if (length(original_paths) > 1) {
          stop(sprintf("'%s' must name one file; it resolved to %d.", arg_name, length(original_paths)),
               call. = FALSE)
        }
        staged_names <- .ANNOTATION_FILES[[arg_name]]
      }
      new_paths <- file.path(dest_dir, staged_names)
      sources <- normalizePath(original_paths, mustWork = FALSE)
      for (k in seq_along(new_paths)) {
        previous <- staged_from[new_paths[k]]
        if (!is.na(previous) && previous != sources[k]) {
          stop(sprintf("Two different input files are named '%s'; rename one, since inputs are staged by name.",
                       basename(new_paths[k])), call. = FALSE)
        }
        staged_from[new_paths[k]] <- sources[k]
      }
      # An argument may already point at its staged copy, which is how a re-run iterates.
      # file.copy() errors on "file can not be copied both 'from' and 'to'".
      to_copy <- normalizePath(original_paths, mustWork = FALSE) !=
        normalizePath(new_paths, mustWork = FALSE)
      if (any(to_copy)) {
        file.copy(original_paths[to_copy], new_paths[to_copy], overwrite = TRUE)
      }

      args[[arg_name]] <- new_paths
      message(sprintf("Staged %d file(s) for '%s' to '%s'", length(new_paths), arg_name, dest_dir))
    }
  }
  # Persist the full provenance (pipeline arguments plus any deployment-specific values),
  # but only return the pipeline arguments themselves.
  qs2::qs_save(c(args, extra[setdiff(names(extra), names(args))]), file.path(raw_data_dir, "args.qs2"))
  return(args)
}

# The data of report steps 1 and 2, run by run_report() itself so that a run writes the same
# files whether or not it renders: step 1 imports with import_data(), step 2 processes with
# runDrugResponseProcessingPipeline() and records the report inputs. The templates of these
# steps only read what is written here. qcs input is imported by deployment code in the step 1
# template, so it needs rendering; Incucyte input is imported and processed by its own templates,
# which share these file names, so this step leaves it alone.
#' @keywords internal
run_report_data_step <- function(plan, step_file, output_dir, render = TRUE, validate_input = TRUE) {
  data_dir <- file.path(output_dir, "gDR_data")
  # Incucyte templates import and process the data themselves
  if (identical(plan$data_type, "incucyte")) {
    return(invisible(NULL))
  }
  if (identical(step_file, "1-data_import.Rmd")) {
    if (identical(plan$data_type, "qcs")) {
      if (!render) {
        stop("qcs input is imported by the step 1 report, so step 1 must be in render_steps.",
             call. = FALSE)
      }
      return(invisible(NULL))
    }
    a <- plan$args
    annotation_dir <- file.path(output_dir, "data_annotation")
    staged <- function(f) if (file.exists(file.path(annotation_dir, f))) file.path(annotation_dir, f)
    dt <- import_data(
      manifest_file = a$manifest,
      template_file = a$treatment,
      results_file = a$raw_data,
      cell_line_annotation = staged("cell_line_annotation.csv"),
      drug_annotation = staged("drug_annotation.csv"),
      long_table = a$long_table,
      prism_data_path = a$prism_data_path,
      meta_data_path = a$meta_data_path,
      cell_line_data_path = a$cell_line_data_path,
      treatment_data_path = a$treatment_data_path,
      annotation_dir = annotation_dir,
      validate_input = validate_input
    )
    qs2::qs_save(dt, file.path(data_dir, "gDR_input.qs2"))
  } else if (identical(step_file, "2-processing_and_QC.Rmd")) {
    dt <- qs2::qs_read(file.path(data_dir, "gDR_input.qs2"))
    inter_dir <- file.path(data_dir, "intermediate")
    dir.create(inter_dir, recursive = TRUE, showWarnings = FALSE)
    mae <- gDRcore::runDrugResponseProcessingPipeline(dt, data_dir = inter_dir)
    # the types the report covers first (single-agent, then combination), as it has always written them
    reported <- report_experiment_types()
    mae <- mae[, , c(intersect(reported, names(mae)), setdiff(names(mae), reported))]
    if (!is_null_or_empty(plan$args$prism_drc_path)) {
      mae <- add_prism_drc(mae, plan$args$prism_drc_path, plan$args$meta_data_path)
    }
    report_inputs_file <- plan$extra_render_params$report_inputs_file
    if (!is.null(report_inputs_file) && nzchar(report_inputs_file)) {
      report_inputs <- qs2::qs_read(report_inputs_file)
      for (experiment in names(mae)) {
        mae[[experiment]] <- gDRutils::record_processing_step(
          mae[[experiment]], "report", settings = report_inputs, max_bytes = 1e6
        )
      }
    }
    qs2::qs_save(mae, file.path(data_dir, "gDR_mae.qs2"))
  }
  invisible(NULL)
}

# The file the data step of a step writes in a build_report_rmd() call, or NULL if it writes none.
# qcs input is imported by rendering step 1 and Incucyte input by its own templates; a resumed run
# without input arguments imports nothing and is processed again only if gDR_mae.qs2 is missing.
#' @keywords internal
build_data_step_file <- function(plan, step_file, run_dir) {
  if (!step_file %in% names(.DATA_STEP_OUTPUTS) ||
        identical(plan$data_type, "incucyte") || uses_incucyte_templates(plan$args$rmd_template_path)) {
    return(NULL)
  }
  file <- .DATA_STEP_OUTPUTS[[step_file]]
  is_import <- identical(step_file, "1-data_import.Rmd")
  if ((is_import && identical(plan$data_type, "qcs")) ||
        (identical(plan$data_type, "existing") && (is_import || file.exists(file.path(run_dir, "gDR_data", file))))) {
    return(NULL)
  }
  file
}

# The curves PRISM fitted to the same data (its DRC table), added to the single-agent Metrics next to
# the gDR fits as fit source "PRISM". A table that does not match the data leaves the gDR results as they
# are; the error is kept as a processing step of the experiment, so the report can say so.
#' @keywords internal
add_prism_drc <- function(mae, drc_path, meta_data_path = NULL) {
  sa_name <- gDRutils::get_supported_experiments("sa")
  tryCatch({
    prism_curves <- gDRimport::read_PRISM_drc(
      drc_path = drc_path,
      meta_data_path = if (!is_null_or_empty(meta_data_path)) meta_data_path
    )
    mae[[sa_name]] <- gDRcore::add_PRISM_metrics(mae[[sa_name]], prism_curves)
    mae
  }, error = function(e) {
    # also in the log of a run started by generate_report.sh, not only in the report
    warning("the PRISM DRC table was not added: ", conditionMessage(e), call. = FALSE)
    mae[[sa_name]] <- gDRutils::record_processing_step(
      mae[[sa_name]], "prism_drc_import_error", settings = list(error = conditionMessage(e))
    )
    mae
  })
}

#' Determine the data type from provided arguments
#'
#' Identifies the data source type (e.g., "qcs", "prism", "mae") based on the primary input arguments.
#'
#' @param args A list of all arguments passed to the main function.
#' @param output_dir Character string with the directory holding a previous run's output. Reports
#' write into a versioned `vN` subdirectory, so this must be the versioned directory returned by
#' `setup_run_environment()` rather than the unversioned `args$output_dir`, which never contains
#' `gDR_data/`.
#'
#' @return A character string representing the determined data type.
#'
#' @keywords internal
determine_data_type <- function(args, output_dir = args$output_dir) {
  checkmate::assert_list(args)
  checkmate::assert_string(output_dir, null.ok = TRUE)

  if (!is_null_or_empty(args$qcs_id)) {
    "qcs"
  } else if (!is_null_or_empty(args$long_table)) {
    "long_table"
  } else if (!is_null_or_empty(args$prism_data_path)) {
    if (!is_null_or_empty(args$cell_line_data_path) && !is_null_or_empty(args$treatment_data_path)) {
      "prism_6"
    } else {
      "prism_5"
    }
  } else if (!is.null(args$mae)) {
    "mae"
  } else if (!is_null_or_empty(args$manifest)) {
    if (!is_null_or_empty(args$configuration_file_path) ||
          uses_incucyte_templates(args$rmd_template_path)) {
      "incucyte"
    } else {
      "bench"
    }
  } else {

    if (!is.null(output_dir) &&
          (file.exists(file.path(output_dir, "gDR_data", "gDR_input.qs2")) ||
             file.exists(file.path(output_dir, "gDR_data", "gDR_mae.qs2")))) {
      "existing"
    } else {
      stop("No valid input source provided. Please specify 'qcs_id', ",
           "'long_table', 'prism_data_path', 'mae', or 'manifest' files.")
    }
  }
}

#' Check whether a run takes its data import template from the Incucyte templates of gDR
#'
#' The draft run of an Incucyte analysis has no configuration file yet, since the draft is what
#' writes it, so the templates are what marks the run as Incucyte. Each template is taken from
#' the first directory of \code{rmd_template_path} that holds it (\code{find_template()}).
#'
#' @param rmd_template_path Character vector of template directories, or \code{NULL}.
#'
#' @return \code{TRUE} if \code{1-data_import.Rmd} is taken from the Incucyte templates of gDR.
#'
#' @keywords internal
uses_incucyte_templates <- function(rmd_template_path) {
  if (is_null_or_empty(rmd_template_path)) {
    return(FALSE)
  }
  import_template <- find_template("1-data_import.Rmd", rmd_template_path)
  incucyte_dir <- system.file("report_templates", "incucyte", package = "gDR")
  !is.na(import_template) && nzchar(incucyte_dir) &&
    identical(normalizePath(dirname(import_template)), normalizePath(incucyte_dir))
}

#' Validate and prepare script inputs based on data type
#'
#' Performs detailed validation and preprocessing of arguments for the specified data type.
#' This includes checking the contents of annotation files.
#'
#' @param args A list of all arguments passed to the main function (with staged paths).
#' @param data_type A character string of the data type, as determined by `determine_data_type`.
#'
#' @return A list of processed and validated arguments.
#'
#' @keywords internal
validate_and_prepare_inputs <- function(args, data_type) {
  checkmate::assert_list(args)
  checkmate::assert_string(data_type)

  checkmate::assert_numeric(args$steps, lower = 1, upper = 4, any.missing = FALSE)
  if (!all(diff(args$steps) == 1)) {
    # If using resume or just step 4, contiguous check might fail if steps > 1.
    if (length(args$steps) > 1 && !all(diff(args$steps) == 1)) {
       stop("Steps must be a valid contiguous sequence (e.g. 1:3) or a single step.")
    }
  }

  # Type-specific validation and processing
  switch(
    data_type,
    "qcs" = {
      if (!is_null_or_empty(args$manifest) || !is_null_or_empty(args$prism_data_path)) {
        stop("Provide either 'qcs_id' or other files, not both.")
      }
      args$qcs_id <- split_comma_separated_string(args$qcs_id)
      checkmate::assert_character(args$qcs_id, min.len = 1)
    },
    "long_table" = {
      if (!is_null_or_empty(args$manifest) || !is_null_or_empty(args$treatment) ||
            !is_null_or_empty(args$raw_data) || !is_null_or_empty(args$prism_data_path) ||
            !is_null_or_empty(args$qcs_id)) {
        stop("Provide either 'long_table' or other input files, not both.")
      }
      checkmate::assert_character(args$long_table, min.len = 1, max.len = 1)
      checkmate::assert_file_exists(args$long_table)
    },
    "prism_5" = {
      checkmate::assert_character(args$prism_data_path, min.len = 1, max.len = 1)
      checkmate::assert_character(args$meta_data_path, min.len = 1, max.len = 1)
      checkmate::assert_true(is_null_or_empty(args$cell_line_data_path) && is_null_or_empty(args$treatment_data_path))
    },
    "prism_6" = {
      checkmate::assert_character(args$prism_data_path, min.len = 1, max.len = 1)
      checkmate::assert_character(args$meta_data_path, min.len = 1, max.len = 1)
    },
    "mae" = {
      # MAE supports only Analysis (3) and Publishing (4).
      # Import (1) and Processing (2) are irrelevant/impossible.
      # We filter the requested/auto-detected steps to keep only 3 and 4.
      args$steps <- intersect(args$steps, c(3, 4))

      # Safety fallback: if intersection is empty (e.g. user explicitly asked for step 1), default to 3.
      if (length(args$steps) == 0) {
        warning("Invalid steps requested for MAE input. Defaulting to Step 3 (Analysis).")
        args$steps <- 3
      }

      if (is.character(args$mae)) {
        checkmate::assert_file_exists(args$mae)
        tryCatch({
          args$mae <- gDRutils::standardize_mae(qs2::qs_read(args$mae))
        }, error = function(e) {
          stop("Failed to read MAE file: ", e$message)
        })
      }
      checkmate::assert_class(args$mae, "MultiAssayExperiment")
      gDRutils::validate_MAE(args$mae)
    },
    "bench" = {
      checkmate::assert_character(args$manifest, min.len = 1)
      checkmate::assert_character(args$treatment, min.len = 1)
      checkmate::assert_character(args$raw_data, min.len = 1)
    },
    "existing" = {
      # Unreachable: assert_numeric() above rejects a NULL `steps`, so the inference below never
      # runs and `mae_path` is never read. Kept as-is rather than repaired or deleted, because
      # either is a behaviour change beyond the scope of the fix that brought this to light.
      mae_path <- file.path(args$output_dir, "gDR_data", "gDR_mae.qs2")
      if (is.null(args$steps)) {
         # If existing and no steps provided, assume analysis (3)
         # If no mae exists, we probably need step 2
         args$steps <- if (file.exists(mae_path)) 3 else 2:3
      }
    }
  )

  # The PRISM DRC table holds the curves PRISM fitted to the data it is imported with
  if (!is_null_or_empty(args$prism_drc_path)) {
    if (!data_type %in% c("prism_5", "prism_6")) {
      stop("'prism_drc_path' is only used with PRISM data ('prism_data_path').")
    }
    checkmate::assert_character(args$prism_drc_path, len = 1)
    checkmate::assert_file_exists(args$prism_drc_path)
  }

  # Process and validate metadata_columns
  if (!is.null(args$meta_data_path)) {
    # It's already staged and validated to exist, so we only expect one file
    checkmate::assert_character(args$meta_data_path, min.len = 1, max.len = 1)
    meta_cols <- names(data.table::fread(args$meta_data_path, nrows = 1))
    args$metadata_columns <- split_comma_separated_string(args$metadata_columns)
    args$metadata_columns <- intersect(args$metadata_columns, meta_cols)
    checkmate::assert_subset(c("ModelID", "CCLEName", "OncotreeLineage", args$metadata_columns), meta_cols)
  }

  # The staging function now handles validation and filtering of feature_sets
  if (!is.null(args$feat_data_path)) {
    checkmate::assert_directory_exists(args$feat_data_path)
  }

  # Validate optional annotation files content
  if (!is.null(args$drug_annotation_path)) {
    checkmate::assert_character(args$drug_annotation_path, min.len = 1, max.len = 1)
    drug_ann <- data.table::fread(args$drug_annotation_path)
    req_cols <- unlist(gDRutils::get_env_identifiers(c("drug", "drug_name", "drug_moa"), simplify = FALSE))
    checkmate::assert_subset(req_cols, names(drug_ann))
  }

  if (!is.null(args$cell_line_annotation_path)) {
    checkmate::assert_character(args$cell_line_annotation_path, min.len = 1, max.len = 1)
    cl_ann <- data.table::fread(args$cell_line_annotation_path)
    req_cols_map <- c(
      cellline = "cellline",
      cellline_name = "cellline_name",
      cellline_tissue = "cellline_tissue",
      cellline_ref_div_time = "cellline_ref_div_time",
      cellline_subtype = "cellline_subtype",
      cellline_parental_identifier = "cellline_parental_identifier"
    )
    req_cols <- unlist(gDRutils::get_env_identifiers(req_cols_map, simplify = FALSE))
    checkmate::assert_subset(req_cols, names(cl_ann))
  }

  # Final check for PRISM special analysis requirements
  if (!is.null(args$special_sections) && args$special_sections == "PRISM") {
    if (is.null(args$feature_sets) && is.null(args$metadata_columns)) {
      stop("For PRISM analysis, provide valid 'feature_sets' or 'metadata_columns'.")
    }
  }

  return(args)
}

#' Whether the single-agent fits of an MAE include a fit source
#'
#' @param mae A MultiAssayExperiment object.
#' @param fit_source Character string, the fit source (e.g. \code{"PRISM"}).
#'
#' @return \code{TRUE} if the \code{Metrics} assay of the single-agent experiment has rows of
#'   \code{fit_source}.
#' @keywords internal
has_fit_source <- function(mae, fit_source) {
  checkmate::assert_class(mae, "MultiAssayExperiment")
  checkmate::assert_string(fit_source)
  sa_name <- gDRutils::get_supported_experiments("sa")
  if (!sa_name %in% names(mae) ||
        !"Metrics" %in% SummarizedExperiment::assayNames(mae[[sa_name]])) {
    return(FALSE)
  }
  metrics <- BumpyMatrix::unsplitAsDataFrame(SummarizedExperiment::assay(mae[[sa_name]], "Metrics"))
  "fit_source" %in% names(metrics) && any(metrics$fit_source %in% fit_source)
}

#' Prepare dynamic parameters for RMarkdown rendering
#'
#' Calculates parameters that depend on the state of the pipeline (e.g., presence of combo data).
#'
#' @param data_type Character string for the type of data being processed.
#' @param mae A MultiAssayExperiment object, if provided.
#' @param output_dir Character string for the output directory.
#' @param steps A numeric vector of pipeline steps to run.
#'
#' @return A list of dynamic parameters (`has_combo`, `has_codilution`, `has_cotreatment`, `plot_iso`,
#'   `plot_GR_values`, `has_prism_fits`).
#' @keywords internal
prepare_dynamic_render_params <- function(data_type, mae, output_dir, steps) {
  checkmate::assert_string(data_type)
  checkmate::assert_class(mae, "MultiAssayExperiment", null.ok = TRUE)
  checkmate::assert_string(output_dir)
  checkmate::assert_numeric(steps)

  params <- list()
  input_dt_path <- file.path(output_dir, "gDR_data", "gDR_input.qs2")
  mae_path_final <- file.path(output_dir, "gDR_data", "gDR_mae.qs2")

  # an MAE input skips steps 1 and 2, so its sections come from the MAE whatever the later steps
  if (data_type == "mae" && !is.null(mae)) {
    covered <- report_mae_experiments(mae)
    params$has_combo <-
      gDRutils::get_supported_experiments("combo") %in% covered
    params$plot_GR_values <- FALSE
    for (experiment in covered) {
      if ("Normalized" %in% SummarizedExperiment::assayNames(mae[[experiment]])) {
        norm_data <- gDRutils::convert_se_assay_to_dt(mae[[experiment]], "Normalized")
        params$plot_GR_values <- any(!is.na(norm_data[norm_data$normalization_type == "GR", "x"]))
        break
      }
    }
    params$has_prism_fits <- has_fit_source(mae, "PRISM")
    params[c("has_codilution", "has_cotreatment")] <- combo_layout_flags(mae)
  } else if (file.exists(input_dt_path)) {
    raw_data <- qs2::qs_read(input_dt_path)
    ids <- gDRutils::get_env_identifiers()
    params$has_combo <-
      gDRutils::get_supported_experiments("combo") %in% gDRcore::identify_data_type(raw_data)$type
    # PRISM level 6 input has no durations, and an NA here breaks the template rendering;
    # without a duration gDRcore computes no GR values from the division time either
    params$plot_GR_values <-
      any(raw_data[[ids$duration]] == 0, na.rm = TRUE) ||
        any(!is.na(raw_data[[ids$cellline_ref_div_time]]) & !is.na(raw_data[[ids$duration]]))
  }

  if (file.exists(mae_path_final)) {
    final_mae <- qs2::qs_read(mae_path_final)
    if (is.null(params$has_prism_fits)) {
      params$has_prism_fits <- has_fit_source(final_mae, "PRISM")
    }
    if (is.null(params$has_codilution)) {
      params[c("has_codilution", "has_cotreatment")] <- combo_layout_flags(final_mae)
    }
    if (gDRutils::get_supported_experiments("combo") %in% names(final_mae)) {
      combo_se <-
        final_mae[[gDRutils::get_supported_experiments("combo")]]
      if ("isobolograms" %in% SummarizedExperiment::assayNames(combo_se)) {
        params$plot_iso <-
          "iso_level" %in% BumpyMatrix::commonColnames(SummarizedExperiment::assay(combo_se, "isobolograms"))
      }
    }
  }
  return(params)
}

#' Layouts of the drug pairs of the combination experiment
#'
#' @param mae A MultiAssayExperiment object.
#'
#' @return Character vector with the layouts of \code{gDRutils::get_combo_layout()} that the
#'   drug pairs of the combination experiment have; empty without a combination experiment.
#' @keywords internal
get_mae_combo_layouts <- function(mae) {
  checkmate::assert_class(mae, "MultiAssayExperiment")

  combo <- gDRutils::get_supported_experiments("combo")
  if (!combo %in% names(mae)) {
    return(character(0))
  }
  averaged <- gDRutils::convert_se_assay_to_dt(mae[[combo]], "Averaged")
  if (!NROW(averaged)) {
    return(character(0))
  }
  unique(gDRutils::get_combo_layout(averaged)$combo_layout)
}

#' Flags of the co-dilution and co-treatment sections of the analysis report
#'
#' The layouts are computed once for both flags. The sections draw their curves with
#' \code{gDRplots::plot_dose_response_combo_series()}, so with gDRplots older than 1.1.5 they are
#' left out, with a message.
#'
#' @param mae A MultiAssayExperiment object.
#'
#' @return Named list with the logical flags \code{has_codilution} and \code{has_cotreatment}.
#' @keywords internal
combo_layout_flags <- function(mae) {
  layouts <- get_mae_combo_layouts(mae)
  flags <- list(has_codilution = "codilution" %in% layouts, has_cotreatment = "cotreatment" %in% layouts)
  if (any(unlist(flags))) {
    # gDRplots is not a declared dependency (the report templates load it), so only its version is read
    plots_version <- tryCatch(utils::packageVersion("gDRplots"), error = function(e) NULL)
    plots_ok <- !is.null(plots_version) && plots_version >= "1.1.5"
    if (!plots_ok) {
      message("The co-dilution and co-treatment sections of the report need gDRplots >= 1.1.5 ",
              "and are left out.")
      flags[] <- FALSE
    }
  }
  flags
}

#' Get next version directory
#'
#' This function determines the next version directory name based on existing version directories.
#' The naming convention depends on whether the report is verbose.
#'
#' @param base_dir Character. The base directory where version directories are stored.
#' @param verbose_mode Logical, indicating if the run is for a verbose report.
#'
#' @return Character. The path to the next version directory (e.g., `v1` or `v1_verbose`).
#'
#' @examples
#' # Assuming "/path/to/dir" has subdirectories "v1", "v2"
#' # get_next_version_dir("/path/to/dir") # Returns "/path/to/dir/v3"
#'
#' @keywords report
#' @export
get_next_version_dir <- function(base_dir, verbose_mode = FALSE) {
  checkmate::assert_string(base_dir)
  checkmate::assert_flag(verbose_mode)

  suffix <- if (verbose_mode) "_verbose" else ""
  pattern <- paste0("^v[0-9]+", suffix, "$")

  version_dirs <- grep(pattern, list.dirs(base_dir, full.names = FALSE, recursive = FALSE), value = TRUE)

  if (length(version_dirs) == 0) {
    next_version_num <- 1
  } else {
    version_numbers <- as.numeric(sub("^v([0-9]+).*", "\\1", version_dirs))
    next_version_num <- max(c(0, version_numbers), na.rm = TRUE) + 1
  }

  file.path(base_dir, paste0("v", next_version_num, suffix))
}

#' Create symbolic link to current version
#'
#' This function creates a symbolic link (`current` or `current_verbose`)
#' that points to the latest version directory.
#'
#' @param base_dir Character. The base directory where the symbolic link should be created.
#' @param latest_version Character. The path to the latest version directory.
#' @param verbose_mode Logical, indicating if the run is for a verbose report.
#'
#' @return NULL
#'
#' @examples
#' # Assume "/path/to/dir/v3" is the latest version
#' \dontrun{
#' create_symlink_to_current("/path/to/dir", "/path/to/dir/v3")
#' }
#'
#' @keywords report
#' @export
create_symlink_to_current <- function(base_dir, latest_version, verbose_mode = FALSE) {
  checkmate::assert_directory_exists(base_dir)
  checkmate::assert_directory_exists(latest_version)
  checkmate::assert_flag(verbose_mode)

  suffix <- if (verbose_mode) "_verbose" else ""
  current_link <- file.path(base_dir, paste0("current", suffix))

  # A dangling link is not seen by file.exists(), which follows it, so ask for the link itself.
  # Sys.readlink() gives "" or NA (depending on the platform) for a path that is not a link.
  link_target <- Sys.readlink(current_link)
  if (file.exists(current_link) || (!is.na(link_target) && nzchar(link_target))) {
    file.remove(current_link)
  }
  # A relative link target resolves from the folder of the link, not from the working directory,
  # so a relative path would leave the link pointing nowhere.
  file.symlink(.absolute_path(latest_version), current_link)
}

# An absolute path, made from the working directory when relative, without resolving links:
# normalizePath() would also replace a symlinked parent (e.g. a web directory) with its target and
# change where the links of existing reports point.
#' @keywords internal
.absolute_path <- function(path) {
  path <- path.expand(path)
  if (!grepl("^(/|[A-Za-z]:)", path)) {
    path <- file.path(getwd(), sub("^\\./", "", path))
  }
  # tidy the spelling as normalizePath() did, but leave ".." alone: its parent may be a link
  path <- gsub("(?<=.)/{2,}", "/", path, perl = TRUE)
  path <- gsub("/(\\./)+", "/", path)
  path <- sub("/\\.$", "/", path)
  sub("(?<=[^/:])/$", "", path, perl = TRUE)
}

# The directory a link points to, as an absolute path; a relative target resolves from the folder
# of the link. A path that is not a link is returned as an absolute path.
#' @keywords internal
.link_target <- function(link) {
  # tidied first: a link spelled with a trailing slash is not read as a link
  link <- .absolute_path(link)
  target <- Sys.readlink(link)
  if (is.na(target) || !nzchar(target)) {
    return(link)
  }
  if (!grepl("^(/|[A-Za-z]:)", target)) {
    target <- file.path(dirname(link), target)
  }
  .absolute_path(target)
}

#' Format a Character Vector for RMarkdown Injection
#'
#' Converts a character vector into a single string formatted for injection into
#' an RMarkdown template via `whisker`. Each element is quoted and separated
#' by a comma and a newline to ensure the rendered R code does not exceed
#' the R console line limit (4096 characters).
#'
#' @param vec Character vector. The vector of strings (e.g., file paths) to format.
#' @param indent_spaces Integer. Number of spaces to indent subsequent lines. Default is 2.
#'
#' @return A single character string.
#'   - If `vec` is NULL, returns "NULL".
#'   - If `vec` contains data, returns a string like: `"path1",\n  "path2",\n  "path3"`
#'
#' @keywords report
#' @keywords internal
format_vector_for_rmd <- function(vec, indent_spaces = 2) {
  .r_string_literal(vec, sep = paste0(",\n", strrep(" ", indent_spaces)))
}

#' Quote values as R string literals
#'
#' Turns a character vector into R code that evaluates to the same strings, for a template to
#' paste into an R chunk. Quotes, backslashes and newlines are escaped by \code{encodeString()},
#' so a value cannot close its string and run as code or break the chunk.
#'
#' @param x character vector, or \code{NULL}
#' @param quote quote character; \code{"'"} gives literals that also survive the double whisker
#'   tag, which HTML-escapes double quotes
#' @param sep separator between the literals of a vector, to be wrapped in \code{c()}
#'
#' @return a single string: the comma-separated literals, or \code{"NULL"} for \code{NULL}
#' @keywords internal
.r_string_literal <- function(x, quote = "\"", sep = ", ") {
  if (is.null(x)) {
    "NULL"
  } else {
    paste(encodeString(as.character(x), quote = quote), collapse = sep)
  }
}

#' Template parameters that are pasted into R code
#'
#' Caller-supplied paths and names reach the templates as R literals, used with the triple whisker
#' tag (\code{wd <- \{\{\{output_dir_literal\}\}\}}). A path pasted between quotes
#' (\code{"\{\{output_dir\}\}"}) breaks on a backslash, and the double tag also HTML-escapes
#' characters such as \code{&}, which changes the path. The plain \code{output_dir},
#' \code{meta_data_path} and so on stay available for templates that show them as text.
#'
#' @param args list of the processed \code{run_report()} arguments
#' @param output_dir string with the versioned run directory
#'
#' @return named list of single strings holding R code
#' @keywords internal
literal_render_params <- function(args, output_dir) {
  checkmate::assert_list(args)
  checkmate::assert_string(output_dir)
  config_path <- args$configuration_file_path
  if (is.null(config_path)) {
    config_path <- ""
  }
  list(
    output_dir_literal = .r_string_literal(output_dir),
    meta_data_path_literal = .r_string_literal(args$meta_data_path),
    feat_data_path_literal = .r_string_literal(args$feat_data_path),
    # the Incucyte templates test for no configuration with nzchar()
    configuration_file_path_literal = .r_string_literal(config_path),
    # single quotes keep templates written as c({{feature_sets}}) working
    feature_sets = .r_string_literal(args$feature_sets, quote = "'"),
    metadata_columns = .r_string_literal(args$metadata_columns, quote = "'")
  )
}


#' Locate template files across a search path
#'
#' Resolves each file name against a list of template directories, taking the first directory
#' that carries it. This lets a deployment assemble its template set from several packages -
#' overriding individual files by listing its own directory first, and contributing steps the
#' other directories do not ship at all.
#'
#' @param file_names Character vector of file names to locate.
#' @param template_dirs Character vector of directories, searched in order.
#'
#' @return Character vector of the same length as `file_names`, holding the resolved path for
#'  each file or `NA_character_` when no directory carries it.
#' @keywords internal
find_template <- function(file_names, template_dirs) {
  checkmate::assert_character(file_names, any.missing = FALSE)
  checkmate::assert_character(template_dirs, min.len = 1, any.missing = FALSE)

  vapply(
    file_names,
    function(file_name) {
      candidates <- file.path(template_dirs, file_name)
      hits <- candidates[file.exists(candidates)]
      if (length(hits) == 0) {
        NA_character_
      } else {
        hits[[1]]
      }
    },
    character(1),
    USE.NAMES = FALSE
  )
}

#' Warn about likely misspelled render parameters
#'
#' Whisker drops a parameter that no template reads without a word. Most such entries of
#' \code{extra_render_params} are read by the hooks of a deployment, so only a name close to a
#' template parameter or to a selection of the report is reported, as the typo it most likely is:
#' one edit away for a name of four to six characters, two for a longer one, and never for a name
#' of three or fewer.
#'
#' @param extra_render_params Named list of deployment-specific render parameters.
#' @param template_paths Character vector of the templates of the run.
#'
#' @return \code{NULL}, invisibly.
#' @keywords internal
warn_misspelled_render_params <- function(extra_render_params, template_paths) {
  template_tags <- unlist(lapply(template_paths, function(path) {
    lines <- readLines(path, warn = FALSE)
    tags <- unlist(regmatches(lines, gregexpr("\\{\\{\\{?[#^/&]?\\s*[A-Za-z0-9_.]+\\s*\\}?\\}\\}", lines)))
    trimws(gsub("[{}#^/&]", "", tags))
  }))
  tags <- unique(c(template_tags, names(.ANALYSIS_CHOICES), .DATA_SELECTIONS))
  unread <- setdiff(names(extra_render_params), tags)
  if (length(unread) == 0) {
    return(invisible(NULL))
  }

  distance <- utils::adist(unread, tags)
  close <- apply(distance, 1, min) <= pmin(2, (nchar(unread) - 1) %/% 3)
  if (any(close)) {
    nearest <- tags[apply(distance[close, , drop = FALSE], 1, which.min)]
    warning(sprintf(
      "'extra_render_params' entries not read by any template of this run: %s.",
      toString(sprintf("'%s' (did you mean '%s'?)", unread[close], nearest))
    ), call. = FALSE)
  }
  invisible(NULL)
}
