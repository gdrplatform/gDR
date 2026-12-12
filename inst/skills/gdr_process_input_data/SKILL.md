---
name: gdr_process_input_data
title: "gDR Process Input Data (raw plates to MAE)"
description: >-
  Turn raw drug-screen plate data into a processed gDR MultiAssayExperiment.
  Takes a manifest, treatment templates and raw plate-reader files — typically
  just uploaded — and runs the gDR processing pipeline over them: import, merge,
  identify the experiment types, normalize, average and fit dose-response
  curves. Saves the result as a .qs2 and reports the path, which is what
  gdr_generate_plots_and_tables and gdr_data_manipulation take as input.
  Also validates and repairs the input before processing, and will do that
  alone if that is all you want: check my data, is this dataset ready to
  import, what is wrong with my plate files, validate my manifest and
  templates, fix my input. Also helps prepare it: what a manifest or template
  should look like, and building templates from a D300 dispense file.
  Activate when someone has plate files and no processed object yet: process
  this screen, import these plates, build a dataset from my raw data, I have a
  manifest and templates, turn this EnVision export into something I can
  analyse. This is the start of the chain. Merging or filtering a processed
  one is gdr_data_manipulation; plots and tables are
  gdr_generate_plots_and_tables, which this skill hands off to.
---

# gDR Process Input Data

## Overview

Raw plate data to a processed `MultiAssayExperiment`. The gDR pipeline reads a
manifest, the treatment templates it points at, and the raw readings from the
plate reader; joins them into one long table; works out which experiment types
are present; and then normalizes, averages and fits dose-response curves for
each of them.

The output is a single `.qs2` file. That path is the deliverable — everything
downstream in the gDR skills takes it as input.

This skill is the start of the chain, and the only one that starts from raw
plate files rather than from a processed object.

## Prerequisites

- **Packages.** Before running anything, read `environment.yml` next to this
  file. Install each package that is missing or does not meet the version
  listed there with `BiocManager::install()`, from the Bioconductor release
  named under `sources:` (the development version until it is released), or from
  the GitHub organisation named there. The gDR packages on Bioconductor 3.24
  and earlier are too old for this skill.
- **The three input roles** — a manifest, one or more treatment templates, and
  one or more raw plate files — readable by the time the script runs. Where
  they come from is not this skill's concern; they are usually uploaded.

## When to Use

Use this skill when the user has raw plate data and no processed object yet:

- "Process this screen" / "import these plates" / "run the pipeline on this".
- "I have a manifest, templates and the EnVision export — can you build a
  dataset?"
- "Turn these files into something I can plot."
- "What does my manifest need to look like?" / "I have a D300 file, not
  templates." — see **Preparing the input** below.

Do **not** use it when:

- There is already a processed `.qs2` — merging or filtering it is
  `gdr_data_manipulation`, plots and tables are
  `gdr_generate_plots_and_tables`.

## Preparing the input

Users often arrive before their files are ready — asking what a manifest
should contain, or holding the output of a dispenser rather than templates.
Help with that first; it is cheaper than repairing a wrong upload.

**What the files should look like comes from gDR, not from you.** Answer from
the gDRimport vignette (the "Load data" and "Validate input data" sections,
also on gDRimport's pkgdown site) and from its example inputs, which are real
files the user can open and copy: `gDRimport::get_test_data()`,
`get_test_Tecan_data()` and `get_test_EnVision_data()`, with
`manifest_path()`, `template_path()` and `result_path()` giving the paths
inside each. `get_test_D300_data()` is shaped differently — a plain list
holding an example `.tdd` and its Gnumber mapping file, for 96- and 384-well
plates (`$f_96w$d300`, `$f_96w$Gnum`). Do not write a column-by-column
spec from memory: the loaders are the authority on what is accepted, and a spec
that drifts from them gets the user an upload that fails validation anyway.

**Offer the importers before anyone builds templates by hand.** gDRimport can
produce some of the input for the user:

- **A D300 dispense file** (`.tdd`) becomes the treatment templates through
  `gDRimport::import_D300(D300_file, destination_path, metadata_file, day0 = TRUE)`
  — one `.xlsx` per plate, plus a vehicle-only day-0 plate with `day0 = TRUE`.
  The `metadata_file` maps the D300 drug names to Gnumbers (`D300_Label`,
  `Gnumber`, as in `get_test_D300_data()$f_96w$Gnum`) and must list every fluid
  of the `.tdd`, the vehicle too, as `DMSO` → `vehicle` — check that before
  running. Without the file the vehicle comes out as a drug; with the vehicle
  left out, its wells lose the control label; a drug missing from it comes out
  as vehicle. None of these warns. That replaces the most error-prone file to
  build by hand. It makes templates only: the manifest and the raw plate files
  are still needed, and from there the run is the normal one below.
- **PRISM** level 5 or level 6 data goes through
  `convert_LEVEL5_prism_to_gDR_input()` or
  `convert_LEVEL6_prism_to_gDR_input()`, and **a single long table** through
  `load_long_table()`. Each returns the merged table the pipeline consumes
  rather than the three files, so the bundled script does not take them. Tell
  the user the route exists and that this skill does not run it yet; do not
  write your own processing to cover the gap (rule 4).

Which plate-reader formats are read is gDRimport's to say, through
`detect_file_format()` (rule 8), so do not list them here or to the user from
memory.

## Required Parameters

| Parameter | Type | Description |
|---|---|---|
| `project_name` | string | Label for the output folder `gDR_processing_<project_name>`. Non-empty, no whitespace or path separators |
| `manifest_file` | string (path) | One manifest file, `.xlsx` or `.tsv` |
| `template_files` | character vector | One or more treatment templates, `.xlsx` |
| `results_files` | character vector | One or more raw plate files, `.xlsx`, `.tsv` or `.csv` |

## Optional Parameters

| Parameter | Default | Description |
|---|---|---|
| `report_steps` | `integer(0)` | No report by default — only the processed object. `1` renders the import page, `2` the processing and quality-control page, `1:2` both. The processed object is the same either way. See rule 9 |
| `output_dir` | `"."` | Where the output folder is created |

## Mandatory Rules

These rules apply throughout all execution steps. Violating any of them
risks producing an MAE that is silently wrong or that later skills reject.

**Use the gDR packages; do not reimplement them.** Before writing code that
touches a gDR object, find the function that already does it: figures come from
`gDRplots`, extraction and identifiers from `gDRutils`, processing from
`gDRcore`. List and check before you write — `ls("package:gDRplots")`, then
`args()` or `?` for the signature. Loading these is slow, so allow for it
rather than giving up and writing your own.

1. **Confirm which file is which with the user.** Do not infer the manifest,
   the templates and the raw files from filenames. A template read as a
   manifest does not fail cleanly — it fails several stages later, with an
   error that points somewhere else entirely. Ask, and wait for an answer.

2. **Ask for `project_name`.** Do not infer it from a filename. Wait for an
   explicit answer before proceeding.

3. **Do not assume which experiment types are present.** The data decides.
   gDR supports **four** — `single-agent`, `combination`, `co-dilution` and
   `time-course` (`gDRutils::get_supported_experiments()`) — and a screen may
   hold any combination of them. The script runs
   `gDRcore::runDrugResponseProcessingPipeline()`, which handles whichever are
   found; report what it identified rather than what you expected.

4. **Run the bundled script rather than reimplementing the pipeline.** If you
   cannot obtain the script, solving that is fine; writing your own processing
   instead is not. The stage ordering and the pre-flight checks in it are the
   accumulated result of these runs going wrong.

5. **Report only names and numbers the script printed.** Drug counts, cell
   line counts, experiment names and the output path all come from its
   summary. Do not supplement them from memory of the input files.

6. **Never change the user's files without saying so first.** The validator
   only reads them. With `fix = TRUE` it copies them to a new `output_dir`
   and repairs the copies, so the uploads stay as they were. Show what will
   change and get agreement before applying it, and say where the repaired
   copies are afterwards. Repairs you make by hand (tier B) go on copies too.
   The fix catalog's three tiers are instructions, not
   suggestions: **A** is mechanical and safe, **B** you perform following
   convention with confirmation, **C** is surfaced for the user to decide and
   never silently changed — the right answer there depends on what the
   experiment was, which you cannot infer from the files.

7. **A warning is not a failure.** Validation reaching PASS, or leaving only
   judgment-call warnings the user has seen, is enough to process. Do not
   refuse a run over a warning the user has accepted, and do not invent fixes
   that are not in the catalog — report what you cannot resolve.

8. **Let the plate-reader format be detected; do not assume one.** The
   validator and the processing both call `gDRimport::detect_file_format()`
   on the first raw file, which is what gDR's own import does. Which formats
   exist is gDRimport's to know and changes when gDRimport changes, so ask it
   rather than naming a value. A wrong format surfaces as a low-level error
   such as `argument is of length zero`, not as a format complaint; the
   processing has no override, so a raw file the detection misreads is a
   finding to report, not something to force.

9. **No report unless the user asks for one.** Leave `report_steps` empty by
   default. Say once that a report of the import and of the processing and
   quality control is available if they want one, and set `report_steps` only
   when they say yes. The processed object is the same with or without it.

## Execution

1. **Gather the inputs.** Establish the three roles and `project_name` per
   rules 1 and 2. If the files were uploaded, the paths are in the attachment
   note on the user's message; otherwise find them. If the user has a D300
   file instead of templates, or is still asking what the files should
   contain, start from **Preparing the input**.

2. **Validate the input first, and fix what is wrong.** Run
   `gDRimport::validate_gdr_input()` over the input files, or the directory
   that holds them:

   ```r
   res <- gDRimport::validate_gdr_input(
     c(manifest_file, template_files, results_files),
     id_patterns = list(cellline = "^CL[0-9]+")
   )
   print(res)
   res$findings
   ```

   It calls the real `gDRimport` loaders, so its verdict is what the pipeline
   will do — and it reports as failures several problems the loaders let
   through without an error, which is how bad data otherwise passes silently.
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

   Then work the loop: **triage the findings, fix the top blocking one,
   re-validate**, until the verdict is PASS or only judgment-call warnings
   remain. For what to do with each finding, read `references/FIX_CATALOG.md`
   — only when there are findings, it is the repair manual and not needed on
   a clean dataset.

   **If validating is all the user asked for, stop here** and give them the
   report: what was wrong, what you fixed, where the repaired copies are, and
   what needs their decision. Do not go on to process.

3. **Take the processing script**, `scripts/gdr_process_input_data.R`, and
   write it to the working directory as
   `gdr_process_input_data_<project_name>.R`. Use it as it is; do not
   reimplement the pipeline.

4. **Parameterise it.** Change **only** the `USER CONFIGURATION` block at the
   top — `project_name`, `manifest_file`, `template_files`, `results_files`,
   and `report_steps` or `output_dir` if the user asked for them. If the input
   was repaired, the file paths are those of the repaired copies. Leave
   everything below that block alone.

5. **Confirm.** Show the user the role assignment and the parameters you are
   about to run with, and wait for approval. This is the last point at which a
   swapped role is cheap to fix.

6. **Run it.** This is a long job, and it is quiet for long stretches —
   fitting in particular prints nothing until it returns, so a run that is
   still working looks the same as one that has hung. Give it a generous
   timeout and do not kill it on silence alone.
   Start `Rscript` with the library path of the R session in which packages
   were checked or installed (set `R_LIBS` to that session's
   `paste(.libPaths(), collapse = ":")`), and check that the `Loaded:` line
   the script prints names the versions you expect. A plain `Rscript` can pick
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
   normalizations** — `norm_types = c("RV", "GR")` — when handing over.
   GR is only available because the screen included Day-0 plates, which is
   effort already spent; defaulting to relative viability alone quietly
   discards it. Recommend rather than assume: both normalizations double the
   number of plots, so it is the user's call once they know it is on offer.

## Definition of a Successful Response

- A question about what the input should look like was answered from gDR's
  documentation and example files, and a user building templates by hand was
  told about `import_D300()` if they have a D300 file.
- The three file roles were confirmed with the user, not inferred.
- The input was validated before processing, and the verdict was reported —
  including anything fixed, where the backups are, and anything left for the
  user to decide.
- If the user asked only to validate, the pipeline was not run.
- The script ran to completion and the `.qs2` exists at the path it printed.
- The reply states the output path, which experiments were found, and the
  drug and cell-line counts per experiment.
- Whether GR metrics are present is stated, since it decides what can be
  plotted downstream — and when they are, both normalizations are recommended
  for the next step rather than left to be discovered.
- The next skill is named, with the path to give it.

## Where to get help

The first time a gDR skill runs in a conversation, tell the user **once** that
questions, requests and problems with gDR or the gDR skills go to
the gDR issue tracker, **https://github.com/gdrplatform/gDR/issues**. Say it again if they ask for
help, or where to report something.

Otherwise do not repeat it — including when another gDR skill runs later in
the same conversation.

Pointing at support is never a substitute for doing the work. If something is
in your way and you can get past it, do that.
