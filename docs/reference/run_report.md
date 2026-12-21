# Run a gDR report pipeline

Infrastructure-agnostic driver for the gDR reporting pipeline. It stages
all input files into a self-contained, versioned output directory,
validates them, and renders the requested RMarkdown steps through
`whisker` and `rmarkdown`. The function can process different types of
input data, including QCS ID, PRISM data, and a MultiAssayExperiment
(MAE) object or a path to a `.qs2` file containing an MAE object.

## Usage

``` r
run_report(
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
  feature_sets = c("CRISPRGeneEffect", "OmicsExpressionProteinCodingGenesTPMLogp1",
    "OmicsSomaticMutationsMatrixHotspot", "OmicsSomaticMutationsMatrixDamaging",
    "OmicsCNGene"),
  metadata_columns = c("OncotreeLineage", "PatientRace"),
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
)
```

## Arguments

- qcs_id:

  Character vector. One or more QCS IDs. Provide these if you want to
  process data using QCS IDs.

- long_table:

  Character. Path to a single CSV/TSV file with a tidy 'long table' of
  drug-response data (the same shape as the `data_imported` object).
  Provide this to import tabular data directly, without going through a
  screening system. The file must contain the `Gnumber`, `clid`,
  `Duration`, `Concentration`, and `ReadoutValue` columns (plus optional
  `Gnumber_2`/`Concentration_2` for combinations). See
  [`load_long_table`](https://gdrplatform.github.io/gDRimport/reference/load_long_table.html).

- manifest:

  Character. Path to the manifest file(s). Can be a single path, a
  comma-separated string of paths, or a regular expression pattern to
  match files in a directory (e.g., "/path/to/manifests/\*.xlsx").
  Required if not using `qcs_id` or `prism_data_path`.

- treatment:

  Character. Path to the treatment file(s). Can be a single path, a
  comma-separated string of paths, or a regular expression pattern.
  Required if not using `qcs_id` or `prism_data_path`.

- raw_data:

  Character. Path to the raw data file(s). Can be a single path, a
  comma-separated string of paths, or a regular expression pattern.
  Required if not using `qcs_id` or `prism_data_path`.

- prism_data_path:

  Character. Path to the PRISM data file. Provide this if you want to
  process PRISM data.

- prism_drc_path:

  Character or NULL. Path to the PRISM DRC table (the curves PRISM
  fitted, e.g. `<screen>_DRC_TABLE.csv`) of the data in
  `prism_data_path`. The curves are added to the `Metrics` assay as
  `fit_source = "PRISM"`
  ([`gDRcore::add_PRISM_metrics()`](https://gdrplatform.github.io/gDRcore/reference/add_PRISM_metrics.html)),
  and the analysis step compares them with the gDR fits. The cell lines
  are mapped with `meta_data_path`.

- cell_line_data_path:

  Character. Path to the cell line data file. Required if using
  `prism_data_path` and processing PRISM level 6 data.

- treatment_data_path:

  Character. Path to the treatment data file. Required if using
  `prism_data_path` and processing PRISM level 6 data.

- drug_annotation_path:

  Character. Path to the drug annotation CSV file. This param can be
  used for using custom annotations for drugs. Annotation file for drugs
  should contain `Gnumber`, `DrugName`, and `drug_moa` columns.

- cell_line_annotation_path:

  Character. Path to the cell line annotation CSV file. This param can
  be used for using custom annotations for cell lines. Annotation file
  for cell line should contain `clid`, `CellLineName`, `Tissue`,
  `ReferenceDivisionTime`, `subtype`, and `parental_identifier` columns.

- meta_data_path:

  Character. Path to metadata file describing all cancer models/cell
  lines which are referenced by a dataset contained within the DepMap
  portal. It is usually a file named `Model.csv`. Required if using
  `prism_data_path`

- feat_data_path:

  Character. Path to the directory containing of the molecular feature
  set files to load from DepMap.

- feature_sets:

  Character. Vector containing the names of the molecular feature sets
  to load from DepMap. These names should also correspond to the file
  names containing the feature data in `feat_data_path` (without the
  extension, which is assumed to be `csv`) Required if using
  `special_sections` equal `"PRISM"`

- metadata_columns:

  Character. Metadata names from file pointed by `meta_data_path`
  Required if using `special_sections` equal `"PRISM"`

- output_dir:

  Character. Directory to store reports and output data. This is a
  required parameter. A relative path is made absolute from
  [`getwd()`](https://rdrr.io/r/base/getwd.html), which is the physical
  working directory.

- viz_format:

  Character. Format for visualizations, `"svg"` (the default) or
  `"png"`.

- rmd_template_path:

  Character vector. One or more directories holding the RMarkdown
  templates. Directories are searched in order and the first match wins,
  so a deployment can both override individual templates and supply
  steps that the other directories do not carry (for instance a
  publication step living outside the open-source template set). Default
  is the templates shipped with gDR.

- steps:

  Integer vector. Steps to run in the pipeline: 1: data import, 2:
  processing and QC, 3: analysis, 4: publish results. Default is `1:3`.
  Note: If `mae` is provided, steps 1 and 2 are automatically skipped.

- mae:

  MultiAssayExperiment or Character. A MultiAssayExperiment object or a
  path to a `.qs2` file containing a MultiAssayExperiment object.

- special_sections:

  String or NULL. Provide this if you want to process data, type PRISM
  or chemical genomics, starting from `mae` to see a section specific to
  them. One of: "PRISM", "chemical_genomics".

- verbose_mode:

  Logical. Whether to generate a detailed report, including detailed
  visualizations by cell line name and drug name. This also affects the
  output directory naming.

- with_decoding:

  logical whether the feature OmicsArmLevelCNA,
  OmicsSomaticMutationsMatrixHotspot and
  OmicsSomaticMutationsMatrixDamaging should be encoded into a 0-1
  scheme

- dpi:

  number, the resolution of the figures in the report pages; the files
  in `plots/` are saved at 300 dpi

- embed:

  Logical. Whether to generate a self-contained HTML report.

- configuration_file_path:

  Character. Path to the configuration file. Currently, required only
  for Incucyte data

- remove_on_failure:

  Logical. Whether to remove the output directory if the pipeline fails.
  Default is `TRUE`. If set to `FALSE`, incomplete output will be kept
  for debugging. A failure in the publication step alone
  (`4-publish_results.Rmd`) never removes the directory when earlier
  steps were rendered in the same run: the report is complete, so it is
  kept and `current` points to it, and publishing can be retried with
  `steps = 4, resume = TRUE`.

- resume:

  Logical. Whether to resume execution in the existing 'current' output
  directory instead of creating a new version. Default is `FALSE`.

- extra_render_params:

  Named list. Additional parameters injected into every RMarkdown
  template alongside the ones derived from the arguments above. Use it
  to pass values that are specific to a given deployment (e.g. dataset
  registry metadata) without adding them to the signature of this
  function. Values are also persisted in `args.qs2`. Names colliding
  with parameters computed by this function are dropped with a warning.
  One entry is read by the templates themselves: `report_inputs_file`,
  the path to a qs2 file with a named list of plain data describing the
  inputs of the run, which the processing step records as the `"report"`
  step in the provenance of every experiment. Others select what the
  analysis step draws. Leave one out to keep all its choices; there is
  no `"all"` value:

  - `sa_metrics`: single-agent metrics of the heatmaps and boxplots,
    from `"xc50"`, `"x_max"`, `"x_mean"`, `"x_AOC"`, `"x_AOC_range"`;

  - `combo_score_metrics`: combination scores of the heatmaps and
    boxplots, from `"hsa_score"`, `"bliss_score"`;

  - `iso_levels`: effect levels of the isobolograms, from -1 to 0.8,
    default `"0.5"`; a level the data does not have draws no isoline and
    is warned about;

  - `norm_types`: normalization types, `"RV"` alone leaves out the GR
    sections;

  - `plots_to_generate`: sections of the report, from
    `"sa_drc_by_drug"`, `"sa_drc_by_cl"`, `"sa_heatmap"`,
    `"sa_boxplot_cl"`, `"sa_boxplot_drug"`, `"sa_boxplot_tissue"`,
    `"combo_drc"`, `"combo_metrics_panel"`, `"combo_isoref"`,
    `"combo_layouts"`, `"combo_codilution"` (drawn only when the data
    have co-dilution pairs), `"combo_cotreatment"` (drawn only when the
    data have co-treatment pairs), `"combo_heatmap"`,
    `"combo_boxplot_cl"`, `"combo_boxplot_drug"`,
    `"combo_boxplot_tissue"`;

  - `table_format`: formats of the assay tables, `"xlsx"` (a workbook
    per experiment type, the default) and `"csv"` (a file per experiment
    type and assay); `c("xlsx", "csv")` writes both, `"csv"` alone
    writes no assay workbook. The data of the heatmaps is always a
    workbook, with a CSV of its `matrix` sheet for `"csv"`.

  Others restrict the data the analysis step draws, by name:
  `drugs_of_interest`, `cell_lines_of_interest`, `codrugs_of_interest`,
  `tissues_of_interest`, `moa_of_interest`, and
  `drug_pairs_of_interest`, a list of pairs `c(drug, co-drug)`. A
  combination is kept when either of its drugs is selected, and a pair
  matches in either order. The subset is written to
  `gDR_data/gDR_mae_selection.qs2`, the sections that need data it no
  longer has are left out, and the analysis step lists the selections at
  its top. A run that publishes its results (step 4) takes no selection.
  Default is an empty list.

- render_steps:

  Integer vector, the steps whose report is rendered; a subset of
  `steps`, all of them by default. Steps 1 and 2 write their data
  (`gDR_data/gDR_input.qs2`, `gDR_data/gDR_mae.qs2`) whether or not they
  render: `run_report()` runs
  [`import_data()`](https://gdrplatform.github.io/gDR/reference/import_data.md)
  and
  [`gDRcore::runDrugResponseProcessingPipeline()`](https://gdrplatform.github.io/gDRcore/reference/runDrugResponseProcessingPipelineFxns.html)
  itself, and the templates only read what it wrote, so the files are
  the same for any `render_steps`. Steps 3 and 4 are reports and must be
  rendered. `integer(0)` with `steps = 1:2` processes the data without a
  report.

- validate_input:

  Logical. Whether step 1 checks bench input with
  [`gDRimport::validate_gdr_input()`](https://gdrplatform.github.io/gDRimport/reference/validate_gdr_input.html)
  before importing it: a FAIL stops the run, WARN and INFO findings are
  reported as messages. Default `TRUE`.

- on_resolve_inputs:

  Function or NULL. Hook called before the data type is determined, used
  to resolve input paths from an external source. It receives `args`
  (the list of input arguments) and `extra_render_params`, and must
  return a list with exactly these two elements, which then replace the
  originals. Only the fields describing the inputs themselves (e.g.
  `manifest`, `treatment`, `raw_data`) may be rewritten; rewriting any
  of the run-control arguments (`output_dir`, `rmd_template_path`,
  `steps`, `verbose_mode`, `resume`, `remove_on_failure`) raises an
  error. This is a hard boundary rather than a convenience check:
  rewriting `steps` would change what the run actually renders and could
  append the publication step behind the back of the caller that decided
  which steps to run. Default is `NULL` (no resolution).

- on_start:

  Function or NULL. Hook called once the output directory exists but
  before any rendering starts, e.g. to notify the user that the run
  began. It receives `output_dir`. The run directory is passed as an
  absolute path; symbolic links in it are not resolved. Errors raised by
  this hook abort the run. Default is `NULL`.

- on_before_render:

  Function or NULL. Hook called after the data type is determined and
  before any file is staged, e.g. to verify connectivity to external
  services. It receives `data_type`. Errors raised by this hook abort
  the run. Default is `NULL`.

- on_success:

  Function or NULL. Hook called after all steps rendered successfully,
  e.g. to publish the results or notify the user. It receives
  `output_dir`, as `on_start` does. Errors raised by this hook are
  caught and reported as a warning, so that a failing notification
  cannot discard an otherwise successful run. Default is `NULL`.

- on_failure:

  Function or NULL. Hook called when the run fails, before the output
  directory is cleaned up, e.g. to notify the user. It receives
  `output_dir`, as `on_start` does, and `error_message`. Errors raised
  by this hook are caught and reported as a message. Default is `NULL`.

## Value

None. The function generates reports and saves them to the specified
output directory.

## Details

Every integration with external infrastructure (dataset registries,
notification systems, authentication, service health checks) is
delegated to optional hooks, so that the driver itself only depends on
`checkmate`, `qs2`, `whisker`, `rmarkdown` and the open-source gDR
packages. See `run_gDR_with_report()` for a wrapper that supplies these
hooks for a specific deployment.

The report templates shipped in `inst/report_templates` additionally
attach `gDRplots` when they are rendered. That package is deliberately
absent from `Suggests`: it is not released on CRAN or Bioconductor yet,
and an unresolvable soft dependency breaks dependency resolution for
everything that installs this package. Install it from
<https://github.com/gdrplatform/gDRplots> before rendering the bundled
templates, or point `rmd_template_path` at templates that do not need
it. The bundled templates of the processing and analysis steps need
gDRplots 1.1.11 or later: its plot functions read the unit of each drug
from the unit columns of the tables and have the argument
`experiment_type`, so that the plots label the concentration axes with
the unit stored with the data and the response axes with the label of
the normalization of the experiment type, and they raise the error of a
drug pair with two units with the class `gDRplots_mixed_units`, which
the analysis report catches to leave that pair out, while any other
error stops the report. The templates check the installed version and
stop with a message that names the version they need and the installed
one when gDRplots is not installed or older.

The tables of the analysis step, written as xlsx or csv files, carry the
unit of each drug next to the concentrations: `Concentration_unit` and
`Concentration_unit_source` for the first drug and
`Concentration_2_unit` and `Concentration_2_unit_source` for the second
drug of a combination. A drug without a stored unit is read in
micromolar and marked `assumed`, and the reports say so.

**By default, if the pipeline fails at any point, it will automatically
clean up by removing the output directory it created for the run. This
can be disabled for debugging.**

## Examples

``` r
if (FALSE) { # \dontrun{
templates <- "path/to/report_templates"

# Standard run from bench files (Runs steps 1-3)
run_report(
  manifest = "path/to/manifest.xlsx",
  treatment = "path/to/treatments.xlsx",
  raw_data = "path/to/plate1.xlsx,path/to/plate2.xlsx",
  output_dir = "~/test_report",
  rmd_template_path = templates
)

# Run from a pre-existing MAE object
run_report(
  mae = "path/to/mae.qs2",
  output_dir = "~/test_report_mae",
  rmd_template_path = templates
)

# Run with a hook notified before rendering starts
run_report(
  manifest = "path/to/manifest.xlsx",
  treatment = "path/to/treatments.xlsx",
  raw_data = "path/to/plate1.xlsx",
  output_dir = "~/test_report_hooked",
  rmd_template_path = templates,
  on_before_render = function(data_type) message("About to render ", data_type)
)

# Assemble the template set from two directories: the first one wins, so it can both
# override individual steps and contribute steps the shared set does not carry.
run_report(
  mae = "path/to/mae.qs2",
  output_dir = "~/test_report_layered",
  rmd_template_path = c("path/to/deployment_templates", templates),
  steps = 3
)
} # }
```
