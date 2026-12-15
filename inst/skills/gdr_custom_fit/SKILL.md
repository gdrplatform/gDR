---
name: gdr_custom_fit
title: "gDR Custom Fit"
description: >-
  Fits a drug-response dataset with a model other than the pipeline's own.
  Takes a processed gDR MultiAssayExperiment, applies a fit function (a
  ready-made one or one supplied by the user) and writes the result to a
  separate assay beside the pipeline's assays, with a provenance record that
  allows a refit. The pipeline's 3-parameter Hill fit is not modified. Use for:
  a different curve model, a custom fitting function, apply_fit(), Bliss or HSA
  synergy on an existing object, a MuSyC surface fit, an additional response
  metric, the list of available fit functions, the choice of solver or a
  user-written solver. This skill changes an object that already exists.
  Building one from raw plate files is gdr_process_input_data, merging or
  filtering is gdr_data_manipulation, and plotting is
  gdr_generate_plots_and_tables. A full Incucyte growth-rate report is
  gdr_timecourse_analysis; use this skill only to apply a custom fit to an
  existing time-course object.
---

# gDR Custom Fit

## Overview

By default the processing pipeline fits one way: a 3-parameter Hill model,
with the upper asymptote fixed at 1, through `fit_SE()`. For a question that model
does not answer (a different curve shape, a response level that it does not
report, a synergy metric that it does not compute), `gDRutils::apply_fit()`
applies any function to an experiment and writes the result to an assay of
its own.

This skill wraps that call and adds the following requirements: the fit
function is chosen from the registered catalog, the pipeline's `Metrics` assay
is not modified, the fit is recorded in the provenance so that it can be
repeated, and the reply states which slices were fitted and which were not. The
Mandatory rules section gives the complete list.

The input is a processed `.qs2`. The output is a new `.qs2` with one assay
added. Nothing is imported, reprocessed or normalized.

## Prerequisites

- **Packages.** Read `environment.yml` next to this file before running
  anything. Install each package that is missing or older than the version
  listed there, with `BiocManager::install()`, from Bioconductor (the release
  named under `sources:` or the development version) or from the GitHub
  organization named there.
- **A processed gDR MultiAssayExperiment saved as `.qs2`.** Building one is
  `gdr_process_input_data`. An object already in the R session can be saved
  with `qs2::qs_save()` first.
- **The catalog is read with `gDRcore` loaded.** A fit function is listed
  only once the package that provides it has been loaded. The catalog states
  in its `available` column whether each function can run in the current
  environment. Offer only the functions that can run, and state which are
  unavailable.

## When to use

Use this skill when a dataset exists and the question is about **how it was
fitted**:

- "Give me the IC90 for this screen." / "I need IC75 and IC90, not just IC50."
- "Add Bliss and HSA scores to this object."
- "Run a MuSyC surface fit on these pairs."
- "I have my own fitting function. Apply it to this screen."
- "What fit functions can I use on combination data?"
- "Fit these with the Morrison tight-binding equation I wrote."
- "Refit this with the standard model and compare, I think a curve is wrong."

Do **not** use it when:

- There is no processed object yet. Use `gdr_process_input_data`.
- The object needs merging or filtering first. Use `gdr_data_manipulation`,
  then return to this skill.
- The full gDR report is wanted from the result. Use
  `gdr_generate_plots_and_tables`. It draws the pipeline's `Metrics` assay and
  not an assay that this skill adds under its own name, so figures of the new
  assay come from gDRplots directly.
- A full Incucyte growth-rate report is wanted. Use
  `gdr_timecourse_analysis`. This skill fits a time-course object that already
  exists; it does not build one or produce that report.

## Required parameters

| Parameter | Description |
|---|---|
| `mae_file` | Path to the processed MultiAssayExperiment, a `.qs2` |
| `experiment` | Which experiment in it to fit, e.g. `single-agent` |
| `fit_fn_name` **or** `fit_fn_file` | A name from the catalog, or a file that defines a user-supplied `fit_fn`. Exactly one |
| `output_assay` | Name for the new assay. Any name that is not already in use, unless the user asked to reuse one. Name it for the model. Avoid names that start with `Metrics` unless the function returns that schema, because such a name is treated as the pipeline metrics schema |
| `fit_source` | Label stamped on every output row and part of the key on which `merge = "merge"` updates rows. Name the analysis, not the function |
| `output_file` | Path for the result. It must differ from the input |

## Optional parameters

| Parameter | Default | Description |
|---|---|---|
| `summary_fn` | none | A second function called once per drug and cell line, over all the rows `fit_fn` produced (`musyc_summary_fn` is the worked example). Needs `summary_assay` |
| `summary_assay` | none | Assay for the summary rows. Required when `summary_fn` is set |
| `fit_args` | none | Extra arguments passed to `fit_fn` after the data, for example `list(levels = c(75, 90))` for IC75 and IC90. Recorded in the provenance, so prefer these to a closure |
| `merge` | `"merge"` | `"merge"` upserts on `fit_source`; `"replace"` overwrites the whole assay. See rule 1 |
| `allow_metrics_replace` | `FALSE` | `merge = "replace"` on `Metrics` is refused unless this is `TRUE`. Set it only when the user asked for it. See rule 1 |
| `solver` | the fit function's default | For a fit function with a `solver` argument: the name of a registered solver, the optimizer that finds the curve parameters. See rule 7 |
| `solver_file`, `solver_name`, `solver_description` | none | Only when the user asked to write a solver: a file defining `solver_fn`, registered for this run under that name and description. See rule 8 |

## Mandatory rules

1. **Add an assay. Replace one only when the user explicitly requests the
   replacement.** The default is a new name, and the pipeline's `Metrics` is
   not modified. Writing into `Metrics` with `merge = "merge"` is legitimate,
   because several `fit_source` values can coexist there, but `merge = "replace"` on
   `Metrics` discards the pipeline's own rows, and everything reading
   `Metrics` changes with it. Say that before doing it; the script refuses it
   unless `allow_metrics_replace` is `TRUE`.

2. **Offer the fit functions that exist; do not rely on memory.** Read the
   catalog from `gDRutils::get_fit_fns()`. Do not name a fit function from
   memory: functions move between packages.

3. **Look up the profile; do not assume it.** `data_type` is a registered fit
   profile, and an experiment name is not guaranteed to be one. Resolve it
   against `gDRutils::get_fit_profiles()` and stop with that list when it does
   not match. An object made with another gDR release can carry an
   experiment for which the installed release has no profile.

4. **A function the user supplies is checked against a known answer first.**
   Run the reference fit for that data type through `apply_fit()` and
   reconcile it with what the pipeline already produced (the Hill fit's
   `xc50` against `Metrics` for single-agent data; for combination, Bliss
   against `scores`, where only the row counts are compared). Only then run
   the function of the user. If the framework cannot reproduce the pipeline's own
   numbers, nothing it produces afterwards is trustworthy, and a wrong
   `fit_fn` does not raise an error: it returns plausible parameters. Where
   there is no reference for the data type, state this; do not let the check
   appear to have passed.

5. **Describe the function, so the provenance names a model.** A user-supplied
   `fit_fn` must be wrapped in `gDRutils::set_fit_fn_info()` with at least a
   `model` and a `description`. Without it the recipe records an anonymous
   closure, and nobody can tell later what was fitted.

6. **Report coverage, because a partial assay looks exactly like a finished
   one.** Failures are skipped with a warning, not raised, so an assay can be
   written with whole slices missing and nothing in the object says so. Give
   the rows written per slice against the rows expected, and name every slice
   that produced none. A written row is not a fit that worked either: where
   the function reports `converged`, report how many rows came back `FALSE`
   and do not quote their parameters.

7. **Say which solver fits the curve, and offer the others.** A fit function
   with a `solver` argument hands each curve to a solver. Its default is
   `formals(fit_fn)$solver`; the registered solvers, with what each does and
   whether it can run here, are `gDRutils::get_solver_info()`. Say which one
   runs by default, offer the registered ones, and pass the user's choice by
   name in `solver`, and not as a function in `fit_args`, which the script
   refuses. A function without a `solver` argument has no solver to choose;
   do not offer one. End the list with the option of
   writing a solver; offer it and do not start it.

8. **Write a solver only when the user agrees.** Then guide the user, and
   keep the solver in its own file:
   - The contract is `gDRutils::solver_drc()`'s: `solver_fn(conc, x, model,
     control)`, where `model` carries `free`, `fixed` (`x_0` when it is
     fixed), `start`, `lower` and `upper`, and it returns
     `list(params = c(h =, x_inf =, x_0 =, ec50 =), rss =, converged =,
     message =)`. Show them `solver_drc` itself as the worked example. It
     fits the parameters within the bounds it is given; the model, its
     bounds and every metric stay the fit function's.
   - Write it to its own file, show it to them before it runs, and agree a
     `solver_name` and a `solver_description` that says what it does.
   - Pass it in `solver_file`, not `solver`. The script checks it on a
     noiseless known curve and stops if it does not recover it, then
     registers it for this run only.
   - Say that a registration lasts for the run, and that the provenance
     stores the solver as source code, so the reproducibility check cannot
     re-run it. Making it permanent means adding it to a package that calls
     `register_solver()`, which is outside this skill.

## Execution

1. **Load the object and say what is in it.** Experiments, the assays each
   one has, and the `fit_source` values already present in `Metrics`. The last
   item shows the user what is being added to.

2. **Resolve the profile** for the chosen experiment, per rule 3, and read its
   `input_assay`. Stop here if there is no profile, or if the input assay is
   absent.

3. **Offer the catalog for that profile**, per rule 2, as a short table:
   name, what it models, and whether it can run here. Take it from the
   environment and not from this page, because entries are added between releases. End
   the list with the option of supplying their own function. Once a function
   is chosen, offer its solvers per rule 7, and their own solver only per
   rule 8.

4. **If they supply their own function**, write it to its own file and show it
   to them before it runs. It must define `fit_fn`, take one `data.table` and
   return a named list, and carry `set_fit_fn_info()` metadata per rule 5. Do
   not inline it into the run script: the user must be able to read, keep
   and correct it.

5. **Write `scripts/gdr_custom_fit.R`** to the working directory as
   `gdr_custom_fit_<fit_source>.R` and fill in only the
   `USER CONFIGURATION` block. Leave everything below that block alone; use
   the script as it is and do not reimplement it.

6. **Run it**: `Rscript gdr_custom_fit_<fit_source>.R`. The validation gate
   runs first for a supplied function. Fitting is quiet while it works, and a
   surface fit such as MuSyC is much slower than a curve fit, so set a long
   timeout and do not stop the run because of the silence.
   Start `Rscript` with the library path of the R session in which packages
   were checked or installed (set `R_LIBS` to that session's
   `paste(.libPaths(), collapse = ":")`), and check that the `Loaded:` line
   the script prints names the expected versions. A plain `Rscript` can pick
   up older copies elsewhere on the path.

7. **Report what it printed**: the output path, the assay added, the model
   and the solver it used, the validation gate for a supplied function, the
   coverage table, the rows that did not converge or have an extrapolated
   `ec50`, the outcome by `fit_type`, the solver check for a solver of their
   own, and anything skipped. Pass on the reproducibility check as printed.
   Do not describe what the numbers mean.

## Completion criteria

- The user has chosen the fit function, and the response states which one was
  chosen and why it was available.
- For a fit function that takes a solver, the response names the solver used,
  states whether it was the default, and records that the user was offered the
  registered solvers and the option of a solver of their own.
- A solver written by the user is written only after the user agrees, is shown
  to the user before it runs, and passes the known-curve check.
- The new `.qs2` file exists at the reported path, and the input file is
  unchanged.
- The named assay is present, and `Metrics` is unchanged unless the user
  requested otherwise.
- Coverage is stated: rows per slice, and every slice that produced none.
- A user-supplied function is reconciled against the reference first, or the
  response states that no reference exists.
- The provenance entry is reported, with the model name that it recorded.

## Support

Direct questions, requests and problems with gDR or the gDR skills to the gDR
issue tracker, **https://github.com/gdrplatform/gDR/issues**. State this once
per conversation, when the first gDR skill runs, and again only when the user
asks for help or for the place to report a problem. Do not refer the user to
the issue tracker in place of completing the task.
