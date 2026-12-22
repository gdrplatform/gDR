# These tests render the report templates through run_report(), so that a chunk that fails on
# knit fails here. Rendering takes minutes, so they do not run on the Bioconductor builders.
# The import and the processing warn about the data (e.g. about the fits), and these warnings are
# not what the tests check. A warning in a chunk goes to the report and does not reach the test.

.skip_unless_templates_render <- function() {
  testthat::skip_on_bioc()
  testthat::skip_if_not(rmarkdown::pandoc_available(), "pandoc is not available")
  # the templates attach or call these packages; summarytools loads tcltk, which warns when there is
  # no display
  for (pkg in c("gDRplots", "gDRtestData", "BiocStyle", "ggplot2", "patchwork", "purrr",
                "summarytools", "writexl")) {
    suppressWarnings(testthat::skip_if_not_installed(pkg))
  }
}

.expect_rendered <- function(out, steps) {
  run_dir <- file.path(out, "current")
  for (step in steps) {
    expect_true(file.exists(file.path(run_dir, paste0(step, ".html"))), info = step)
  }
}

test_that("the templates render steps 1 to 3 of single-agent bench data", {
  .skip_unless_templates_render()
  td <- gDRimport::get_test_data()
  out <- tempfile("gdr_render_sa_")
  on.exit(unlink(out, recursive = TRUE), add = TRUE)

  # plate reader files, which step 1 imports with gDRimport
  suppressWarnings(run_report(
    manifest = gDRimport::manifest_path(td),
    treatment = paste(gDRimport::template_path(td), collapse = ","),
    raw_data = paste(gDRimport::result_path(td), collapse = ","),
    output_dir = out,
    steps = 1:3
  ))

  .expect_rendered(out, c("1-data_import", "2-processing_and_QC", "3-analysis"))
})

test_that("the templates render steps 1 to 3 of combination data", {
  .skip_unless_templates_render()
  out <- tempfile("gdr_render_combo_")
  on.exit(unlink(out, recursive = TRUE), add = TRUE)
  # a 3 x 2 drug matrix for 2 cell lines, as a long table
  mae <- gDRutils::get_synthetic_data("finalMAE_combo_matrix_small.qs2")
  long_table <- tempfile("combo_", fileext = ".csv")
  on.exit(unlink(long_table), add = TRUE)
  data.table::fwrite(gDRcore::convert_mae_to_raw_data(mae), long_table)

  suppressWarnings(run_report(long_table = long_table, output_dir = out, steps = 1:3))

  .expect_rendered(out, c("1-data_import", "2-processing_and_QC", "3-analysis"))
})
