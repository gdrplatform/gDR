# Changelog

## gDR 1.13.29 - 2026-12-28

- change the analysis report to take the experiments the report covers
  instead of a fixed single-agent experiment
- add an error that names each experiment of an MAE the report does not
  cover and the reason
- add a table of the experiment types and the steps for a registered
  type to the guide for agents

## gDR 1.13.28 - 2026-12-27

- change the custom fit skill script to read assays with
  [`gDRutils::convert_se_assay_to_dt()`](https://gdrplatform.github.io/gDRutils/reference/convert_se_assay_to_dt.html),
  not BumpyMatrix

## gDR 1.13.27 - 2026-12-23

- change the normalizations the analysis report offers to the ones the
  reported experiment types declare
- add an error that names a reported experiment type with a
  normalization the report templates do not draw

## gDR 1.13.26 - 2026-12-22

- fix the PRISM report stopping when it is given metadata columns but no
  feature data

## gDR 1.13.25 - 2026-12-21

- change
  [`run_report()`](https://gdrplatform.github.io/gDR/reference/run_report.md)
  and the processing report to take the types they cover from the
  `report` flag of the registry

## gDR 1.13.24 - 2026-12-21

- add tests that render steps 1 to 3 of the report templates for
  single-agent and combination data

## gDR 1.13.23 - 2026-12-20

- add validate_gdr_input() to the bench import of run_report() and
  import_data(), with validate_input to skip it

## gDR 1.13.22 - 2026-12-18

- fix
  [`import_data()`](https://gdrplatform.github.io/gDR/reference/import_data.md)
  dropping the units that a template or long table declares, so
  [`run_report()`](https://gdrplatform.github.io/gDR/reference/run_report.md)
  keeps them
- change the processing skill to describe the Unit columns of a .tsv
  template
- change DESCRIPTION to need gDRcore 1.13.32 and gDRimport 1.13.6

## gDR 1.13.21 - 2026-12-17

- fix the report to skip a drug pair only when its plot stops because of
  mixed units; every other error fails the render
- use the condition class gDRplots_mixed_units of that error to tell the
  case apart
- change the lowest gDRplots version of the report and of the skills to
  1.1.11, which raises that class

## gDR 1.13.20 - 2026-12-17

- fix the skills to name three experiment types, with co-dilution as a
  layout inside combination
- change the processing skill to take .tsv treatment templates and to
  need gDRcore 1.13.33

## gDR 1.13.19 - 2026-12-17

- make the report plots take the unit of each drug from the unit columns
  of the tables; needs gDRplots 1.1.10
- add the unit columns to the saved tables and a note on assumed units
  to the processing and analysis reports
- handle a co-dilution or co-treatment pair that cannot be drawn by
  leaving it out with a note in the report

## gDR 1.13.18 - 2026-12-16

- fix the untreated tag call, data types and time-course steps in the
  vignette, and the fit type in the analysis report

## gDR 1.13.16 - 2026-12-14

- add five agent skills under `inst/skills` with a guide for agents and
  a clean-environment check

## gDR 1.13.15 - 2026-12-14

- fix
  [`build_report_rmd()`](https://gdrplatform.github.io/gDR/reference/build_report_rmd.md)
  writing steps 1 and 2 without the data their templates read
- make
  [`build_report_rmd()`](https://gdrplatform.github.io/gDR/reference/build_report_rmd.md)
  import and process the data of steps 1 and 2 itself, as
  [`run_report()`](https://gdrplatform.github.io/gDR/reference/run_report.md)
  does

## gDR 1.13.14 - 2026-12-14

- avoid resolving a symlinked parent of output_dir in the run directory,
  the hook arguments and the current link

## gDR 1.13.13 - 2026-12-14

- remove the import of the deprecated gDRutils fit_curves(), which would
  stop gDR from loading once it is removed

## gDR 1.13.12 - 2026-12-12

- remove references to internal components from the documentation
- change the expansion of gDR in the PRISM import text of the report
  template to Generalized Drug Response

## gDR 1.13.11 - 2026-12-11

- change the metrics heatmaps and reference isobolograms of the analysis
  report to show only pairs with an isobologram

## gDR 1.13.10 - 2026-12-09

- fix report templates running caller paths and names as R code; pass
  them as quoted R literals
- handle markup characters in the selected names shown for a narrowed
  analysis step
- fix plate visualization file names for barcodes with a slash

## gDR 1.13.9 - 2026-12-09

- add the co-treatment sections to the analysis report

## gDR 1.13.8 - 2026-12-07

- add the drug pair layouts and the co-dilution sections to the analysis
  report

## gDR 1.13.7 - 2026-12-03

- fix
  [`run_report()`](https://gdrplatform.github.io/gDR/reference/run_report.md)
  importing an Incucyte draft run, which has no configuration file yet,
  with the EnVision reader
- fix
  [`run_report()`](https://gdrplatform.github.io/gDR/reference/run_report.md)
  with a relative `output_dir`, which the templates could not find

## gDR 1.13.6 - 2026-12-01

- remove the unused Dockerfile, which wrote a GitHub token into an image
  layer

## gDR 1.13.5 - 2026-11-27

- fix
  [`run_report()`](https://gdrplatform.github.io/gDR/reference/run_report.md)
  ignoring `dpi`; the templates now use it as the resolution of their
  figures
- fix
  [`run_report()`](https://gdrplatform.github.io/gDR/reference/run_report.md)
  ignoring an annotation file with another name than the import reads
- fix
  [`run_report()`](https://gdrplatform.github.io/gDR/reference/run_report.md)
  with an MAE and the publication step: it saved the MAE unread and
  dropped combo and GR sections

## gDR 1.13.4 - 2026-11-24

- fix
  [`create_symlink_to_current()`](https://gdrplatform.github.io/gDR/reference/create_symlink_to_current.md)
  linking nowhere for a relative path, and not replacing a dangling
  `current` link

## gDR 1.13.3 - 2026-11-24

- change
  [`import_data()`](https://gdrplatform.github.io/gDR/reference/import_data.md)
  to import and annotate every input type; `instrument` is detected
  unless given
- change
  [`run_report()`](https://gdrplatform.github.io/gDR/reference/run_report.md)
  to run the data of steps 1-2 itself, with `render_steps` picking the
  pages to render, or none
- change the processing step to process every data type, add PRISM
  curves, stop on duplicate files, skip Incucyte

## gDR 1.13.2 - 2026-11-24

- add the curves of a PRISM DRC table to the report (prism_drc_path) and
  compare them with the gDR fits

## gDR 1.13.1 - 2026-11-24

- synchronize Bioconductor and GitHub versioning

## gDR 1.11.30 - 2026-11-23

- fix the PRISM report leaving out the GR plots and tables when GR
  values are selected

## gDR 1.11.29 - 2026-11-18

- replace the cell line comparison of the chemical genomics report with
  resistant vs parental pairs

## gDR 1.11.28 - 2026-11-18

- fix the Incucyte growth-rate axis label, which named a raw rate even
  on runs where every plotted row was normalized
- fix data selections in the report failing with MultiAssayExperiment
  1.38 by loading MultiAssayExperiment with gDR

## gDR 1.11.27 - 2026-11-17

- add selections of metrics, synergy scores, isobologram levels,
  sections, normalization types and data to the report
- add `table_format` to write the assay tables of the report as CSV
  files, next to or instead of the workbooks
- prevent
  [`run_report()`](https://gdrplatform.github.io/gDR/reference/run_report.md)
  from removing the rendered steps when a data selection does not match
  the data

## gDR 1.11.26 - 2026-11-16

- fix the cell line comparison of the chemical genomics report for
  screens with several co-treatment concentrations

## gDR 1.11.25 - 2026-11-16

- add the templates shipped with gDR as the default `rmd_template_path`
  of
  [`run_report()`](https://gdrplatform.github.io/gDR/reference/run_report.md)
  and
  [`build_report_rmd()`](https://gdrplatform.github.io/gDR/reference/build_report_rmd.md)
- add a warning for an `extra_render_params` entry no template reads but
  close to a template parameter

## gDR 1.11.24 - 2026-11-05

- add
  [`build_report_rmd()`](https://gdrplatform.github.io/gDR/reference/build_report_rmd.md),
  which writes the `.Rmd` files of a report without rendering them

## gDR 1.11.23 - 2026-11-03

- fix the processing step of PRISM level 6 reports, which failed on
  input without durations

## gDR 1.11.22 - 2026-11-03

- add a `report` step to the provenance from
  `extra_render_params$report_inputs_file`, a list of the run’s inputs

## gDR 1.11.21 - 2026-11-02

- add a note to the processing report when it leaves out data types it
  does not process, such as co-dilution

## gDR 1.11.20 - 2026-11-02

- add the optional `treatment_time` config key to the Incucyte report,
  the hour the treatment marker is drawn at

## gDR 1.11.19 - 2026-10-30

- use
  [`runDrugResponseProcessingPipeline()`](https://gdrplatform.github.io/gDRcore/reference/runDrugResponseProcessingPipelineFxns.html)
  in the processing report and read its saved steps for the quality
  control
- fix the missing import step in the provenance of the processing
  report’s MAE
- bump the gDRcore requirement to 1.11.29, which exports
  [`read_intermediate_data()`](https://gdrplatform.github.io/gDRcore/reference/read_intermediate_data.html)

## gDR 1.11.18 - 2026-10-26

- correct the Incucyte report wording on `rate_0`, the control rate
  pooled over all plates

## gDR 1.11.17 - 2026-10-23

- fix the Incucyte error bars to use the SD of growth rates normalized
  to the control of the same plate

## gDR 1.11.16 - 2026-10-23

- add a period_labels key to the Incucyte analysis config to name the
  growth-rate periods in the plots
- fix Incucyte period labels hidden behind the curves in the time-course
  plots

## gDR 1.11.15 - 2026-10-23

- add a growth_metric key to the Incucyte analysis config to plot GR
  values instead of normalized growth rates

## gDR 1.11.14 - 2026-10-23

- prevent the removal of the rendered report when only the publication
  step fails, and point `current` to it

## gDR 1.11.13 - 2026-10-21

- add a “How These Numbers Were Produced” section to the processing
  reports, listing the recorded fits and steps

## gDR 1.11.12 - 2026-10-19

- fix the clipped legend on Incucyte analysis pages with many doses by
  showing one legend per page

## gDR 1.11.11 - 2026-10-08

- update authors data

## gDR 1.11.10 - 2026-10-03

- use qualified calls for the fitting-layer functions the Incucyte
  report templates rely on

## gDR 1.11.9 - 2026-09-30

- read the Incucyte analysis configuration supplied for the run, and
  fail if it cannot be staged
- fix the silent removal of a path argument that resolves to no file

## gDR 1.11.8 - 2026-09-24

- fix rendering of the rowData and colData tables in the processing
  report on Bioconductor 3.24

## gDR 1.11.7 - 2026-09-19

- fix detection of an existing report so that push-only runs can start

## gDR 1.11.6 - 2026-09-14

- drop gDRplots from Suggests, since it has no CRAN or Bioconductor
  release and blocks dependency resolution
- document the gDRplots run-time requirement of the bundled report
  templates in
  [`run_report()`](https://gdrplatform.github.io/gDR/reference/run_report.md)

## gDR 1.11.5 - 2026-09-11

- add the five Incucyte helpers the Incucyte report templates call, so
  those templates run outside a deployment

## gDR 1.11.4 - 2026-09-01

- add
  [`run_report()`](https://gdrplatform.github.io/gDR/reference/run_report.md),
  a deployment-agnostic driver for the report pipeline, together with
  its report templates

## gDR 1.11.3 - 2026-06-08

- add custom annotation support to `import_data`

## gDR 1.11.2 - 2026-05-26

- apply updated gDRstyle rules

## gDR 1.11.1 - 2026-04-29

- synchronize Bioconductor and GitHub versioning

## gDR 1.9.1 - 2025-10-30

- synchronize Bioconductor and GitHub versioning

## gDR 1.7.2 - 2025-06-11

- update installation instructions

## gDR 1.5.1 - 2024-11-05

- synchronize Bioconductor and GitHub versioning

## gDR 1.3.1 - 2024-05-27

- synchronize Bioconductor and GitHub versioning

## gDR 1.1.7 - 2024-05-15

- fix check notes

## gDR 1.1.6 - 2024-05-08

- fix typo

## gDR 1.1.5 - 2024-02-26

- improve pkgdown site
  - improved references
  - valid NEWS.md

## gDR 1.1.4 - 2024-02-12

- make documentation compatible with pkdgdown

## gDR 1.1.3 - 2024-01-22

- add new description fields

## gDR 1.1.2 - 2024-01-19

- update package vignette

## gDR 1.1.1 - 2023-11-22

- sync main with devel branch

## gDR 1.1.0 - 2023-10-24

- release Bioc 3.18

## gDR 1.0.0 - 2023-10-24

- prerelease Bioc 3.18

## gDR 0.99.9 - 2023-10-18

- adjust NEWS to Bioc format

## gDR 0.99.8 - 2023-08-17

- update README

## gDR 0.99.7 - 2023-08-17

- clean-up
- update documentation
- simplify Docker-based installation

## gDR 0.99.6 - 2023-05-22

- format the vignette with BiocStyle

## gDR 0.99.5 - 2023-05-11

- fix related with data.table

## gDR 0.99.4 - 2023-04-20

- switch to OSI license

## gDR 0.99.3 - 2023-04-13

- update documentation - Bioc-compatibility

## gDR 0.99.2 - 2023-04-07

- update maintainer

## gDR 0.99.1 - 2023-04-04

- update requirements - gDRcore

## gDR 0.99.0 - 2023-03-23

- switch to Bioc compatible versioning

## gDR 0.1.37 - 2023-03-23

- drop gDRcomponents dependency

## gDR 0.1.3.6 - 2023-03-13

- bugfix - assure proper path to shared_dir in the vignette

## gDR 0.1.3.5 - 2023-03-08

- add functions from gDRcomponents

## gDR 0.1.3.4 - 2023-02-28

- update vignette

## gDR 0.1.3.3 - 2023-01-18

- fixed NOTES

## gDR 0.1.3.2 - 2022-12-15

- update deps

## gDR 0.1.3.1 - 2022-10-05

- add BioCparallel and kableExtra as dep

## gDR 0.1.3.0 - 2022-06-02

- release 1.3.0

## gDR 0.0.0.12 - 2022-04-21

- update unit tests

## gDR 0.0.0.11 - 2022-04-21

- remove redundant function argument

## gDR 0.0.0.10 - 2022-04-20

- adjust for removal of large RDS files from gDRtestData

## gDR 0.0.0.9 - 2021-09-13

- update CODEOWNERS to use teams

## gDR 0.0.0.7 - 2021-09-13

- remove unnecessary exports

## gDR 0.0.0.6 - 2021-09-13

- update version and package dependencies

## gDR 0.0.0.5 - 2021-09-13

- update vignette

## gDR 0.0.0.4 - 2021-06-25

- update version and package dependencies

## gDR 0.0.0.3 - 2021-06-25

- update roxygen documentation

## gDR 0.0.0.2 - 2021-06-24

- add example data

## gDR 0.0.0.1 - 2021-02-03

- initial version
