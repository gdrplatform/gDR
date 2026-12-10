# Values the caller or the data supply that are also R code, quotes or knitr markup. Each one sets
# the `gdr_value_code_ran` option if any of it runs.
code_in_values <- c(
  dquote = "a\"); options(gdr_value_code_ran = TRUE); (\"",
  squote = "a'); options(gdr_value_code_ran = TRUE); ('",
  backslash = "C:\\dir\\",
  inline = "x `r options(gdr_value_code_ran = TRUE)`",
  newline = "x\n```{r}\noptions(gdr_value_code_ran = TRUE)\n```",
  markup = "a&b <i>c</i> {d}"
)

# Whisker tags of the R chunks of a template, as "name" for {{name}} and "{name}" for {{{name}}}.
.code_tags <- function(path) {
  lines <- readLines(path, warn = FALSE)
  in_chunk <- FALSE
  tags <- character(0)
  for (line in lines) {
    if (grepl("^\\s*```+\\s*\\{", line)) {
      in_chunk <- TRUE
    } else if (in_chunk && grepl("^\\s*```+\\s*$", line)) {
      in_chunk <- FALSE
    } else if (in_chunk) {
      found <- regmatches(line, gregexpr("\\{\\{\\{?\\s*[A-Za-z0-9_.]+\\s*\\}?\\}\\}", line))[[1]]
      tags <- c(tags, gsub("^\\{\\{|\\}\\}$|\\s", "", found))
    }
  }
  unique(tags)
}

test_that(".r_string_literal returns R code that evaluates to the values", {
  for (quote in c("\"", "'")) {
    code <- .r_string_literal(unname(code_in_values), quote = quote)
    expect_false(grepl("\n", code, fixed = TRUE))
    expect_identical(eval(parse(text = sprintf("c(%s)", code))), unname(code_in_values))
  }
  expect_identical(.r_string_literal(NULL), "NULL")
  expect_identical(.r_string_literal("plain"), "\"plain\"")
})

test_that("format_vector_for_rmd quotes the values as R strings", {
  code <- format_vector_for_rmd(unname(code_in_values))
  expect_identical(eval(parse(text = sprintf("c(%s)", code))), unname(code_in_values))
  expect_identical(format_vector_for_rmd(c("a", "b")), "\"a\",\n  \"b\"")
  expect_identical(format_vector_for_rmd(NULL), "NULL")
})

test_that("literal_render_params survive both whisker tags and run nothing", {
  options(gdr_value_code_ran = NULL)
  withr::defer(options(gdr_value_code_ran = NULL))
  args <- list(meta_data_path = code_in_values[["dquote"]],
               feat_data_path = code_in_values[["backslash"]],
               configuration_file_path = code_in_values[["inline"]],
               feature_sets = unname(code_in_values),
               metadata_columns = code_in_values[c("squote", "markup")])
  params <- literal_render_params(args, output_dir = code_in_values[["newline"]])
  code <- whisker::whisker.render(paste(
    "wd <- {{{output_dir_literal}}}",
    "meta <- {{{meta_data_path_literal}}}",
    "feat <- {{{feat_data_path_literal}}}",
    "config_arg <- {{{configuration_file_path_literal}}}",
    "feature_sets <- c({{{feature_sets}}})",
    "metadata_columns <- c({{{metadata_columns}}})",
    # templates written before the literals, with the double tag whisker HTML-escapes
    "old_feature_sets <- c({{feature_sets}})",
    sep = "\n"), params)
  exprs <- parse(text = code)
  expect_length(exprs, 7L)
  env <- new.env()
  for (e in exprs) eval(e, env)
  expect_null(getOption("gdr_value_code_ran"))
  expect_identical(env$wd, code_in_values[["newline"]])
  expect_identical(env$meta, code_in_values[["dquote"]])
  expect_identical(env$feat, code_in_values[["backslash"]])
  expect_identical(env$config_arg, code_in_values[["inline"]])
  expect_identical(env$feature_sets, unname(code_in_values))
  expect_identical(env$metadata_columns, unname(code_in_values[c("squote", "markup")]))
  # the old double tag cannot run code; it only HTML-escapes characters such as & and "
  expect_length(env$old_feature_sets, length(code_in_values))

  empty <- literal_render_params(list(), output_dir = "/tmp/run")
  expect_identical(empty$meta_data_path_literal, "NULL")
  # no configuration file is an empty string, which the Incucyte templates test with nzchar()
  expect_identical(empty$configuration_file_path_literal, "\"\"")
  expect_identical(eval(parse(text = sprintf("c(%s)", empty$feature_sets))), NULL)
})

test_that("the templates put no unquoted caller value into R code", {
  # Tags allowed in R chunks: values the driver validates to a fixed set, numbers or flags, or
  # computes itself, and the {{{ }}} literals built with encodeString().
  vetted <- c("viz_format", "dpi", "verbose_mode", "with_decoding", "plot_GR", "analysis_mae_file",
              "{output_dir_literal}", "{meta_data_path_literal}", "{feat_data_path_literal}",
              "{configuration_file_path_literal}", "{feature_sets}", "{metadata_columns}",
              "{sa_metrics}", "{combo_score_metrics}", "{iso_levels}", "{manifest}", "{treatment}", "{raw_data}")
  templates <- list.files(system.file("report_templates", package = "gDR"), pattern = "\\.Rmd$",
                          full.names = TRUE, recursive = TRUE)
  testthat::skip_if(length(templates) == 0, "templates not installed")
  for (path in templates) {
    expect_identical(setdiff(.code_tags(path), vetted), character(0), label = basename(path))
  }
})

test_that("every template sets its working directory from the quoted literal", {
  templates <- list.files(system.file("report_templates", package = "gDR"), pattern = "\\.Rmd$",
                          full.names = TRUE, recursive = TRUE)
  testthat::skip_if(length(templates) == 0, "templates not installed")
  for (path in templates) {
    wd_lines <- grep("^wd <- ", readLines(path, warn = FALSE), value = TRUE)
    if (length(wd_lines) == 0) next
    literal <- .r_string_literal(code_in_values[["dquote"]])
    rendered <- whisker::whisker.render(wd_lines, list(output_dir_literal = literal))
    env <- new.env()
    eval(parse(text = rendered), env)
    expect_identical(env$wd, code_in_values[["dquote"]], label = basename(path))
  }
})

test_that("describe_report_selection shows selected names as written in markdown", {
  options(gdr_value_code_ran = NULL)
  withr::defer(options(gdr_value_code_ran = NULL))
  params <- resolve_analysis_params(list())
  selection <- list(drugs_of_interest = code_in_values[c("inline", "newline", "markup")])
  note <- describe_report_selection(params, selection)
  expect_identical(
    note,
    paste0("* **Drugs:** x &#96;r options(gdr_value_code_ran = TRUE)&#96;, ",
           "x &#96;&#96;&#96;&#123;r&#125; options(gdr_value_code_ran = TRUE) &#96;&#96;&#96;, ",
           "a&#38;b &#60;i&#62;c&#60;/i&#62; &#123;d&#125;")
  )
  knitr::knit(text = note, quiet = TRUE, envir = new.env())
  expect_null(getOption("gdr_value_code_ran"))
})

test_that("the data import step names plate files after the escaped barcode", {
  path <- system.file("report_templates", "1-data_import.Rmd", package = "gDR")
  testthat::skip_if(path == "", "template not installed")
  lines <- readLines(path, warn = FALSE)
  file_lines <- grep("\"plate_stack_\"", lines, value = TRUE, fixed = TRUE)
  expect_gte(length(file_lines), 2L)
  expect_true(all(grepl("escape_special_characters(barcode_name)", file_lines, fixed = TRUE)))
})
