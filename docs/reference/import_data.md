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
  annotation_dir = NULL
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

## Value

a `data.table`, carrying the import record of gDRimport in its
`gDR_import` attribute.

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
  [`gDRimport::load_long_table()`](https://gdrplatform.github.io/gDRimport/reference/load_long_table.html),
  then
  [`gDRcore::cleanup_metadata()`](https://gdrplatform.github.io/gDRcore/reference/cleanup_metadata.html).

- PRISM level 5 or 6:
  [`gDRimport::convert_LEVEL5_prism_to_gDR_input()`](https://gdrplatform.github.io/gDRimport/reference/convert_LEVEL5_prism_to_gDR_input.html)
  or `convert_LEVEL6_prism_to_gDR_input()`, then
  [`gDRcore::cleanup_metadata()`](https://gdrplatform.github.io/gDRcore/reference/cleanup_metadata.html).

Then, with `annotate = TRUE`, drugs and cell lines are annotated with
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
#> INFO [2026-12-16 01:25:08] Manifest loaded successfully
#> INFO [2026-12-16 01:25:08] Reading Template_7daytreated.xlsx with load_templates_xlsx
#> INFO [2026-12-16 01:25:08] Reading Template_Untreated.xlsx with load_templates_xlsx
#> INFO [2026-12-16 01:25:09] Loading Template_7daytreated.xlsx
#> INFO [2026-12-16 01:25:09] Loading Template_Untreated.xlsx
#> INFO [2026-12-16 01:25:09] Templates loaded successfully!
#> INFO [2026-12-16 01:25:09] Reading file /home/runner/work/_temp/Library/gDRimport/extdata/data1/RawData_day0.xlsx, sheet Readout_0077vs0068_day7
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
#> INFO [2026-12-16 01:25:09] Plate 201904190a read; 384 wells
#> INFO [2026-12-16 01:25:09] Plate 201904190b read; 384 wells
#> INFO [2026-12-16 01:25:09] Plate 201904190c read; 384 wells
#> INFO [2026-12-16 01:25:09] Plate 201904190d read; 384 wells
#> INFO [2026-12-16 01:25:09] Plate 201904190e read; 384 wells
#> INFO [2026-12-16 01:25:09] Plate 201904190f read; 384 wells
#> INFO [2026-12-16 01:25:09] File done
#> INFO [2026-12-16 01:25:09] Reading file /home/runner/work/_temp/Library/gDRimport/extdata/data1/RawData_day7.xlsx, sheet Readout_0077vs0068_day7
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
#> INFO [2026-12-16 01:25:09] Plate 201904197a read; 384 wells
#> INFO [2026-12-16 01:25:09] Plate 201904197b read; 384 wells
#> INFO [2026-12-16 01:25:09] Plate 201904197c read; 384 wells
#> INFO [2026-12-16 01:25:09] Plate 201904197d read; 384 wells
#> INFO [2026-12-16 01:25:09] Plate 201904197e read; 384 wells
#> INFO [2026-12-16 01:25:09] Plate 201904197f read; 384 wells
#> INFO [2026-12-16 01:25:09] File done
#> INFO [2026-12-16 01:25:09] Merging data
#> INFO [2026-12-16 01:25:09] Merging the metadata (manifest and treatment files)
#> WARN [2026-12-16 01:25:09] 4608 well loaded, 768 wells discarded for lack of annotation,
#>     3840 data point selected
#> INFO [2026-12-16 01:25:09] No annotation package: cell line identifiers are used as names, the other annotations are filled in
#> INFO [2026-12-16 01:25:09] No annotation package: drug identifiers are used as names, the other annotations are filled in
```
