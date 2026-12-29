skills_dir <- system.file("skills", package = "gDR")
skill_names <- c(
  "gdr_process_input_data",
  "gdr_generate_plots_and_tables",
  "gdr_data_manipulation",
  "gdr_custom_fit",
  "gdr_timecourse_analysis"
)

.skill_files <- function(skill) {
  list.files(file.path(skills_dir, skill), recursive = TRUE, full.names = TRUE)
}
.skill_text <- function(files) {
  unlist(lapply(files, readLines, warn = FALSE), use.names = FALSE)
}

test_that("the agent skills ship with gDR", {
  expect_true(nzchar(skills_dir))
  expect_setequal(list.dirs(skills_dir, recursive = FALSE, full.names = FALSE), skill_names)
  for (skill in skill_names) {
    expect_true(file.exists(file.path(skills_dir, skill, "SKILL.md")), info = skill)
    expect_true(file.exists(file.path(skills_dir, skill, "environment.yml")), info = skill)
  }
})

test_that("each SKILL.md is named after its folder and describes when to use it", {
  skip_if_not_installed("yaml")
  for (skill in skill_names) {
    lines <- readLines(file.path(skills_dir, skill, "SKILL.md"), warn = FALSE)
    fence <- which(lines == "---")
    expect_gte(length(fence), 2, label = skill)
    meta <- yaml::yaml.load(paste(lines[(fence[1] + 1):(fence[2] - 1)], collapse = "\n"))
    expect_identical(meta$name, skill)
    expect_gt(nchar(meta$description), 200)
    expect_lte(nchar(meta$description), 1024)
    expect_null(meta$metadata, info = skill)
  }
})

test_that("each environment.yml lists packages and installs only from public sources", {
  skip_if_not_installed("yaml")
  for (skill in skill_names) {
    env <- yaml::read_yaml(file.path(skills_dir, skill, "environment.yml"))
    expect_setequal(names(env), c("r_packages", "sources"))
    expect_setequal(names(env$sources), c("bioconductor", "github"))
    expect_identical(env$sources$github, "gdrplatform")
    versions <- unlist(env$r_packages)
    expect_true(all(versions == "" | grepl("^>=[0-9]+(\\.[0-9]+)+$", versions)), info = skill)
  }
})

test_that("the skills point only at the gdrplatform organization and carry no e-mail address", {
  for (skill in skill_names) {
    text <- .skill_text(.skill_files(skill))
    urls <- unlist(regmatches(text, gregexpr("https?://[^ )>`\"']+", text)))
    urls <- sub("[*.,;]+$", "", urls)
    expect_true(all(grepl("^https://github\\.com/gdrplatform/", urls)), info = skill)
    expect_false(any(grepl("[A-Za-z0-9._-]+@[A-Za-z0-9-]+\\.[A-Za-z]+", text)), info = skill)
  }
})

test_that("every gDR function a skill names is exported by its package", {
  for (skill in skill_names) {
    text <- .skill_text(.skill_files(skill))
    refs <- unique(unlist(regmatches(text, gregexpr("\\bgDR[A-Za-z]*::[A-Za-z_.][A-Za-z0-9_.]*", text))))
    for (ref in refs) {
      parts <- strsplit(ref, "::", fixed = TRUE)[[1]]
      if (requireNamespace(parts[[1]], quietly = TRUE)) {
        expect_true(parts[[2]] %in% getNamespaceExports(parts[[1]]), info = paste(skill, ref))
      }
    }
  }
})

test_that("the skill scripts parse", {
  scripts <- unlist(lapply(skill_names, function(skill) {
    grep("\\.R$", .skill_files(skill), value = TRUE)
  }))
  expect_gte(length(scripts), 4)
  for (script in scripts) {
    expect_no_error(parse(script))
  }
})

test_that("the skill scripts read assays through exported gDR functions", {
  scripts <- unlist(lapply(skill_names, function(skill) {
    grep("\\.R$", .skill_files(skill), value = TRUE)
  }))
  for (script in scripts) {
    expect_false(any(grepl("BumpyMatrix::", readLines(script, warn = FALSE), fixed = TRUE)),
                 info = basename(script))
  }
})

test_that("the processing script avoids the deprecated validator argument and its list names gDRplots", {
  script <- parse(file.path(skills_dir, "gdr_process_input_data", "scripts", "gdr_process_input_data.R"))
  is_ext <- vapply(script, function(e) {
    is.call(e) && identical(e[[1]], as.name("<-")) && identical(e[[2]], as.name(".gdr_valid_ext"))
  }, logical(1))
  expect_true(any(is_ext))
  expect_false(any(grepl("expect_single_agent", deparse(script), fixed = TRUE)))
  skip_if_not_installed("yaml")
  env <- yaml::read_yaml(file.path(skills_dir, "gdr_process_input_data", "environment.yml"))
  expect_true("gDRplots" %in% names(env$r_packages))
})

test_that("the processing skill stops on a FAIL verdict before it takes the script", {
  text <- paste(readLines(file.path(skills_dir, "gdr_process_input_data", "SKILL.md"), warn = FALSE),
                collapse = " ")
  text <- gsub("[[:space:]]+", " ", text)
  validator <- regexpr("gDRimport::validate_gdr_input(", text, fixed = TRUE)
  stop_rule <- regexpr("A FAIL verdict stops processing", text, fixed = TRUE)
  script <- regexpr("Take the processing script", text, fixed = TRUE)
  expect_true(all(c(validator, stop_rule, script) > 0))
  expect_true(validator < stop_rule && stop_rule < script)
})

test_that("the skills contain no em-dash or en-dash", {
  files <- c(unlist(lapply(skill_names, .skill_files)), file.path(skills_dir, "AGENTS.md"))
  dashes <- vapply(c(0x2013, 0x2014), intToUtf8, character(1))
  for (f in files) {
    text <- readLines(f, warn = FALSE)
    for (d in dashes) {
      expect_false(any(grepl(d, text, fixed = TRUE, useBytes = TRUE)), info = f)
    }
  }
})

test_that("the guide for agents names every skill and points only at the gdrplatform organization", {
  guide <- file.path(skills_dir, "AGENTS.md")
  expect_true(file.exists(guide))
  text <- readLines(guide, warn = FALSE)
  for (skill in skill_names) {
    expect_true(any(grepl(skill, text, fixed = TRUE)), info = skill)
  }
  urls <- unlist(regmatches(text, gregexpr("https?://[^ )>`\"']+", text)))
  urls <- sub("[*.,;]+$", "", urls)
  expect_true(all(grepl("^https://github\\.com/gdrplatform/", urls)))
  expect_false(any(grepl("[A-Za-z0-9._-]+@[A-Za-z0-9-]+\\.[A-Za-z]+", text)))
  refs <- unique(unlist(regmatches(text, gregexpr("\\bgDR[A-Za-z]*::[A-Za-z_.][A-Za-z0-9_.]*", text))))
  expect_gte(length(refs), 1)
  for (ref in refs) {
    parts <- strsplit(ref, "::", fixed = TRUE)[[1]]
    if (requireNamespace(parts[[1]], quietly = TRUE)) {
      expect_true(parts[[2]] %in% getNamespaceExports(parts[[1]]), info = ref)
    }
  }
})

test_that("the types table of the guide for agents is the one the registry gives", {
  text <- readLines(file.path(skills_dir, "AGENTS.md"), warn = FALSE)
  records <- gDRutils::get_experiment_types()
  expected <- vapply(records, function(r) {
    sprintf("| `%s` | `%s` | %s | %s | %s | %s |", r[["name"]], r[["key"]], r[["status"]],
            toString(gDRutils::get_experiment_normalizations(r[["name"]])),
            if (isTRUE(r[["report"]])) "yes" else "no", sub("\\. .*$", "", r[["description"]]))
  }, character(1))
  table_rows <- grep("^\\| `[^`]+` \\| `", text, value = TRUE)
  expect_identical(table_rows, unname(expected))
})
