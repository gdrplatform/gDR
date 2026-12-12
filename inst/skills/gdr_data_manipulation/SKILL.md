---
name: gdr_data_manipulation
title: "gDR Data Manipulation"
description: >-
  Merge, filter and relabel drug-response datasets that already exist.
  Combines several MultiAssayExperiments into one with provenance, subsets by
  drug, cell line, tissue, MoA or experiment type, and disambiguates colliding
  drug and cell line names, writing the result as an MAE the other gDR skills
  can consume. Activate for: merge, combine, join, pool or concatenate two
  datasets or screens; filter, subset, restrict, narrow, keep only, drop or
  exclude cell lines, drugs, tissues, MoAs or experiments; rename, relabel,
  deduplicate or disambiguate colliding drug or cell line names; cut a screen
  down before plotting it. Users will not usually say "gDR" or "MAE" — any
  request to combine or cut down drug-response data belongs here. This skill
  changes data you already have: building one from raw plate files is
  gdr_process_input_data, and plotting one is gdr_generate_plots_and_tables.
---

# gDR Data Manipulation

## Overview

Operations on gDR datasets that already exist, between loading them and
plotting them. Three jobs:

- **Merge** several `MultiAssayExperiment` objects into one, keeping track of
  which rows came from where.
- **Filter** down to the drugs, cell lines, tissues, MoAs or experiments of
  interest.
- **Relabel** entities whose names collide, which is what a merge usually
  creates.

They compose: merging two datasets is what produces duplicate `DrugName`s for
different `Gnumber`s, and filtering first is what makes a merge tractable.

The result is written as a `.qs2` that `gdr_generate_plots_and_tables` can read.

There is no bundled script. These operations are a handful of lines each, and
which lines depends entirely on the request — so this skill tells you which
function to reach for and what goes wrong, and you write the code.

## Prerequisites

- **Packages.** Before running anything, read `environment.yml` next to this
  file. Install each package that is missing or does not meet the version
  listed there with `BiocManager::install()`, from the Bioconductor release
  named under `sources:` (the development version until it is released), or from
  the GitHub organisation named there. The gDR packages on Bioconductor 3.24
  and earlier are too old for this skill.
- **One or more gDR-processed MAEs**, reachable as `.qs2` files by the time the
  operation runs. Building them is not this skill's concern, but finding them
  is: files already in this conversation come first, before anything you go
  looking for elsewhere. An object the user has already given you is the one
  they mean.

## When to Use

- The user wants to combine datasets: merge, join, concatenate, pool, "put
  these two together".
- The user wants less data than they have: filter, subset, restrict, drop,
  keep only, exclude.
- The user hits colliding or ambiguous names after a merge, or asks to rename
  or disambiguate drugs or cell lines.

Changing how a dataset was *fitted* — a different curve model, a synergy
metric the pipeline does not compute — is `gdr_custom_fit`. It adds an assay
rather than changing which rows and columns are there.

Use a different skill when there is nothing to manipulate yet:
`gdr_process_input_data` to build an MAE from raw plate files.
Plotting the result is `gdr_generate_plots_and_tables` — filtering purely to restrict a
report is that skill's own parameters, not this one.

**Not `time-course` experiments.** Nothing renders one, and its growth rates
are not in the MAE, so a merged or filtered copy cannot be drawn. Send those
back to `gdr_timecourse_analysis` and narrow its inputs or config.

## Required Parameters

- `mae_files` — one or more paths to gDR-processed MAEs saved as `.qs2`. More
  than one implies a merge.
- `output_file` — path for the resulting `.qs2`. Never overwrite an input.

## Optional Parameters

Filter axes. Each accepts names that appear in the data; leave unset to keep
everything.

| Parameter | Filters on | Identifier key |
|---|---|---|
| `drugs` | drug name | `drug_name` |
| `drug_ids` | drug identifier | `drug` |
| `cell_lines` | cell line name | `cellline_name` |
| `cell_line_ids` | cell line identifier | `cellline` |
| `tissues` | tissue | `cellline_tissue` |
| `moas` | mechanism of action | `drug_moa` |
| `experiments` | experiment name | — (names the MAE experiment) |

Merge options, passed to `gDRutils::merge_MAE()`:

- `additional_col_name` — column recording provenance. Default `"data_source"`,
  and its values are the **names of the input list** (see rule 2). It is written
  into the assay tables, not into `rowData` or `colData`, so do not go looking
  for it there. It is honoured: ask for `"src_custom"` and the assay tables
  have a `src_custom` column. The default is usually what the user wants,
  since later skills expect `data_source`.
- `discard_keys` — metadata fields not to merge on. The default already covers
  `normalization_type`, `fit_source`, `record_id`, `isDay0`, `swap_sa`,
  `control_type`, `iso_level`, `conc_1`, `conc_2`, which is why the default is
  usually right. **Do not shorten it.** It is passed through, but a list that
  leaves out some of the default keys fails the merge with
  `length of 'dimnames' [1] not equal to array extent`, which says nothing
  about `discard_keys`. If a value is needed, start
  from the full default and add to it.
- `allow_mismatch` — default `FALSE`: the merge stops when the inputs
  contradict each other (step 3). **Never set it to `TRUE` unless the user has
  read the contradiction and agreed.** It turns a refusal into a warning, and
  the merged rows then carry one `fit_source` label for two different methods.
- `title`, `description` — free text stored on the merged result. These arrive
  as well: they land in each experiment's
  `experiment_metadata`, not the MAE's top-level `metadata()`, which is where
  you would look first and find nothing. Auto-generated when `NULL` —
  "Merged MAE: a + b", and a description that lists the inputs' original
  titles.
- `source_name`, `source_id` — provenance strings, stored in the same
  `experiment_metadata` under `sources`. Default to
  `"merged_analysis"` and `"merged_dataset"`.

Relabel options:

- `disambiguate` — one of `drugs`, `cell_lines`, `both`, `none`.

## Mandatory Rules

These rules apply throughout all execution steps. Violating any of them
risks producing an MAE that is silently wrong or that later skills reject.

**Use the gDR packages; do not reimplement them.** Before writing code that
touches a gDR object, find the function that already does it: figures come from
`gDRplots`, extraction and identifiers from `gDRutils`, processing from
`gDRcore`. List and check before you write — `ls("package:gDRplots")`, then
`args()` or `?` for the signature. Loading these is slow, so allow for it
rather than giving up and writing your own.

1. **Resolve every column name through the identifiers.** gDR stores entity
   names in columns whose names come from configuration, not from the code.
   Read them with `gDRutils::get_env_identifiers()` and index by key:

   ```r
   idfs <- gDRutils::get_env_identifiers()
   idfs$drug_name       # currently "DrugName"
   idfs$cellline_name   # currently "CellLineName"
   idfs$cellline_tissue # currently "Tissue"
   ```

   Hardcoding `"DrugName"` works until it does not, and it fails silently —
   the filter matches nothing and the result is an empty experiment rather than
   an error.

2. **Name the inputs of `merge_MAE()` and `merge_SE()`.** The names become the
   `data_source` values, so they are the provenance labels, not decoration:

   ```r
   merge_MAE(list(screen_A = mae1, screen_B = mae2)) # labels screen_A, screen_B
   merge_MAE(list(mae1, mae2))                       # runs; labels are 1 and 2
   ```

   An input without a name is named by its position, so an unnamed list runs.
   Its `data_source` is then a bare number that says nothing about where the
   rows came from, and every table that carries `data_source` inherits that.
   Give each input a name the user would recognise.

3. **A cell line in both inputs is pooled into one column, silently. Ask
   first.** Merging a dataset with a copy of itself, every `clid` shared, gives
   **as many columns as one copy, not twice as many**. Shared cell lines are not kept
   apart — their data is nested together and `data_source` records the origin
   inside the assay table, not in `colData`. There is no warning.

   Both readings are legitimate and they answer different questions:

   | The user wants | Do this | Result |
   |---|---|---|
   | one cell line per column, screens **pooled** as replicates | nothing — merge as-is | shared lines collapse |
   | the same line **kept apart per screen**, to compare across them | suffix before merging (rule 6) | one column per line × screen |

   So when the inputs share cell lines, **stop and ask which one they mean**.
   Report the overlap count when you ask. Defaulting to either is choosing a
   scientific question on the user's behalf, and the object gives no sign of
   which was chosen.

4. **Check for empty experiments after every filter.** A filter that removes
   everything from one experiment produces an MAE that looks fine and then
   fails downstream. Use `gDRutils::is_any_exp_empty(mae)` and
   `gDRutils::is_mae_empty(mae)`, and stop and report rather than writing an
   empty result.

5. **Validate before writing.** Run `gDRutils::validate_MAE()` on the result.
   If it fails, report the failure — do not write the file and do not work
   around the validation.

6. **`set_unique_*` does not separate by source — it is for a different
   collision.** `set_unique_cl_names(se)` rewrites `CellLineName` to
   `"HCC827 (CL1234)"` when two *different* cell lines share a display name. It
   never touches `clid`, it knows nothing about which dataset a column came
   from, and on a screen with no duplicate names it changes nothing at all.
   Reaching for it to keep screens apart gives no error
   and pooled data.

   They also take a `SummarizedExperiment`, not an MAE — passing an MAE fails.
   For MAE-level use `gDRutils::set_unique_identifiers(mae)`, or apply the
   per-SE functions through `gDRutils::MAEpply()`.

7. **Do not rename by editing a column — with one exception.** Renaming an
   entity means changing the values in the identifier column resolved per rule
   1, consistently across `rowData`, `colData` and the nested assay data.
   Editing one of those and not the others produces an MAE whose annotation
   disagrees with its data.

   The exception is **tagging cell lines by source immediately before a merge**,
   which is how rule 3's "keep apart" is done and the only way to do it:

   ```r
   for (e in names(MultiAssayExperiment::experiments(mae))) {   # never mae[[1]]
     cd <- SummarizedExperiment::colData(mae[[e]])
     cd$CellLineName <- paste0(cd$CellLineName, "_", source_id)
     cd$clid         <- paste0(cd$clid,         "_", source_id)
     SummarizedExperiment::colData(mae[[e]]) <- cd
   }
   ```

   This is consistent, not a half-rename: the merge flattens through `colData`,
   so both columns travel together into the merged object. Suffix **both** even
   though either alone separates the columns — tagging only the name leaves
   `clid` asserting the two are the same cell line, so the object contradicts
   itself and anything keying on `clid` re-pools them.

8. **Name guard.** Only use drug, cell line, tissue and MoA names that appear
   in the data. Never invent or assume names. If the user names something
   absent, say so and show what is available.

9. **Do not fabricate annotation.** A merge can leave `unknown` fills where the
   inputs disagreed. Report those rather than filling them in. Re-annotating is
   `gDRcore::annotate_mae_with_drug()` / `annotate_mae_with_cell_line()`, which
   need a real annotation table.

10. **Report rows and distinct entities separately, before and after.** They
    diverge: an SE row is a drug **and a `Duration`**, so merging two datasets
    run at different durations doubles the row count without adding a drug.
    Give both numbers, or a correct merge looks like duplication.

11. **Iterate experiments by name, never by position.** gDR has four experiment
    types — `single-agent`, `combination`, `co-dilution`, `time-course` — and a
    dataset carries whichever it has. `mae[[1]]` / `mae[[2]]` is the shape
    hand-written merge scripts take; it errors on a single-agent-only dataset
    and silently skips the third experiment of one that has three. Always
    `for (e in names(MultiAssayExperiment::experiments(mae)))`.

    **Not `names(mae)`.** Measured: with the package loaded but not
    *attached* — which is what `pkg::`-qualified code gives you — `names(mae)`
    returns `NULL`, so the loop runs zero times, nothing is tagged, and the
    merge pools. That is the exact failure rule 3 exists to prevent, arriving
    silently. Going through `experiments()` works either way.

## Execution

1. **Load.** Read each MAE and confirm each is a `MultiAssayExperiment`.
   Read it with `qs2::qs_read()`. When reading from a gDR report folder,
   **pin the version**
   (`<project>/v13/gDR_data/gDR_mae.qs2`) rather than `current`: a merge is an
   artifact someone re-runs, and `current` moves under it. Record which
   version each input came from, and report it in step 9. If the user named something else — a
   screen name, an object in the session — getting from that to an MAE on disk
   is yours to work out, and it is not a reason to refuse the request.

2. **Inspect.** For each input report: experiment names, and per experiment the
   number of drugs and cell lines, plus the tissues and MoAs present. Drug
   annotation is `rowData(se)`, cell line annotation is `colData(se)`. This is
   what the user needs to choose what to keep.

3. **Check compatibility — merges only.** Before planning anything, run the
   automatic check, then compare the inputs on the axes it does not cover.

   **Automatic check.** For every experiment that more than one input has
   (iterate by name, rule 11), print what `gDRutils::merge_compatibility()`
   finds. Give it the same **named** list the merge will get (rule 2):

   ```r
   for (e in shared_experiments) {
     # maes is the named list; only the inputs that have this experiment
     has_e <- Filter(function(m) e %in% names(MultiAssayExperiment::experiments(m)), maes)
     report <- gDRutils::merge_compatibility(
       lapply(has_e, function(m) m[[e]])
     )
     cat("Experiment", e, "\n"); print(report)
   }
   ```

   `print()` shows one line per finding as `[severity] topic: detail`, or
   `no differences`. The object is a list of tables (`identifiers`, `assays`,
   `normalization_types`, `fit_recipes`, `fit_parameters`, `versions`, `issues`);
   `report$issues` has the columns `severity`, `topic`, `detail`. Report every
   line to the user. There are two severities:

   - **`contradiction`** — the same `fit_source` in the same assay was made by
     different methods in different inputs (another fit function or solver).
     `merge_MAE()` and `merge_SE()` **stop** on it, with
     `the inputs contradict each other: ...` and the hint
     `merge anyway with allow_mismatch = TRUE`. Do not take that hint on your
     own: see "If any axis differs" below.
   - **`difference`** — everything else: other identifier columns (the merge
     renames them to the first input's), a missing assay, other normalization
     types, the same method with other settings (for example another
     concentration range) or another package version, an input without
     provenance. The merge goes ahead, so these are for the user to know about.

   An input that is itself the result of an earlier merge brings no recipes to
   this check (they sit under its `provenance$sources`), so a contradiction
   hidden in one is not caught. With the default `additional_col_name` such an
   input does not merge at all: `x has duplicated column name [data_source]`.
   To combine three or more datasets, put them all in one named list instead of
   merging in stages.

   **Manual axes.** `merge_compatibility()` does not look at the rows below
   except Assays. Compare the inputs on each and state, for each, whether they
   **match** or **differ**:

   | Axis | How to read it | What differing means |
   |---|---|---|
   | `Duration` | `unique(rowData(se)[[idfs$duration]])` | The same drug becomes two rows, and every merged metric mixes treatment times |
   | Experiments | `names(experiments(mae))` | An experiment only one input has keeps **only that input's cell lines** — see below |
   | Assays | `assayNames(se)` per shared experiment (`report$assays` has it) | Assays missing from one input are padded with `NA` — see below |
   | Cell lines | `unique(colData(se)[[idfs$cellline_name]])` | No overlap means a wider, sparser matrix. **Overlap means those lines pool into one column unless you tag them — rule 3, ask the user** |
   | Cell line annotation | `subtype`, `Tissue`, `ReferenceDivisionTime` for shared `clid`s | One input's values win, silently |
   | Drugs and batches | raw `rowData(se)[[idfs$drug]]`, suffixes included | `remove_drug_batch()` strips suffixes during the merge, so `G00000001.1-5` and `G00000001.2-1` silently become one entity |
   | Day 0 / GR | whether normalized data carries non-NA GR | GR analyses on the merge cover only part of it |
   | Concentrations | range per shared drug | Curves get fitted across inconsistent ranges |

   Three of these are silent in `merge_MAE()` and will not announce themselves:

   - **Shared cell lines pool.** The most consequential one, and rule 3's
     subject. Report the overlap count and ask.

   - A **missing experiment** is dropped from that input's contribution, so
     merging a single-agent-only dataset with a single-agent + combination one
     yields a combination experiment holding only the second input's cell
     lines — no error, no warning.
   - A **missing assay** inside a shared experiment is filled with `NA` rather
     than refused.

   **If every axis matches**, say so in one line and go to step 4.

   **If any axis differs, stop and ask.** Name the axis, give the values on
   each side, say what merging would mean for later analysis, and offer the
   choices that actually exist — merge as-is and accept the mixture, filter one
   input down to the common subset first, merge only the shared experiments, or
   not merge at all. Do not pick for the user and do not default to merging
   because it is what they asked for: a merge across conditions is a
   scientific decision, and only they can make it.

   **A `contradiction` is the sharpest case.** Merging anyway
   (`allow_mismatch = TRUE`) puts rows made by two different methods under one
   `fit_source` label, and nothing in the result says which row is which. The
   choices are: merge with `allow_mismatch = TRUE` and accept that, refit one
   input with the other's method first (`gdr_custom_fit`), merge only the
   inputs that agree, or not merge. Quote the `detail` line, say which inputs
   disagree, and wait. Never retry with `allow_mismatch = TRUE` because the
   first attempt stopped.

4. **Plan.** State the operations in order, and for a filter state what will be
   removed, by count and by name where the list is short. For a merge, report
   which names collide between inputs — those are what will need
   disambiguating.

   When predicting the merged size, remember a row is a drug **and a
   `Duration`** (rule 10), so inputs that differ there give twice the rows for
   the same drugs.

5. **Confirm.** Present the plan and wait for approval before writing anything.
   A wrong filter is cheap to run and expensive to notice later. If step 3
   raised a question, this is where the answer gets folded in — do not proceed
   on an assumption about it.

6. **Run it.** Give it a generous timeout. Whole-dataset merges have been killed
   mid-run, having printed nothing and written nothing — `merge_MAE()` works
   through every assay of every experiment and is silent until it returns, so
   a run that is still working looks identical to one that has hung. How long
   it takes depends on the datasets, so raise the timeout rather than
   predicting it, and do not kill it on silence alone.

   Keep the load, the merge and the write in one cell, or in cells of one
   kernel: the MAEs are tens of megabytes and re-reading them per step costs
   more than the operation.

   Then, in this order, because each step changes what the next one sees:

   - **Disambiguate first if merging.** Colliding names are easier to fix
     before the merge than after.
   - **Merge** with
     `gDRutils::merge_MAE(list(label1 = mae1, label2 = mae2), ...)`. A list,
     not separate arguments, and **named** — see rule 2. Use the dataset or
     screen names the user gave as the labels, since they become `data_source`.

     Do not pass `allow_mismatch` here unless the user agreed to it in step 3
     or 5. If the merge stops with `the inputs contradict each other`, that is
     step 3's contradiction arriving late: report it and ask, do not retry.

     After the merge, each experiment keeps the compatibility report at
     `S4Vectors::metadata(merged[[e]])$merge_report` (the same tables as
     `merge_compatibility()`, plus `target_identifiers` and `allow_mismatch`),
     and every input's own provenance is under
     `S4Vectors::metadata(merged[[e]])$provenance$sources`, named like the
     input list. Use them in step 9 rather than recomputing.

     Merging strips drug batch suffixes: `remove_drug_batch()` turns
     `G00000001.1-5` into `G00000001`. Step 3 is where that gets checked and
     raised; here, just do not undo it.
   - **Filter.** In a gDR `SummarizedExperiment`, rows are treatments and
     columns are cell lines, so a drug filter is a row subset and a cell line
     filter is a column subset:

     ```r
     se <- mae[["single-agent"]]
     keep_rows <- SummarizedExperiment::rowData(se)[[idfs$drug_name]] %in% drugs
     keep_cols <- SummarizedExperiment::colData(se)[[idfs$cellline_name]] %in% cell_lines
     se <- se[keep_rows, keep_cols]
     ```

     **In `combination`, match every drug column, not just `drug_name`.** A
     drug can sit in `DrugName_2` — `drug_021` in `finalMAE_combo_matrix_small`
     has 0 rows as `DrugName` and 3 as `DrugName_2` — so filtering on the
     first column alone empties the experiment without raising anything:

     ```r
     drug_cols <- intersect(
       unlist(idfs[c("drug_name", "drug_name2", "drug_name3")]),
       names(SummarizedExperiment::rowData(se))
     )
     keep_rows <- Reduce(`|`, lapply(drug_cols, function(col)
       SummarizedExperiment::rowData(se)[[col]] %in% drugs))
     ```

     To filter on a field that is nested inside the assay rather than present
     in `rowData` or `colData`, promote it first with
     `gDRutils::promote_fields()`.

   - **Standardize.** `gDRutils::standardize_mae()` on the result.

7. **Validate** with `gDRutils::validate_MAE()`, and check rule 4's empty-
   experiment conditions. Report any failure instead of writing.

8. **Write** to `output_file` with `qs2::qs_save()`.

9. **Report** the output path, and per experiment the **rows and the distinct
   drugs and cell lines**, before and after (rule 10). Then anything that was
   dropped, collided, stripped of a batch suffix, or left as `unknown` — and
   for `unknown`, whether it was already that way in the inputs.

   Restate how each mismatch from step 3 was resolved, including every
   `difference` line the automatic check printed and whether `allow_mismatch`
   was used (and by whose decision), and call out anywhere
   the result differs from what step 4 predicted, with the reason. A plan that
   said twelve rows and a result with twenty-four is fine if the cause is two
   durations, and alarming if it is not explained.

## Outputs

- The manipulated MAE at `output_file`, as `.qs2`.
- No plots and no tables. Those are `gdr_generate_plots_and_tables`, which reads this
  file.

## Definition of a Successful Response

- The output `.qs2` exists, is non-empty, and reads back as a
  `MultiAssayExperiment`.
- `validate_MAE()` passes on it and no experiment is empty.
- For a merge, every compatibility axis in Execution step 3 is reported as
  matching or differing — and where any differed, the user was asked and their
  answer is what the result reflects.
- For a merge, the `merge_compatibility()` output was shown. A `contradiction`
  was put to the user, and `allow_mismatch = TRUE` was used only with their
  agreement.
- Per experiment, rows and distinct drugs and cell lines are reported for
  before and after, and are consistent with the operations requested.
- Any divergence from the predicted counts is explained, not just stated.
- Every name used appears in the data.
- Anything dropped, collided, batch-stripped or left as `unknown` is stated
  rather than quietly resolved.

## Where to get help

The first time a gDR skill runs in a conversation, tell the user **once** that
questions, requests and problems with gDR or the gDR skills go to
the gDR issue tracker, **https://github.com/gdrplatform/gDR/issues**. Say it again if they ask for
help, or where to report something.

Otherwise do not repeat it — including when another gDR skill runs later in
the same conversation.

Pointing at support is never a substitute for doing the work. If something is
in your way and you can get past it, do that.
