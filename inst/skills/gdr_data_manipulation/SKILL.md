---
name: gdr_data_manipulation
title: "gDR Data Manipulation"
description: >-
  Merges, filters and relabels drug-response datasets that already exist.
  Combines several MultiAssayExperiments into one with provenance, subsets by
  drug, cell line, tissue, mechanism of action or experiment type, and
  disambiguates colliding drug and cell line names, writing the result as a
  MultiAssayExperiment that the other gDR skills accept. Use for: merge,
  combine, join, pool or concatenate datasets or screens; filter, subset,
  restrict, keep or exclude cell lines, drugs, tissues, mechanisms of action or
  experiments; rename, relabel or disambiguate colliding drug or cell line
  names; reduce a screen before plotting. A request does not need to mention
  gDR or MAE: any request to combine or reduce drug-response data belongs to
  this skill. This skill operates on existing data. Building a dataset from raw
  plate files is gdr_process_input_data, and plotting is
  gdr_generate_plots_and_tables.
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
different `Gnumber`s, and a filter after the merge cuts the result down.

The result is written as a `.qs2` that `gdr_generate_plots_and_tables` can read.

This skill has no bundled script. The code for each operation is short and
depends on the request. The skill names the function for each operation and the
known failure modes; write the code for the request.

## Prerequisites

- **Packages.** Read `environment.yml` next to this file before running
  anything. Install each package that is missing or older than the version
  listed there, with `BiocManager::install()`, from Bioconductor (the release
  named under `sources:` or the development version) or from the GitHub
  organization named there.
- **One or more gDR-processed MAEs**, reachable as `.qs2` files by the time the
  operation runs. Building them is outside the scope of this skill. Use the
  files or objects that the user has provided.

## When to use

- The user wants to combine datasets: merge, join, concatenate, pool, "put
  these two together".
- The user wants less data than they have: filter, subset, restrict, drop,
  keep only, exclude.
- The user hits colliding or ambiguous names after a merge, or asks to rename
  or disambiguate drugs or cell lines.

Changing how a dataset was *fitted* (a different curve model, a synergy
metric that the pipeline does not compute) is `gdr_custom_fit`. It adds an
assay and does not change which rows and columns are present.

Use a different skill when there is nothing to manipulate yet:
`gdr_process_input_data` builds an MAE from raw plate files. Plotting the
result is `gdr_generate_plots_and_tables`; filtering only to restrict a report
uses the parameters of that skill and not this one.

**Time-course experiments are not supported.** No skill renders a merged or
filtered `time-course` experiment, because its growth rates are not stored in
the MAE. Refer these requests to `gdr_timecourse_analysis` and narrow its
inputs or its configuration file.

## Required parameters

- `mae_files`: one or more paths to gDR-processed MAEs saved as `.qs2`. More
  than one implies a merge.
- `output_file`: path for the resulting `.qs2`. Never overwrite an input.

## Optional parameters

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
| `experiments` | experiment name | none (names the MAE experiment) |

Merge options, passed to `gDRutils::merge_MAE()`:

- `additional_col_name`: column recording provenance. Default `"data_source"`,
  and its values are the **names of the input list** (see rule 2). It is written
  into the assay tables and not into `rowData` or `colData`, therefore it is not
  present there. The default is usually appropriate.
- `discard_keys`: metadata fields not to merge on. The default already covers
  `normalization_type`, `fit_source`, `record_id`, `isDay0`, `swap_sa`,
  `control_type`, `iso_level`, `conc_1`, `conc_2`, so the default is usually
  appropriate. **Do not shorten the default list.** A list that omits some of
  the default keys makes the merge fail with
  `length of 'dimnames' [1] not equal to array extent`, an error message that
  does not mention `discard_keys`. To change the list, start from the full
  default and add to it.
- `allow_mismatch`: default `FALSE`. The merge stops when the inputs
  contradict each other (step 3). **Never set it to `TRUE` unless the user has
  read the contradiction and agreed.** It turns a refusal into a warning, and
  the merged rows then carry one `fit_source` label for two different methods.
- `title`, `description`: free text stored on the merged result, in each
  experiment's `experiment_metadata` and not in the top-level `metadata()` of
  the MAE. Generated automatically when `NULL`: "Merged MAE: a + b", and a
  description that lists the original titles of the inputs.
- `source_name`, `source_id`: provenance strings, stored in the same
  `experiment_metadata` under `sources`. Default to
  `"merged_analysis"` and `"merged_dataset"`.

Relabel:

- `gDRutils::set_unique_identifiers(mae)` makes colliding drug and cell line
  names unique in every experiment. It takes only the MAE and has no options
  (rule 6).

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

1. **Resolve every column name through the identifiers.** gDR stores entity
   names in columns whose names come from configuration, not from the code.
   Read them with `gDRutils::get_env_identifiers()` and index by key:

   ```r
   idfs <- gDRutils::get_env_identifiers()
   idfs$drug_name       # default "DrugName"
   idfs$cellline_name   # default "CellLineName"
   idfs$cellline_tissue # default "Tissue"
   ```

   A hardcoded `"DrugName"` fails when the configured identifier differs from
   the default, and it fails silently: the filter matches nothing and the
   result is an empty experiment and not an error.

2. **Name the inputs of `merge_MAE()` and `merge_SE()`.** The names become the
   `data_source` values, so they are the provenance labels:

   ```r
   merge_MAE(list(screen_A = mae1, screen_B = mae2)) # labels screen_A, screen_B
   merge_MAE(list(mae1, mae2))                       # runs; labels are 1 and 2
   ```

   An input without a name is named by its position, so an unnamed list runs.
   Its `data_source` is then a bare number that says nothing about where the
   rows came from, and every table that carries `data_source` inherits that.
   Give each input a name that the user would recognize.

3. **A cell line in both inputs is pooled into one column, silently. Ask
   first.** Merging a dataset with a copy of itself, every `clid` shared, gives
   **as many columns as one copy, not twice as many**. Shared cell lines are not kept
   apart. Their data is nested together and `data_source` records the origin
   inside the assay table and not in `colData`. There is no warning.

   Both readings are legitimate and they answer different questions:

   | The user wants | Do this | Result |
   |---|---|---|
   | one cell line per column, screens **pooled** as replicates | nothing; merge as-is | shared lines collapse |
   | the same line **kept apart per screen**, to compare across them | suffix before merging (rule 7) | one column per line and screen |

   So when the inputs share cell lines, **stop and ask which one they mean**.
   Report the overlap count with the question. Defaulting to either choice
   selects a scientific question on behalf of the user, and the object gives no
   sign of which was chosen.

4. **Check for empty experiments after every filter.** A filter that removes
   everything from one experiment produces an MAE that looks fine and then
   fails downstream. Use `gDRutils::is_any_exp_empty(mae)` and
   `gDRutils::is_mae_empty(mae)`, and stop and report rather than writing an
   empty result.

5. **Validate before writing.** Run `gDRutils::validate_MAE()` on the result.
   If it fails, report the failure. Do not write the file and do not work
   around the validation.

6. **`set_unique_*` does not separate by source; it is for a different
   collision.** `set_unique_cl_names(se)` rewrites `CellLineName` to
   `"LineA (CL00001)"` when two *different* cell lines share a display name. It
   never touches `clid`, it knows nothing about which dataset a column came
   from, and on a screen with no duplicate names it changes nothing at all.
   Using it to keep screens apart gives no error
   and produces pooled data.

   They also take a `SummarizedExperiment` and not an MAE; passing an MAE fails.
   For MAE-level use `gDRutils::set_unique_identifiers(mae)`, or apply the
   per-SE functions through `gDRutils::MAEpply()`.

7. **Do not rename by editing a column, with one exception.** Renaming an
   entity means changing the values in the identifier column resolved per rule
   1, consistently across `rowData`, `colData` and the nested assay data.
   Editing one of those and not the others produces an MAE whose annotation
   disagrees with its data.

   The exception is **tagging cell lines by source immediately before a merge**,
   which is the only way to carry out the "keep apart" option of rule 3:

   ```r
   idfs <- gDRutils::get_env_identifiers()
   source_label <- "screen_A"  # the label of this input, as named in the list given to merge_MAE()
   for (e in names(MultiAssayExperiment::experiments(mae))) {   # never mae[[1]]
     cd <- SummarizedExperiment::colData(mae[[e]])
     for (id in c(idfs$cellline_name, idfs$cellline)) {
       cd[[id]] <- paste0(cd[[id]], "_", source_label)
     }
     SummarizedExperiment::colData(mae[[e]]) <- cd
   }
   ```

   Suffix **both** the name and the id: tagging only the name leaves the id
   saying the two are one cell line, and anything keyed on the id re-pools them.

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

11. **Iterate experiments by name, never by position.** gDR has three experiment
    types (`single-agent`, `combination` and `time-course`), and a dataset
    carries whichever it has. Co-dilution and co-treatment pairs are layouts of
    drug pairs inside `combination`, not experiments of their own; an object of
    an older release can still hold a `co-dilution` experiment. Indexing by
    position (`mae[[1]]`) errors on a single-agent-only dataset and silently
    skips the third experiment of one that has three. Always
    `for (e in names(MultiAssayExperiment::experiments(mae)))`.

    **Not `names(mae)`.** With the package loaded but not attached, as in
    `pkg::`-qualified code, it returns `NULL`: the loop runs zero times, nothing
    is tagged, and the merge pools silently. `experiments()` works either way.

## Execution

1. **Load.** Read each MAE and confirm each is a `MultiAssayExperiment`.
   Read it with `qs2::qs_read()`. When reading from a gDR report folder,
   **pin the version**
   (`<project>/v<N>/gDR_data/gDR_mae.qs2`) rather than `current`: a merge is an
   artifact someone re-runs, and `current` moves under it. Record which
   version each input came from, and report it in step 9. An object in the R session can be used directly.

2. **Inspect.** For each input report: experiment names, and per experiment the
   number of drugs and cell lines, plus the tissues and MoAs present. Drug
   annotation is `rowData(se)`, cell line annotation is `colData(se)`. This is
   what the user needs to choose what to keep.

3. **Check compatibility (merges only).** Before planning anything, run the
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

   - **`contradiction`**: the same `fit_source` in the same assay was made by
     different methods in different inputs (another fit function or solver).
     `merge_MAE()` and `merge_SE()` **stop** on it, with
     `the inputs contradict each other: ...` and the hint
     `merge anyway with allow_mismatch = TRUE`. Do not follow that hint
     without the agreement of the user: see "If any axis differs" below.
   - **`difference`**: everything else, such as other identifier columns (the merge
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
   | Experiments | `names(experiments(mae))` | An experiment only one input has keeps **only that input's cell lines** (see below) |
   | Assays | `assayNames(se)` per shared experiment (`report$assays` has it) | Assays missing from one input are padded with `NA` (see below) |
   | Cell lines | `unique(colData(se)[[idfs$cellline_name]])` | No overlap means a wider, sparser matrix. **Overlap means those lines pool into one column unless they are tagged (rule 3, ask the user)** |
   | Cell line annotation | `subtype`, `Tissue`, `ReferenceDivisionTime` for shared `clid`s | One input's values win, silently |
   | Drugs and batches | raw `rowData(se)[[idfs$drug]]`, suffixes included | `remove_drug_batch()` strips suffixes during the merge, so `G00000001.1-5` and `G00000001.2-1` silently become one entity |
   | Day 0 / GR | whether normalized data carries non-NA GR | GR analyses on the merge cover only part of it |
   | Concentrations | range per shared drug | Curves get fitted across inconsistent ranges |

   Besides shared cell lines (rule 3), two of these are silent in `merge_MAE()`:

   - A **missing experiment** is dropped from that input's contribution, so
     merging a single-agent-only dataset with a single-agent + combination one
     yields a combination experiment holding only the second input's cell
     lines, with no error and no warning.
   - A **missing assay** inside a shared experiment is filled with `NA` rather
     than refused.

   **If every axis matches**, say so in one line and go to step 4.

   **If any axis differs, stop and ask.** Name the axis, give the values on
   each side, say what merging would mean for later analysis, and offer the
   choices that exist: merge as-is and accept the mixture, filter one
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
   which names collide between inputs, because those names need
   disambiguation.

5. **Confirm.** Present the plan and wait for approval before writing anything.
   A wrong filter runs without an error and is costly to detect later. If
   step 3 raised a question, include the answer in the plan; do not proceed
   on an assumption about it.

6. **Run it.** `merge_MAE()` works through every assay of every experiment and
   prints nothing until it returns, so a running job cannot be told apart from
   a stalled one by its output. Set a long timeout and do not stop the run
   because of the silence.

   Keep the load, the merge and the write in one R session: the MAEs are tens
   of megabytes and re-reading them per step costs more than the operation.

   Then, in this order, because each step changes what the next one sees:

   - **Disambiguate first if merging.** Colliding names are easier to fix
     before the merge than after.
   - **Merge** with
     `gDRutils::merge_MAE(list(label1 = mae1, label2 = mae2), ...)`. A list,
     not separate arguments, and **named** (see rule 2). Use the dataset or
     screen names the user gave as the labels, since they become `data_source`.

     Pass `allow_mismatch` only if the user agreed to it in step 3 or 5. If the
     merge stops with `the inputs contradict each other`, go back to step 3.

     After the merge, each experiment keeps the compatibility report at
     `S4Vectors::metadata(merged[[e]])$merge_report` (the same tables as
     `merge_compatibility()`, plus `target_identifiers` and `allow_mismatch`),
     and every input's own provenance is under
     `S4Vectors::metadata(merged[[e]])$provenance$sources`, named like the
     input list. Use them in step 9 rather than recomputing.
   - **Filter.** In a gDR `SummarizedExperiment`, rows are treatments and
     columns are cell lines, so a drug filter is a row subset and a cell line
     filter is a column subset:

     ```r
     se <- mae[["single-agent"]]
     keep_rows <- SummarizedExperiment::rowData(se)[[idfs$drug_name]] %in% drugs
     keep_cols <- SummarizedExperiment::colData(se)[[idfs$cellline_name]] %in% cell_lines
     se <- se[keep_rows, keep_cols]
     ```

     **In `combination`, match every drug column and not only `drug_name`.** A
     drug can occur in the second drug column and not in the first, so
     filtering on the first column alone can empty the experiment without
     raising an error:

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
   dropped, collided, stripped of a batch suffix, or left as `unknown`, and
   for `unknown`, whether it was already that way in the inputs.

   Restate how each mismatch from step 3 was resolved, including every
   `difference` line the automatic check printed and whether `allow_mismatch`
   was used (and by whose decision), and identify every place where
   the result differs from what step 4 predicted, with the reason. A plan that
   states twelve rows and a result with twenty-four rows is correct when two
   durations explain it, and requires an explanation otherwise.

## Outputs

- The manipulated MAE at `output_file`, as `.qs2`.
- No plots and no tables. Those are produced by `gdr_generate_plots_and_tables`,
  which reads this file.

## Completion criteria

- The output `.qs2` file exists, is non-empty, and reads back as a
  `MultiAssayExperiment`.
- `validate_MAE()` passes on it and no experiment is empty.
- For a merge, every compatibility axis in Execution step 3 is reported as
  matching or differing, and where any axis differs, the user has been asked
  and the result reflects the answer.
- For a merge, the `merge_compatibility()` output is shown. A `contradiction`
  is put to the user, and `allow_mismatch = TRUE` is used only with the
  agreement of the user.
- Per experiment, rows and distinct drugs and cell lines are reported for
  before and after, and are consistent with the requested operations.
- Any divergence from the predicted counts is explained and not only stated.
- Every name used appears in the data.
- Anything dropped, collided, batch-stripped or left as `unknown` is stated
  and not resolved silently.

## Support

Direct questions, requests and problems with gDR or the gDR skills to the gDR
issue tracker, **https://github.com/gdrplatform/gDR/issues**. State this once
per conversation, when the first gDR skill runs, and again only when the user
asks for help or for the place to report a problem. Do not refer the user to
the issue tracker in place of completing the task.
