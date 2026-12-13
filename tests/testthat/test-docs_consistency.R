# The vignette and the analysis report state facts about the code: call forms, argument names,
# the data types and the model that is fitted. These tests read those facts from the code.

.docs_pkgs <- c("gDR", "gDRcore", "gDRutils", "gDRimport")

.docs_function <- function(name) {
  for (pkg in .docs_pkgs) {
    if (name %in% getNamespaceExports(pkg)) {
      return(getExportedValue(pkg, name))
    }
  }
  NULL
}

# the installed source of the vignette, or the one of the source tree
.vignette_parts <- function() {
  path <- system.file("doc", "gDR.Rmd", package = "gDR")
  if (path == "") {
    path <- testthat::test_path("..", "..", "vignettes", "gDR.Rmd")
  }
  testthat::skip_if_not(file.exists(path), "vignette source not available")
  lines <- readLines(path, warn = FALSE)
  # a fence opens a block and the next fence closes it; only ```{r blocks hold code
  fence <- grepl("^\\s{0,3}```", lines)
  block <- cumsum(fence)
  r_blocks <- block[fence & grepl("^\\s{0,3}```\\{r", lines)]
  list(
    code = lines[block %in% r_blocks & !fence],
    prose = lines[block %% 2L == 0L & !fence]
  )
}

# every call to a named function in an expression, nested calls included
.docs_calls <- function(expr) {
  if (is.call(expr)) {
    own <- if (is.symbol(expr[[1L]])) list(expr) else list()
    c(own, unlist(lapply(as.list(expr), .docs_calls), recursive = FALSE))
  } else {
    list()
  }
}

.vignette_calls <- function(parts) {
  code_calls <- unlist(lapply(as.list(parse(text = parts$code)), .docs_calls), recursive = FALSE)
  # the spans between backticks in the prose that hold a call
  pieces <- unlist(lapply(strsplit(parts$prose, "`", fixed = TRUE), function(p) p[seq_along(p) %% 2L == 0L]))
  spans <- grep("(", grep("^[?]", pieces, value = TRUE, invert = TRUE), fixed = TRUE, value = TRUE)
  span_calls <- unlist(lapply(spans, function(s) {
    tryCatch(.docs_calls(parse(text = s)[[1L]]), error = function(e) list())
  }), recursive = FALSE)
  c(code_calls, span_calls)
}

test_that("the calls shown in the vignette match the signatures of the functions", {
  calls <- .vignette_calls(.vignette_parts())
  suite_calls <- Filter(function(cl) !is.null(.docs_function(as.character(cl[[1L]]))), calls)
  # the calls of the steps of the pipeline and of the identifiers are among them
  shown <- vapply(suite_calls, function(cl) as.character(cl[[1L]]), character(1))
  expect_true(all(c("import_data", "set_env_identifier", "create_and_normalize_SE", "fit_SE") %in% shown))
  for (cl in suite_calls) {
    fn <- .docs_function(as.character(cl[[1L]]))
    expect_error(match.call(fn, cl), NA, info = deparse1(cl))
  }
})

test_that("the arguments the vignette names for a function are arguments of it", {
  prose <- .vignette_parts()$prose
  pattern <- "arguments? (of|within|in) `([^`]+)`"
  lines <- grep(pattern, prose, value = TRUE)
  expect_gt(length(lines), 0L)
  for (line in lines) {
    fn_name <- regmatches(line, regexec(pattern, line))[[1L]][3L]
    fn <- .docs_function(fn_name)
    expect_false(is.null(fn), info = fn_name)
    named <- gsub("`", "", regmatches(line, gregexpr("`[A-Za-z_.][A-Za-z0-9_.]*`", line))[[1L]])
    named <- setdiff(named, fn_name)
    expect_true(all(named %in% names(formals(fn))),
                info = paste(fn_name, "has no argument", toString(setdiff(named, names(formals(fn))))))
  }
})

test_that("the data types the vignette names are data types of the code", {
  prose <- .vignette_parts()$prose
  lines <- grep("data types", prose, value = TRUE)
  expect_gt(length(lines), 0L)
  named <- gsub("'", "", unlist(regmatches(lines, gregexpr("'[^']+'", lines))))
  expect_gt(length(named), 0L)
  expect_true(all(named %in% gDRutils::get_supported_experiments()),
              info = paste("not a data type:", toString(setdiff(named, gDRutils::get_supported_experiments()))))
})

test_that("the analysis report names the fit type of a successful fit of the default fit", {
  path <- system.file("report_templates", "3-analysis.Rmd", package = "gDR")
  testthat::skip_if(path == "", "template not installed")
  line <- grep("^\\* `fit_type`: The status of the curve fit", readLines(path, warn = FALSE), value = TRUE)
  expect_length(line, 1L)
  named <- regmatches(line, regexec("\"(DRC[A-Za-z0-9]+)\" for a successful ([0-9])-parameter", line))[[1L]]
  expect_length(named, 3L)

  conc <- c(0.001, 0.003, 0.01, 0.03, 0.1, 0.3, 1, 3, 10)
  noise <- c(0.01, -0.01, 0.005, -0.005, 0.01, -0.01, 0.005, -0.005, 0)
  # the top of the curve is at 0.9, so a fit that estimates the top asymptote leaves 1
  dt <- data.table::data.table(
    Concentration = conc,
    x = 0.1 + 0.8 / (1 + (conc / 0.1)^1.5) + noise,
    normalization_type = "RV"
  )
  fit <- gDRutils::fit_drug_response_metrics(dt)
  expect_identical(fit$fit_type, named[2L])
  # the 3 parameters are h, x_inf and ec50, with the top asymptote x_0 fixed
  expect_identical(named[3L], "3")
  expect_identical(fit$x_0, 1)
  expect_match(line, "`x_0` fixed", fixed = TRUE)
  # the fit that estimates x_0 is the 4-parameter one, with another fit type
  fit_4p <- gDRutils::fit_drug_response_metrics_4p(dt)
  expect_identical(fit_4p$fit_type, "DRC4pHillFitModel")
  expect_gt(abs(fit_4p$x_0 - 1), 0.02)
})
