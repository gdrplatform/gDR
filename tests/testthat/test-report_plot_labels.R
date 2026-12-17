# The report plots take the unit of each drug from the unit columns of their tables and the label of the
# response from the experiment type, and the report names what it assumes and what it leaves out.

# The units stored for the drugs of an experiment and its tables with the unit columns.
# `by_drug` names the unit of each drug by its identifier; the other drugs have `unit`.
.unit_tables <- function(se, assays, unit = "uM", by_drug = NULL) {
  row_data <- SummarizedExperiment::rowData(se)
  slots <- intersect(c("Gnumber", "Gnumber_2"), names(row_data))
  ids <- unique(as.character(unlist(lapply(slots, function(slot) row_data[[slot]]))))
  units <- stats::setNames(rep(unit, length(ids)), ids)
  units[names(by_drug)] <- by_drug
  se <- gDRutils::set_drug_units(se, units)
  stats::setNames(lapply(assays, function(assay) {
    gDRutils::convert_se_assay_to_dt(se, assay, unify_metadata = TRUE, merge_additional_variables = TRUE,
                                     include_units = TRUE)
  }), assays)
}

# The code of the first R chunk `name` of a template, with its whisker tags filled from `data`.
.template_chunk <- function(file, name, data = list()) {
  path <- system.file("report_templates", file, package = "gDR")
  testthat::skip_if(path == "", paste("template not installed:", file))
  lines <- readLines(path, warn = FALSE)
  open <- grep(sprintf("^```\\{r %s[,}]", name), lines)[[1]]
  close <- which(lines == "```" & seq_along(lines) > open)[[1]]
  whisker::whisker.render(paste(lines[(open + 1L):(close - 1L)], collapse = "\n"), data)
}

# The calls of the functions `fns` in the R chunks of a template, direct ones and those where the function
# is handed to pmap(), lapply() and the like; each as list(fn, args) with the names of the arguments. The
# whisker tags are dropped (sections) or replaced by a literal.
.call_sites <- function(file, fns) {
  path <- system.file("report_templates", file, package = "gDR")
  testthat::skip_if(path == "", paste("template not installed:", file))
  lines <- readLines(path, warn = FALSE)
  fence <- grepl("^\\s*```", lines)
  chunk <- cumsum(fence)
  code <- lines[chunk %in% chunk[fence & grepl("^\\s*```\\{r", lines)] & !fence]
  code <- gsub("\\{\\{\\{?[^}]+\\}?\\}\\}", "TRUE", code[!grepl("^\\s*\\{\\{[#^/][^}]*\\}\\}\\s*$", code)])
  sites <- list()
  visit <- function(e) {
    if (!is.call(e)) {
      return(invisible(NULL))
    }
    parts <- as.list(e)
    arg_names <- names(parts)
    if (is.null(arg_names)) {
      arg_names <- rep("", length(parts))
    }
    if (is.symbol(e[[1]]) && as.character(e[[1]]) %in% fns) {
      sites[[length(sites) + 1L]] <<- list(fn = as.character(e[[1]]), args = arg_names[-1])
    } else {
      handed <- vapply(parts[-1], function(p) is.symbol(p) && as.character(p) %in% fns, logical(1))
      for (i in which(handed) + 1L) {
        sites[[length(sites) + 1L]] <<- list(fn = as.character(parts[[i]]), args = arg_names[-c(1L, i)])
      }
    }
    invisible(lapply(parts, visit))
  }
  invisible(lapply(as.list(parse(text = code, keep.source = FALSE)), visit))
  sites
}

test_that("the plot functions that the templates call pass the argument that .assert_plots_labels looks for", {
  required <- gDR:::.PLOTS_LABELS_ARGS
  for (file in c("2-processing_and_QC.Rmd", "3-analysis.Rmd")) {
    sites <- .call_sites(file, names(required))
    for (site in sites) {
      expect_true(all(required[[site$fn]] %in% site$args), info = paste(file, site$fn))
      expect_false("conc_unit" %in% site$args, info = paste(file, site$fn))
    }
  }
  # every function of the list is called by a template
  called <- unlist(lapply(c("2-processing_and_QC.Rmd", "3-analysis.Rmd"), function(file) {
    vapply(.call_sites(file, names(required)), `[[`, character(1), "fn")
  }))
  expect_setequal(called, names(required))
})

test_that("the headers of the PRISM report keep the labels they have, so the tab anchors stay", {
  # the registry labels the GR normalization "GR value"; the headers of every template say "GR Value"
  sites <- .call_sites("3-1-PRISM_analysis.Rmd", "prep_nested_plot_chunk")
  expect_length(sites, 2L)
  for (site in sites) {
    expect_false("experiment_type" %in% site$args)
  }
})

test_that(".plots_installed and .plots_arguments read the installed gDRplots", {
  expect_type(gDR:::.plots_installed(), "logical")
  expect_error(gDR:::.plots_arguments(1), "string")
  expect_null(gDR:::.plots_arguments("no_such_plot_function"))
  testthat::skip_if_not_installed("gDRplots")
  expect_true("normalization_type" %in% gDR:::.plots_arguments("plot_dose_response_sa"))
})

test_that(".assert_plots_labels stops for a gDRplots without the argument the templates pass", {
  required <- list(plot_a = "experiment_type", plot_b = "experiment_type")
  # the check as it runs for an installed (or missing) gDRplots whose functions have the arguments `args_of`
  check_with <- function(installed, args_of) {
    check <- gDR:::.assert_plots_labels
    mockery::stub(check, ".plots_installed", function() installed)
    mockery::stub(check, ".plots_arguments", function(fn) args_of[[fn]])
    check
  }
  all_there <- list(plot_a = c("dt", "experiment_type"), plot_b = c("dt", "experiment_type"))

  # the argument is there
  expect_true(check_with(TRUE, all_there)(required))
  expect_true(check_with(TRUE, c(all_there, list(plot_c = "dt")))(required))

  # none of them: the message names the argument, the functions and what to install
  none <- list(plot_a = "dt", plot_b = "dt")
  expect_error(check_with(TRUE, none)(required), "version with the argument experiment_type in its plot")
  expect_error(check_with(TRUE, none)(required), "lacks experiment_type in plot_a, plot_b[.]")
  expect_error(check_with(TRUE, none)(required), "Install a gDRplots version that provides it")

  # one function lacks it, and a function that gDRplots does not export
  expect_error(check_with(TRUE, list(plot_a = all_there$plot_a, plot_b = "dt"))(required),
               "lacks experiment_type in plot_b[.]")
  expect_error(check_with(TRUE, list(plot_a = all_there$plot_a))(required), "lacks experiment_type in plot_b[.]")

  # no gDRplots at all
  expect_error(check_with(FALSE, all_there)(required), "gDRplots is not installed. Install it from https://")

  # the argument of the check
  expect_error(gDR:::.assert_plots_labels(list()), "length")
  expect_error(gDR:::.assert_plots_labels("experiment_type"), "list")
  expect_error(gDR:::.assert_plots_labels(list("experiment_type")), "names")
})

test_that(".assert_plots_labels accepts the gDRplots that the templates are written for", {
  testthat::skip_if_not_installed("gDRplots", minimum_version = "1.1.10")
  expect_true(gDR:::.assert_plots_labels())
})

test_that(".plot_pairs draws every pair and leaves out the pairs that stop with an error", {
  draw <- function(k) {
    if (k == 2L) {
      stop("the concentrations are in more than one unit")
    }
    if (k == 3L) {
      return(NULL)
    }
    paste("plot", k)
  }
  res <- gDR:::.plot_pairs(c("a x b", "c x d", "e x f", "g x h"), draw)
  expect_identical(res$plots, list(`a x b` = "plot 1", `g x h` = "plot 4"))
  # the reason is kept for the pair that stopped; the pair with nothing to draw has none
  expect_identical(res$skipped, c(`c x d` = "the concentrations are in more than one unit"))

  # a warning is not caught
  expect_warning(gDR:::.plot_pairs("a x b", function(k) {
    warning("a warning")
    "plot"
  }), "a warning")

  none <- gDR:::.plot_pairs(character(0), draw)
  expect_length(none$plots, 0L)
  expect_length(none$skipped, 0L)
  expect_error(gDR:::.plot_pairs(c("a", NA), draw), "missing")
  expect_error(gDR:::.plot_pairs("a", "not a function"), "function")
})

test_that(".skipped_pairs_note names the pairs that were left out and the reason", {
  expect_identical(gDR:::.skipped_pairs_note(character(0), "co-dilution curves"), "")

  skipped <- c(`drug_004 + drug_021 (1:1)` = "units 'a' and <b> in `one` curve", `x x y` = "another reason")
  note <- gDR:::.skipped_pairs_note(skipped, "co-dilution curves")
  expect_match(note, "^\\*\\*Not drawn:\\*\\* the co-dilution curves of the following pairs are left out")
  expect_match(note, paste0("\n\n\\* drug_004 \\+ drug_021 \\(1:1\\): ",
                            "units &#39;a&#39; and &#60;b&#62; in &#96;one&#96; curve\n"))
  expect_match(note, "\n\\* x x y: another reason\n$")

  expect_error(gDR:::.skipped_pairs_note(c("reason without a pair"), "curves"), "names")
  expect_error(gDR:::.skipped_pairs_note(skipped, c("a", "b")), "length 1")
})

test_that(".assumed_units_note says which drugs have an assumed unit and stays silent otherwise", {
  sa_name <- gDRutils::get_supported_experiments("sa")
  se <- gDRutils::get_synthetic_data("finalMAE_small")[[sa_name]]
  convert <- function(object, assay = "Metrics") {
    suppressWarnings(gDRutils::convert_se_assay_to_dt(object, assay, unify_metadata = TRUE,
                                                      merge_additional_variables = TRUE, include_units = TRUE))
  }
  stored <- .unit_tables(se, "Metrics")[[1]]
  expect_identical(gDR:::.assumed_units_note(list(stored)), "")
  expect_identical(gDR:::.assumed_units_note(list()), "")

  # no unit record: every drug has the default unit, assumed
  legacy <- convert(se)
  expect_true(all(legacy[["Concentration_unit_source"]] == "assumed"))
  n_drugs <- data.table::uniqueN(legacy[["DrugName"]])
  note <- gDR:::.assumed_units_note(list(legacy))
  expect_match(note, sprintf("no unit is stored with the data for %d of the %d drugs", n_drugs, n_drugs),
               fixed = TRUE)
  expect_match(note, "assumed to be in \U00B5M, and the plots label them so", fixed = TRUE)
  expect_match(note, "`gDRutils::set_drug_units()`", fixed = TRUE)
  expect_match(note, "(drug_", fixed = TRUE)
  # a table without the unit columns says nothing
  expect_identical(gDR:::.assumed_units_note(list(legacy[, !grepl("_unit", names(legacy)), with = FALSE])), "")

  # a record for one drug: only the others are named, in both drug slots of a combination
  combo_name <- gDRutils::get_supported_experiments("combo")
  combo <- gDRutils::get_synthetic_data("combo_matrix_small")[[combo_name]]
  partial <- convert(gDRutils::set_drug_units(combo, c(G00004 = "nM")))
  drugs <- unique(c(partial[["DrugName"]], partial[["DrugName_2"]]))
  note <- gDR:::.assumed_units_note(list(partial))
  expect_match(note, sprintf("no unit is stored with the data for %d of the %d drugs (drug_005",
                             length(drugs) - 1L, length(drugs)), fixed = TRUE)
  expect_false(grepl("drug_004", note, fixed = TRUE))

  # five drugs are named, the others are counted
  many <- data.table::data.table(DrugName = sprintf("drug_%02d", 8:1), Concentration_unit = "uM",
                                 Concentration_unit_source = "assumed")
  expect_match(gDR:::.assumed_units_note(list(many)),
               "for 8 of the 8 drugs (drug_01, drug_02, drug_03, drug_04, drug_05 and 3 more)", fixed = TRUE)
  expect_error(gDR:::.assumed_units_note(list(NULL)), "missing")
})

test_that("a co-dilution pair with two units is left out with its units and the advice, the others are drawn", {
  testthat::skip_if_not_installed("gDRplots", minimum_version = "1.1.10")
  combo_name <- gDRutils::get_supported_experiments("combo")
  se <- gDRutils::get_synthetic_data("combo_matrix_small")[[combo_name]]
  tables <- list(
    mixed = .unit_tables(se, c("Metrics", "Averaged"), by_drug = c(G00004 = "nM", G00021 = "uM")),
    same = .unit_tables(se, c("Metrics", "Averaged"), unit = "nM")
  )
  cell_lines <- unique(tables$same$Metrics[["CellLineName"]])
  draw <- function(k) {
    gDRplots::plot_dose_response_combo_series(tables[[k]]$Metrics, tables[[k]]$Averaged, "drug_004", "drug_021",
                                              cell_lines, layout = "codilution", ratio = 1,
                                              normalization_type = "RV", experiment_type = combo_name)
  }
  res <- gDR:::.plot_pairs(c("mixed pair", "same pair"), draw)

  expect_identical(names(res$plots), "same pair")
  expect_identical(res$plots[["same pair"]][[1]][["labels"]][["x"]], "Concentration [nM]")
  expect_identical(names(res$skipped), "mixed pair")
  expect_match(res$skipped[["mixed pair"]], "(nM, uM)", fixed = TRUE)
  expect_match(res$skipped[["mixed pair"]], "gDRutils::convert_concentration()", fixed = TRUE)
  note <- gDR:::.skipped_pairs_note(res$skipped, "co-dilution curves")
  expect_match(note, "* mixed pair: ", fixed = TRUE)
  expect_match(note, "convert_concentration()", fixed = TRUE)
})

test_that("the analysis report draws the single-agent curves with the units of its tables", {
  testthat::skip_if_not_installed("gDRplots", minimum_version = "1.1.10")
  sa_name <- gDRutils::get_supported_experiments("sa")
  se <- gDRutils::get_synthetic_data("finalMAE_small")[[sa_name]]
  metrics <- gDRutils::convert_se_assay_to_dt(se, "Metrics", unify_metadata = TRUE,
                                              merge_additional_variables = TRUE)
  drugs <- unique(metrics[["DrugName"]])
  ids <- vapply(drugs, function(d) unique(metrics[["Gnumber"]][metrics[["DrugName"]] == d]), character(1))

  # the chunks of the template that make the tables, note the assumed units and draw the curves of the drugs
  run_report_chunks <- function(object, wd, curves = "fit_data_curv_cl_viz_RV") {
    env <- new.env(parent = globalenv())
    env$mae <- MultiAssayExperiment::MultiAssayExperiment(experiments = stats::setNames(list(object), sa_name))
    env$sa_name <- sa_name
    env$wd <- wd
    chunks <- c("split_assay", "save_csv", "prepare_data_sa", curves)
    code <- vapply(chunks, .template_chunk, character(1), file = "3-analysis.Rmd",
                   data = list(verbose_mode = TRUE, viz_format = "png"))
    packages <- c("SummarizedExperiment", "data.table", "gDRutils", "gDRplots", "purrr")
    suppressWarnings(eval(parse(text = c(sprintf("library(%s)", packages), code)), envir = env))
    note_code <- .template_chunk("3-analysis.Rmd", "units_note")
    env$note <- paste(utils::capture.output(eval(parse(text = note_code), envir = env)), collapse = "\n")
    env
  }
  x_label <- function(env, drug) env$ls_curv_RV[[drug]][["labels"]][["x"]]

  wd <- tempfile("report_")
  dir.create(file.path(wd, "tables"), recursive = TRUE)
  on.exit(unlink(wd, recursive = TRUE), add = TRUE)

  # one drug in nanomolar, the others in micromolar: each plot has the unit of its drug
  units <- stats::setNames(c("nM", rep("uM", length(ids) - 1L)), ids)
  one_nm <- run_report_chunks(gDRutils::set_drug_units(se, units), wd)
  expect_identical(x_label(one_nm, drugs[[1]]), "Concentration [nM]")
  expect_identical(x_label(one_nm, drugs[[2]]), "Concentration [\U00B5M]")
  expect_identical(one_nm$ls_curv_RV[[1]][["labels"]][["y"]], "Relative Viability")
  expect_identical(one_nm$note, "")
  # the curves of the cell lines, with all drugs on one axis
  by_drugs <- run_report_chunks(gDRutils::set_drug_units(se, units), wd, curves = "fit_data_curv_d_viz_RV")
  expect_identical(by_drugs$ls_curv_RV[[1]][["labels"]][["x"]], "Concentration [nM, \U00B5M]")
  # the saved tables have the unit columns
  saved <- data.table::fread(file.path(wd, "tables", sprintf("%s-assay-data__Metrics.csv", sa_name)),
                             nrows = 1L)
  expect_true(all(c("Concentration_unit", "Concentration_unit_source") %in% names(saved)))
  expect_identical(saved[["Concentration_unit_source"]], "declared")

  # no unit record: micromolar, and the report says that it is assumed
  legacy <- run_report_chunks(se, wd)
  expect_identical(x_label(legacy, drugs[[1]]), "Concentration [\U00B5M]")
  expect_match(legacy$note, "no unit is stored with the data for", fixed = TRUE)
})
