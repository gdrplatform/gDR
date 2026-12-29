# Using the gDR skills

This folder holds five skills for coding agents that analyze drug dose-response data in R with the gDR packages. The instructions are in the `SKILL.md` of each skill. Read the one that matches the request before running anything.

## Install the skills

A skill is a folder with an instruction file (`SKILL.md`), a package list (`environment.yml`) and, for four of the five, a script. gDR provides no function to install them. Copy the folders that are needed from the installed package into the skills directory of the agent:

- Claude Code: `.claude/skills/` in the analysis project, or `~/.claude/skills/` for every project.
- Other agents: the skills directory of that agent, or tell the agent to read the `SKILL.md` that matches the request.

The folder of an installed gDR is `system.file("skills", package = "gDR")`. Each skill lists the packages it needs, and where to install them from, in its `environment.yml`.

To give an agent this file as well, copy it to `AGENTS.md` in the analysis project. Claude Code reads `CLAUDE.md`: put the line `@AGENTS.md` in it.

## Which skill for which request

| The user wants to | Skill | It takes | It writes |
|---|---|---|---|
| process raw plate data, check or repair input files, learn what a manifest or template should look like | `gdr_process_input_data` | manifest, treatment templates, raw plate-reader files | a processed `MultiAssayExperiment` as `.qs2`; the path is printed |
| plots and tables of a processed dataset, the analysis report | `gdr_generate_plots_and_tables` | a processed `.qs2` | an output folder with the HTML report, plots, workbooks and CSVs; the parameterized script is written beside it |
| merge, filter or relabel datasets that already exist | `gdr_data_manipulation` | one or more processed `.qs2` | a new processed `.qs2`; a merge records where the rows came from |
| fit with another model or solver, add a metric to an object | `gdr_custom_fit` | a processed `.qs2` | a new `.qs2` with an assay added beside the pipeline's |
| growth rates per time window from live-cell imaging (Incucyte) | `gdr_timecourse_analysis` | manifest, templates, one export per plate | a report folder with tables and plots, and a time-course object |

A request does not need to mention gDR or MAE. A request to combine, reduce, refit, plot or process drug-response data belongs to one of these skills.

## How the skills hand over

```
raw plates --> gdr_process_input_data --> processed .qs2
                                            |--> gdr_data_manipulation (merge, filter, relabel) --> .qs2
                                            |--> gdr_custom_fit (another model) --> .qs2 with one more assay
                                            `--> gdr_generate_plots_and_tables --> plots and tables
Incucyte exports --> gdr_timecourse_analysis (its own report and object)
```

The processed `.qs2` is what passes from one skill to the next, and the output of `gdr_data_manipulation` or `gdr_custom_fit` can go to either of the others. The processing skill names the next step and the path to give it, and the custom-fit script prints the same. The plots and time-course skills end the chain. The report draws the pipeline's `Metrics` assay only: an assay added by `gdr_custom_fit` is drawn with gDRplots directly. The time-course object can be refitted with a function supplied by the user. The time-course analysis has two phases, a draft and the analysis, run with the same project name.

## What the five have in common

- **Use the gDR packages and do not reimplement them.** Figures come from gDRplots, extraction and identifiers from gDRutils, processing from gDRcore. Before writing code that touches a gDR object, list the functions and read their documentation: `sort(getNamespaceExports("gDRplots"))`, then `args()` or `?`. Fits and synergy scores come from gDR; another model goes through `gdr_custom_fit`.
- **Read `environment.yml` first** and install the packages that are missing or older than listed. Start `Rscript` with the library path of the session in which the packages were installed, and check the versions the script prints.
- **Ask, do not infer.** Which files are the manifest, the templates and the raw data, the project name and the choices that change the result are confirmed with the user, not guessed from file names. The skills wait for the answer, so in a run without a user (a script or a headless agent) put the answers in the request.
- **Inputs are not modified.** Results are written as new files and the reply gives their paths. Where a skill repairs input files it works on copies, says what it will change, and gets agreement first.
- **Report what the script or the functions printed.** Names, counts and paths come from their output, not from memory of the files. Do not describe what a plot or a number means unless asked.
- **Use the bundled script** where a skill has one (all but `gdr_data_manipulation`); it holds the order of the steps and the input checks. Long runs print nothing while they work: set a long timeout and do not stop a run because of the silence.
- **State once per conversation** that questions and problems with gDR go to https://github.com/gdrplatform/gDR/issues.

## Decisions that belong to the user

Do not make these for the user: the time windows and the normalization of a time-course analysis, whether cell lines or drugs shared by two datasets are pooled in a merge, a merge that continues despite a mismatch, and which normalization (RV or GR) to use when the data have both. Use only drug and cell line names that appear in the data. Enter time windows exactly as the user gave them.

## Experiment types

The packages read the type of each experiment from the experiment-type registry of gDRutils. The built-in types, as `gDRutils::get_experiment_types()` returns them (the first sentence of each description):

| Name | Key | Status | Normalizations | In the report | Description |
|---|---|---|---|---|---|
| `single-agent` | `sa` | live | RV, GR | yes | One drug per treatment; dose-response curve over one concentration series |
| `combination` | `combo` | live | RV, GR | yes | Two drugs per treatment; response over a concentration grid, co-treatment or dose-ratio series |
| `co-dilution` | `cd` | legacy | RV, GR | no | Legacy: keeps old objects and the golden objects valid; becomes the layout codilution inside combination |
| `time-course` | `time-course` | live | RV, GR | no | Live-cell imaging; cell counts over time |

A legacy type only keeps objects created earlier valid. Another readout, such as an enzyme assay, is registered for the R session with `gDRutils::register_experiment_type()`. Its help page and the section "Bring your own experiment type" of the gDRcore vignette on custom fitting register the same enzyme-inhibition type: key `ei`, normalization `EI` labelled "Enzyme activity (fraction of control)", metrics `ec50` (IC50) and `h` (Hill coefficient).

Processing does not detect a registered type yet, so its data go through these steps by hand:

1. A long table with one row per measurement and at least these columns: the row identifier (for example the compound), the column identifier (for example the target), `Concentration`, the response `x`, and `normalization_type` holding the id of a normalization that the record declares.
2. In the same session, register a fit profile that slices by `normalization_type` with `gDRutils::register_fit_profile()`, then the type. Both are lost when the session ends.
3. Build the experiment with `gDRutils::convert_dt_to_se()` into the `Averaged` assay, fit it with `gDRutils::apply_fit()` and check it with `gDRutils::validate_SE()`. The fit function returns `x_0`, `x_inf`, `ec50` and `h`, the columns the plots need.
4. Draw the curves with `gDRplots::plot_dose_response_sa()` and the metrics with `gDRplots::plot_boxplot_metric_sa()`, with `experiment_type` set, inside `gDRutils::with_identifiers()` that maps the drug and cell line roles to the two identifier columns.

The analysis report draws only the types marked "yes" above and stops on an MAE that has no experiment of those types.

## What the skills do not cover

- The plots and tables skill draws single-agent and combination experiments. A time-course experiment is drawn only by `gdr_timecourse_analysis`, which keeps its growth rates in tables and not in the object; `gdr_data_manipulation` does not take that object, and it can be refitted with a function supplied by the user.
- The standard path checks the class and structure of its inputs and not the content of the data. Run `gDRimport::validate_gdr_input()` on the plate files before processing, as Execution step 2 of `gdr_process_input_data` prescribes; the bundled script does not run it. Repairs go on copies and are agreed with the user. A FAIL verdict stops processing; without a user to answer, the findings and open questions are the result.

## When no skill fits

Use the packages directly and check each function before calling it: `gDRimport::validate_gdr_input()` for plate files, `gDR::import_data()` and `gDRcore::runDrugResponseProcessingPipeline()` to process, `gDRutils::convert_se_assay_to_dt()` to read an assay of an experiment as a table, `gDRutils::apply_fit()` to add a fit to an experiment, `gDR::run_report()` for the reports, and the functions listed by `sort(getNamespaceExports("gDRplots"))` for figures. Examples and public data: https://github.com/gdrplatform/gDRworkshops.
