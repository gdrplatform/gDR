# The report templates pass the stored concentration unit and the experiment type to the plot functions
# of gDRplots, which then label their axes with them.

# The code of the R chunks of a template, parsed: the whisker tags that stand on a line of their own
# (sections) are dropped and the others become a literal, so that the code of every section is read.
.template_exprs <- function(file) {
  path <- system.file("report_templates", file, package = "gDR")
  testthat::skip_if(path == "", paste("template not installed:", file))
  lines <- readLines(path, warn = FALSE)
  fence <- grepl("^\\s*```", lines)
  chunk <- cumsum(fence)
  r_chunks <- chunk[fence & grepl("^\\s*```\\{r", lines)]
  code <- lines[chunk %in% r_chunks & !fence]
  code <- code[!grepl("^\\s*\\{\\{[#^/][^}]*\\}\\}\\s*$", code)]
  code <- gsub("\\{\\{\\{?[^}]+\\}?\\}\\}", "TRUE", code)
  list(text = code, exprs = parse(text = code, keep.source = FALSE))
}

# The calls of the functions `fns` in `exprs`, direct ones and those where the function is handed to
# pmap(), lapply() and the like; each one as list(fn, args) with `args` the arguments of the call by name.
.call_sites <- function(exprs, fns) {
  sites <- list()
  visit <- function(e) {
    if (!is.call(e)) {
      return(invisible(NULL))
    }
    arg_names <- names(e)
    if (is.null(arg_names)) {
      arg_names <- rep("", length(e))
    }
    parts <- lapply(seq_along(e), function(i) if (identical(e[[i]], quote(expr = ))) NULL else e[[i]])
    names(parts) <- arg_names
    if (is.symbol(e[[1]]) && as.character(e[[1]]) %in% fns) {
      sites[[length(sites) + 1L]] <<- list(fn = as.character(e[[1]]), args = parts[-1])
    } else {
      for (i in seq_along(parts)[-1]) {
        if (is.symbol(parts[[i]]) && as.character(parts[[i]]) %in% fns) {
          sites[[length(sites) + 1L]] <<- list(fn = as.character(parts[[i]]), args = parts[-c(1L, i)])
        }
      }
    }
    invisible(lapply(parts, visit))
  }
  invisible(lapply(as.list(exprs), visit))
  sites
}

# every call of a plot function of gDRplots in the templates, with the variables that it gets its unit
# table and its experiment type from (NA: the argument is not passed)
.expected_sites <- data.table::data.table(
  file = c("2-processing_and_QC.Rmd", rep("3-analysis.Rmd", 6L)),
  fn = c("plot_dose_response_sa_qc_panel", "plot_dose_response_sa_by_CLs", "plot_dose_response_sa_by_drugs",
         "plot_dose_response_combo_panel", "plot_dose_response_combo_series", "heatmap_combo_metrics_panel",
         "heatmap_combo_with_isoref_panel"),
  n = 2L,
  units = c("sa_units", "sa_units", "sa_units", "combo_units", "combo_units", "combo_units", "combo_units"),
  type = c("sa_name", "sa_name", "sa_name", "combo_name", "combo_name", NA, NA)
)

test_that("every call of a plot function in the report templates passes the unit table and the experiment type", {
  for (template_file in unique(.expected_sites$file)) {
    template <- .template_exprs(template_file)
    expected <- .expected_sites[.expected_sites$file == template_file]
    sites <- .call_sites(template$exprs, expected$fn)
    # no call of the template is left out of the check, and none is added without it
    expect_identical(length(sites), sum(expected$n), info = template_file)
    for (i in seq_len(NROW(expected))) {
      fn_sites <- Filter(function(s) identical(s$fn, expected$fn[[i]]), sites)
      expect_length(fn_sites, expected$n[[i]])
      for (site in fn_sites) {
        info <- paste(template_file, expected$fn[[i]])
        expect_identical(site$args[["conc_unit"]], as.symbol(expected$units[[i]]), info = info)
        if (is.na(expected$type[[i]])) {
          # the heatmaps have no response label to take
          expect_false("experiment_type" %in% names(site$args), info = info)
        } else {
          expect_identical(site$args[["experiment_type"]], as.symbol(expected$type[[i]]), info = info)
        }
      }
    }
  }
})

test_that("the templates read the unit table once per experiment and name the experiment of the plots", {
  qc <- .template_exprs("2-processing_and_QC.Rmd")$text
  analysis <- .template_exprs("3-analysis.Rmd")$text
  expect_identical(sum(grepl("^sa_units <- gDR:::\\.report_drug_units\\(se_sa\\)$", qc)), 1L)
  expect_identical(sum(grepl("^sa_units <- gDR:::\\.report_drug_units\\(mae\\[\\[sa_name\\]\\]\\)$", analysis)), 1L)
  expect_identical(sum(grepl("^combo_units <- gDR:::\\.report_drug_units\\(mae\\[\\[combo_name\\]\\]\\)$",
                             analysis)), 1L)
  for (code in list(qc, analysis)) {
    expect_identical(sum(code == "gDR:::.assert_plots_labels()"), 1L)
    # the check is made where gDRplots is attached, before the first unit table is read
    check_line <- which(code == "gDR:::.assert_plots_labels()")
    expect_gt(check_line, which(code == "library(gDRplots)"))
    expect_lt(check_line, which(grepl("^sa_units <- ", code)))
  }
})

test_that("the headers of the PRISM report keep the labels they have, so the tab anchors stay", {
  # the registry labels the GR normalization "GR value"; the headers of every template say "GR Value"
  prism <- .template_exprs("3-1-PRISM_analysis.Rmd")
  sites <- .call_sites(prism$exprs, "prep_nested_plot_chunk")
  expect_length(sites, 2L)
  for (site in sites) {
    expect_false("experiment_type" %in% names(site$args))
  }
})

test_that("the arguments that .assert_plots_labels looks for are the ones the templates pass", {
  required <- gDR:::.PLOTS_LABELS_ARGS
  expect_setequal(names(required), .expected_sites$fn)
  for (i in seq_len(NROW(.expected_sites))) {
    fn <- .expected_sites$fn[[i]]
    expected <- if (is.na(.expected_sites$type[[i]])) "conc_unit" else c("conc_unit", "experiment_type")
    expect_identical(required[[fn]], expected, info = fn)
  }
})

test_that(".assert_plots_labels stops for a gDRplots without the arguments the templates pass", {
  required <- list(plot_a = c("conc_unit", "experiment_type"), plot_b = "conc_unit")
  # the check as it runs for an installed (or missing) gDRplots whose functions have the arguments `args_of`
  check_with <- function(installed, args_of) {
    check <- gDR:::.assert_plots_labels
    mockery::stub(check, ".plots_installed", function() installed)
    mockery::stub(check, ".plots_arguments", function(fn) args_of[[fn]])
    check
  }
  all_there <- list(plot_a = c("dt", "conc_unit", "experiment_type"), plot_b = c("dt", "conc_unit"))

  # the arguments are there
  expect_true(check_with(TRUE, all_there)(required))
  expect_true(check_with(TRUE, c(all_there, list(plot_c = "dt")))(required))

  # none of them: the message names the arguments, the functions and what to install
  none <- list(plot_a = "dt", plot_b = "dt")
  expect_error(check_with(TRUE, none)(required), "version with the arguments conc_unit, experiment_type in its plot")
  expect_error(check_with(TRUE, none)(required), "lacks conc_unit in plot_a, plot_b; experiment_type in plot_a[.]")
  expect_error(check_with(TRUE, none)(required), "Install a gDRplots version that provides them")

  # one argument of one function, and a function that gDRplots does not export
  no_type <- list(plot_a = c("dt", "conc_unit"), plot_b = c("dt", "conc_unit"))
  expect_error(check_with(TRUE, no_type)(required), "lacks experiment_type in plot_a[.]")
  not_exported <- list(plot_a = all_there$plot_a)
  expect_error(check_with(TRUE, not_exported)(required), "lacks conc_unit in plot_b[.]")

  # no gDRplots at all
  expect_error(check_with(FALSE, all_there)(required), "gDRplots is not installed. Install it from https://")
})

test_that(".assert_plots_labels reads the plot functions of the gDRplots that is installed", {
  if (!nzchar(system.file(package = "gDRplots"))) {
    expect_error(gDR:::.assert_plots_labels(), "gDRplots is not installed")
  } else {
    panel <- getExportedValue("gDRplots", "plot_dose_response_sa_qc_panel")
    if ("conc_unit" %in% names(formals(panel))) {
      expect_true(gDR:::.assert_plots_labels())
    } else {
      expect_error(gDR:::.assert_plots_labels(), "lacks conc_unit in plot_dose_response_sa_qc_panel, ")
    }
  }
})

test_that(".report_drug_units returns the unit table and keeps the warning of gDRutils for the report quiet", {
  se <- gDRutils::get_synthetic_data("finalMAE_small")[[gDRutils::get_supported_experiments("sa")]]
  expect_error(gDR:::.report_drug_units(NULL), "SummarizedExperiment")

  # an object without a unit record: every drug in micromolar, assumed, and no warning
  units <- gDR:::.report_drug_units(se)
  expect_s3_class(units, "data.table")
  expect_named(units, c("drug", "unit", "unit_source", "converted_from"))
  expect_true(all(units$unit == "uM"))
  expect_true(all(units$unit_source == "assumed"))

  # the classed warning of an assumed unit is muffled, any other warning is not
  warns <- function(condition) {
    fn <- gDR:::.report_drug_units
    mockery::stub(fn, "gDRutils::get_drug_units", function(se) {
      warning(condition)
      data.table::data.table(drug = "G00002", unit = "uM", unit_source = "assumed", converted_from = NA_character_)
    })
    fn(se)
  }
  assumed <- structure(class = c("gDR_units_legacy_assumed", "gDR_units_assumed", "warning", "condition"),
                       list(message = "units assumed", call = NULL))
  expect_no_warning(warns(assumed))
  expect_warning(warns(simpleWarning("another warning")), "another warning")

  # the real function: the warning is given once per session, so forget that it was
  reset <- tryCatch(utils::getFromNamespace(".reset_units_warning", "gDRutils"), error = function(e) NULL)
  if (!is.null(reset)) {
    reset()
    expect_warning(gDRutils::get_drug_units(se), class = "gDR_units_assumed")
    reset()
    expect_no_warning(gDR:::.report_drug_units(se))
  }

  # a stored unit is read as it is, with no assumption
  drugs <- gDRutils::get_drug_units(se)$drug
  stored <- gDRutils::set_drug_units(se, stats::setNames(rep("nM", length(drugs)), drugs))
  expect_no_warning(units <- gDR:::.report_drug_units(stored))
  expect_true(all(units$unit == "nM"))
  expect_true(all(units$unit_source == "declared"))
})

test_that("the axis label of a report plot changes only when a unit is stored for the drug", {
  testthat::skip_if_not_installed("gDRplots")
  qc_panel <- getExportedValue("gDRplots", "plot_dose_response_sa_qc_panel")
  testthat::skip_if_not("conc_unit" %in% names(formals(qc_panel)), "the installed gDRplots has no conc_unit argument")
  sa_name <- gDRutils::get_supported_experiments("sa")
  se <- gDRutils::get_synthetic_data("finalMAE_small")[[sa_name]]
  metrics <- gDRutils::convert_se_assay_to_dt(se, "Metrics", unify_metadata = TRUE, merge_additional_variables = TRUE)
  averaged <- gDRutils::convert_se_assay_to_dt(se, "Averaged", unify_metadata = TRUE,
                                               merge_additional_variables = TRUE)
  cl <- unique(metrics[["CellLineName"]])[1]
  drugs <- unique(metrics[["DrugName"]])[2:3]
  ids <- vapply(drugs, function(d) unique(metrics[["Gnumber"]][metrics[["DrugName"]] == d]), character(1))
  conc_label <- function(unit) bquote(.("Concentration") ~ "[" ~ .(unit) ~ "]")
  micromolar <- bquote(.("Concentration") ~ "[" ~ mu * M ~ "]")

  # the calls of the report: the arguments are passed the way the template passes them
  report_panel <- function(object, normalization_type = "RV") {
    qc_panel(dt_metrics = metrics, dt_average = averaged, cl_name = cl, d_names = drugs,
             normalization_type = normalization_type, conc_unit = gDR:::.report_drug_units(object),
             experiment_type = sa_name)
  }
  without_arguments <- qc_panel(dt_metrics = metrics, dt_average = averaged, cl_name = cl, d_names = drugs,
                                normalization_type = "RV")

  # no unit stored: the axis is the one the plot has without the arguments, micromolar
  plain <- report_panel(se)
  expect_identical(plain[["labels"]][["x"]], micromolar)
  expect_identical(plain[["labels"]][["x"]], without_arguments[["labels"]][["x"]])
  expect_identical(ggplot2::ggplot_build(plain)$data, ggplot2::ggplot_build(without_arguments)$data)

  # nanomolar for one of the two drugs: the axis lists both units
  one_nm <- gDRutils::set_drug_units(se, stats::setNames("nM", ids[[1]]))
  expect_identical(report_panel(one_nm)[["labels"]][["x"]], conc_label("nM, \U00B5M"))
  # nanomolar for both
  both_nm <- gDRutils::set_drug_units(se, stats::setNames(rep("nM", 2L), ids))
  expect_identical(report_panel(both_nm)[["labels"]][["x"]], conc_label("nM"))
  # a unit that is stored for another drug changes nothing here
  other <- setdiff(gDR:::.report_drug_units(se)$drug, ids)[[1]]
  elsewhere <- gDRutils::set_drug_units(se, stats::setNames("nM", other))
  expect_identical(report_panel(elsewhere)[["labels"]][["x"]], micromolar)

  # the response axis shows the label that the experiment type declares for the normalization
  expect_identical(without_arguments[["labels"]][["y"]], "RV")
  expect_identical(plain[["labels"]][["y"]], "Relative Viability")
  expect_identical(report_panel(se, "GR")[["labels"]][["y"]], "GR value")
})
