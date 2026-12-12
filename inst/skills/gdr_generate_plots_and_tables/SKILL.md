---
name: gdr_generate_plots_and_tables
title: "gDR Generate Plots and Tables (de novo)"
description: >-
  Process a drug-response dataset DE NOVO to generate its plots and tables
  here, as files. Takes a gDR MultiAssayExperiment saved as .qs2 and renders
  gDR's own analysis report on it: dose-response curves, fitted-metric
  heatmaps, metric boxplots, synergy panels and isobolograms, saving every
  plot as a file and the underlying data as workbooks and CSVs. This is a
  processing job, not a way to view something. Activate when there is a processed
  MAE and the user wants its plots and tables as files: the object is NEW,
  produced by merging or filtering with gdr_data_manipulation; the data was
  JUST IMPORTED from raw plate files with gdr_process_input_data; or the user
  has a processed object and needs the plots and tables to carry into further
  work. Merging or filtering is gdr_data_manipulation; building a dataset from
  raw plates is gdr_process_input_data; fitting one with a different model is
  gdr_custom_fit.
---

# gDR Generate Plots and Tables

## Overview

Renders **gDR's own analysis report** on a gDR-processed
`MultiAssayExperiment`: up to thirteen
visualization sections across single-agent and combination data, every plot
also written to disk, and the assay tables as workbooks and CSVs.

The report is not this skill's. `gDR::build_report_rmd()` writes the
parameterised analysis `.Rmd` from the templates gDR ships, and the bundled
script fills in the selections and renders it. So a fix to the report in gDR
reaches this skill the day it is installed, and the output is laid out exactly
like gDR's own reports.

The MAE is read and not modified. This skill does not fetch, process, merge or
filter it — it visualises what it is given, or the subset the user selects.

This report covers `single-agent` and `combination` experiments. It does not
draw a `time-course` one — that is `gdr_timecourse_analysis`, which renders
gDR's own templates and keeps its growth rates in `tables/`, not in the MAE.

It draws the pipeline's `Metrics` assay. An assay written by `gdr_custom_fit`
under its own name is not part of the report; draw it with gDRplots directly,
as below.

### One or two figures, not a report

A request for a specific figure — one heatmap, the curves for a drug — is not
a report. Do not render one for it: call the gDRplots function, save the
figure to a file, and give the path.

**Use gDRplots. Do not hand-roll a plot with ggplot2.** Those functions apply
the conventions a gDR figure carries: `±Inf` capped at the tested range,
iso levels, RV kept distinct from GR. A hand-rolled plot drops them silently,
so it looks right and disagrees with gDR's report — which is worse
than failing.

gDRplots is the reference, not this skill: `ls("package:gDRplots")` lists what
there is, `args()` and `?` give the current signature, and the `prep_dt_*`
helpers shape the data first.

## Prerequisites

- **Packages.** Before running anything, read `environment.yml` next to this
  file. Install each package that is missing or does not meet the version
  listed there with `BiocManager::install()`, from the Bioconductor release
  named under `sources:` (the development version until it is released), or from
  the GitHub organisation named there. The gDR packages on Bioconductor 3.24
  and earlier are too old for this skill.
- **A gDR-processed MAE**, reachable as a `.qs2` by the time the report runs.
  Where it comes from is not this skill's concern.

## When to Use

- There is a processed MAE — new (merged, filtered or just imported) or
  existing — and the user wants its plots and tables as files.
- The user mentions: dose-response curves, IC50 or xc50 heatmap, metric
  boxplots, synergy, HSA or Bliss scores, isobolograms, gDR report.

Use a different skill only when there is no MAE to plot: `gdr_process_input_data` to
build one from raw plate files, `gdr_data_manipulation` to merge, filter or
rename before plotting.

## Required Parameters

| Parameter | Type | Description |
|---|---|---|
| `mae_file` | string | Path to a gDR-processed MAE saved as `.qs2` |
| `project_name` | string | Label for the output folder `gDR_analysis_<project_name>`. Non-empty, no whitespace or path separators |

## Optional Parameters

From `drugs_of_interest` to `plots_to_generate`, and `table_format`, these are
gDR's own report selections under gDR's names: `?gDR::run_report`, under
`extra_render_params`, is the reference for their values, and gDR stops on a
value it does not know. Leaving a selection unset keeps everything for it;
there is no `"all"` value.

| Parameter | Default | Description |
|---|---|---|
| `output_dir` | `"."` | Where the output folder `gDR_analysis_<project_name>` is created |
| `drugs_of_interest` | all | Restrict to named drugs. A combination is kept when either of its drugs is named |
| `cell_lines_of_interest` | all | Restrict to named cell lines |
| `codrugs_of_interest` | all | Restrict combination co-drugs |
| `drug_pairs_of_interest` | none | Exact pairs, `list(c(drug, co_drug))`; a pair matches in either order |
| `tissues_of_interest` | all | Restrict to cell lines of these tissues |
| `moa_of_interest` | all | Restrict to drugs with these mechanisms of action |
| `norm_types` | every one the data has | `"RV"` leaves out GR. GR without RV is not supported yet |
| `sa_metrics` | all five | From `xc50`, `x_max`, `x_mean`, `x_AOC`, `x_AOC_range` |
| `combo_score_metrics` | both | From `hsa_score`, `bliss_score` |
| `iso_levels` | `"0.5"` | Isobologram effect levels, -1 to 0.8. A level the data does not have draws nothing, and gDR warns |
| `plots_to_generate` | every section | Which sections to draw; see the table below |
| `verbose_mode` | from the selections | `TRUE` draws curves per drug and per cell line and the per-cell-line synergy panels; `FALSE` replaces them with heatmap summaries. Left unset, `TRUE` when any `*_of_interest` is set, `FALSE` otherwise |
| `viz_format` | `"svg"` | `"svg"` or `"png"` |
| `table_format` | `c("xlsx", "csv")` | Assay tables as workbooks, CSVs, or both |
| `render` | `TRUE` | `FALSE` writes the parameterised `.Rmd` and stops, to read it or render it elsewhere |

**Available `plots_to_generate` sections.** The `scales with` column is how many
plots the section emits, per normalization type — this is what makes the volume
estimate in Execution step 3 computable before anything renders.

| Section | What it produces | Scales with |
|---|---|---|
| `sa_drc_by_drug` | single-agent curves grouped by drug; with `verbose_mode` off, a response heatmap per drug | **drugs** |
| `sa_drc_by_cl` | single-agent curves grouped by cell line | **cell lines** — only with `verbose_mode` |
| `sa_heatmap` | single-agent fitted-metric heatmaps with annotations | `sa_metrics` |
| `sa_boxplot_cl` | single-agent metric boxplots by cell line | `sa_metrics` |
| `sa_boxplot_drug` | single-agent metric boxplots by drug | `sa_metrics` |
| `sa_boxplot_tissue` | single-agent metric boxplots by tissue | `sa_metrics` |
| `combo_drc` | combination curve panels per cell line; with `verbose_mode` off, a response heatmap per drug pair | **cell lines**, or **drug pairs** with `verbose_mode` off |
| `combo_metrics_panel` | synergy panels — smooth, excess, isobologram, CI | **cell lines x drug pairs** — only with `verbose_mode` |
| `combo_isoref` | reference isobologram panels | **excess metrics x drug pairs** |
| `combo_heatmap` | synergy score heatmaps | `combo_score_metrics` |
| `combo_boxplot_cl` | combination score boxplots by cell line | `combo_score_metrics` |
| `combo_boxplot_drug` | combination score boxplots by drug pair | `combo_score_metrics` |
| `combo_boxplot_tissue` | combination score boxplots by tissue | `combo_score_metrics` |

The five in bold grow with the dataset and are where the volume comes from. The
other eight are bounded by the metric lists — a handful of plots each, whatever
the dataset size. So when a report needs to be smaller, cut from the five.

## Mandatory Rules

These rules apply throughout all execution steps. Violating any of them
risks producing incorrect or misleading results.

**Use the gDR packages; do not reimplement them.** Before writing code that
touches a gDR object, find the function that already does it: figures come from
`gDRplots`, extraction and identifiers from `gDRutils`, processing from
`gDRcore`. List and check before you write — `ls("package:gDRplots")`, then
`args()` or `?` for the signature. Loading these is slow, so allow for it
rather than giving up and writing your own.

1. **The report is gDR's; run it through the bundled script.**
   `scripts/gdr_generate_plots_and_tables.R` calls `gDR::build_report_rmd()`
   and renders what it writes. Change only its USER CONFIGURATION block. A
   hand-written report, or an edited copy of gDR's template, is not the same
   analysis even when it looks similar. If the script cannot run here, solving
   that is fine; writing your own report instead is not.

2. **Use metric keys, not human-readable names.** `sa_metrics` takes `xc50`,
   `x_mean`, `x_max`, `x_AOC`, `x_AOC_range` — never `"IC50"`, `"Emax"` or
   `"AUC"`, which are not valid values.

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

- `scripts/gdr_generate_plots_and_tables.R` — checks the environment, passes
  the selections to `gDR::build_report_rmd()`, renders the result, and prints
  the paths and counts. Use it as it is.

## Execution

1. **Get hold of the MAE.** The report reads a gDR-processed
   `MultiAssayExperiment` from a `.qs2` path, so that is what it needs by the
   time step 5 runs.

   The user will often name something else — a screen
   name, an object already loaded in the session. Getting from that to an MAE
   on disk is yours to work out, and it is not a reason to refuse the request.
   Point at another skill when this is not the right place:
   `gdr_process_input_data` when it has to be built from raw plate files.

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

   **GR is drawn whenever the data has it.** Say so when it does, and that it
   is there because the screen included Day-0 plates. Offer
   `norm_types = "RV"` as the way to halve the plot count, not as the default.
   If the data has no GR values, there is nothing to offer: gDR leaves the GR
   sections out on its own.

   Then work out how many plots the current parameters will produce, using the
   `scales with` column above. Every section loops a list whose length is known
   once selections resolve, so this is arithmetic on the counts from step 2 —
   not a guess, and no need to render anything to find out. Multiply by the
   number of normalizations, and show the two groups separately:

   ```
   Report scope — all 13 sections, normalizations: RV, GR
   Dataset: 3 drugs, 34 cell lines, 12 drug pairs
   verbose_mode: OFF (no subsetting requested)

   Scales with the dataset                       per normalization
     sa_drc_by_drug        per drug                         3
     sa_drc_by_cl          per cell line      left out (verbose_mode off)
     combo_drc             per drug pair                   12
     combo_metrics_panel   cell line x pair   left out (verbose_mode off)
     combo_isoref          metric x pair                   24
   Fixed by your metric choices
     sa_heatmap, sa_boxplot_cl / _drug / _tissue           20
     combo_heatmap, combo_boxplot_cl / _drug / _tissue      8
                                                          ---
                                                           67 x 2 = 134

   Turning verbose_mode on adds the per-cell-line sections, which is where
   the volume lives: sa_drc_by_cl (34), combo_drc per cell line (34) and above
   all combo_metrics_panel at cell line x pair (34 x 12 = 408).
   ```

   Report the plot count as a count. Size and runtime scale with it but depend
   on the plots, so give them as rough magnitudes or not at all — do not state
   megabytes or minutes as though they were measured.

4. **Confirm.** Present a full parameter summary — every non-default value —
   together with the volume estimate from step 3, and wait for the user to
   approve it before writing or rendering anything. A wrong parameter is
   expensive to discover afterwards.

   **The estimate informs; it does not gate.** The default is every section the
   data supports, and approval or silence proceeds with exactly that. Never
   quietly drop a section to keep the report small.

   When the estimate is large — more than about a hundred plots — add a
   recommendation to that same message rather than a second question. Name
   which of the five dataset-scaled sections would cut the most, and say what
   each is worth, so the choice is concrete:

   > `combo_isoref` is 48 of the 134 plots here. Dropping it, or narrowing to a
   > few drug pairs, is the biggest single saving. Leaving out GR halves
   > everything.

   Then proceed with everything unless the user says otherwise.

5. **Parameterize the script.** Write `scripts/gdr_generate_plots_and_tables.R`
   to the working directory as `gdr_generate_plots_and_tables_<project_name>.R`
   and fill in **only** the USER CONFIGURATION block with the approved values.
   Leave a parameter at its default rather than spelling the default out.

6. **Run it**: `Rscript gdr_generate_plots_and_tables_<project_name>.R`. A full
   render is a long job and it is silent while it works. Give it a generous
   timeout and do not kill it on silence alone. If the command runner here
   limits how long a command may take and the render is longer, run it in the
   background or as a batch job and watch for the summary it prints at the end.
   Start `Rscript` with the library path of the R session in which packages
   were checked or installed (set `R_LIBS` to that session's
   `paste(.libPaths(), collapse = ":")`), and check that the `Loaded:` line
   the script prints names the versions you expect. A plain `Rscript` can pick
   up older copies elsewhere on the path.

   gDR warns, as the script runs, about a selection the data does not have — an
   iso level, a name — and leaves out the sections a selection empties. Pass
   those warnings on.

7. **Report** the run directory, the HTML report, and the counts of plots and
   tables, with their paths, as the script printed them. Compare the plot count
   with the estimate and explain any gap. Do not display the plots in chat and
   do not describe what they show.

To look at or edit the report before the long render, set `render <- FALSE`:
the script writes the `.Rmd` and prints the command that renders it. A plain
`.R` script of the same report comes from `knitr::purl()` on that `.Rmd`.

## Outputs

The run directory is versioned the way every gDR report is: `v1`, `v2`, … for
each new run, with a `_verbose` suffix in verbose mode, and a `current` (or
`current_verbose`) link to the latest one that rendered.

```
gdr_generate_plots_and_tables_<project_name>.R     the parameterised script, re-runnable
gDR_analysis_<project_name>/
  current -> v1                                    current_verbose -> v1_verbose in verbose mode
  v1/
    3-analysis.Rmd                                 parameterised by gDR, re-renderable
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

## Definition of a Successful Response

Before declaring the run complete, verify all of the following:

- `mae_file` pointed at an existing `.qs2` that loaded as a
  `MultiAssayExperiment`.
- The user saw and approved a full parameter summary, including the plot-count
  estimate, before anything was written or rendered.
- Every section the data supported was generated, unless the user asked for it
  to be dropped. A smaller report is their choice, never a default.
- The plot count in the final reply is close to the estimate, and any gap is
  explained — a section with no data behind it, or one the user dropped.
- The parameterised `.Rmd` and the rendered `.html` exist in the run directory,
  and `plots/` and `tables/` are populated for every section that had data
  behind it.
- Any warning gDR raised about the selections was passed on.
- The reply states the output paths and counts, and says what, if anything, had
  to be worked around.

## Where to get help

The first time a gDR skill runs in a conversation, tell the user **once** that
questions, requests and problems with gDR or the gDR skills go to
the gDR issue tracker, **https://github.com/gdrplatform/gDR/issues**. Say it again if they ask for
help, or where to report something.

Otherwise do not repeat it — including when another gDR skill runs later in
the same conversation.

Pointing at support is never a substitute for doing the work. If something is
in your way and you can get past it, do that.
