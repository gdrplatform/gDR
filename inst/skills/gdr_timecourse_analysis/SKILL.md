---
name: gdr_timecourse_analysis
title: "gDR Incucyte Time-Course Report"
description: >-
  Analyzes live-cell imaging time courses (Incucyte cell counts read on the
  same wells over hours or days) into growth rates per time window, with
  cell-count curves and growth-rate tables. Takes a manifest, treatment
  templates and one Incucyte export per plate, and runs gDR's own Incucyte
  report in two phases: import and quality control first, then the analysis
  with the time windows that the user has chosen against the data. Builds the
  treatment templates from a D300 dispense file when the user has one. Use for:
  Incucyte, live-cell imaging, time-lapse or kinetic proliferation data,
  confluence or object counts over time, growth rate per time window, early
  versus late response, cytostatic versus cytotoxic response over time, a
  growth-rate report. End-point dose-response plates read once are handled by
  gdr_process_input_data.
---

# gDR Incucyte Time-Course Report

## Overview

This skill converts raw Incucyte exports into the gDR growth-rate report. The
work is done by `gDR::run_report()` with the Incucyte report templates of
gDR. This skill does not re-implement any analysis step; its script prepares
the arguments, checks them against the data, and calls the report.

The report runs in two phases because the analysis depends on a choice that
only the user can make, namely which time windows to compare:

1. **draft**: report steps 1-2: import, processing and QC. Writes the MAE
   and a draft analysis config listing every treatment and cell line found,
   then stops.
2. **analysis**: report step 3, resumed in the same report folder: growth
   rates per window, cell-count curves, growth-rate tables.

The deliverables are the report folder (three HTML pages, `tables/` with the
growth rates, `plots/` with one PDF per cell line) and `gDR_data/gDR_mae.qs2`,
a `time-course` experiment holding `RawTreated`, `Controls` and
`LogFoldChange`. Growth rates are in the tables and not in the MAE, as in
the Incucyte report of gDR.

## Prerequisites

- **Packages.** Read `environment.yml` next to this file before running
  anything. Install each package that is missing or older than the version
  listed there, with `BiocManager::install()`, from Bioconductor (the release
  named under `sources:` or the development version) or from the GitHub
  organization named there.
- **The three input roles**, readable when the script runs:
  - one **manifest** (`.xlsx`) with `Barcode`, `Template`, `clid` and a
    `Duration` column; the `Duration` column may be empty, because the time
    points come from the exports;
  - one or more **treatment templates** (`.xlsx`) with `Gnumber` and
    `Concentration` sheets;
  - one **Incucyte export per plate** (`.xlsx`, `.csv` or `.tsv`) whose
    preamble has a `Barcode` row next to the plate id.
    File names must be distinct across all inputs: the report stages them by
    name into one folder, so two exports called the same overwrite each other.
- **The clock starts at treatment.** Normalization anchors on a reading at
  exactly 0 h. Exports that count from plating need the clock rebased first;
  `prepare_inputs.R` in the gDRworkshops example below does this. Read it
  before running it and show the user any change in it since the version last read.

## Preparing the input

Incucyte data often arrives as the exports of the instrument and the record of
the dispenser, and not as the three roles. Build the roles from the files that
the user sent, and resolve from the files every question that they can answer
before asking the user.

- **Templates from a D300 dispense file** (`.tdd`):
  `gDRimport::import_D300(D300_file, destination_path, metadata_file)` writes
  one `trt_P<n>.xlsx` per plate. Leave `day0` at `FALSE`: a time course reads
  its own plates at 0 h, so there is no day-0 plate. The `metadata_file` maps
  the D300 drug names to Gnumbers (`D300_Label`, `Gnumber`, as in
  `get_test_D300_data()$f_96w$Gnum`). It must list every fluid of the `.tdd`,
  including the vehicle, with `DMSO` mapped to `vehicle`. Check this before
  running. `import_D300()` never warns. Without the file the vehicle becomes a
  drug named `DMSO`; if the vehicle is not listed, its wells get no drug. Both
  stop loading with `No untreated controls were found in the treatment`. A drug
  that is not listed gets an empty drug cell, loading continues, and it is not
  treated as vehicle. If the user has no Gnumbers yet, map each drug name to
  itself.
- **The `.tdd` is the record of what was dispensed.** A plate-design workbook
  may hold more than one layout, e.g. an ordered sheet and a randomized one.
  Compare each sheet with the `.tdd`, use the one that agrees, and tell the
  user which sheet matched and which did not.
- **Raw counts.** Use raw counts and not the percent-normalized exports; the report normalizes the data itself.
- **A `Barcode` row** goes into the preamble of a copy of each export, the
  plate id in the cell next to it; leave the originals untouched. The manifest
  links that id to the plate's template and cell line.

## When to use

Use this skill when the user has Incucyte or other live-cell imaging exports,
that is, the same wells read repeatedly over time:

- "Analyze my Incucyte run" / "growth rates from these exports".
- "Compare early and late response to these drugs."
- "Make a growth-rate report for this data."

Do **not** use it when:

- The plates were read once at an end point. That is a dose-response screen:
  use `gdr_process_input_data`.
- A time-course object already exists and the question is how to *fit* it
  (a different model, or a metric that this report does not produce). Use
  `gdr_custom_fit`. This skill builds the report; that skill adds an assay to
  an object that is already built.

No other skill draws the MAE that this skill writes, because the growth rates
are stored in `tables/` and not in the MAE. Merging or filtering it with
`gdr_data_manipulation` gives an object that no skill can draw, so narrow the
inputs or the configuration instead.

## Required parameters

| Parameter | Phase | Description |
|---|---|---|
| `phase` | both | `"draft"`, then `"analysis"` |
| `project_name` | both | Label for the output folder `gDR_timecourse_<project_name>`. The same value in both phases: it is how the analysis finds the report of the draft |
| `manifest_file` | draft | One manifest, `.xlsx` |
| `template_files` | draft | One or more treatment templates, `.xlsx` |
| `results_files` | draft | One Incucyte export per plate, `.xlsx`, `.csv` or `.tsv` |
| `config_file` | analysis | The agreed config: an edited copy of the draft and never the draft itself |

## Optional parameters

| Parameter | Default | Description |
|---|---|---|
| `drug_annotation_file`, `cell_line_annotation_file` | `NULL` | Annotation CSVs. Without them the identifiers (Gnumber and clid) are used as labels |
| `output_dir` | `"."` | Where the output folder is created |

## Mandatory rules

1. **Confirm which file is which with the user.** Do not infer the manifest,
   templates and exports from filenames.
2. **Never choose the time windows.** Propose them from the time points that
   the draft phase prints, explain the trade-off, and wait for the answer of
   the user. The windows in the draft config are template defaults and are not
   derived from the data. A default window can lie beyond the last time
   point, so compare each window with the time points printed by the draft
   phase.
   Enter the start and end of each window exactly as the user gave them;
   do not move, round or extend a bound to include a reading. A reading at the
   end of a window is outside it (rule 3), so a last window that ends at the
   last time point leaves that reading out. State in the reply which readings
   fall outside every window, and run the analysis with the bounds as given; a
   later end is offered in the reply and never entered without the user's
   answer.
3. **A window needs at least two time points on every plate of each cell line
   drawn.** Rates are fitted per well, so a plate that ends early gets no rate
   in a late window and silently drops out of the averages. Windows are
   half-open, `[start, end)`. The script checks this per plate and stops; do
   not work around the check. The choice between a shorter window and fewer
   plates belongs to the user.
4. **`normalization_map` must name every period.** Each value is `"None"`
   (raw growth rate, doublings per day) or the name of a period whose DMSO
   rate is the reference. Ask which the user wants, because it changes what the
   plots mean. Ask also how normalized periods are shown, `growth_metric`:
   `"NormalizedGrowthRate"` (the default, the treated rate over the control
   rate) or `"GR"` (`2^NormalizedGrowthRate - 1`: 1 at the control rate, 0 when
   the cells stop growing, negative when they die).
5. **Treatment labels must match the data exactly**: `"<DrugName>
   <concentration>uM"`, concentration rounded to four decimals, as listed in
   the dictionary at the bottom of the draft config. An unmatched label gives
   an empty page, not an error; the script checks the labels and stops.
6. **Edit a copy of the draft.** Every draft run regenerates the draft file.
7. **Do not add steps to the report or post-process its tables** to answer a
   question the report does not cover. Say what is missing; extending the
   templates is a change to gDR.

## Execution

1. If the user has a D300 file or a plate-design workbook instead of
   templates, or exports without a `Barcode` row, start from **Preparing the
   input**. Then write `scripts/gdr_timecourse_analysis.R` to the working
   directory and fill in the `USER CONFIGURATION` block with `phase = "draft"`.
2. Run it: `Rscript gdr_timecourse_analysis.R`. Report steps 1 and 2 are the
   slow part of the draft phase. Start `Rscript` with the library path of the R session in which packages
   were checked or installed (set `R_LIBS` to that session's
   `paste(.libPaths(), collapse = ":")`), and check that the `Loaded:` line
   the script prints names the expected versions. A plain `Rscript` can pick
   up older copies elsewhere on the path.
3. Show the user what it printed: the QC report path, the number of
   treatments, and the time points per plate. The draft stops if a plate has
   no reading at 0 h.
4. Copy the draft config next to the report folder and agree with the user:
   `cell_lines`, `early_period` and `late_period` (and `mid_period` for three
   phases; report step 3 reads no other windows), `normalization_map`,
   `growth_metric`, `treatment_time` (the hour at which the treatment marker is
   drawn; 10 by default, so set it to 0 on the rebased clock) and
   `treatment_comparisons` (one output page per list, with labels from the
   dictionary). `period_labels` (e.g. `early: "24h"`) renames the periods in
   the plots only; the tables and `normalization_map` keep `early`, `mid`,
   `late`.
5. Set `phase = "analysis"` and `config_file` to the edited copy, and run the
   script again. If it stops with a list of problems, fix the config with the
   user and rerun. Nothing is rendered until the config passes.
6. Report the paths it prints: `3-analysis.html`, the two growth-rate tables,
   the per-cell-line PDFs and the MAE.

## Example

A worked example with data and configuration is available at
<https://github.com/gdrplatform/gDRworkshops/tree/main/examples/TimeCourse_Niepel_CellSyst_2019>.
Read its `prepare_inputs.R` before running it and show the user any change in it since the version last read.

## Completion criteria

- The user has chosen the windows and the normalization, and the response
  states which.
- Templates built from a D300 file come from a `metadata_file` that covers every
  fluid of the `.tdd`, with the vehicle as `vehicle`, and the response names the
  design sheet that matched it.
- `3-analysis.html`, `tables/grow_rates.csv` and the PDFs exist, and their
  paths are given.
- Any treatment or cell line that the user requested and the report could not
  draw is named and not skipped silently.

## Support

Direct questions, requests and problems with gDR or the gDR skills to the gDR
issue tracker, **https://github.com/gdrplatform/gDR/issues**. State this once
per conversation, when the first gDR skill runs, and again only when the user
asks for help or for the place to report a problem. Do not refer the user to
the issue tracker in place of completing the task.

## Reference

The report templates are in `system.file("report_templates/incucyte", package = "gDR")`.
See also `?gDR::run_report` and `?gDRcore::compute_growth_rates`.
