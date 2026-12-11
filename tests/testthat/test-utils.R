context("utils")

test_that("import_data", {

  # Define path for data stored in gDR package
  dataDir <- system.file("extdata", "data1", package = "gDRimport")

  # Extract path for example raw_data
  manifest <- list.files(dataDir, pattern = "manifest", full.names = TRUE)
  template <- list.files(dataDir, pattern = "Template", full.names = TRUE)
  raw_data <- list.files(dataDir, pattern = "^RawData", full.names = TRUE)
  suppressWarnings(
    checkmate::expect_data_table(import_data(manifest, template, raw_data))
  )
})

test_that("gDR imports MultiAssayExperiment, so an MAE read from a file keeps its names", {
  # the selection of report data fails on MultiAssayExperiment >= 1.38 when names() of the MAE is empty
  expect_true("MultiAssayExperiment" %in% names(getNamespaceImports("gDR")))
})

test_that("gDR imports no deprecated gDRutils functions", {
  # a deprecated function is removed later and the gDR namespace would then fail to load
  imported <- setdiff(getNamespaceImports("gDR")[["gDRutils"]], "")
  is_deprecated <- vapply(imported, function(f) {
    any(grepl(".Deprecated", deparse(getExportedValue("gDRutils", f)), fixed = TRUE))
  }, logical(1))
  expect_length(imported, 1)
  expect_identical(names(which(is_deprecated)), character(0))
})
