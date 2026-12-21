context("utils")

test_that("import_data", {

  # Define path for data stored in gDR package
  dataDir <- system.file("extdata", "data1", package = "gDRimport")

  # Extract path for example raw_data
  manifest <- list.files(dataDir, pattern = "manifest", full.names = TRUE)
  template <- list.files(dataDir, pattern = "Template", full.names = TRUE)
  raw_data <- list.files(dataDir, pattern = "^RawData", full.names = TRUE)
  # the input is checked before the import, and its INFO findings are reported
  expect_message(
    suppressWarnings(checkmate::expect_data_table(import_data(manifest, template, raw_data))),
    "INFO import_corrections"
  )
})

# A copy of the bench input of gDRimport with a concentration that is not a number, which
# load_data() drops without an error.
.broken_bench_input <- function(envir = parent.frame()) {
  dir <- withr::local_tempdir(.local_envir = envir)
  file.copy(list.files(system.file("extdata", "data1", package = "gDRimport"), full.names = TRUE), dir)
  template <- file.path(dir, "Template_7daytreated.xlsx")
  sheets <- lapply(stats::setNames(nm = readxl::excel_sheets(template)), function(s) {
    readxl::read_excel(template, sheet = s, col_names = FALSE, .name_repair = "minimal")
  })
  conc <- sheets[["Concentration"]]
  col <- which(vapply(conc, is.numeric, logical(1)))[[1]]
  conc[[col]] <- as.character(conc[[col]])
  conc[[col]][which(!is.na(conc[[col]]))[[1]]] <- "1,5"
  sheets[["Concentration"]] <- conc
  writexl::write_xlsx(sheets, template, col_names = FALSE)
  list(
    manifest = file.path(dir, "manifest.xlsx"),
    template = list.files(dir, pattern = "Template", full.names = TRUE),
    raw_data = list.files(dir, pattern = "^RawData.*xlsx$", full.names = TRUE)
  )
}

test_that("import_data stops on bench input that fails validation", {
  input <- .broken_bench_input()
  expect_error(
    suppressMessages(import_data(input$manifest, input$template, input$raw_data)),
    "FAIL concentration_not_numeric"
  )
})

test_that("import_data with validate_input = FALSE imports without the check", {
  input <- .broken_bench_input()
  validator <- mockery::mock(NULL)
  local_mocked_bindings(validate_gdr_input = validator, .package = "gDRimport")
  suppressWarnings(checkmate::expect_data_table(
    import_data(input$manifest, input$template, input$raw_data, validate_input = FALSE)
  ))
  mockery::expect_called(validator, 0)
})

test_that("gDR imports MultiAssayExperiment, so an MAE read from a file keeps its names", {
  # the selection of report data fails on MultiAssayExperiment >= 1.38 when names() of the MAE is empty
  expect_true("MultiAssayExperiment" %in% names(getNamespaceImports("gDR")))
})

test_that("gDR imports no deprecated functions from the gDR packages it depends on", {
  # a deprecated function is removed later and the gDR namespace would then fail to load
  # sees only direct .Deprecated() calls (not .Defunct or lifecycle) and also flags a deprecated argument
  imports <- getNamespaceImports("gDR")
  for (pkg in c("gDRutils", "gDRcore", "gDRimport")) {
    imported <- unique(unlist(imports[names(imports) == pkg], use.names = FALSE))
    expect_gt(length(imported), 0)
    is_deprecated <- vapply(imported, function(f) {
      any(grepl(".Deprecated", deparse(getExportedValue(pkg, f)), fixed = TRUE))
    }, logical(1))
    expect_false(any(is_deprecated), info = paste0(pkg, ": ", toString(imported[is_deprecated])))
  }
})

test_that(".validate_bench_input stops on FAIL and only warns when a check itself errors", {
  findings <- function(check, severity) {
    list(findings = data.frame(check = check, severity = severity, detail = "d"))
  }
  local_mocked_bindings(validate_gdr_input = function(...) findings("internal", "FAIL"), .package = "gDRimport")
  expect_warning(.validate_bench_input("m", "t", "r", "EnVision"), "could not finish")
  local_mocked_bindings(validate_gdr_input = function(...) findings("concentration_not_numeric", "FAIL"),
                        .package = "gDRimport")
  expect_error(.validate_bench_input("m", "t", "r", "EnVision"), "concentration_not_numeric")
})
