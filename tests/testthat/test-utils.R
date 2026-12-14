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
