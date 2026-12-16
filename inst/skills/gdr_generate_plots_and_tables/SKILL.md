---
name: gdr_generate_plots_and_tables
title: "gDR Generate Plots and Tables"
description: >-
  Renders gDR's own analysis report on a processed drug-response dataset and
  saves its plots and tables as files. Takes a gDR MultiAssayExperiment saved
  as .qs2 and produces dose-response curves, fitted-metric heatmaps, metric
  boxplots, synergy panels and isobolograms, with every plot written as a file
  and the underlying data written as workbooks and CSV files. Use when a
  processed MultiAssayExperiment exists, including one produced by
  gdr_process_input_data or gdr_data_manipulation, and the user wants its plots
  and tables. Merging or filtering is gdr_data_manipulation; building a dataset
  from raw plates is gdr_process_input_data; fitting with a different model is
  gdr_custom_fit.
---

# gDR Generate Plots and Tables

## Overview

Renders **gDR's own analysis report** on a gDR-processed
`MultiAssayExperiment`: up to sixteen visualization sections across
single-agent and combination data, every plot also written to disk, and the
assay tables as workbooks and CSVs.

The report belongs to gDR and not to this skill. `gDR::build_report_rmd()`
writes the parameterized analysis `.Rmd` from the templates that gDR ships, and
the bundled script fills in the selections and renders it. A change to the
report in gDR therefore applies to this skill after the package is updated, and
the output has the layout of the gDR reports.

The MAE is read and not modified. This skill does not fetch, process, merge or
filter it. It visualizes the MAE as given, or the subset that the user selects.

This report covers `single-agent` and `combination` experiments. It does not
draw a `time-course` experiment. That is `gdr_timecourse_analysis`, which renders
gDR's own templates and keeps its growth rates in `tables/` and not in the MAE.
The report requires a single-agent experiment.

It draws the pipeline's `Metrics` assay. An assay written by `gdr_custom_fit`
under its own name is not part of the report; draw it with gDRplots directly,
as below.

### One or two figures, not a report

A request for a specific figure (one heatmap, the curves for a drug) is not
a request for a report. Do not render a report for it: call the gDRplots
function, save the figure to a file and give the path.

**Use gDRplots. Do not write plotting code with ggplot2.** The gDRplots
functions apply the conventions of a gDR figure: infinite values (`Inf` and `-Inf`) capped at the
tested range, iso levels, and RV kept distinct from GR. Custom plotting code
omits them without a warning, and the figure then disagrees with the gDR
report.

gDRplots is the reference, not this skill: `sort(getNamespaceExports("gDRplots"))` lists
what there is, `args()` and `?` give the current signature, and the `prep_dt_*`
helpers shape the data first.

## Prerequisites

- **Packages.** Read `environment.yml` next to this file before running
  anything. Install each package that is missing or older than the version
  listed there, with `BiocManager::install()`, from Bioconductor (the release
  named under `sources:` or the development version) or from the GitHub
  organization named there.
- **A gDR-processed MAE**, reachable as a `.qs2` file when the report runs.
  The origin of the file is outside the scope of this skill.

## When to use

- There is a processed MAE and the user wants its plots and tables as files.
- The user mentions: dose-response curves, IC50 or xc50 heatmap, metric
  boxplots, synergy, HSA or Bliss scores, isobolograms, gDR report.

When there is no MAE to plot yet, use `gdr_process_input_data` to build one
from raw plate files, or `gdr_data_manipulation` to merge, filter or rename
one first.

## Required parameters

| Parameter | Type | Description |
|---|---|---|
| `mae_file` | string | Path to a gDR-processed MAE saved as `.qs2` |
| `project_name` | string | Label for the output folder `gDR_analysis_<project_name>`. Non-empty, no whitespace or path separators |

## Optional parameters

The parameters `drugs_of_interest` to `plots_to_generate`, and `table_format`,
are report selections. They use the names of `?gDR::run_report`, which lists
their values under `extra_render_params`, and gDR stops on a value that it does
not know. An unset selection keeps everything; there is no `"all"` value.

| Parameter | Default | Description |
|---|---|---|
| `output_dir` | `"."` | Where the output folder `gDR_analysis_<project_name>` is created |
| `drugs_of_interest` | all | Restrict to named drugs. A combination is kept when either of its drugs is named |
| `cell_lines_of_interest` | all | Restrict to named cell lines |
| `codrugs_of_interest` | all | Restrict combination co-drugs |
| `drug_pairs_of_interest` | none | Exact pairs, `list(c(drug, co_drug))`; a pair matches in either order |
| `tissues_of_interest` | all | Restrict to cell lines of these tissues |
| `moa_of_interest` | all | Restrict to drugs with these mechanisms of action |
| `norm_types` | every one the data has | `"RV"` leaves out GR. GR without RV is not supported |
| `sa_metrics` | all five | From `xc50`, `x_max`, `x_mean`, `x_AOC`, `x_AOC_range` |
| `combo_score_metrics` | both | From `hsa_score`, `bliss_score` |
| `iso_levels` | `"0.5"` | Isobologram effect levels, -1 to 0.8. A level the data does not have draws nothing, and gDR warns |
| `plots_to_generate` | every section | Which sections to draw; see the table below |
| `verbose_mode` | from the selections | `TRUE` draws curves per drug and per cell line and the per-cell-line synergy panels; `FALSE` replaces them with heatmap summaries. Left unset, `TRUE` when any `*_of_interest` is set, `FALSE` otherwise |
| `viz_format` | `"svg"` | `"svg"` or `"png"` |
| `table_format` | `c("xlsx", "csv")` | Assay tables as workbooks, CSVs, or both |
| `render` | `TRUE` | `FALSE` writes the parameterized `.Rmd` and stops, to read it or render it elsewhere |

**Available `plots_to_generate` sections.** The `scales with` column is how many
plots the section emits, per normalization type, which is what Execution step 3
uses to estimate the volume.

| Section | What it produces | Scales with |
|---|---|---|
| `sa_drc_by_drug` | single-agent curves grouped by drug; with `verbose_mode` off, a response heatmap per drug | **drugs** |
| `sa_drc_by_cl` | single-agent curves grouped by cell line | **cell lines** (only with `verbose_mode`) |
| `sa_heatmap` | single-agent fitted-metric heatmaps with annotations | `sa_metrics` |
| `sa_boxplot_cl` | single-agent metric boxplots by cell line | `sa_metrics` |
| `sa_boxplot_drug` | single-agent metric boxplots by drug | `sa_metrics` |
| `sa_boxplot_tissue` | single-agent metric boxplots by tissue | `sa_metrics` |
| `combo_drc` | combination curve panels per cell line; with `verbose_mode` off, a response heatmap per drug pair | **cell lines**, or **drug pairs** with `verbose_mode` off |
| `combo_metrics_panel` | synergy panels: smooth, excess, isobologram, CI | **cell lines x drug pairs** (only with `verbose_mode`) |
| `combo_isoref` | reference isobologram panels | **excess metrics x drug pairs with an isobologram** |
| `combo_layouts` | a table of each drug pair's layout: matrix, co-dilution or co-treatment | no plots |
| `combo_codilution` | curves per co-dilution series, xc50 and AOC heatmaps, synergy heatmaps | **co-dilution series** |
| `combo_cotreatment` | curves per co-treatment pair, metric shift plots, synergy heatmaps | **co-treatment pairs** |
| `combo_heatmap` | synergy score heatmaps | `combo_score_metrics` |
| `combo_boxplot_cl` | combination score boxplots by cell line | `combo_score_metrics` |
| `combo_boxplot_drug` | combination score boxplots by drug pair | `combo_score_metrics` |
| `combo_boxplot_tissue` | combination score boxplots by tissue | `combo_score_metrics` |

The seven in bold grow with the dataset and are where the volume comes from. The
other nine are bounded by the metric lists, a handful of plots each whatever
the dataset size. To reduce the size of a report, restrict the seven sections that scale with the dataset.

gDR detects each drug pair's layout itself. The co-dilution and co-treatment
sections draw only the pairs of their layout and are left out when there are
none; isobolograms need a matrix.

## Mandatory rules

These rules apply throughout all execution steps. Violating any of them
risks producing incorrect or misleading results.

**Use the gDR packages; do not reimplement them.** Before writing code that
touches a gDR object, find the function that already does it: figures come from
`gDRplots`, extraction and identifiers from `gDRutils`, processing from
`gDRcore`. List and check before writing code:
`sort(getNamespaceExports("gDRplots"))`, then
`args()` or `?` for the signature. Loading the packages takes time; wait for
the load to finish.

1. **The report is gDR's; run it through the bundled script.**
   `scripts/gdr_generate_plots_and_tables.R` calls `gDR::build_report_rmd()`
   and renders what it writes. Change only its `USER CONFIGURATION` block. A
   hand-written report, or an edited copy of gDR's template, is not the same
   analysis even when it looks similar. If the script cannot run, resolve the
   cause. Do not write a substitute report.

2. **Use metric keys, not human-readable names.** `sa_metrics` takes `xc50`,
   `x_mean`, `x_max`, `x_AOC`, `x_AOC_range`. The values `"IC50"`, `"Emax"` and
   `"AUC"` are not valid.

3. **Use only valid `plots_to_generate` values.** Only section names from the
   table above. Do not invent section names.

4. **Do not assume experiment types.** Never assume the MAE contains
   single-agent or combination data. Check, and tell the user when a requested
   section has no data behind it.

5. **Name guard.** Only use drug, cell line, co-drug, tissue and MoA names that
   appear in the MAE. Never invent or assume names. If the user names something
   absent from the dataset, say so and show what is available.

6. **Each run starts fresh.** Do not carry parameter values over from a
   previous analysis in the same conversation. Start from the defaults and
   re-confirm.

7. **Report only what is in the output.** Paths, sizes, counts, and names that
   appear in the data. Do not describe what the plots show.

## Bundled files

- `scripts/gdr_generate_plots_and_tables.R`: checks the environment, passes
  the selections to `gDR::build_report_rmd()`, renders the result, and prints
  the paths and counts.

## Execution

1. **Obtain the MAE.** The report reads a gDR-processed
   `MultiAssayExperiment` from a `.qs2` path. An object loaded in the R session
   can be saved with `qs2::qs_save()`.

2. **Explore.** Load the MAE and report what it contains: which experiments,
   how many drugs, cell lines and drug pairs, and whether it has GR values.
   This is what the user needs to choose parameters.

3. **Parameterize, and estimate the volume.** Offer subsetting based on what the
   exploration found. If the user restricts nothing, say that `verbose_mode`
   will be off, so per-drug and per-pair heatmap summaries replace the
   individual dose-response curves and the per-cell-line sections are left out.

   Recommend `verbose_mode = FALSE` when **drugs + cell lines > 100** for
   single-agent data, or **cell lines x drug pairs > 100** for combination
   data, even if the user selected a subset.

   **GR is drawn whenever the data has it.** Say so when it does, and offer
   `norm_types = "RV"` as the way to halve the plot count, not as the default.
   If the data has no GR values, there is nothing to offer: gDR leaves the GR
   sections out on its own.

   Then work out how many plots the current parameters will produce from the
   `scales with` column above and the counts from step 2. Multiply by the
   number of normalizations, and show the two groups separately:

   ```
   Report scope: all 16 sections, normalizations: RV, GR
   Dataset: 3 drugs, 34 cell lines, 12 drug pairs (all matrix, 8 with an isobologram)
   verbose_mode: OFF (no subsetting requested)

   Scales with the dataset                       per normalization
     sa_drc_by_drug        per drug                         3
     sa_drc_by_cl          per cell line      left out (verbose_mode off)
     combo_drc             per drug pair                   12
     combo_metrics_panel   cell line x pair   left out (verbose_mode off)
     combo_isoref          3 metrics x 8 pairs             24
     combo_codilution      per series         left out (no co-dilution pairs)
     combo_cotreatment     per pair           left out (no co-treatment pairs)
   Fixed by the metric choices
     sa_heatmap, sa_boxplot_cl / _drug / _tissue           20
     combo_heatmap, combo_boxplot_cl / _drug / _tissue      8
                                                          ---
                                                           67 x 2 = 134

   Turning verbose_mode on adds the per-cell-line sections, which is where
   the volume lives: sa_drc_by_cl (34), combo_drc per cell line (34) and above
   all combo_metrics_panel at cell line x pair (34 x 12 = 408).
   ```

   Report the plot count as a count. Size and runtime scale with it but depend
   on the plots, so give them as rough magnitudes or not at all. Do not state
   megabytes or minutes as though they were measured.

4. **Confirm.** Present every non-default value with the volume estimate and
   wait for approval before writing or rendering. The estimate informs and does
   not block. When no user can answer, use only the parameters given in the
   request, or stop here and return the summary and the estimate.

   When the estimate is large (more than about a hundred plots), add a
   recommendation to that same message and do not ask a second question. Name
   the dataset-scaled sections that would reduce the count the most, and state
   the reduction for each:

   > `combo_isoref` is 48 of the 134 plots here. Dropping it, or narrowing to a
   > few drug pairs, is the biggest single saving. Leaving out GR halves
   > everything.

   Then proceed with everything unless the user says otherwise.

5. **Parameterize the script.** Write `scripts/gdr_generate_plots_and_tables.R`
   to the working directory as `gdr_generate_plots_and_tables_<project_name>.R`
   and fill in only the `USER CONFIGURATION` block with the approved values.
   Leave a parameter at its default rather than spelling the default out.

6. **Run it**: `Rscript gdr_generate_plots_and_tables_<project_name>.R`. A full
   render is a long job and prints nothing while it works. Set a long timeout
   and do not stop the render because of the silence. If the command runner
   limits the duration of a command and the render takes longer, run it in the
   background or as a batch job and read its output until the summary appears.
   Start `Rscript` with the library path of the R session in which packages
   were checked or installed (set `R_LIBS` to that session's
   `paste(.libPaths(), collapse = ":")`), and check that the `Loaded:` line
   the script prints names the expected versions. A plain `Rscript` can pick
   up older copies elsewhere on the path.

   gDR stops with an error that names the value when a selected drug, co-drug,
   cell line, tissue, mechanism of action or drug pair is not in the data. It
   warns when an iso level is not in the isobolograms. Pass every message on.

7. **Report** the run directory, the HTML report, and the counts of plots and
   tables, with their paths, as the script printed them. Compare the plot count
   with the estimate and explain any gap. Do not display the plots in chat.

To look at or edit the report before the long render, set `render <- FALSE`:
the script writes the `.Rmd` and prints the command that renders it. A plain
`.R` script of the same report comes from `knitr::purl()` on that `.Rmd`.

## Outputs

The run directory is versioned the way every gDR report is: `v1`, `v2` and so on for
each new run, with a `_verbose` suffix in verbose mode, and a `current` (or
`current_verbose`) link to the latest one that rendered.

```
gdr_generate_plots_and_tables_<project_name>.R     the parameterized script, re-runnable
gDR_analysis_<project_name>/
  current -> v1                                    current_verbose -> v1_verbose in verbose mode
  v1/
    3-analysis.Rmd                                 parameterized by gDR, re-renderable
    3-analysis.html                                the rendered report
    plots/                                         every plot, as svg or png
    tables/
      <experiment>-assay-data.xlsx                 a workbook per experiment ("xlsx")
      <experiment>-assay-data__<assay>.csv         a file per experiment and assay ("csv")
      ...                                          the data behind each heatmap, as a workbook,
                                                   with a __matrix.csv beside it for "csv"
    gDR_data/gDR_mae.qs2                           the MAE as given
    gDR_data/gDR_mae_selection.qs2                 the subset drawn, when a selection was made
```

Combination outputs appear only when the MAE has a combination experiment. The
script prints the files it actually wrote; report those rather than this list.

## Completion criteria

Before declaring the run complete, verify all of the following:

- `mae_file` is an existing `.qs2` file that loads as a `MultiAssayExperiment`.
- The user has seen and approved a full parameter summary, including the
  plot-count estimate, before anything is written or rendered, or no user could
  answer and only the parameters given in the request were used.
- Every section that the data supports is generated, unless the user asked for
  it to be dropped. A smaller report is the choice of the user and never a
  default.
- The plot count in the final reply is close to the estimate, and any gap is
  explained (a section without data, or a section that the user dropped).
- The parameterized `.Rmd` file and the rendered `.html` file exist in the run
  directory, and `plots/` and `tables/` are populated for every section that has
  data.
- Every warning that gDR raises about the selections is passed on.
- The reply states the output paths and counts, and lists every deviation from
  the approved parameters.

## Support

Direct questions, requests and problems with gDR or the gDR skills to the gDR
issue tracker, **https://github.com/gdrplatform/gDR/issues**. State this once
per conversation, when the first gDR skill runs, and again only when the user
asks for help or for the place to report a problem. Do not refer the user to
the issue tracker in place of completing the task.
