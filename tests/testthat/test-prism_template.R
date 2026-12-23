test_that("the PRISM template plots GR values when plot_GR is on", {
  # ifelse() returns a result as long as its test, so a single TRUE gave only "RV"
  path <- system.file("report_templates", "3-1-PRISM_analysis.Rmd", package = "gDR")
  testthat::skip_if(path == "", "template not installed")
  lines <- readLines(path, warn = FALSE)
  code <- grep("^normalization_type_vec <- ", lines, value = TRUE)
  expect_length(code, 2L)

  norm_types <- function(plot_GR) {
    env <- new.env()
    eval(parse(text = whisker::whisker.render(code[1], list(plot_GR = plot_GR))), envir = env)
    env$normalization_type_vec
  }
  expect_equal(norm_types(TRUE), c("RV", "GR"))
  expect_equal(norm_types(FALSE), "RV")
  expect_identical(code[1], code[2])
})

test_that("the PRISM template skips the feature sets and drugs that have no association plots", {
  # without feature data the plot list holds only the metadata columns, so the RV branch got NULL
  path <- system.file("report_templates", "3-1-PRISM_analysis.Rmd", package = "gDR")
  testthat::skip_if(path == "", "template not installed")
  lines <- readLines(path, warn = FALSE)
  chunk_code <- function(label) {
    start <- grep(sprintf("^```\\{r %s[,}]", label), lines)
    end <- start + which(lines[-seq_len(start)] == "```")[1]
    whisker::whisker.render(paste(lines[(start + 1):(end - 1)], collapse = "\n"), list(viz_format = "png"))
  }

  saved <- new.env()
  saved$paths <- character(0)
  run_chunk <- function(label, ids, vars) {
    env <- list2env(vars, envir = new.env(parent = environment()))
    env$feature_sets <- "expression"
    env$metadata_columns <- "lineage"
    env$wd <- tempdir()
    env$obj_plot <- list(
      ls_plot = list(lineage = stats::setNames(list(list(RV = list(volcano = "plot"))), ids[1])),
      ls_assoc_data = list(lineage = stats::setNames(list(list(RV = list(table = data.frame(rho = 0.5)))), ids[1]))
    )
    env$prep_filename_path <- function(plt_list, prefix = NULL, path_file = NULL, file_format = NULL) {
      stopifnot(is.list(plt_list))
      as.list(file.path(path_file, paste0(prefix, names(plt_list))))
    }
    env$neutralize_spaces <- function(x) gsub(" ", "_", x)
    env$loop <- lapply
    env$save_plot <- function(plt, path, format) saved$paths <- c(saved$paths, path)
    env$write_xlsx <- function(x, path) saved$paths <- c(saved$paths, path)
    env$prep_nested_plot_chunk <- function(plt_list, link_list, dwn_list, chunk_name) link_list
    env$setorder <- data.table::setorder
    eval(parse(text = chunk_code(label)), envir = env)
    env$ls_link
  }

  sa_links <- run_chunk("txt_feature_meta_sa", c("drug A", "drug B"), list(drug_name_vec = c("drug A", "drug B")))
  expect_identical(names(sa_links), "lineage")
  expect_identical(names(sa_links$lineage), "drug A")

  combo <- data.table::data.table(DrugName = c("drug A", "drug B"), DrugName_2 = "drug C")
  combo_links <- run_chunk("txt_feature_meta_combo", c("drug A x drug C", "drug B x drug C"),
                           list(response_metrics_combo = combo, drug_name_vec = c("drug A", "drug B"),
                                codrug_name_vec = "drug C"))
  expect_identical(names(combo_links), "lineage")
  expect_identical(names(combo_links$lineage), "drug A x drug C")
  expect_length(saved$paths, 4L)
})
