# The concentration units that a template declares reach the table of import_data(), and from it the
# experiments that the processing pipeline stores.

# The .tsv test data of gDRimport (a single-agent and a combination plate, drugs G01 to G05) in a new
# directory. `unit` and `unit_2` are named vectors, drug -> unit, written on the wells of the drug in
# Gnumber and in Gnumber_2 (controls get none); without them the templates are copied as they are.
.tsv_inputs <- function(unit = NULL, unit_2 = NULL) {
  td <- gDRimport::get_test_tsv_data()
  dir <- tempfile("gdr_import_units_")
  dir.create(dir)
  file.copy(c(td$m_file, td$r_files, td$t_files), dir)
  if (!is.null(unit) || !is.null(unit_2)) {
    path <- file.path(dir, basename(grep("Template_trt", td$t_files, value = TRUE)))
    tpl <- data.table::fread(path, sep = "\t")
    if (!is.null(unit)) {
      data.table::set(tpl, j = "Unit", value = unname(unit[tpl$Gnumber]))
    }
    if (!is.null(unit_2)) {
      data.table::set(tpl, j = "Unit_2", value = unname(unit_2[tpl$Gnumber_2]))
    }
    data.table::fwrite(tpl, path, sep = "\t", na = "")
  }
  list(
    manifest = file.path(dir, basename(td$m_file)),
    templates = file.path(dir, basename(td$t_files)),
    results = file.path(dir, basename(td$r_files)),
    dir = dir
  )
}

.import_tsv <- function(inputs, ...) {
  suppressWarnings(suppressMessages(import_data(inputs$manifest, inputs$templates, inputs$results, ...)))
}

# the units that the experiments of `mae` store, as a named character vector drug -> "unit/source"
.stored_units <- function(mae, experiment) {
  got <- suppressWarnings(gDRutils::get_drug_units(mae[[experiment]]))
  stats::setNames(sprintf("%s/%s", got$unit, got$unit_source), got$drug)
}

.nm_mm_inputs <- function() {
  .tsv_inputs(unit = c(G01 = "nM", G02 = "nM"), unit_2 = c(G03 = "mM", G04 = "mM", G05 = "mM"))
}

test_that("import_data() carries the units of the columns Unit and Unit_2 of a template", {
  inputs <- .nm_mm_inputs()
  for (annotate in c(TRUE, FALSE)) {
    dt <- .import_tsv(inputs, annotate = annotate)
    units <- attr(dt, "gDR_import", exact = TRUE)$units
    expect_equal(units[["drug"]], c("G01", "G02", "G03", "G04", "G05"))
    expect_equal(units[["unit"]], c("nM", "nM", "mM", "mM", "mM"))
    expect_equal(units[["source"]], rep("declared", 5))
    expect_equal(units[["level"]], rep("well", 5))
    # the unit columns are not columns of the table
    expect_false(any(c("Unit", "Unit_2") %in% names(dt)))
  }
})

test_that("the units of a template are stored in each experiment by the processing pipeline", {
  dt <- .import_tsv(.nm_mm_inputs())
  mae <- suppressMessages(suppressWarnings(gDRcore::runDrugResponseProcessingPipeline(dt)))
  declared <- c(G01 = "nM/declared", G02 = "nM/declared", G03 = "mM/declared", G04 = "mM/declared",
                G05 = "mM/declared")
  for (experiment in names(mae)) {
    stored <- .stored_units(mae, experiment)
    expect_equal(stored, declared[names(stored)], info = experiment)
  }
  expect_gt(length(names(mae)), 1L)
})

test_that("import_data() on a template without unit columns carries no unit record", {
  dt <- .import_tsv(.tsv_inputs())
  expect_null(attr(dt, "gDR_import", exact = TRUE)$units)
  mae <- suppressMessages(suppressWarnings(gDRcore::runDrugResponseProcessingPipeline(dt)))
  # the object stays as one stored before units were recorded: the unit is assumed, with a warning
  se <- mae[[1]]
  expect_null(S4Vectors::metadata(se)[["drug_units"]])
  # gDRutils gives this warning once per session
  gDRutils:::.reset_units_warning()
  expect_warning(got <- gDRutils::get_drug_units(se), "assumed")
  expect_equal(unique(got$unit), "uM")
  expect_equal(unique(got$unit_source), "assumed")
})

test_that("import_data() stops on a unit that is not a known unit and lists the known units", {
  inputs <- .tsv_inputs(unit = c(G01 = "foo", G02 = "nM"))
  expect_error(
    .import_tsv(inputs),
    "unknown concentration unit: 'foo'; known units are: M, mM, uM, nM, pM, fM",
    fixed = TRUE
  )
})

test_that("import_data() carries the units of a long table", {
  long_table <- data.table::data.table(
    Gnumber = c("vehicle", "G1", "G1", "G2"),
    Gnumber_2 = c("vehicle", "vehicle", "G3", "vehicle"),
    clid = "CL1", Duration = 72,
    Concentration = c(0, 1, 2, 1), Concentration_2 = c(0, 0, 1, 0),
    ReadoutValue = 100,
    Unit = c(NA, "nM", "nM", "ug/mL"), Unit_2 = c(NA, NA, "pM", NA)
  )
  path <- tempfile(fileext = ".csv")
  data.table::fwrite(long_table, path)
  dt <- suppressWarnings(suppressMessages(import_data(long_table = path, annotate = FALSE)))
  units <- attr(dt, "gDR_import", exact = TRUE)$units
  expect_equal(units$drug, c("G1", "G2", "G3"))
  expect_equal(units$unit, c("nM", "ug/mL", "pM"))
  expect_equal(units$source, rep("declared", 3))
  expect_false(any(c("Unit", "Unit_2") %in% names(dt)))

  # a long table that declares no unit carries no record
  data.table::fwrite(long_table[, !c("Unit", "Unit_2")], path)
  dt <- suppressWarnings(suppressMessages(import_data(long_table = path, annotate = FALSE)))
  expect_null(attr(dt, "gDR_import", exact = TRUE)$units)
})
