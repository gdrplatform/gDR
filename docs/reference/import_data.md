# Import raw data

The one import of the gDR report and of every other caller: it reads any
of the supported inputs, cleans the metadata, and annotates drugs and
cell lines, returning the raw data that
[`gDRcore::runDrugResponseProcessingPipeline()`](https://gdrplatform.github.io/gDRcore/reference/runDrugResponseProcessingPipelineFxns.html)
processes.
[`run_report()`](https://gdrplatform.github.io/gDR/reference/run_report.md)
calls it for step 1, so a caller who imports with it gets the same table
as the report.

## Usage

``` r
import_data(
  manifest_file = NULL,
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
  validate_input = TRUE
)
```

## Arguments

- manifest_file:

  character, file path(s) to manifest(s)

- template_file:

  character, with datapaths and names of results file(s) or character
  with file path of templates file(s)

- results_file:

  character, with datapaths and names of results file(s) or character
  with file path of results file(s)

- instrument:

  string with type of instrument used. `NULL` (default) detects it from
  the first results file with
  [`gDRimport::detect_file_format()`](https://gdrplatform.github.io/gDRimport/reference/detect_file_format.html).

- cell_line_annotation:

  optional cell line annotation, a `data.table` or the path of a CSV. If
  `NULL` (default), bench data is annotated from the annotation package
  set in the option `gDRcore.annotation_package` (for example
  gDRtestData) or, without it, from the default annotation package if
  one is installed (see
  [`gDRcore::get_cell_line_annotation()`](https://gdrplatform.github.io/gDRcore/reference/get_cell_line_annotation.html)),
  and the annotation pass uses the annotation already in the data.

- drug_annotation:

  optional drug annotation, as `cell_line_annotation`.

- long_table:

  character, file path(s) of a long table (`load_long_table()`).

- prism_data_path, meta_data_path:

  character, the PRISM data and metadata files.

- cell_line_data_path, treatment_data_path:

  character, the PRISM level 6 cell line and treatment files.

- annotate:

  logical, whether to run the annotation pass. Default `TRUE`.

- annotation_dir:

  optional directory in which to write the annotation used, as
  `drug_annotation.csv` and `cell_line_annotation.csv`.

- validate_input:

  logical, whether to check bench input with
  [`gDRimport::validate_gdr_input()`](https://gdrplatform.github.io/gDRimport/reference/validate_gdr_input.html)
  before loading it. Default `TRUE`.

## Value

a `data.table`, carrying the import record of gDRimport in its
`gDR_import` attribute, with the element `units` when the input declares
a unit.

## Details

The input type is decided as in
[`run_report()`](https://gdrplatform.github.io/gDR/reference/run_report.md):
a long table if `long_table` is given, PRISM level 6 if
`prism_data_path`, `cell_line_data_path` and `treatment_data_path` are,
PRISM level 5 if only `prism_data_path` is, and otherwise bench data
from the manifest, templates and raw files.

- bench:
  [`gDRimport::load_data()`](https://gdrplatform.github.io/gDRimport/reference/load_data.html)
  and
  [`gDRcore::merge_data()`](https://gdrplatform.github.io/gDRcore/reference/merge_data.html),
  which annotates from `cell_line_annotation` and `drug_annotation` when
  given.

- long table:
  [`gDRimport::load_long_table()`](https://gdrplatform.github.io/gDRimport/reference/load_long_table.html)
  and
  [`gDRimport::resolve_concentration_units()`](https://gdrplatform.github.io/gDRimport/reference/resolve_concentration_units.html),
  then
  [`gDRcore::cleanup_metadata()`](https://gdrplatform.github.io/gDRcore/reference/cleanup_metadata.html).

- PRISM level 5 or 6:
  [`gDRimport::convert_LEVEL5_prism_to_gDR_input()`](https://gdrplatform.github.io/gDRimport/reference/convert_LEVEL5_prism_to_gDR_input.html)
  or `convert_LEVEL6_prism_to_gDR_input()`, then
  [`gDRcore::cleanup_metadata()`](https://gdrplatform.github.io/gDRcore/reference/cleanup_metadata.html).

Bench input given as file paths is first checked with
[`gDRimport::validate_gdr_input()`](https://gdrplatform.github.io/gDRimport/reference/validate_gdr_input.html):
a FAIL stops the import with the findings, WARN and INFO findings are
reported as messages.

The concentration unit that the input declares is carried into the
import record with
[`gDRcore::set_import_units()`](https://gdrplatform.github.io/gDRcore/reference/import_units.html):
the columns `Unit` and `Unit_2` of the templates (or of the long table)
or the column `Unit` of the manifest give the unit of each drug, and
[`gDRcore::runDrugResponseProcessingPipeline()`](https://gdrplatform.github.io/gDRcore/reference/runDrugResponseProcessingPipelineFxns.html)
stores it in each experiment. A table whose input declares no unit
carries no unit record, and
[`gDRutils::get_drug_units()`](https://gdrplatform.github.io/gDRutils/reference/drug_units.html)
reads its concentrations as uM, assumed, with a warning. PRISM data
carries no unit record. Then, with `annotate = TRUE`, drugs and cell
lines are annotated with
[`gDRcore::annotate_dt_with_drug()`](https://gdrplatform.github.io/gDRcore/reference/annotate_dt_with_drug.html)
and `annotate_dt_with_cell_line()`, from the annotation given or,
without it, from the annotation the data already carries.

## Examples

``` r
td <- get_test_data()
i_df <- import_data(manifest_path(td), template_path(td), result_path(td))
#> New names:
#> • `` -> `...2`
#> • `` -> `...3`
#> • `` -> `...4`
#> • `` -> `...5`
#> • `` -> `...6`
#> • `` -> `...7`
#> • `` -> `...8`
#> • `` -> `...9`
#> • `` -> `...10`
#> • `` -> `...11`
#> • `` -> `...12`
#> • `` -> `...13`
#> • `` -> `...14`
#> • `` -> `...15`
#> • `` -> `...16`
#> • `` -> `...17`
#> • `` -> `...18`
#> • `` -> `...19`
#> • `` -> `...20`
#> • `` -> `...21`
#> • `` -> `...22`
#> • `` -> `...23`
#> • `` -> `...24`
#> • `` -> `...25`
#> Input validation:
#> INFO combo_degenerate: Template(s) hold the second drug at a single dose, so the combination has no Drug 2 gradient: Template_7daytreated.xlsx
#> INFO import_corrections: load_data() changed the case of 320 untreated tag(s).
#> INFO plate_outliers: Not checked: no group of 4 or more plates with the same Duration and cell line.
#> INFO [2026-12-29 11:28:45] Manifest loaded successfully
#> INFO [2026-12-29 11:28:45] Reading Template_7daytreated.xlsx with load_templates_xlsx
#> INFO [2026-12-29 11:28:45] Reading Template_Untreated.xlsx with load_templates_xlsx
#> INFO [2026-12-29 11:28:46] Loading Template_7daytreated.xlsx
#> INFO [2026-12-29 11:28:46] Loading Template_Untreated.xlsx
#> INFO [2026-12-29 11:28:46] Templates loaded successfully!
#> INFO [2026-12-29 11:28:46] Reading file /home/runner/work/_temp/Library/gDRimport/extdata/data1/RawData_day0.xlsx, sheet Readout_0077vs0068_day7
#> New names:
#> • `` -> `...1`
#> • `` -> `...2`
#> • `` -> `...3`
#> • `` -> `...4`
#> • `` -> `...5`
#> • `` -> `...6`
#> • `` -> `...7`
#> • `` -> `...8`
#> • `` -> `...9`
#> • `` -> `...10`
#> • `` -> `...11`
#> • `` -> `...12`
#> • `` -> `...13`
#> • `` -> `...14`
#> • `` -> `...15`
#> • `` -> `...16`
#> • `` -> `...17`
#> • `` -> `...18`
#> • `` -> `...19`
#> • `` -> `...20`
#> • `` -> `...21`
#> • `` -> `...22`
#> • `` -> `...23`
#> • `` -> `...24`
#> • `` -> `...25`
#> INFO [2026-12-29 11:28:46] Plate 201904190a read; 384 wells
#> INFO [2026-12-29 11:28:46] Plate 201904190b read; 384 wells
#> INFO [2026-12-29 11:28:46] Plate 201904190c read; 384 wells
#> INFO [2026-12-29 11:28:46] Plate 201904190d read; 384 wells
#> INFO [2026-12-29 11:28:46] Plate 201904190e read; 384 wells
#> INFO [2026-12-29 11:28:46] Plate 201904190f read; 384 wells
#> INFO [2026-12-29 11:28:46] File done
#> INFO [2026-12-29 11:28:46] Reading file /home/runner/work/_temp/Library/gDRimport/extdata/data1/RawData_day7.xlsx, sheet Readout_0077vs0068_day7
#> New names:
#> • `` -> `...1`
#> • `` -> `...2`
#> • `` -> `...3`
#> • `` -> `...4`
#> • `` -> `...5`
#> • `` -> `...6`
#> • `` -> `...7`
#> • `` -> `...8`
#> • `` -> `...9`
#> • `` -> `...10`
#> • `` -> `...11`
#> • `` -> `...12`
#> • `` -> `...13`
#> • `` -> `...14`
#> • `` -> `...15`
#> • `` -> `...16`
#> • `` -> `...17`
#> • `` -> `...18`
#> • `` -> `...19`
#> • `` -> `...20`
#> • `` -> `...21`
#> • `` -> `...22`
#> • `` -> `...23`
#> • `` -> `...24`
#> • `` -> `...25`
#> INFO [2026-12-29 11:28:46] Plate 201904197a read; 384 wells
#> INFO [2026-12-29 11:28:46] Plate 201904197b read; 384 wells
#> INFO [2026-12-29 11:28:46] Plate 201904197c read; 384 wells
#> INFO [2026-12-29 11:28:46] Plate 201904197d read; 384 wells
#> INFO [2026-12-29 11:28:46] Plate 201904197e read; 384 wells
#> INFO [2026-12-29 11:28:46] Plate 201904197f read; 384 wells
#> INFO [2026-12-29 11:28:46] File done
#> INFO [2026-12-29 11:28:46] Concentration units resolved for 3 drug(s)
#> INFO [2026-12-29 11:28:46] Merging data
#> INFO [2026-12-29 11:28:46] Merging the metadata (manifest and treatment files)
#> WARN [2026-12-29 11:28:46] 4608 well loaded, 768 wells discarded for lack of annotation,
#>     3840 data point selected
#> INFO [2026-12-29 11:28:46] No annotation package: cell line names are the identifiers and the other annotations are filled in, unless the input data give them
#> INFO [2026-12-29 11:28:46] No annotation package: drug names are the identifiers and the other annotations are filled in, unless the input data give them
```
