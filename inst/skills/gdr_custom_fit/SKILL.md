---
name: gdr_custom_fit
title: "gDR Custom Fit"
description: >-
  Fit a drug-response dataset with a model other than the pipeline's own.
  Takes a processed gDR MultiAssayExperiment, applies a fit function — one of
  the ready-made ones, or a function you supply — and writes the result to its
  own assay beside the pipeline's, with a provenance record that can refit it.
  Activate for: fit this with a different model, custom fitting function,
  apply_fit, Bliss or HSA synergy on an object I already have, MuSyC surface
  fit, a different curve model, add a metric to a dataset, refit with my own
  function, which fit functions are available, what models can I fit, which
  solver or optimiser does the fit use, fit with a different solver, use my
  own solver. The
  pipeline's own 3-parameter Hill fit is never disturbed. This
  skill changes an object you already have: building one from raw plate files is
  gdr_process_input_data, merging or
  filtering one is gdr_data_manipulation, and plotting one is
  gdr_generate_plots_and_tables. A full Incucyte growth-rate report is
  gdr_timecourse_analysis; use this skill instead only to apply a custom fit
  to a time-course object that already exists.
---

# gDR Custom Fit

## Overview

By default the processing pipeline fits one way: a 3-parameter Hill model,
with the upper asymptote fixed at 1, through `fit_SE()`. For a question that model
does not answer — a different curve shape, a response level it does not
report, a synergy metric it does not compute — `gDRutils::apply_fit()`
applies any function to an experiment and writes the result to an assay of
its own.

This skill is that call, with four things made mandatory because they are easy
to get wrong: the choice comes from the fit functions that actually exist, the
pipeline's `Metrics` assay is left alone, the fit is recorded so it can be
replayed, and the reply says which slices were fitted and which were not.

The input is a processed `.qs2`. The output is a new `.qs2` with one assay
added — nothing is imported, reprocessed or normalized.

## Prerequisites

- **Packages.** Before running anything, read `environment.yml` next to this
  file. Install each package that is missing or does not meet the version
  listed there with `BiocManager::install()`, from the Bioconductor release
  named under `sources:` (the development version until it is released), or from
  the GitHub organisation named there. The gDR packages on Bioconductor 3.24
  and earlier are too old for this skill.
- **A processed gDR MultiAssayExperiment saved as `.qs2`.** Building one is
  `gdr_process_input_data`. The user will often name something else — a screen
  name, an object already loaded in the session. Getting from that to an MAE on disk is
  yours to work out, and it is not a reason to refuse the request. Say which
  dataset version you loaded.

- **The catalogue is read with `gDRcore` loaded.** A fit function is listed
  only once the package that provides it has been loaded. The catalogue says
  whether each one can run here, in its `available` column. Offer only those
  that can — say which are unavailable here and offer the rest.

## When to Use

Use this skill when a dataset exists and the question is about **how it was
fitted**:

- "Give me the IC90 for this screen." / "I need IC75 and IC90, not just IC50."
- "Add Bliss and HSA scores to this object."
- "Run a MuSyC surface fit on these pairs."
- "I have my own fitting function — apply it to this screen."
- "What fit functions can I use on combination data?"
- "Fit these with the Morrison tight-binding equation I wrote."
- "Refit this with the standard model and compare, I think a curve is wrong."

Do **not** use it when:

- There is no processed object yet — that is `gdr_process_input_data`.
- The object needs merging or filtering first — that is
  `gdr_data_manipulation`, then come back.
- The full gDR report is wanted from the result — that is
  `gdr_generate_plots_and_tables`. It draws the pipeline's `Metrics` assay,
  not an assay this skill adds under its own name, so figures of the new
  assay come from gDRplots directly.
- A full Incucyte growth-rate report is wanted — that is
  `gdr_timecourse_analysis`. This skill fits a time-course object that already
  exists; it does not build one or produce that report.

## Required Parameters

| Parameter | Description |
|---|---|
| `mae_file` | Path to the processed MultiAssayExperiment, a `.qs2` |
| `experiment` | Which experiment in it to fit, e.g. `single-agent` |
| `fit_fn_name` **or** `fit_fn_file` | A name from the catalogue, or a file defining your own `fit_fn`. Exactly one |
| `output_assay` | Name for the new assay. Anything but a name already in use, unless the user asked for that. Name it for the model. Avoid `Metrics...` unless the function really returns that schema — a name claiming to be metrics will be read as if it were |
| `fit_source` | Label stamped on every output row, and half the upsert key. Name the analysis, not the function |
| `output_file` | Path for the result. Never the input |

## Optional Parameters

| Parameter | Default | Description |
|---|---|---|
| `summary_fn` | none | A second function called once per drug and cell line, over all the rows `fit_fn` produced — `musyc_summary_fn` is the worked example. Needs `summary_assay` |
| `summary_assay` | none | Assay for the summary rows. Required when `summary_fn` is set |
| `fit_args` | none | Extra arguments passed to `fit_fn` after the data — e.g. `list(levels = c(75, 90))` for IC75 and IC90. Recorded in the provenance, so prefer these to a closure |
| `merge` | `"merge"` | `"merge"` upserts on `fit_source`; `"replace"` overwrites the whole assay. See rule 1 |
| `solver` | the fit function's default | For a fit function with a `solver` argument: the name of a registered solver, the optimiser that finds the curve parameters. See rule 8 |
| `solver_file`, `solver_name`, `solver_description` | none | Only when the user asked to write a solver: a file defining `solver_fn`, registered for this run under that name and description. See rule 9 |

## Mandatory Rules

1. **Add an assay. Replace one only when the user asks in those words.** The
   default is a new name, and the pipeline's `Metrics` is left as it is.
   Writing into `Metrics` with `merge = "merge"` is legitimate — several
   `fit_source` values already coexist there — but `merge = "replace"` on
   `Metrics` discards the pipeline's own rows. That is recoverable, because
   `fit_SE()` records its recipe too, but a refit is only as good as what the
   recipe stored, and everything downstream reading `Metrics` changes under
   it. Say that before doing it.

2. **Offer what exists, not what you remember.** Read the catalogue from
   `gDRutils::get_fit_fns()` where that function is available, and otherwise
   from the list the script falls back to. Do not name a fit function from
   memory: they move between packages, and a name that was right in a
   document is not evidence it is installed here.

3. **The profile is looked up, not assumed.** `data_type` is a registered fit
   profile, and an experiment name is not guaranteed to be one. Resolve it
   against `gDRutils::get_fit_profiles()` and stop with that list when it does
   not match — an object from an older registered dataset can carry an
   experiment this release has no profile for.

4. **A function the user supplies is checked against a known answer first.**
   Run the reference fit for that data type through `apply_fit()` and
   reconcile it with what the pipeline already produced — the Hill fit against
   `Metrics` for single-agent data, Bliss against `scores` for combination.
   Only then run theirs. If the framework cannot reproduce the pipeline's own
   numbers, nothing it produces afterwards is trustworthy, and a wrong
   `fit_fn` does not raise an error: it returns plausible parameters. Where
   there is no reference for the data type, say so rather than let the check
   appear to have passed.

5. **Describe the function, so the provenance names a model.** A user-supplied
   `fit_fn` must be wrapped in `gDRutils::set_fit_fn_info()` with at least a
   `model` and a `description`. Without it the recipe records an anonymous
   closure, and in six months nobody can tell what was fitted.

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
   name in `solver` — not as a function in `fit_args`, which the script
   refuses. A function without a `solver` argument has no solver to choose;
   do not offer one. End the list with the option of
   writing their own solver — offer it, do not start it.

8. **A solver of their own is written only if they say yes.** Then guide
   them, and keep the solver in its own file:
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
   one has, and the `fit_source` values already present in `Metrics` — that
   last one tells the user what they are adding to.

2. **Resolve the profile** for the chosen experiment, per rule 3, and read its
   `input_assay`. Stop here if there is no profile, or if the input assay is
   absent.

3. **Offer the catalogue for that profile**, per rule 2, as a short table:
   name, what it models, and whether it can run here. Take it from the
   environment, not from this page — entries are added between releases. End
   the list with the option of supplying their own function. Once a function
   is chosen, offer its solvers per rule 7, and their own solver only per
   rule 8.

4. **If they supply their own function**, write it to its own file and show it
   to them before it runs. It must define `fit_fn`, take one `data.table` and
   return a named list, and carry `set_fit_fn_info()` metadata per rule 5. Do
   not inline it into the run script — the user has to be able to read, keep
   and correct it.

5. **Write `scripts/gdr_custom_fit.R`** to the working directory as
   `gdr_custom_fit_<fit_source>.R` and fill in **only** the
   `USER CONFIGURATION` block. Leave everything below that block alone; use
   the script as it is and do not reimplement it.

6. **Run it**: `Rscript gdr_custom_fit_<fit_source>.R`. The validation gate
   runs first for a supplied function. Fitting is quiet while it works, and a
   surface fit such as MuSyC is much slower than a curve fit, so give it a
   generous timeout and do not kill it on silence alone.
   Start `Rscript` with the library path of the R session in which packages
   were checked or installed (set `R_LIBS` to that session's
   `paste(.libPaths(), collapse = ":")`), and check that the `Loaded:` line
   the script prints names the versions you expect. A plain `Rscript` can pick
   up older copies elsewhere on the path.

7. **Report what it printed**: the output path, the assay added, the solver
   it used, the coverage table, the outcome by `fit_type`, the solver check
   for a solver of their own, and anything skipped. Pass on the reproducibility check as printed.
   Do not describe what the numbers mean.

## Definition of a Successful Response

- The user chose the fit function, and the response says which one and why it
  was available.
- For a fit function that takes a solver, the response names the solver used,
  says whether it was the default, and the user was offered the registered
  ones and the option of their own.
- A solver of their own was written only after they said yes, shown to them
  before it ran, and passed the known-curve check.
- The new `.qs2` exists at the path reported, and the input file is unchanged.
- The named assay is present, and `Metrics` is as it was unless the user asked
  otherwise.
- Coverage is stated: rows per slice, and every slice that produced none.
- A user-supplied function was reconciled against the reference first, or the
  response says plainly that no reference existed.
- The provenance entry is reported, with the model name it recorded.

## Where to get help

The first time a gDR skill runs in a conversation, tell the user **once** that
questions, requests and problems with gDR or the gDR skills go to
the gDR issue tracker, **https://github.com/gdrplatform/gDR/issues**. Say it again if they ask for
help, or where to report something.

Otherwise do not repeat it — including when another gDR skill runs later in
the same conversation.

Pointing at support is never a substitute for doing the work. If something is
in your way and you can get past it, do that.
