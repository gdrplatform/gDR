# The report plots take the unit of each drug from the unit columns of their tables and the label of the
# response from the experiment type, and the report names what it assumes and what it leaves out.

# `se` with the unit `unit` stored for each drug and `by_drug` (units named by the identifier of a drug) for
# some of them.
.set_units <- function(se, unit = "uM", by_drug = NULL) {
  row_data <- SummarizedExperiment::rowData(se)
  slots <- intersect(c("Gnumber", "Gnumber_2"), names(row_data))
  ids <- unique(as.character(unlist(lapply(slots, function(slot) row_data[[slot]]))))
  units <- stats::setNames(rep(unit, length(ids)), ids)
  hit <- intersect(names(by_drug), ids)
  units[hit] <- by_drug[hit]
  gDRutils::set_drug_units(se, units)
}

# The tables `assays` of an experiment with the unit columns, after its units are stored.
.unit_tables <- function(se, assays, unit = "uM", by_drug = NULL) {
  se <- .set_units(se, unit, by_drug)
  stats::setNames(lapply(assays, function(assay) {
    gDRutils::convert_se_assay_to_dt(se, assay, unify_metadata = TRUE, merge_additional_variables = TRUE,
                                     include_units = TRUE)
  }), assays)
}

# The synthetic object `name` with the units stored for its experiments `with_units`; the others have no unit
# record.
.mae_with_units <- function(name, with_units, unit = "uM", by_drug = NULL) {
  mae <- gDRutils::get_synthetic_data(name)
  for (experiment in intersect(with_units, names(MultiAssayExperiment::experiments(mae)))) {
    mae[[experiment]] <- .set_units(mae[[experiment]], unit, by_drug)
  }
  mae
}

# The lines of a bundled report template.
.template_lines <- function(file) {
  path <- system.file("report_templates", file, package = "gDR")
  testthat::skip_if(path == "", paste("template not installed:", file))
  readLines(path, warn = FALSE)
}

# The code of the first R chunk `name` of a template, with its whisker tags filled from `data`.
.template_chunk <- function(file, name, data = list()) {
  lines <- .template_lines(file)
  open <- grep(sprintf("^```\\{r %s[,}]", name), lines)[[1]]
  close <- which(lines == "```" & seq_along(lines) > open)[[1]]
  whisker::whisker.render(paste(lines[(open + 1L):(close - 1L)], collapse = "\n"), data)
}

# Evaluates the R chunks `chunks` of a template one after the other in `env`.
.eval_chunks <- function(env, file, chunks, data = list(verbose_mode = TRUE, viz_format = "png", plot_GR = TRUE)) {
  code <- vapply(chunks, .template_chunk, character(1), file = file, data = data)
  packages <- c("MultiAssayExperiment", "SummarizedExperiment", "data.table", "gDRutils", "gDRplots", "purrr")
  suppressWarnings(eval(parse(text = c(sprintf("library(%s)", packages), code)), envir = env))
  invisible(env)
}

# What the chunk `name` of a template writes to the report with cat().
.chunk_output <- function(env, file, name) {
  code <- .template_chunk(file, name)
  paste(utils::capture.output(eval(parse(text = code), envir = env)), collapse = "\n")
}

# What the tab chunk `name` of a template and the inline code below it write to the report, knitted without
# pandoc.
.knit_tab <- function(env, file, name, data = list(viz_format = "png", plot_GR = TRUE)) {
  lines <- .template_lines(file)
  open <- grep(sprintf("^```\\{r %s[,}]", name), lines)[[1]]
  inline <- grep("^`r ", lines)
  inline <- inline[inline > open][[1]]
  text <- whisker::whisker.render(paste(lines[open:inline], collapse = "\n"), data)
  trimws(knitr::knit(text = text, envir = env, quiet = TRUE))
}

# The error that gDRplots raises for a group of drawn concentrations in more than one unit, with the class that
# its documentation promises. `extra` classes come first, as in the class of a subclass.
.mixed_units_error <- function(message, extra = character(0)) {
  structure(class = c(extra, "gDRplots_mixed_units", "error", "condition"), list(message = message, call = NULL))
}

# The environment of the co-dilution section of the analysis report after its chunks that make the tables and
# draw the curves, for the synthetic co-dilution data with the units `unit` and `by_drug`.
.codilution_env <- function(unit = "uM", by_drug = NULL) {
  env <- new.env(parent = globalenv())
  env$mae <- .mae_with_units("combo_codilution_small", gDRutils::get_supported_experiments("combo"), unit, by_drug)
  .eval_chunks(env, "3-analysis.Rmd",
               c("split_assay", "prepare_data_combo", "codilution_prepare", "codilution_curves_viz"))
}

# The same for the co-treatment section. The function that draws a pair stops for the diluted drugs `stop_for`,
# with the mixed-unit error of gDRplots, or with a plain error when `plain` is TRUE.
.cotreatment_env <- function(stop_for = character(0), plain = FALSE) {
  env <- new.env(parent = globalenv())
  env$mae <- .mae_with_units("combo_2dose_nonoise", gDRutils::get_supported_experiments("combo"),
                             by_drug = c(G00026 = "nM"))
  env$plot_dose_response_combo_series <- function(dt_metrics, dt_average, drug1_name, drug2_name, ...) {
    if (drug1_name %in% stop_for) {
      msg <- paste("the plot stops for", drug1_name)
      stop(if (plain) simpleError(msg) else .mixed_units_error(msg))
    }
    gDRplots::plot_dose_response_combo_series(dt_metrics, dt_average, drug1_name, drug2_name, ...)
  }
  .eval_chunks(env, "3-analysis.Rmd",
               c("split_assay", "prepare_data_combo", "cotreatment_prepare", "cotreatment_curves_viz"))
}

test_that(".assert_plots_labels stops for a gDRplots that is not installed or older than the floor", {
  # the check as it runs for the gDRplots version `version`, or for no gDRplots (NULL)
  check_with <- function(version) {
    check <- gDR:::.assert_plots_labels
    mockery::stub(check, "utils::packageVersion", function(pkg, ...) {
      if (is.null(version)) {
        stop(errorCondition("there is no package called 'gDRplots'", class = "packageNotFoundError",
                            package = pkg, lib.loc = NULL))
      }
      package_version(version)
    })
    check
  }

  # an older version stops, with the floor and the installed version in the message; the numbers are compared
  # as versions, so 1.1.9 is older than 1.1.11
  expect_error(check_with("1.1.9")("1.1.11"), "needs gDRplots 1.1.11 or later; the installed version is 1.1.9[.]")
  expect_error(check_with("1.1.9")("1.1.11"), "Install a newer version from https://github.com/gdrplatform/gDRplots")
  expect_error(check_with("0.9.0")("1.1.11"), "installed version is 0.9.0")
  # the last version without the class of the mixed-unit error is older than the floor
  expect_error(check_with("1.1.10")("1.1.11"), "the installed version is 1.1.10[.]")

  # the floor and later versions pass
  expect_true(check_with("1.1.11")("1.1.11"))
  expect_true(check_with("1.2.0")("1.1.11"))
  expect_true(check_with("2.0.0")("1.1.11"))
  expect_invisible(check_with("1.2.0")("1.1.11"))

  # no gDRplots at all
  expect_error(check_with(NULL)("1.1.11"), "needs gDRplots 1.1.11 or later, and gDRplots is not installed[.]")
  expect_error(check_with(NULL)("1.1.11"), "Install it from https://github.com/gdrplatform/gDRplots")

  # the floor of the templates is the default
  min_version <- gDR:::.GDRPLOTS_MIN_VERSION
  # the report catches the class of the mixed-unit error, which gDRplots raises from 1.1.11
  expect_true(package_version(min_version) >= "1.1.11")
  expect_error(check_with("1.1.10")(), "needs gDRplots 1.1.11 or later; the installed version is 1.1.10[.]")
  expect_true(check_with(min_version)())
  expect_error(check_with("0.0.1")(), sprintf("needs gDRplots %s or later; the installed", min_version), fixed = TRUE)

  # the argument of the check
  expect_error(gDR:::.assert_plots_labels(1), "string")
  expect_error(gDR:::.assert_plots_labels(c("1.1.11", "1.1.12")), "length 1")
})

test_that(".assert_plots_labels accepts the gDRplots that the templates are written for", {
  testthat::skip_if_not_installed("gDRplots", minimum_version = gDR:::.GDRPLOTS_MIN_VERSION)
  expect_true(gDR:::.assert_plots_labels())
})

test_that("each report template that attaches gDRplots checks its version first", {
  testthat::skip_if_not_installed("gDRplots")
  testthat::skip_if_not_installed("ggplot2")
  testthat::skip_if_not_installed("qs2")
  # a floor that no gDRplots reaches: the chunk that attaches the packages stops with the message of the check
  testthat::local_mocked_bindings(.GDRPLOTS_MIN_VERSION = "99.0.0", .package = "gDR")
  for (file in c("2-processing_and_QC.Rmd", "3-analysis.Rmd")) {
    code <- .template_chunk(file, "libraries")
    expect_error(suppressPackageStartupMessages(eval(parse(text = code), envir = new.env(parent = globalenv()))),
                 "needs gDRplots 99.0.0 or later", info = file)
  }
})

test_that(".plot_pairs draws every pair and leaves out the pairs that stop with the mixed-unit error", {
  msg <- "the concentrations are in more than one unit"
  draw <- function(k) {
    if (k == 2L) {
      stop(.mixed_units_error(msg))
    }
    if (k == 3L) {
      return(NULL)
    }
    paste("plot", k)
  }
  res <- gDR:::.plot_pairs(c("a x b", "c x d", "e x f", "g x h"), draw)
  expect_identical(res$plots, list(`a x b` = "plot 1", `g x h` = "plot 4"))
  # the reason is kept for the pair that stopped; the pair with nothing to draw has none
  expect_identical(res$skipped, c(`c x d` = msg))

  # an error of a class that inherits from the mixed-unit error is left out in the same way
  sub <- gDR:::.plot_pairs(c("a", "b"), function(k) {
    if (k == 1L) stop(.mixed_units_error(msg, extra = "a_subclass")) else "plot"
  })
  expect_identical(sub$skipped, c(a = msg))
  expect_identical(sub$plots, list(b = "plot"))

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

test_that(".plot_pairs lets every other error stop the report", {
  # a plain error, as a fault of a plot function raises it, is not left out of the report
  expect_error(gDR:::.plot_pairs(c("a x b", "c x d"), function(k) if (k == 2L) stop("boom") else "plot"),
               "boom", fixed = TRUE)
  expect_error(gDR:::.plot_pairs("a x b", function(k) stop("boom")), "boom", fixed = TRUE)
  # so is an error with a class of its own, and an error whose class only resembles the mixed-unit one
  expect_error(gDR:::.plot_pairs("a x b", function(k) stop(errorCondition("boom", class = "another_class"))),
               class = "another_class")
  expect_error(gDR:::.plot_pairs("a x b", function(k) stop(errorCondition("boom", class = "gDRplots_mixed_unit"))),
               class = "gDRplots_mixed_unit")
  # a condition of the class that is not an error is not an error of the draw function: it is signalled only
  expect_no_error(gDR:::.plot_pairs("a x b", function(k) {
    withCallingHandlers(
      {
        warning(structure(class = c("gDRplots_mixed_units", "warning", "condition"),
                          list(message = "a warning of that class", call = NULL)))
        "plot"
      },
      warning = function(w) invokeRestart("muffleWarning")
    )
  }))
})

test_that(".plot_pairs leaves out the pairs with two units and stops at a pair with another error", {
  msg <- "the concentrations are in more than one unit"
  labels <- c("a x b", "c x d", "e x f", "g x h")
  draw_with <- function(failure) {
    function(k) {
      if (k == 1L) {
        stop(.mixed_units_error(msg))
      }
      if (k == 3L) {
        stop(failure)
      }
      paste("plot", k)
    }
  }
  # a pair with two units and a pair with another error: the report stops, with the message of the other error
  expect_error(gDR:::.plot_pairs(labels, draw_with(simpleError("boom"))), "boom", fixed = TRUE)
  # the same pairs when the second failure is also a mixed-unit one: both are named
  both <- gDR:::.plot_pairs(labels, draw_with(.mixed_units_error("two units again")))
  expect_identical(both$skipped, c(`a x b` = msg, `e x f` = "two units again"))
  expect_identical(both$plots, list(`c x d` = "plot 2", `g x h` = "plot 4"))
})

test_that(".skipped_pairs_note names the pairs that were left out and the reason", {
  expect_identical(gDR:::.skipped_pairs_note(character(0), "co-dilution curves"), "")

  skipped <- c(`drug_004 + drug_021 (1:1)` = "units 'a' and <b> in `one` curve", `x x y` = "another reason")
  note <- gDR:::.skipped_pairs_note(skipped, "co-dilution curves")
  expect_match(note, "^\\*\\*Not drawn:\\*\\* the co-dilution curves of the following pairs are left out")
  expect_match(note, paste0("\n\n\\* drug_004 \\+ drug_021 \\(1:1\\): ",
                            "units &#39;a&#39; and &#60;b&#62; in &#96;one&#96; curve\n"))
  expect_match(note, "\n\\* x x y: another reason\n$")

  # the note of a pair that .plot_pairs left out
  res <- gDR:::.plot_pairs(c("drug_004 + drug_021 (1:1)", "drug_001 + drug_002 (1:1)"), function(k) {
    if (k == 1L) stop(.mixed_units_error("units (nM, uM)")) else "plot"
  })
  expect_identical(gDR:::.skipped_pairs_note(res$skipped, "co-dilution curves"), paste0(
    "**Not drawn:** the co-dilution curves of the following pairs are left out, because the plot function ",
    "stopped:\n\n* drug_004 + drug_021 (1:1): units (nM, uM)\n"))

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

test_that(".assumed_units_note names the experiments when only some of them have drugs without a unit record", {
  sa_name <- gDRutils::get_supported_experiments("sa")
  combo_name <- gDRutils::get_supported_experiments("combo")
  sa <- gDRutils::get_synthetic_data("finalMAE_small")[[sa_name]]
  combo <- gDRutils::get_synthetic_data("combo_matrix_small")[[combo_name]]
  convert <- function(object) {
    suppressWarnings(gDRutils::convert_se_assay_to_dt(object, "Metrics", unify_metadata = TRUE,
                                                      merge_additional_variables = TRUE, include_units = TRUE))
  }
  sa_legacy <- convert(sa)
  combo_legacy <- convert(combo)
  combo_stored <- .unit_tables(combo, "Metrics")[[1]]
  sa_drugs <- data.table::uniqueN(sa_legacy[["DrugName"]])

  # a record in one experiment and none in the other: the experiment without it is named, the other is not
  note <- gDR:::.assumed_units_note(stats::setNames(list(sa_legacy, combo_stored), c(sa_name, combo_name)))
  expect_match(note, sprintf(paste0("^\\*\\*Concentration unit:\\*\\* the experiments below have drugs for which no ",
                                    "unit is stored with the data:\n\n\\* %s: %d of the %d drugs \\(drug_002, "),
                             sa_name, sa_drugs, sa_drugs))
  expect_false(grepl(combo_name, note, fixed = TRUE))
  expect_match(note, "\n\nTheir concentrations are assumed to be in \U00B5M", fixed = TRUE)
  expect_identical(gDR:::.assumed_units_note(stats::setNames(list(combo_stored, sa_legacy), c(combo_name, sa_name))),
                   note)

  # a record for some of the drugs in both experiments: each experiment has its own count
  sa_partial <- convert(gDRutils::set_drug_units(sa, c(G00002 = "nM")))
  combo_partial <- convert(gDRutils::set_drug_units(combo, c(G00004 = "nM")))
  note <- gDR:::.assumed_units_note(stats::setNames(list(sa_partial, combo_partial), c(sa_name, combo_name)))
  expect_match(note, sprintf("\n* %s: %d of the %d drugs (drug_003", sa_name, sa_drugs - 1L, sa_drugs), fixed = TRUE)
  expect_match(note, sprintf("\n* %s: 4 of the 5 drugs (drug_005", combo_name), fixed = TRUE)

  # no record in any experiment: one sentence for the drugs of all of them
  all_drugs <- data.table::uniqueN(c(sa_legacy[["DrugName"]], combo_legacy[["DrugName"]],
                                     combo_legacy[["DrugName_2"]]))
  note <- gDR:::.assumed_units_note(stats::setNames(list(sa_legacy, combo_legacy), c(sa_name, combo_name)))
  expect_match(note, sprintf("^\\*\\*Concentration unit:\\*\\* no unit is stored with the data for %d of the %d drugs",
                             all_drugs, all_drugs))
  expect_false(grepl("experiment", note, fixed = TRUE))

  # experiments without a name are numbered
  expect_match(gDR:::.assumed_units_note(list(sa_legacy, combo_stored)), "\n* experiment 1: ", fixed = TRUE)
})

test_that("a co-dilution pair with two units is left out with its units and the advice, the others are drawn", {
  testthat::skip_if_not_installed("gDRplots", minimum_version = gDR:::.GDRPLOTS_MIN_VERSION)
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
  # gDRplots raises the mixed-unit stop with the class that .plot_pairs catches
  expect_error(draw(1L), class = "gDRplots_mixed_units")
  res <- gDR:::.plot_pairs(c("mixed pair", "same pair"), draw)

  expect_identical(names(res$plots), "same pair")
  expect_identical(res$plots[["same pair"]][[1]][["labels"]][["x"]], "Concentration [nM]")
  expect_identical(names(res$skipped), "mixed pair")
  expect_match(res$skipped[["mixed pair"]], "(nM, uM)", fixed = TRUE)
  expect_match(res$skipped[["mixed pair"]], "gDRutils::convert_concentration()", fixed = TRUE)
  note <- gDR:::.skipped_pairs_note(res$skipped, "co-dilution curves")
  expect_match(note, "* mixed pair: ", fixed = TRUE)
  expect_match(note, "convert_concentration()", fixed = TRUE)

  # an error of the plot function that is not the mixed-unit one is not left out
  expect_error(
    gDR:::.plot_pairs("mixed pair", function(k) {
      gDRplots::plot_dose_response_combo_series("not a table", tables$same$Averaged, "drug_004", "drug_021",
                                                cell_lines, layout = "codilution", ratio = 1,
                                                normalization_type = "RV", experiment_type = combo_name)
    })
  )
})

test_that("the analysis report draws the single-agent curves with the units of its tables", {
  testthat::skip_if_not_installed("gDRplots", minimum_version = gDR:::.GDRPLOTS_MIN_VERSION)
  sa_name <- gDRutils::get_supported_experiments("sa")
  se <- gDRutils::get_synthetic_data("finalMAE_small")[[sa_name]]
  metrics <- gDRutils::convert_se_assay_to_dt(se, "Metrics", unify_metadata = TRUE,
                                              merge_additional_variables = TRUE)
  drugs <- unique(metrics[["DrugName"]])
  ids <- vapply(drugs, function(d) unique(metrics[["Gnumber"]][metrics[["DrugName"]] == d]), character(1))

  # the chunks of the template that make the tables, save the csv files, note the assumed units and draw the
  # curves of the drugs, for both normalizations
  run_report_chunks <- function(object, wd, curves = c("fit_data_curv_cl_viz_RV", "fit_data_curv_cl_viz_GR")) {
    env <- new.env(parent = globalenv())
    env$mae <- MultiAssayExperiment::MultiAssayExperiment(experiments = stats::setNames(list(object), sa_name))
    env$wd <- wd
    .eval_chunks(env, "3-analysis.Rmd", c("split_assay", "save_csv", "prepare_data_sa", curves))
    env$note <- .chunk_output(env, "3-analysis.Rmd", "units_note")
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
  expect_identical(one_nm$ls_curv_GR[[1]][["labels"]][["y"]], "GR value")
  expect_identical(one_nm$note, "")
  # the curves of the cell lines, with all drugs on one axis
  by_drugs <- run_report_chunks(gDRutils::set_drug_units(se, units), wd,
                                curves = c("fit_data_curv_d_viz_RV", "fit_data_curv_d_viz_GR"))
  expect_identical(by_drugs$ls_curv_RV[[1]][["labels"]][["x"]], "Concentration [nM, \U00B5M]")
  expect_identical(by_drugs$ls_curv_RV[[1]][["labels"]][["y"]], "Relative Viability")
  expect_identical(by_drugs$ls_curv_GR[[1]][["labels"]][["y"]], "GR value")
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

test_that("the analysis report names the experiment whose drugs have no stored unit", {
  testthat::skip_if_not_installed("gDRplots", minimum_version = gDR:::.GDRPLOTS_MIN_VERSION)
  sa_name <- gDRutils::get_supported_experiments("sa")
  combo_name <- gDRutils::get_supported_experiments("combo")
  note_of <- function(with_units) {
    env <- new.env(parent = globalenv())
    env$mae <- .mae_with_units("combo_2dose_nonoise", with_units, by_drug = c(G00026 = "nM"))
    .eval_chunks(env, "3-analysis.Rmd", c("split_assay", "prepare_data_sa"))
    .chunk_output(env, "3-analysis.Rmd", "units_note")
  }
  # a unit record for the combination experiment only
  note <- note_of(combo_name)
  expect_match(note, sprintf("\n* %s: 4 of the 4 drugs (drug_002, drug_003, drug_004, drug_026)", sa_name),
               fixed = TRUE)
  expect_false(grepl(combo_name, note, fixed = TRUE))
  # a record for both experiments, and for none
  expect_identical(note_of(c(sa_name, combo_name)), "")
  expect_match(note_of(character(0)), "no unit is stored with the data for 4 of the 4 drugs (drug_002", fixed = TRUE)
})

test_that("the analysis report draws the combination panels with the units and the response labels", {
  testthat::skip_if_not_installed("gDRplots", minimum_version = gDR:::.GDRPLOTS_MIN_VERSION)
  env <- new.env(parent = globalenv())
  env$mae <- .mae_with_units("combo_matrix_small", gDRutils::get_supported_experiments("combo"),
                             by_drug = c(G00026 = "nM"))
  # the chunks of the two normalizations
  .eval_chunks(env, "3-analysis.Rmd", c("split_assay", "prepare_data_combo", "fit_data_combo_curv_cl_viz_GR",
                                        "fit_data_combo_curv_cl_viz_RV"))
  expect_identical(env$ls_curv_RV[[1]][["labels"]][["colour"]], "Co-treatment [nM, \U00B5M]")
  expect_identical(env$ls_curv_RV[[1]][["labels"]][["y"]], "Relative Viability")
  expect_identical(env$ls_curv_GR[[1]][["labels"]][["y"]], "GR value")
})

test_that("the processing report draws the quality-control curves with the units of its tables", {
  testthat::skip_if_not_installed("gDRplots", minimum_version = gDR:::.GDRPLOTS_MIN_VERSION)
  sa_name <- gDRutils::get_supported_experiments("sa")
  se <- gDRutils::get_synthetic_data("finalMAE_small")[[sa_name]]
  ids <- unique(as.character(SummarizedExperiment::rowData(se)[["Gnumber"]]))
  # the chunks that make the tables of the single-agent experiment, draw the curve panels and note the units
  run_report_chunks <- function(se_sa) {
    env <- new.env(parent = globalenv())
    env$se_sa <- se_sa
    env$sa_name <- sa_name
    .eval_chunks(env, "2-processing_and_QC.Rmd", c("average_data_viz_RV", "fit_data_curv_panel_RV",
                                                   "fit_data_curv_panel_GR"))
    env$note <- .chunk_output(env, "2-processing_and_QC.Rmd", "fit_data_curv_panel_units_note")
    env
  }

  # one drug in nanomolar, the others in micromolar
  stored <- run_report_chunks(.set_units(se, by_drug = stats::setNames("nM", ids[[1]])))
  for (tbl in list(stored$response_data_sa, stored$response_metrics_sa)) {
    expect_true(all(c("Concentration_unit", "Concentration_unit_source") %in% names(tbl)))
  }
  expect_identical(stored$ls_panel_RV[[1]][["labels"]][["x"]], "Concentration [nM, \U00B5M]")
  expect_identical(stored$ls_panel_RV[[1]][["labels"]][["y"]], "Relative Viability")
  expect_identical(stored$ls_panel_GR[[1]][["labels"]][["y"]], "GR value")
  expect_identical(stored$note, "")

  # no unit record: micromolar, and the report says that it is assumed
  legacy <- run_report_chunks(se)
  expect_identical(legacy$ls_panel_RV[[1]][["labels"]][["x"]], "Concentration [\U00B5M]")
  expect_match(legacy$note, sprintf("no unit is stored with the data for %1$d of the %1$d drugs", length(ids)),
               fixed = TRUE)
})

test_that("the co-dilution curves of the analysis report leave out a pair with two units and name it", {
  testthat::skip_if_not_installed("gDRplots", minimum_version = gDR:::.GDRPLOTS_MIN_VERSION)
  file <- "3-analysis.Rmd"

  # drug_004 in nanomolar against drug_001 in micromolar: one of the three pairs has two units
  mixed <- .codilution_env(by_drug = c(G00004 = "nM"))
  expect_length(mixed$ls_codil_curv_RV, 2L)
  expect_length(mixed$ls_codil_curv_GR, 2L)
  expect_identical(names(mixed$codil_curves_RV$skipped), "drug_004 + drug_001 (1:1)")
  note <- .chunk_output(mixed, file, "codilution_curves_note")
  expect_match(note, "^\\*\\*Not drawn:\\*\\* the co-dilution curves of the following pairs are left out")
  expect_match(note, "* drug_004 + drug_001 (1:1): ", fixed = TRUE)
  expect_match(note, "(nM, uM)", fixed = TRUE)
  expect_match(note, "convert_concentration()", fixed = TRUE)
  expect_false(grepl("drug_002", note, fixed = TRUE))

  # one unit for all drugs: every pair is drawn and there is no note
  same <- .codilution_env(unit = "nM")
  expect_length(same$ls_codil_curv_RV, 3L)
  expect_length(same$codil_curves_RV$skipped, 0L)
  expect_identical(.chunk_output(same, file, "codilution_curves_note"), "")
  expect_identical(same$ls_codil_curv_RV[[1]][[1]][["labels"]][["x"]], "Concentration [nM]")
  expect_identical(same$ls_codil_curv_RV[[1]][[1]][["labels"]][["y"]], "Relative Viability")
  expect_identical(same$ls_codil_curv_GR[[1]][[1]][["labels"]][["y"]], "GR value")

  # every pair has two units: all are named, and the tabs of the section are empty
  none <- .codilution_env(by_drug = c(G00001 = "nM"))
  expect_length(none$ls_codil_curv_RV, 0L)
  expect_length(none$ls_codil_curv_GR, 0L)
  expect_length(none$codil_curves_RV$skipped, 3L)
  expect_match(.chunk_output(none, file, "codilution_curves_note"), "* drug_003 + drug_001 (1:1): ", fixed = TRUE)
  testthat::skip_if_not_installed("knitr")
  expect_identical(.knit_tab(none, file, "codilution_curves_tab_RV"), "")
  expect_identical(.knit_tab(none, file, "codilution_curves_tab_GR"), "")
})

test_that("the co-treatment curves of the analysis report leave out a pair with two units and stop at another error", {
  testthat::skip_if_not_installed("gDRplots", minimum_version = gDR:::.GDRPLOTS_MIN_VERSION)
  file <- "3-analysis.Rmd"

  # every pair is drawn, there is no note
  drawn <- .cotreatment_env()
  expect_length(drawn$ls_cotrt_curv_RV, 3L)
  expect_identical(.chunk_output(drawn, file, "cotreatment_curves_note"), "")
  expect_identical(drawn$ls_cotrt_curv_RV[[1]][[1]][["labels"]][["y"]], "Relative Viability")
  expect_identical(drawn$ls_cotrt_curv_GR[[1]][[1]][["labels"]][["y"]], "GR value")

  # the plot of one pair stops with the mixed-unit error: the pair is named with the message, the others are drawn
  one <- .cotreatment_env(stop_for = "drug_003")
  expect_length(one$ls_cotrt_curv_RV, 2L)
  expect_length(one$ls_cotrt_curv_GR, 2L)
  note <- .chunk_output(one, file, "cotreatment_curves_note")
  expect_match(note, "^\\*\\*Not drawn:\\*\\* the co-treatment curves of the following pairs are left out")
  expect_match(note, "\n* drug_003 x drug_026: the plot stops for drug_003", fixed = TRUE)
  expect_false(grepl("drug_002", note, fixed = TRUE))

  # the plot of one pair stops with another error: the report stops
  expect_error(.cotreatment_env(stop_for = "drug_003", plain = TRUE), "the plot stops for drug_003", fixed = TRUE)

  # no pair can be drawn: the tabs of the section are empty
  none <- .cotreatment_env(stop_for = c("drug_002", "drug_003", "drug_004"))
  expect_length(none$ls_cotrt_curv_RV, 0L)
  testthat::skip_if_not_installed("knitr")
  expect_identical(.knit_tab(none, file, "cotreatment_curves_tab_RV"), "")
  expect_identical(.knit_tab(none, file, "cotreatment_curves_tab_GR"), "")
})
