---
name: gdr_process_input_data
title: "gDR Process Input Data (raw plates to MAE)"
description: >-
  Turns raw drug-screen plate data into a processed gDR MultiAssayExperiment
  saved as a .qs2 file. Takes a manifest, treatment templates and raw
  plate-reader files, validates the input, repairs it on copies when the user
  agrees, and runs the gDR processing pipeline: import, merge, identification
  of experiment types, normalization, averaging and dose-response curve
  fitting. Also validates the input without processing it, explains what a
  manifest or a treatment template contains, and builds treatment templates
  from a D300 dispense file. Use when plate files exist and no processed object
  exists yet, for example: process this screen, import these plates, validate
  this manifest and these templates, build a dataset from raw plate data. This
  skill starts the chain. Merging or filtering a processed object is
  gdr_data_manipulation; plots and tables are gdr_generate_plots_and_tables;
  live-cell imaging time courses are gdr_timecourse_analysis.
---

# gDR Process Input Data

## Overview

This skill converts raw plate data into a processed `MultiAssayExperiment`. The
gDR pipeline reads a manifest, the treatment templates that it references, and
the raw readings from the plate reader; joins them into one long table;
identifies the experiment types that are present; and then normalizes, averages
and fits dose-response curves for each of them.

The output is a single `.qs2` file. That path is the deliverable; every
downstream gDR skill takes it as input.

This skill is the start of the chain and the only one that starts from raw
plate files and not from a processed object.

## Prerequisites

- **Packages.** Read `environment.yml` next to this file before running
  anything. Install each package that is missing or older than the version
  listed there, with `BiocManager::install()`, from Bioconductor (the release
  named under `sources:` or the development version) or from the GitHub
  organization named there.
- **The three input roles** (a manifest, one or more treatment templates and
  one or more raw plate files), readable when the script runs. The origin of
  the files is outside the scope of this skill.

## When to use

Use this skill when the user has raw plate data and no processed object yet:

- "Process this screen" / "import these plates" / "run the pipeline on this".
- "I have a manifest, templates and the EnVision export. Can you build a
  dataset?"
- "Turn these files into something I can plot."
- "What does my manifest need to look like?" / "I have a D300 file, not
  templates." See **Preparing the input** below.

Do **not** use it when:

- A processed `.qs2` already exists. Merging or filtering it is
  `gdr_data_manipulation`; plots and tables are
  `gdr_generate_plots_and_tables`.
- The data are live-cell imaging time courses, that is, the same wells read
  repeatedly over time (for example Incucyte exports). Use
  `gdr_timecourse_analysis`.

## Preparing the input

Users often ask before their files are ready, for example what a manifest
should contain, or they hold the output of a dispenser instead of templates.
Resolve this first; it is less costly than repairing incorrect files.

**Take the description of the input files from gDR and not from memory.**
Answer from the gDRimport vignette (the "Load data" and "Validate input data"
sections, also on the pkgdown site of gDRimport) and from its example inputs,
which are real files that the user can open and copy:
`gDRimport::get_test_data()`, `get_test_Tecan_data()` and
`get_test_EnVision_data()`. `manifest_path()`, `template_path()` and
`result_path()` accept only the object of `get_test_data()`;
`get_test_Tecan_data()` and `get_test_EnVision_data()` return plain lists
(`m_file`, `t_files`, `r_files`). `get_test_D300_data()` is shaped
differently: a plain list holding an example `.tdd` and its Gnumber mapping
file, for 96- and 384-well plates (`$f_96w$d300`, `$f_96w$Gnum`). Do not write
a column-by-column specification from memory. The loaders define what is
accepted, and a specification that differs from them produces files that fail
validation.

**Offer the importers before templates are built by hand.** gDRimport can
produce part of the input:

- **A D300 dispense file** (`.tdd`) is converted into treatment templates by
  `gDRimport::import_D300(D300_file, destination_path, metadata_file, day0 = TRUE)`.
  The function writes one `.xlsx` per plate, plus a vehicle-only day-0 plate with
  `day0 = TRUE`. The `metadata_file` maps the D300 drug names to Gnumbers
  (`D300_Label`, `Gnumber`, as in `get_test_D300_data()$f_96w$Gnum`). It must
  list every fluid of the `.tdd`, including the vehicle, with `DMSO` mapped to
  `vehicle`. Check this before running. `import_D300()` never warns. Without
  the file the vehicle becomes a drug named `DMSO`; if the vehicle is not
  listed, its wells get no drug. With `day0 = TRUE` the vehicle-only day-0
  plate supplies the controls and loading continues; without it both stop
  loading with `No untreated controls were found in the treatment`. A drug that is not
  listed gets an empty drug cell, loading continues, and it is not treated as
  vehicle. This replaces the construction of treatment
  templates by hand. It produces templates only: the manifest and the raw plate
  files are still needed, and the run then continues as described below.
- **PRISM** level 5 or level 6 data goes through
  `convert_LEVEL5_prism_to_gDR_input()` or
  `convert_LEVEL6_prism_to_gDR_input()`, and **a single long table** through
  `load_long_table()`. Each returns the merged table the pipeline consumes
  and not the three files, so the bundled script does not take them. Tell
  the user that the route exists and that this skill does not run it; do not
  write substitute processing code to cover the gap (rule 4).

## Required parameters

| Parameter | Type | Description |
|---|---|---|
| `project_name` | string | Label for the output folder `gDR_processing_<project_name>`. Non-empty, no whitespace or path separators |
| `manifest_file` | string (path) | One manifest file, `.xlsx` or `.tsv` |
| `template_files` | character vector | One or more treatment templates, `.xlsx` or `.tsv` |
| `results_files` | character vector | One or more raw plate files, `.xlsx`, `.tsv` or `.csv` |

A `.tsv` template is one tab-separated table with a row per well: `WellRow`,
`WellColumn`, `Gnumber` and `Concentration`, plus `Gnumber_2` and
`Concentration_2` for a second drug. The optional columns `Unit` and `Unit_2`
give the concentration unit of `Gnumber` and `Gnumber_2` in each well, one value
per drug, for example `nM`. The processed object then stores the unit of each drug
and `gDRutils::get_drug_units()` reports it as declared; a value that is not a
known unit stops the import. Without these columns the unit is assumed to be `uM`,
and `get_drug_units()` warns of it. A comma-separated `.csv` is not read as a
template.

## Optional parameters

| Parameter | Default | Description |
|---|---|---|
| `report_steps` | `integer(0)` | No report by default, only the processed object. `1` renders the import page, `2` the processing and quality-control page, `1:2` both. The processed object is the same either way. See rule 9 |
| `output_dir` | `"."` | Where the output folder is created |

## Mandatory rules

These rules apply throughout all execution steps. Violating any of them
risks producing an MAE that is silently wrong or that later skills reject.

**Use the gDR packages; do not reimplement them.** Before writing code that
touches a gDR object, find the function that already does it: figures come from
`gDRplots`, extraction and identifiers from `gDRutils`, processing from
`gDRcore`. List and check before writing code:
`sort(getNamespaceExports("gDRplots"))`, then
`args()` or `?` for the signature. Loading the packages takes time; wait for
the load to finish.

1. **Confirm which file is which with the user.** Do not infer the manifest,
   the templates and the raw files from filenames. A template read as a
   manifest does not fail cleanly: it fails several stages later, with an
   error message that names a different cause. Ask, and wait for an answer.

2. **Ask for `project_name`.** Do not infer it from a filename. Wait for an
   explicit answer before proceeding.

3. **Do not assume which experiment types are present.** The data decides.
   gDR identifies **three** (`single-agent`, `combination` and `time-course`),
   and a screen may hold any combination of them. Co-dilution and co-treatment
   pairs are layouts inside `combination`: `gDRutils::get_combo_layout()` labels
   each drug pair `matrix`, `cotreatment` or `codilution`, and the processed
   object has no experiment of its own for them.
   `gDRutils::get_supported_experiments()` also lists the legacy name
   `co-dilution`, which only keeps objects of older releases valid. The script
   runs `gDRcore::runDrugResponseProcessingPipeline()`, which handles whichever
   are found; report what it identified and not what was expected. The script
   covers single-agent and combination experiments only: an MAE that holds
   only a time-course experiment stops with
   `MAE contains no supported experiment(s)`. Time courses go through
   `gdr_timecourse_analysis`.

4. **Run the bundled script and do not reimplement the pipeline.** If the
   script is not available, obtain it. Do not write substitute processing code.
   The script holds the order of the stages and the input checks.

5. **Report only names and numbers the script printed.** Drug counts, cell
   line counts, experiment names and the output path all come from its
   summary. Do not supplement them from memory of the input files.

6. **Never change the user's files without saying so first.** The validator
   only reads them. With `fix = TRUE` it copies them to a new `output_dir`
   and repairs the copies, so the originals stay as they were. Show what will
   change and get agreement before applying it, and state afterwards where the
   repaired copies are. Repairs made by hand (tier B) are applied to copies too.
   The three tiers of the fix catalog are instructions and not
   suggestions: **A** is mechanical and safe, **B** is performed following
   convention with confirmation, and **C** is reported for the user to decide
   and never changed silently, because the correct action depends on what the
   experiment was, which the files do not show.

7. **A warning is not a failure.** Validation reaching PASS, or leaving only
   judgment-call warnings the user has seen, is enough to process. Do not
   refuse a run over a warning the user has accepted, and do not invent fixes
   that are not in the catalog. Report what cannot be resolved.

8. **Let the plate-reader format be detected; do not assume one.** The
   validator and the processing both call `gDRimport::detect_file_format()`
   on the first raw file, which is what gDR's own import does. Which formats
   exist is gDRimport's to say, so do not list them from memory. A wrong
   format surfaces as a low-level error
   such as `argument is of length zero`, not as a format complaint; the
   processing has no override, so a raw file the detection misreads is a
   finding to report, not something to force.

9. **No report unless the user asks for one.** Leave `report_steps` empty by
   default. Say once that a report of the import and of the processing and
   quality control is available if they want one, and set `report_steps` only
   when they say yes. The processed object is the same with or without it.

## Execution

1. **Gather the inputs.** Establish the three roles and `project_name` per
   rules 1 and 2. If the user has a D300 file instead of templates, or is
   still asking what the files should contain, start from **Preparing the
   input**.

2. **Validate the input first, and fix what is wrong.** Run
   `gDRimport::validate_gdr_input()` over the input files, or the directory
   that holds them:

   ```r
   res <- gDRimport::validate_gdr_input(c(manifest_file, template_files, results_files))
   print(res)
   res$findings
   ```

   If the cell-line ids follow a fixed format, give it as
   `id_patterns = list(cellline = "<regex>")`; the check then also catches a
   space inside an id.

   It calls the real `gDRimport` loaders, so its verdict is what the pipeline
   will do, and it also reports as failures several problems that the loaders
   accept without an error.
   `res$verdict` is `PASS`, `WARN` or `FAIL`. Each row of `res$findings` has
   `check`, `severity`, `detail`, `fix_tier` (A, B, C, or `NA` when there is
   nothing to fix) and `status_code`, the matching row of
   `gDRimport::get_exception_data()`. `type` overrides the detected kind of
   input (`"bench"`, `"prism"`, `"mae"`, `"pre_d300"`) and `instrument` the
   detected plate-reader format.

   For the tier A repairs, run it again with `fix = TRUE` and a new or empty
   `output_dir`, such as `gDR_input_fixed_<project_name>`. The repaired copies
   are validated again, so read the new `findings`; `fixes` lists what was
   changed, and `files$path` gives the copies. From then on, work on the copies.

   Repeat the following until the verdict is PASS or only judgment-call
   warnings remain: **triage the findings, fix the most severe blocking
   finding, validate again**. Read `references/FIX_CATALOG.md` for the action
   for each finding. Read it only when findings exist; it is not needed for a
   clean dataset.

   **A FAIL verdict stops processing:** do not run the script on files that
   have a FAIL finding. Repair them on copies after the user agrees, validate the
   copies again, and return each tier C finding to the user as a question that
   names the file and the values. A general instruction to decide without
   asking is not an answer to a tier C finding. When the request gives no answer
   and no user can reply (a script or a headless agent), process nothing: return the
   findings and the open questions as the result, in the reply and, if the task
   asks for deliverables in an output folder, in a file there. A WARN verdict
   does not stop processing (rule 7); report each warning.

   **If validating is all the user asked for, stop here** and give them the
   report: what was wrong, what was fixed, where the repaired copies are, and
   what needs a decision of the user. Do not go on to process.

3. **Take the processing script**, `scripts/gdr_process_input_data.R`, and
   write it to the working directory as
   `gdr_process_input_data_<project_name>.R`. Use it as it is; do not
   reimplement the pipeline.

4. **Parameterize the script.** Change only the `USER CONFIGURATION` block at
   the top: `project_name`, `manifest_file`, `template_files`, `results_files`,
   and `report_steps` or `output_dir` if the user asked for them. If the input
   was repaired, the file paths are those of the repaired copies. Leave
   everything below that block alone.

5. **Confirm.** Show the user the role assignment and the parameters of the
   run, and wait for approval. This is the last point at which a swapped role
   can be corrected at low cost.

6. **Run it.** This is a long job that prints nothing for long periods.
   Fitting in particular prints nothing until it returns, so a running job
   cannot be told apart from a stalled one by its output. Set a long timeout
   and do not stop the run because of the silence.
   Start `Rscript` with the library path of the R session in which packages
   were checked or installed (set `R_LIBS` to that session's
   `paste(.libPaths(), collapse = ":")`), and check that the `Loaded:` line
   the script prints names the expected versions. A plain `Rscript` can pick
   up older copies elsewhere on the path.

7. **Report what it produced.** The script prints the `.qs2` path, the
   plate-reader format it detected, the experiments, the drug and cell-line
   counts per experiment, the assay names, whether GR metrics are
   available, and the report pages if any were rendered. Pass those on as
   printed.

8. **Hand off.** Name the next step explicitly and give the path:
   `gdr_generate_plots_and_tables` for plots and tables, taking the `.qs2` as
   `mae_file`; or `gdr_data_manipulation` to merge or filter it first.

   **If the script reported GR metrics present, say so and recommend both
   normalizations** (`norm_types = c("RV", "GR")`) when handing over.
   Recommend and do not assume: both normalizations double the number of
   plots, so the choice belongs to the user when GR metrics are available.

## Completion criteria

- A question about the form of the input is answered from the documentation and
  the example files of gDR, and a user who builds templates by hand is told
  about `import_D300()` if a D300 file exists.
- The three file roles are confirmed with the user and not inferred.
- The input is validated before processing, and the reply reports the verdict,
  every repair, the location of the repaired copies and every open decision.
- If the user asked only to validate, the pipeline is not run.
- If a FAIL finding remains, the pipeline is not run and the reply holds the
  findings and the open questions.
- The script runs to completion and the `.qs2` file exists at the path that it
  printed.
- The reply states the output path, the experiments found, and the drug and
  cell line counts per experiment.
- The reply states whether GR metrics are present, because this determines what
  can be plotted downstream, and when they are present, recommends both
  normalizations for the next step.
- The reply names the next skill and the path to pass to it.

## Support

Direct questions, requests and problems with gDR or the gDR skills to the gDR
issue tracker, **https://github.com/gdrplatform/gDR/issues**. State this once
per conversation, when the first gDR skill runs, and again only when the user
asks for help or for the place to report a problem. Do not refer the user to
the issue tracker in place of completing the task.
