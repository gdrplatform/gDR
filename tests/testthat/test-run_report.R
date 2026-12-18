# Tests for run_report() and its helpers - the infrastructure-agnostic report driver.

# --- Tests for setup_run_environment (Resume Logic) ---

test_that("setup_run_environment handles resume mode correctly", {
  # Setup temporary directory
  root_dir <- tempfile("gdr_root")
  dir.create(root_dir)
  on.exit(unlink(root_dir, recursive = TRUE))

  # 1. Standard run (creates v1)
  # setup_run_environment creates 'v1' directory.
  # Ideally, the main pipeline creates 'current' symlink at the end.
  # We simulate this manually here.
  env1 <- setup_run_environment(root_dir, verbose_mode = FALSE, resume = FALSE)
  expect_true(dir.exists(file.path(root_dir, "v1")))
  file.symlink(file.path(root_dir, "v1"), file.path(root_dir, "current"))

  close(env1$stdout_con)
  close(env1$stderr_con)

  # 2. Subsequent standard run (creates v2)
  env2 <- setup_run_environment(root_dir, verbose_mode = FALSE, resume = FALSE)
  expect_true(dir.exists(file.path(root_dir, "v2")))

  # Update symlink manually to simulate successful v2 run
  unlink(file.path(root_dir, "current"))
  file.symlink(file.path(root_dir, "v2"), file.path(root_dir, "current"))

  close(env2$stdout_con)
  close(env2$stderr_con)

  # 3. Resume Mode (should use existing v2 via 'current')
  env3 <- setup_run_environment(root_dir, verbose_mode = FALSE, resume = TRUE)
  # output_dir should resolve to the v2 path
  expect_equal(normalizePath(env3$output_dir), normalizePath(file.path(root_dir, "v2")))

  close(env3$stdout_con)
  close(env3$stderr_con)

  # 4. Resume fail (missing 'current' symlink)
  unlink(file.path(root_dir, "current"))
  expect_error(
    setup_run_environment(root_dir, resume = TRUE),
    "RESUME MODE FAILED"
  )
})

# --- Tests for validate_and_prepare_inputs (MAE Steps Logic) ---

test_that("validate_and_prepare_inputs filters steps for MAE input", {
  # Create a dummy MAE file
  dummy_mae_path <- tempfile(fileext = ".qs2")
  # A minimal valid MAE object to pass checkmate::assert_class
  mae <- MultiAssayExperiment::MultiAssayExperiment()
  qs2::qs_save(mae, dummy_mae_path)
  on.exit(unlink(dummy_mae_path))

  # Access internal function
  val_func <- gDR:::validate_and_prepare_inputs

  # Stub validate_MAE. We deliberately do not reassign val_func.
  # We only stub validate_MAE because the empty MAE might fail business logic checks,
  # but we are only testing the 'steps' logic here.
  mockery::stub(val_func, "gDRutils::validate_MAE", TRUE)

  # Scenario 1: Default steps (1:3) with MAE input -> Should keep only 3
  args1 <- list(mae = dummy_mae_path, steps = 1:3, output_dir = ".")
  res1 <- val_func(args1, data_type = "mae")
  expect_equal(res1$steps, 3)

  # Scenario 2: Full pipeline (1:4) -> Should keep 3 and 4
  args2 <- list(mae = dummy_mae_path, steps = 1:4, output_dir = ".")
  res2 <- val_func(args2, data_type = "mae")
  expect_equal(res2$steps, c(3, 4))

  # Scenario 3: Only publication (4) -> Should keep 4
  args3 <- list(mae = dummy_mae_path, steps = 4, output_dir = ".")
  res3 <- val_func(args3, data_type = "mae")
  expect_equal(res3$steps, 4)

  # Scenario 4: Invalid steps (1) -> Fallback to 3
  args4 <- list(mae = dummy_mae_path, steps = 1, output_dir = ".")
  expect_warning(
    res4 <- val_func(args4, data_type = "mae"),
    "Invalid steps requested for MAE input"
  )
  expect_equal(res4$steps, 3)
})

# --- Tests for run_report (generic driver) ---

# Builds a temporary template directory with renderable stubs for every pipeline step.
.setup_dummy_templates <- function() {
  template_dir <- tempfile("templates")
  dir.create(template_dir)

  rmd_files <- c(
    "1-data_import.Rmd",
    "2-processing_and_QC.Rmd",
    "3-analysis.Rmd",
    "4-publish_results.Rmd"
  )
  for (f in rmd_files) {
    writeLines("# dummy step", file.path(template_dir, f))
  }
  file.create(file.path(template_dir, "gdr_logo-01.png"))

  template_dir
}

# Stubs every side effect of run_report() that would touch the file system or render a report.
.stub_run_report_io <- function(test_fn, output_dir, render_mock) {
  mockery::stub(test_fn, "setup_run_environment", function(...) {
    list(
      output_dir = output_dir,
      stdout_con = file(tempfile(), open = "wt"),
      stderr_con = file(tempfile(), open = "wt")
    )
  })
  # These run in prepare_report_steps(), out of reach of a stub on test_fn.
  local_mocked_bindings(
    determine_data_type = function(...) "bench",
    stage_and_update_paths = function(args, ...) args,
    validate_and_prepare_inputs = function(args, ...) list(),
    .env = parent.frame()
  )
  mockery::stub(test_fn, "rmarkdown::render", render_mock)
  mockery::stub(test_fn, "create_symlink_to_current", NULL)
  # the data of steps 1 and 2 (import and processing) is not what these tests are about
  mockery::stub(test_fn, "run_report_data_step", NULL)

  test_fn
}

test_that("run_report renders every requested step with all hooks left NULL", {

  dummy_out <- tempfile()
  dir.create(dummy_out)
  template_dir <- .setup_dummy_templates()
  on.exit({
    unlink(dummy_out, recursive = TRUE)
    unlink(template_dir, recursive = TRUE)
  })

  mock_render <- mockery::mock(TRUE, cycle = TRUE)
  test_fn <- .stub_run_report_io(run_report, dummy_out, mock_render)

  expect_no_error(
    test_fn(
      manifest = "manifest.xlsx",
      output_dir = dummy_out,
      rmd_template_path = template_dir,
      steps = 1:3
    )
  )

  expect_length(mockery::mock_args(mock_render), 3)
})

test_that("run_report hands validate_input to the data steps", {
  dummy_out <- withr::local_tempdir()
  template_dir <- .setup_dummy_templates()
  withr::defer(unlink(template_dir, recursive = TRUE))
  test_fn <- .stub_run_report_io(run_report, dummy_out, mockery::mock(TRUE, cycle = TRUE))
  data_step <- mockery::mock(NULL, cycle = TRUE)
  mockery::stub(test_fn, "run_report_data_step", data_step)

  test_fn(manifest = "manifest.xlsx", output_dir = dummy_out, rmd_template_path = template_dir,
          steps = 1:3, validate_input = FALSE)
  mockery::expect_called(data_step, 3)
  expect_false(mockery::mock_args(data_step)[[1]][[5]])
})

test_that("run_report_data_step passes validate_input to import_data", {
  out <- withr::local_tempdir()
  dir.create(file.path(out, "gDR_data"))
  importer <- mockery::mock(data.table::data.table(x = 1))
  local_mocked_bindings(import_data = importer)
  plan <- list(data_type = "bench", args = list(manifest = "m.xlsx", treatment = "t.xlsx", raw_data = "r.xlsx"))

  run_report_data_step(plan, "1-data_import.Rmd", out, validate_input = FALSE)
  expect_false(mockery::mock_args(importer)[[1]][["validate_input"]])
})

test_that("run_report calls every hook once, in pipeline order", {

  dummy_out <- tempfile()
  dir.create(dummy_out)
  template_dir <- .setup_dummy_templates()
  on.exit({
    unlink(dummy_out, recursive = TRUE)
    unlink(template_dir, recursive = TRUE)
  })

  test_fn <- .stub_run_report_io(run_report, dummy_out, mockery::mock(TRUE, cycle = TRUE))

  calls <- character(0)
  record <- function(name) {
    function(...) {
      calls <<- c(calls, name)
      invisible(NULL)
    }
  }

  test_fn(
    manifest = "manifest.xlsx",
    output_dir = dummy_out,
    rmd_template_path = template_dir,
    steps = 1,
    on_resolve_inputs = function(args, extra_render_params) {
      calls <<- c(calls, "resolve")
      list(args = args, extra_render_params = extra_render_params)
    },
    on_start = record("start"),
    on_before_render = record("before_render"),
    on_success = record("success"),
    on_failure = record("failure")
  )

  expect_equal(calls, c("start", "resolve", "before_render", "success"))
})

test_that("run_report runs on_failure before the output directory is removed", {

  dummy_out <- tempfile()
  dir.create(dummy_out)
  template_dir <- .setup_dummy_templates()
  on.exit({
    unlink(dummy_out, recursive = TRUE)
    unlink(template_dir, recursive = TRUE)
  })

  test_fn <- .stub_run_report_io(run_report, dummy_out, mockery::mock(TRUE, cycle = TRUE))
  local_mocked_bindings(determine_data_type = function(...) stop("boom"))

  seen <- new.env(parent = emptyenv())

  expect_error(
    test_fn(
      manifest = "manifest.xlsx",
      output_dir = dummy_out,
      rmd_template_path = template_dir,
      steps = 1,
      on_failure = function(output_dir, error_message) {
        seen$dir_existed <- dir.exists(output_dir)
        seen$message <- error_message
      }
    ),
    "boom"
  )

  # The hook must still be able to read the logs from the output directory.
  expect_true(seen$dir_existed)
  expect_match(seen$message, "boom")
  # ... and the clean-up must still happen afterwards.
  expect_false(dir.exists(dummy_out))
})

test_that("run_report keeps the rendered report when only the publication step fails", {

  dummy_out <- tempfile()
  dir.create(dummy_out)
  template_dir <- .setup_dummy_templates()
  on.exit({
    unlink(dummy_out, recursive = TRUE)
    unlink(template_dir, recursive = TRUE)
  })

  # Steps 1-3 render, the upload in step 4 fails.
  mock_render <- mockery::mock(TRUE, TRUE, TRUE, stop("upload failed"))
  mock_symlink <- mockery::mock(NULL)
  test_fn <- .stub_run_report_io(run_report, dummy_out, mock_render)
  mockery::stub(test_fn, "create_symlink_to_current", mock_symlink)

  failure_seen <- FALSE
  expect_error(
    test_fn(
      manifest = "manifest.xlsx",
      output_dir = dummy_out,
      rmd_template_path = template_dir,
      steps = 1:4,
      on_failure = function(output_dir, error_message) failure_seen <<- TRUE
    ),
    "upload failed"
  )

  # The run still counts as failed, ...
  expect_true(failure_seen)
  # ... but the report stays and becomes 'current', so that step 4 can be resumed.
  expect_true(dir.exists(dummy_out))
  expect_length(mockery::mock_args(mock_symlink), 1)
  expect_equal(mockery::mock_args(mock_symlink)[[1]][[2]], dummy_out)
})

test_that("run_report still removes the output directory when a step before publication fails", {

  dummy_out <- tempfile()
  dir.create(dummy_out)
  template_dir <- .setup_dummy_templates()
  on.exit({
    unlink(dummy_out, recursive = TRUE)
    unlink(template_dir, recursive = TRUE)
  })

  mock_symlink <- mockery::mock(NULL)
  test_fn <- .stub_run_report_io(run_report, dummy_out, mockery::mock(TRUE, stop("QC failed")))
  mockery::stub(test_fn, "create_symlink_to_current", mock_symlink)

  expect_error(
    test_fn(
      manifest = "manifest.xlsx",
      output_dir = dummy_out,
      rmd_template_path = template_dir,
      steps = 1:4
    ),
    "QC failed"
  )

  expect_false(dir.exists(dummy_out))
  expect_length(mockery::mock_args(mock_symlink), 0)
})

test_that("run_report removes the output directory when a publication-only run fails", {

  dummy_out <- tempfile()
  dir.create(dummy_out)
  template_dir <- .setup_dummy_templates()
  on.exit({
    unlink(dummy_out, recursive = TRUE)
    unlink(template_dir, recursive = TRUE)
  })

  # Nothing was rendered in this run, so there is no report worth keeping.
  test_fn <- .stub_run_report_io(run_report, dummy_out, mockery::mock(stop("upload failed")))

  expect_error(
    test_fn(
      manifest = "manifest.xlsx",
      output_dir = dummy_out,
      rmd_template_path = template_dir,
      steps = 4
    ),
    "upload failed"
  )

  expect_false(dir.exists(dummy_out))
})

test_that("run_report keeps the rendered steps when the data selection does not match the data", {

  dummy_out <- tempfile()
  dir.create(dummy_out)
  template_dir <- .setup_dummy_templates()
  on.exit({
    unlink(dummy_out, recursive = TRUE)
    unlink(template_dir, recursive = TRUE)
  })

  # Steps 1 and 2 render; the names of the selection are checked once step 2 wrote the data.
  mock_symlink <- mockery::mock(NULL)
  test_fn <- .stub_run_report_io(run_report, dummy_out, mockery::mock(TRUE, TRUE))
  mockery::stub(test_fn, "create_symlink_to_current", mock_symlink)
  local_mocked_bindings(
    read_report_mae = function(...) NULL,
    select_report_data = function(...) .stop_selection("'drugs_of_interest' has value(s) not found in the data: nope.")
  )

  expect_error(
    test_fn(
      manifest = "manifest.xlsx",
      output_dir = dummy_out,
      rmd_template_path = template_dir,
      steps = 1:3,
      extra_render_params = list(drugs_of_interest = "nope")
    ),
    "drugs_of_interest"
  )

  expect_true(dir.exists(dummy_out))
  expect_length(mockery::mock_args(mock_symlink), 1)
})

test_that("run_report refuses to narrow a report it publishes", {

  dummy_out <- tempfile()
  dir.create(dummy_out)
  template_dir <- .setup_dummy_templates()
  on.exit({
    unlink(dummy_out, recursive = TRUE)
    unlink(template_dir, recursive = TRUE)
  })

  mock_render <- mockery::mock(TRUE, cycle = TRUE)
  test_fn <- .stub_run_report_io(run_report, dummy_out, mock_render)
  run <- function(steps) {
    test_fn(
      manifest = "manifest.xlsx",
      output_dir = dummy_out,
      rmd_template_path = template_dir,
      steps = steps,
      extra_render_params = list(plots_to_generate = "sa_heatmap", cell_lines_of_interest = "x")
    )
  }

  expect_error(run(1:4), "step 4.*'cell_lines_of_interest', 'plots_to_generate'")
  expect_length(mockery::mock_args(mock_render), 0)
})

test_that("run_report injects extra_render_params into the template data", {

  dummy_out <- tempfile()
  dir.create(dummy_out)
  template_dir <- .setup_dummy_templates()
  on.exit({
    unlink(dummy_out, recursive = TRUE)
    unlink(template_dir, recursive = TRUE)
  })

  mock_whisker <- mockery::mock("rendered", cycle = TRUE)
  test_fn <- .stub_run_report_io(run_report, dummy_out, mockery::mock(TRUE, cycle = TRUE))
  local_mocked_bindings(whisker.render = mock_whisker, .package = "whisker")

  # 'output_dir' is shadowed by a computed parameter, which is reported to the caller.
  expect_warning(
    test_fn(
      manifest = "manifest.xlsx",
      output_dir = dummy_out,
      rmd_template_path = template_dir,
      steps = 1,
      extra_render_params = list(
        title = "My dataset",
        testing = FALSE,
        output_dir = "/hijacked"
      )
    ),
    "shadowed by parameters computed by run_report"
  )

  # whisker.render(template, data) -> the second positional argument holds the render params.
  render_data <- mockery::mock_args(mock_whisker)[[1]][[2]]

  # Values that templates such as 4-publish_results.Rmd rely on must reach whisker.
  expect_equal(render_data$title, "My dataset")
  expect_false(render_data$testing)

  # Parameters computed by the driver always win over deployment-specific ones.
  expect_equal(render_data$output_dir, dummy_out)
})

test_that("run_report lets on_resolve_inputs rewrite inputs and render params", {

  dummy_out <- tempfile()
  dir.create(dummy_out)
  template_dir <- .setup_dummy_templates()
  on.exit({
    unlink(dummy_out, recursive = TRUE)
    unlink(template_dir, recursive = TRUE)
  })

  mock_stage <- mockery::mock(list(), cycle = TRUE)
  test_fn <- .stub_run_report_io(run_report, dummy_out, mockery::mock(TRUE, cycle = TRUE))
  local_mocked_bindings(stage_and_update_paths = mock_stage)

  test_fn(
    manifest = "manifest.xlsx",
    output_dir = dummy_out,
    rmd_template_path = template_dir,
    steps = 1,
    extra_render_params = list(dataset_label = "before"),
    on_resolve_inputs = function(args, extra_render_params) {
      args$manifest <- "/resolved/manifest.xlsx"
      extra_render_params$dataset_label <- "after"
      list(args = args, extra_render_params = extra_render_params)
    }
  )

  staged <- mockery::mock_args(mock_stage)[[1]]
  expect_equal(staged[[1]]$manifest, "/resolved/manifest.xlsx")
  expect_equal(staged$extra$dataset_label, "after")
})

test_that("run_report rejects an on_resolve_inputs hook rewriting run-control arguments", {

  dummy_out <- tempfile()
  dir.create(dummy_out)
  template_dir <- .setup_dummy_templates()
  on.exit({
    unlink(dummy_out, recursive = TRUE)
    unlink(template_dir, recursive = TRUE)
  })

  test_fn <- .stub_run_report_io(run_report, dummy_out, mockery::mock(TRUE, cycle = TRUE))

  expect_error(
    test_fn(
      manifest = "manifest.xlsx",
      output_dir = dummy_out,
      rmd_template_path = template_dir,
      steps = 1,
      remove_on_failure = FALSE,
      on_resolve_inputs = function(args, extra_render_params) {
        args$output_dir <- "/somewhere/else"
        list(args = args, extra_render_params = extra_render_params)
      }
    ),
    "must not modify the run-control argument\\(s\\): output_dir"
  )
})

test_that("run_report rejects an on_resolve_inputs hook appending the publication step", {

  # Unlike 'output_dir', 'steps' is still live when the hook runs: it travels through
  # validate_and_prepare_inputs() and is written back by list2env(). Without the guard a hook
  # could therefore append step 4 and publish results the caller never asked to publish, which
  # is exactly what the safety lock in run_gDR_with_report() is meant to prevent.
  dummy_out <- tempfile()
  dir.create(dummy_out)
  template_dir <- .setup_dummy_templates()
  on.exit({
    unlink(dummy_out, recursive = TRUE)
    unlink(template_dir, recursive = TRUE)
  })

  mock_render <- mockery::mock(TRUE, cycle = TRUE)
  test_fn <- .stub_run_report_io(run_report, dummy_out, mock_render)

  expect_error(
    test_fn(
      manifest = "manifest.xlsx",
      output_dir = dummy_out,
      rmd_template_path = template_dir,
      steps = 1,
      remove_on_failure = FALSE,
      on_resolve_inputs = function(args, extra_render_params) {
        args$steps <- 1:4
        list(args = args, extra_render_params = extra_render_params)
      }
    ),
    "must not modify the run-control argument\\(s\\): steps"
  )

  # Nothing may have been rendered - least of all 4-publish_results.Rmd.
  expect_length(mockery::mock_args(mock_render), 0)
})

test_that("run_report warns about extra_render_params shadowed by computed parameters", {

  dummy_out <- tempfile()
  dir.create(dummy_out)
  template_dir <- .setup_dummy_templates()
  on.exit({
    unlink(dummy_out, recursive = TRUE)
    unlink(template_dir, recursive = TRUE)
  })

  test_fn <- .stub_run_report_io(run_report, dummy_out, mockery::mock(TRUE, cycle = TRUE))

  expect_warning(
    test_fn(
      manifest = "manifest.xlsx",
      output_dir = dummy_out,
      rmd_template_path = template_dir,
      steps = 1,
      extra_render_params = list(output_dir = "/hijacked", title = "kept")
    ),
    "shadowed by parameters computed by run_report\\(\\): output_dir"
  )
})

test_that("run_report keeps the results when the success hook fails", {

  dummy_out <- tempfile()
  dir.create(dummy_out)
  template_dir <- .setup_dummy_templates()
  on.exit({
    unlink(dummy_out, recursive = TRUE)
    unlink(template_dir, recursive = TRUE)
  })

  failure_seen <- FALSE
  test_fn <- .stub_run_report_io(run_report, dummy_out, mockery::mock(TRUE, cycle = TRUE))

  # A broken notification must not be reported as a failed run, ...
  expect_warning(
    test_fn(
      manifest = "manifest.xlsx",
      output_dir = dummy_out,
      rmd_template_path = template_dir,
      steps = 1,
      on_success = function(output_dir) stop("mailhost down"),
      on_failure = function(output_dir, error_message) failure_seen <<- TRUE
    ),
    "Success hook raised an error: mailhost down"
  )

  # ... so neither the failure hook nor the clean-up may run.
  expect_false(failure_seen)
  expect_true(dir.exists(dummy_out))
})

test_that("run_report closes its log connections when the start hook fails", {

  dummy_out <- tempfile()
  dir.create(dummy_out)
  template_dir <- .setup_dummy_templates()
  on.exit({
    unlink(dummy_out, recursive = TRUE)
    unlink(template_dir, recursive = TRUE)
  })

  test_fn <- .stub_run_report_io(run_report, dummy_out, mockery::mock(TRUE, cycle = TRUE))

  open_before <- NROW(showConnections())
  expect_error(
    test_fn(
      manifest = "manifest.xlsx",
      output_dir = dummy_out,
      rmd_template_path = template_dir,
      steps = 1,
      remove_on_failure = FALSE,
      on_start = function(output_dir) stop("cannot reach the mail server")
    ),
    "cannot reach the mail server"
  )
  expect_equal(NROW(showConnections()), open_before)
})

# --- Tests for long_table input dispatch ---

test_that("determine_data_type detects long_table input", {
  det <- gDR:::determine_data_type

  expect_equal(det(list(long_table = "some.csv")), "long_table")

  # qcs_id takes precedence over long_table
  expect_equal(det(list(qcs_id = "Q1", long_table = "some.csv")), "qcs")
})

test_that("determine_data_type classifies an Incucyte draft by its templates", {
  det <- gDR:::determine_data_type
  templates <- system.file("report_templates", package = "gDR")
  incucyte <- file.path(templates, "incucyte")
  bench_args <- list(manifest = "manifest.xlsx", treatment = "template.xlsx", raw_data = "results.xlsx")

  # the draft run has no configuration file yet, only the Incucyte templates
  expect_equal(det(c(bench_args, list(rmd_template_path = c(incucyte, templates)))), "incucyte")
  expect_equal(det(c(bench_args, list(rmd_template_path = incucyte))), "incucyte")

  # a configuration file still makes the run Incucyte on its own
  expect_equal(det(c(bench_args, list(configuration_file_path = "params.yml"))), "incucyte")
})

test_that("determine_data_type keeps a bench run bench when the Incucyte templates are not first", {
  det <- gDR:::determine_data_type
  templates <- system.file("report_templates", package = "gDR")
  incucyte <- file.path(templates, "incucyte")
  bench_args <- list(manifest = "manifest.xlsx", treatment = "template.xlsx", raw_data = "results.xlsx")

  expect_equal(det(bench_args), "bench")
  expect_equal(det(c(bench_args, list(rmd_template_path = templates))), "bench")
  # the import template is taken from the first directory that holds it
  expect_equal(det(c(bench_args, list(rmd_template_path = c(templates, incucyte)))), "bench")

  # a deployment directory with its own import template wins over the Incucyte one
  custom <- tempfile()
  dir.create(custom)
  on.exit(unlink(custom, recursive = TRUE))
  file.create(file.path(custom, "1-data_import.Rmd"))
  expect_equal(det(c(bench_args, list(rmd_template_path = c(custom, incucyte)))), "bench")
})

test_that("setup_run_environment returns an absolute directory for a relative output_dir", {
  # a relative path, resolved against the working directory of the tests
  rel <- basename(tempfile("run_env_"))
  on.exit(unlink(rel, recursive = TRUE))

  env <- gDR:::setup_run_environment(rel)
  close(env$stdout_con)
  close(env$stderr_con)

  # the templates are rendered from another working directory, so a relative one is not found
  expect_equal(env$output_dir, normalizePath(file.path(rel, "v1")))
  expect_true(startsWith(env$output_dir, "/"))
})

test_that("setup_run_environment keeps a symlinked parent, so the current link keeps it too", {
  skip_on_os("windows")
  root <- tempfile("run_env_link_")
  dir.create(root)
  root <- normalizePath(root)
  on.exit(unlink(root, recursive = TRUE), add = TRUE)
  # /real/runs reached through the link /via, as a web directory can be on a server
  dir.create(file.path(root, "real", "runs"), recursive = TRUE)
  file.symlink(file.path(root, "real"), file.path(root, "via"))
  via_runs <- file.path(root, "via", "runs")

  env <- gDR:::setup_run_environment(via_runs)
  close(env$stdout_con)
  close(env$stderr_con)
  expect_equal(env$output_dir, file.path(via_runs, "v1"))

  # what run_report() then does with it
  create_symlink_to_current(dirname(env$output_dir), env$output_dir)
  expect_equal(Sys.readlink(file.path(via_runs, "current")), file.path(via_runs, "v1"))

  # resuming follows the link without resolving the parent, and relinks to the same path
  env_resume <- gDR:::setup_run_environment(via_runs, resume = TRUE)
  close(env_resume$stdout_con)
  close(env_resume$stderr_con)
  expect_equal(env_resume$output_dir, file.path(via_runs, "v1"))
  create_symlink_to_current(dirname(env_resume$output_dir), env_resume$output_dir)
  expect_equal(Sys.readlink(file.path(via_runs, "current")), file.path(via_runs, "v1"))

  # a relative link target, as left by older runs, resolves from the folder of the link
  unlink(file.path(via_runs, "current"))
  file.symlink("v1", file.path(via_runs, "current"))
  env_rel <- gDR:::setup_run_environment(via_runs, resume = TRUE)
  close(env_rel$stdout_con)
  close(env_rel$stderr_con)
  expect_equal(env_rel$output_dir, file.path(via_runs, "v1"))
  # also when the link is spelled with a trailing slash
  expect_equal(gDR:::.link_target(paste0(file.path(via_runs, "current"), "/")), file.path(via_runs, "v1"))
})

test_that("setup_run_environment tidies the spelling of output_dir without resolving links", {
  skip_on_os("windows")
  root <- tempfile("run_env_tidy_")
  dir.create(file.path(root, "work"), recursive = TRUE)
  root <- normalizePath(root)
  on.exit(unlink(root, recursive = TRUE), add = TRUE)

  # a trailing slash, as left by tab completion
  env <- gDR:::setup_run_environment(paste0(file.path(root, "runs"), "/"))
  close(env$stdout_con)
  close(env$stderr_con)
  expect_equal(env$output_dir, file.path(root, "runs", "v1"))

  # relative paths become absolute from the working directory; ".." is kept, its parent may be a link
  withr::local_dir(file.path(root, "work"))
  env_up <- gDR:::setup_run_environment("../reports")
  close(env_up$stdout_con)
  close(env_up$stderr_con)
  expect_equal(env_up$output_dir, file.path(getwd(), "..", "reports", "v1"))
  env_dot <- gDR:::setup_run_environment("./runs")
  close(env_dot$stdout_con)
  close(env_dot$stderr_con)
  expect_equal(env_dot$output_dir, file.path(getwd(), "runs", "v1"))

  expect_equal(gDR:::.absolute_path("/a//b///c/"), "/a/b/c")
  expect_equal(gDR:::.absolute_path("/a/./b/."), "/a/b")
  expect_equal(gDR:::.absolute_path("/"), "/")
  expect_equal(gDR:::.absolute_path("//srv/share/x/"), "//srv/share/x")
})

test_that("setup_run_environment resumes in a current directory that is not a link", {
  skip_on_os("windows")
  root <- tempfile("run_env_dir_")
  dir.create(file.path(root, "current"), recursive = TRUE)
  root <- normalizePath(root)
  on.exit(unlink(root, recursive = TRUE), add = TRUE)

  expect_equal(gDR:::.link_target(file.path(root, "current")), file.path(root, "current"))
  env <- gDR:::setup_run_environment(root, resume = TRUE)
  close(env$stdout_con)
  close(env$stderr_con)
  expect_equal(env$output_dir, file.path(root, "current"))
})

test_that("validate_and_prepare_inputs handles long_table input", {
  val_func <- gDR:::validate_and_prepare_inputs

  lt_path <- tempfile(fileext = ".csv")
  writeLines(
    c("Gnumber,clid,Duration,Concentration,ReadoutValue", "G1,CL1,72,1,1000"),
    lt_path
  )
  on.exit(unlink(lt_path))

  # A valid, single, existing long_table path passes and is preserved
  res <- val_func(list(long_table = lt_path, steps = 1:3, output_dir = "."),
                  data_type = "long_table")
  expect_equal(res$long_table, lt_path)

  # Mixing long_table with other inputs is rejected
  expect_error(
    val_func(list(long_table = lt_path, manifest = "m.xlsx", steps = 1:3, output_dir = "."),
             data_type = "long_table"),
    "not both"
  )
  expect_error(
    val_func(list(long_table = lt_path, raw_data = "raw.csv", steps = 1:3, output_dir = "."),
             data_type = "long_table"),
    "not both"
  )

  # A non-existent file is rejected
  expect_error(
    val_func(list(long_table = tempfile(fileext = ".csv"), steps = 1:3, output_dir = "."),
             data_type = "long_table")
  )
})

test_that("run_report refuses a qcs run without an injected import section", {

  dummy_out <- tempfile()
  dir.create(dummy_out)
  template_dir <- .setup_dummy_templates()
  on.exit({
    unlink(dummy_out, recursive = TRUE)
    unlink(template_dir, recursive = TRUE)
  })

  test_fn <- .stub_run_report_io(run_report, dummy_out, mockery::mock(TRUE, cycle = TRUE))
  local_mocked_bindings(determine_data_type = function(...) "qcs")

  # The driver cannot import screening-system sessions on its own.
  expect_error(
    test_fn(
      qcs_id = "QCS-1",
      output_dir = dummy_out,
      rmd_template_path = template_dir,
      steps = 1,
      remove_on_failure = FALSE
    ),
    "requires the import section to be supplied"
  )

  # Supplying the rendered section is what the internal wrapper does.
  expect_no_error(
    test_fn(
      qcs_id = "QCS-1",
      output_dir = dummy_out,
      rmd_template_path = template_dir,
      steps = 1,
      extra_render_params = list(extra_sections_import = "```{r}\n1 + 1\n```")
    )
  )
})

test_that("build_report_rmd takes svg or png as viz_format, not a name containing one", {
  out <- withr::local_tempdir()
  template_dir <- withr::local_tempdir()
  writeLines("{{viz_format}}", file.path(template_dir, "3-analysis.Rmd"))
  file.create(file.path(template_dir, "gdr_logo-01.png"))
  build <- function(viz_format) {
    build_report_rmd(mae = gDRutils::get_synthetic_data("finalMAE_combo_matrix_small.qs2"), output_dir = out,
                     rmd_template_path = template_dir, steps = 3, viz_format = viz_format)
  }

  expect_equal(readLines(build("png")[["3-analysis"]]), "png")
  expect_error(build("mysvgfile"), "viz_format")
})

test_that("run_report reports a missing step template up front", {

  dummy_out <- tempfile()
  dir.create(dummy_out)
  template_dir <- .setup_dummy_templates()
  on.exit({
    unlink(dummy_out, recursive = TRUE)
    unlink(template_dir, recursive = TRUE)
  })

  # A deployment without publishing support simply does not ship the step-4 template.
  unlink(file.path(template_dir, "4-publish_results.Rmd"))

  test_fn <- .stub_run_report_io(run_report, dummy_out, mockery::mock(TRUE, cycle = TRUE))

  expect_error(
    test_fn(
      manifest = "manifest.xlsx",
      output_dir = dummy_out,
      rmd_template_path = template_dir,
      steps = 4,
      remove_on_failure = FALSE
    ),
    "4-publish_results\\.Rmd.*not available in this installation"
  )
})

test_that("find_template searches the directories in order", {

  first <- tempfile("tpl_first")
  second <- tempfile("tpl_second")
  dir.create(first)
  dir.create(second)
  on.exit({
    unlink(first, recursive = TRUE)
    unlink(second, recursive = TRUE)
  })

  writeLines("override", file.path(first, "shared.Rmd"))
  writeLines("base", file.path(second, "shared.Rmd"))
  writeLines("publish", file.path(second, "only-in-second.Rmd"))

  found <- gDR:::find_template(
    c("shared.Rmd", "only-in-second.Rmd", "nowhere.Rmd"),
    c(first, second)
  )

  # The earlier directory wins, later ones still contribute what they alone carry.
  expect_equal(found[[1]], file.path(first, "shared.Rmd"))
  expect_equal(found[[2]], file.path(second, "only-in-second.Rmd"))
  expect_true(is.na(found[[3]]))
})

test_that("run_report assembles its templates from several directories", {

  dummy_out <- tempfile()
  dir.create(dummy_out)
  template_dir <- .setup_dummy_templates()
  publish_dir <- tempfile("tpl_publish")
  dir.create(publish_dir)
  on.exit({
    unlink(dummy_out, recursive = TRUE)
    unlink(template_dir, recursive = TRUE)
    unlink(publish_dir, recursive = TRUE)
  })

  # Mirrors the post-migration layout: the publication step lives outside the shared set.
  file.rename(
    file.path(template_dir, "4-publish_results.Rmd"),
    file.path(publish_dir, "4-publish_results.Rmd")
  )

  mock_render <- mockery::mock(TRUE, cycle = TRUE)
  test_fn <- .stub_run_report_io(run_report, dummy_out, mock_render)

  expect_no_error(
    test_fn(
      manifest = "manifest.xlsx",
      output_dir = dummy_out,
      rmd_template_path = c(publish_dir, template_dir),
      steps = 4
    )
  )
  expect_length(mockery::mock_args(mock_render), 1)
})

# --- Tests for the versioned output directory in existing-report detection ---

test_that("determine_data_type finds an existing report in the versioned directory", {
  det <- gDR:::determine_data_type

  base <- tempfile()
  versioned <- file.path(base, "v1")
  dir.create(file.path(versioned, "gDR_data"), recursive = TRUE)
  file.create(file.path(versioned, "gDR_data", "gDR_mae.qs2"))
  on.exit(unlink(base, recursive = TRUE))

  expect_equal(det(list(output_dir = base), versioned), "existing")

  # reports never write gDR_data into the unversioned directory, so looking there finds nothing
  expect_error(det(list(output_dir = base)), "No valid input source provided")

  # an explicit input source still wins over the directory probe
  expect_equal(det(list(output_dir = base, long_table = "some.csv"), versioned), "long_table")
})

test_that("validate_and_prepare_inputs requires steps, which makes its existing-report inference dead", {
  val_func <- gDR:::validate_and_prepare_inputs

  # The "existing" branch infers `steps` when they are absent, but the assertion at the top of the
  # function rejects a NULL `steps` first, so that inference cannot run. Pinned here so a change to
  # either end shows up as a test failure rather than as silently revived code.
  expect_error(
    val_func(list(output_dir = "."), data_type = "existing"),
    "Assertion on 'args\\$steps' failed"
  )
})

test_that("run_report refuses a configuration file that could not be staged", {
  dummy_out <- withr::local_tempdir()
  template_dir <- .setup_dummy_templates()
  withr::defer(unlink(template_dir, recursive = TRUE))

  test_fn <- .stub_run_report_io(run_report, dummy_out, mockery::mock(TRUE, cycle = TRUE))
  # Staging drops a path argument it cannot resolve; the report must not carry on with the
  # configuration the templates generate for themselves.
  local_mocked_bindings(stage_and_update_paths = function(args, ...) {
    args$configuration_file_path <- NULL
    args
  })

  expect_error(
    test_fn(
      manifest = "manifest.xlsx",
      configuration_file_path = "windows.yml",
      output_dir = dummy_out,
      rmd_template_path = template_dir,
      steps = 1,
      remove_on_failure = FALSE
    ),
    "no file could be resolved and staged"
  )
})

test_that("run_report passes a staged configuration file through to the templates", {
  dummy_out <- withr::local_tempdir()
  template_dir <- .setup_dummy_templates()
  withr::defer(unlink(template_dir, recursive = TRUE))

  test_fn <- .stub_run_report_io(run_report, dummy_out, mockery::mock(TRUE, cycle = TRUE))
  staged <- file.path(dummy_out, "raw_data", "my_windows.yml")
  local_mocked_bindings(stage_and_update_paths = function(args, ...) {
    args$configuration_file_path <- staged
    args
  })

  expect_no_error(
    test_fn(
      manifest = "manifest.xlsx",
      configuration_file_path = "windows.yml",
      output_dir = dummy_out,
      rmd_template_path = template_dir,
      steps = 1,
      remove_on_failure = FALSE
    )
  )
})

test_that("stage_and_update_paths reports a path argument it had to drop", {
  out <- withr::local_tempdir()
  for (d in c("raw_data", "data_annotation")) {
    dir.create(file.path(out, d))
  }

  expect_warning(
    res <- stage_and_update_paths(
      list(manifest = file.path(out, "*.nomatch")),
      out
    ),
    "resolved to no file"
  )
  expect_null(res$manifest)
})

test_that("stage_and_update_paths leaves a file that is already staged intact", {
  out <- withr::local_tempdir()
  for (d in c("raw_data", "data_annotation")) {
    dir.create(file.path(out, d))
  }
  staged <- file.path(out, "raw_data", "my_windows.yml")
  writeLines("early_period: [44, 92]", staged)

  # Re-running with the configuration edited in place is the normal way to iterate; file.copy()
  # errors when a file is both source and destination, so an unguarded staging step fails the run.
  res <- stage_and_update_paths(list(configuration_file_path = staged), out)

  expect_equal(res$configuration_file_path, staged)
  expect_equal(readLines(staged), "early_period: [44, 92]")
})

test_that("stage_and_update_paths stages the PRISM DRC table next to the PRISM data", {
  out <- withr::local_tempdir()
  for (d in c("raw_data", "data_annotation")) {
    dir.create(file.path(out, d))
  }
  src <- withr::local_tempdir()
  drc <- file.path(src, "MTS_DRC_TABLE.csv")
  writeLines("depmap_id,auc", drc)

  res <- suppressMessages(stage_and_update_paths(list(prism_drc_path = drc), out))

  expect_equal(res$prism_drc_path, file.path(out, "raw_data", "MTS_DRC_TABLE.csv"))
  expect_true(file.exists(res$prism_drc_path))
})

test_that("prepare_dynamic_render_params handles input without durations, as in PRISM level 6", {
  td <- function(f) system.file("testdata", f, package = "gDRimport")
  raw_data <- purrr::quietly(gDRimport::convert_LEVEL6_prism_to_gDR_input)(
    td("prism_collapsed_LOGFC.csv"), td("prism_cell_lines.csv"), td("prism_treatment.csv"), td("prism_model.csv")
  )$result
  expect_true(all(is.na(raw_data[[gDRutils::get_env_identifiers("duration")]])))

  output_dir <- tempfile()
  dir.create(file.path(output_dir, "gDR_data"), recursive = TRUE)
  on.exit(unlink(output_dir, recursive = TRUE))
  qs2::qs_save(raw_data, file.path(output_dir, "gDR_data", "gDR_input.qs2"))

  params <- gDR:::prepare_dynamic_render_params("prism_6", NULL, output_dir, c(1, 2, 3))
  expect_false(params$plot_GR_values)
  expect_false(params$has_combo)

  # a division time alone does not give GR values when the duration is missing
  raw_data[[gDRutils::get_env_identifiers("cellline_ref_div_time")]] <- 30
  qs2::qs_save(raw_data, file.path(output_dir, "gDR_data", "gDR_input.qs2"))
  params <- gDR:::prepare_dynamic_render_params("prism_6", NULL, output_dir, c(1, 2, 3))
  expect_false(params$plot_GR_values)
})

# --- Tests for build_report_rmd ---

# Runs run_report() with the render call stubbed out and returns the .Rmd files it wrote.
.rmd_written_by_run_report <- function(output_dir, ...) {
  test_fn <- run_report
  mockery::stub(test_fn, "rmarkdown::render", TRUE)
  mockery::stub(test_fn, "run_report_data_step", NULL)
  test_fn(output_dir = output_dir, ...)
  list.files(file.path(output_dir, "current"), pattern = "\\.Rmd$", full.names = TRUE)
}

test_that("build_report_rmd writes the same .Rmd files as run_report", {
  templates <- system.file("report_templates", package = "gDR")
  mae <- gDRutils::get_synthetic_data("finalMAE_combo_matrix_small.qs2")
  long_table <- withr::local_tempfile(fileext = ".csv")
  writeLines("Gnumber,clid,Duration,Concentration,ReadoutValue", long_table)

  cases <- list(
    mae = list(mae = mae, steps = 3),
    long_table = list(long_table = long_table, steps = 1)
  )
  for (case in names(cases)) {
    out <- withr::local_tempdir()
    expected <- do.call(.rmd_written_by_run_report, c(list(out, rmd_template_path = templates), cases[[case]]))
    expected <- stats::setNames(lapply(expected, readLines), basename(expected))

    # resume writes into the directory run_report() used, so the paths in the documents match
    local_mocked_bindings(run_report_data_step = function(...) NULL)
    rmd <- do.call(
      build_report_rmd,
      c(list(output_dir = file.path(out, "current"), rmd_template_path = templates, resume = TRUE), cases[[case]])
    )
    expect_length(rmd, length(expected))
    expect_equal(stats::setNames(lapply(rmd, readLines), basename(rmd)), expected, info = case)
  }
})

test_that("build_report_rmd writes into a new run directory and renders nothing", {
  out <- withr::local_tempdir()
  template_dir <- .setup_dummy_templates()
  withr::defer(unlink(template_dir, recursive = TRUE))
  long_table <- withr::local_tempfile(fileext = ".csv")
  writeLines("Gnumber,clid,Duration,Concentration,ReadoutValue", long_table)
  local_mocked_bindings(run_report_data_step = function(...) NULL)

  rmd <- build_report_rmd(long_table = long_table, output_dir = out, rmd_template_path = template_dir, steps = 1)
  expect_named(rmd, "1-data_import")
  expect_equal(dirname(rmd), file.path(out, "v1"), ignore_attr = TRUE)
  expect_true(file.exists(rmd))
  expect_length(list.files(out, pattern = "\\.html$", recursive = TRUE), 0)
  # 'current' is left to the run that renders the report
  expect_false(file.exists(file.path(out, "current")))
})

test_that("build_report_rmd refuses a step whose input the previous step has not written yet", {
  out <- withr::local_tempdir()
  template_dir <- .setup_dummy_templates()
  withr::defer(unlink(template_dir, recursive = TRUE))
  data_step <- mockery::mock(NULL, cycle = TRUE)
  local_mocked_bindings(run_report_data_step = data_step)

  # qcs input is imported by rendering step 1; the processing of step 2 would write gDR_mae.qs2
  expect_error(
    build_report_rmd(qcs_id = "Q1", output_dir = out, rmd_template_path = template_dir,
                     extra_render_params = list(extra_sections_import = "import")),
    "^2-processing_and_QC read\\(s\\) 'gDR_data/gDR_input.qs2', which"
  )
  expect_false(dir.exists(file.path(out, "v1")))

  # only the data steps of the same call write what a step reads
  long_table <- withr::local_tempfile(fileext = ".csv")
  writeLines("Gnumber,clid,Duration,Concentration,ReadoutValue", long_table)
  expect_error(
    build_report_rmd(long_table = long_table, output_dir = out, rmd_template_path = template_dir, steps = 2:3),
    "^2-processing_and_QC read\\(s\\) 'gDR_data/gDR_input.qs2', which"
  )
  expect_false(dir.exists(file.path(out, "v1")))
  expect_error(
    build_report_rmd(long_table = long_table, output_dir = out, rmd_template_path = template_dir, steps = 3),
    "^3-analysis read\\(s\\) 'gDR_data/gDR_mae.qs2', which"
  )
  expect_false(dir.exists(file.path(out, "v1")))
  mockery::expect_called(data_step, 0)
})

test_that("build_report_rmd leaves the data of a resumed Incucyte run to its templates", {
  out <- withr::local_tempdir()
  templates <- system.file("report_templates", "incucyte", package = "gDR")
  inputs <- file.path(withr::local_tempdir(), c("manifest.xlsx", "treatment.xlsx", "results.xlsx"))
  file.create(inputs)
  data_step <- mockery::mock(NULL, cycle = TRUE)
  local_mocked_bindings(
    run_report_data_step = data_step,
    prepare_dynamic_render_params = function(...) list()
  )

  rmd <- build_report_rmd(manifest = inputs[[1]], treatment = inputs[[2]], raw_data = inputs[[3]],
                          output_dir = out, rmd_template_path = templates, steps = 1)
  run_dir <- dirname(rmd[[1]])
  # what rendering step 1 writes
  qs2::qs_save(data.table::data.table(), file.path(run_dir, "gDR_data", "gDR_input.qs2"))

  # without a manifest only the templates mark the run as Incucyte; its step 2 writes gDR_mae.qs2
  expect_error(
    build_report_rmd(output_dir = run_dir, rmd_template_path = templates, steps = 2:3, resume = TRUE),
    "^3-analysis read\\(s\\) 'gDR_data/gDR_mae.qs2', which"
  )
  expect_false(file.exists(file.path(run_dir, "gDR_data", "gDR_mae.qs2")))
  mockery::expect_called(data_step, 0)
})

test_that("build_report_rmd writes the data that the templates of steps 1 and 2 read", {
  out <- withr::local_tempdir()
  template_dir <- .setup_dummy_templates()
  withr::defer(unlink(template_dir, recursive = TRUE))
  long_table <- withr::local_tempfile(fileext = ".csv")
  writeLines("Gnumber,clid,Duration,Concentration,ReadoutValue", long_table)
  mae <- gDRutils::get_synthetic_data("finalMAE_combo_2dose_nonoise.qs2")
  local_mocked_bindings(
    import_data = function(...) data.table::data.table(x = 1:3),
    prepare_dynamic_render_params = function(...) list()
  )
  pipeline <- mockery::mock(mae, cycle = TRUE)
  local_mocked_bindings(runDrugResponseProcessingPipeline = pipeline, .package = "gDRcore")

  rmd <- build_report_rmd(long_table = long_table, output_dir = out, rmd_template_path = template_dir)
  expect_named(rmd, c("1-data_import", "2-processing_and_QC", "3-analysis"))
  run_dir <- dirname(rmd[[1]])
  imported <- qs2::qs_read(file.path(run_dir, "gDR_data", "gDR_input.qs2"))
  expect_equal(imported, data.table::data.table(x = 1:3))
  # step 2 processes what step 1 wrote in the same call
  mockery::expect_called(pipeline, 1)
  expect_equal(mockery::mock_args(pipeline)[[1]][[1]], imported)
  expect_true(file.exists(file.path(run_dir, "gDR_data", "gDR_mae.qs2")))

  # the next step of a run directory, as run_report() would write it
  unlink(file.path(run_dir, "gDR_data", "gDR_mae.qs2"))
  build_report_rmd(output_dir = run_dir, rmd_template_path = template_dir, steps = 2, resume = TRUE)
  expect_true(file.exists(file.path(run_dir, "gDR_data", "gDR_mae.qs2")))
})

test_that("build_report_rmd with resume and no inputs writes the steps from the data of the run directory", {
  run_dir <- withr::local_tempdir()
  template_dir <- .setup_dummy_templates()
  withr::defer(unlink(template_dir, recursive = TRUE))
  dir.create(file.path(run_dir, "gDR_data"))
  qs2::qs_save(data.table::data.table(x = 1), file.path(run_dir, "gDR_data", "gDR_input.qs2"))
  qs2::qs_save(list(), file.path(run_dir, "gDR_data", "gDR_mae.qs2"))
  data_step <- mockery::mock(NULL, cycle = TRUE)
  local_mocked_bindings(
    run_report_data_step = data_step,
    prepare_dynamic_render_params = function(...) list()
  )

  rmd <- build_report_rmd(output_dir = run_dir, rmd_template_path = template_dir, resume = TRUE)
  expect_named(rmd, c("1-data_import", "2-processing_and_QC", "3-analysis"))
  expect_true(all(file.exists(rmd)))
  mockery::expect_called(data_step, 0)

  # step 1 does not import without inputs
  unlink(file.path(run_dir, "gDR_data", "gDR_input.qs2"))
  expect_error(
    build_report_rmd(output_dir = run_dir, rmd_template_path = template_dir, steps = 1, resume = TRUE),
    "^1-data_import read\\(s\\) 'gDR_data/gDR_input.qs2', which"
  )
  expect_true(dir.exists(run_dir))
  mockery::expect_called(data_step, 0)
})

test_that("build_report_rmd with resume and no inputs leaves an existing gDR_mae.qs2 untouched", {
  run_dir <- withr::local_tempdir()
  template_dir <- .setup_dummy_templates()
  withr::defer(unlink(template_dir, recursive = TRUE))
  dir.create(file.path(run_dir, "gDR_data"))
  qs2::qs_save(data.table::data.table(x = 1), file.path(run_dir, "gDR_data", "gDR_input.qs2"))
  # stands for an earlier result that processing the data again would replace
  mae_file <- file.path(run_dir, "gDR_data", "gDR_mae.qs2")
  qs2::qs_save(list(kept = TRUE), mae_file)
  pipeline <- mockery::mock(gDRutils::get_synthetic_data("finalMAE_combo_2dose_nonoise.qs2"), cycle = TRUE)
  local_mocked_bindings(prepare_dynamic_render_params = function(...) list())
  local_mocked_bindings(runDrugResponseProcessingPipeline = pipeline, .package = "gDRcore")

  rmd <- build_report_rmd(output_dir = run_dir, rmd_template_path = template_dir, steps = 2:3, resume = TRUE)
  expect_named(rmd, c("2-processing_and_QC", "3-analysis"))
  mockery::expect_called(pipeline, 0)
  expect_equal(qs2::qs_read(mae_file), list(kept = TRUE))
})

test_that("build_report_rmd with resume writes the next step into the given run directory", {
  out <- withr::local_tempdir()
  template_dir <- .setup_dummy_templates()
  withr::defer(unlink(template_dir, recursive = TRUE))
  long_table <- withr::local_tempfile(fileext = ".csv")
  writeLines("Gnumber,clid,Duration,Concentration,ReadoutValue", long_table)
  local_mocked_bindings(
    prepare_dynamic_render_params = function(...) list(),
    run_report_data_step = function(...) NULL
  )

  rmd <- build_report_rmd(long_table = long_table, output_dir = out, rmd_template_path = template_dir, steps = 1)
  run_dir <- dirname(rmd[[1]])
  expect_error(
    build_report_rmd(output_dir = run_dir, rmd_template_path = template_dir, steps = 2, resume = TRUE),
    "No valid input source"
  )
  expect_true(dir.exists(run_dir))

  # what rendering step 1 writes
  qs2::qs_save(data.table::data.table(), file.path(run_dir, "gDR_data", "gDR_input.qs2"))
  rmd2 <- build_report_rmd(output_dir = run_dir, rmd_template_path = template_dir, steps = 2, resume = TRUE)
  expect_equal(rmd2, c("2-processing_and_QC" = file.path(run_dir, "2-processing_and_QC.Rmd")))
  expect_length(list.dirs(out, recursive = FALSE), 1)

  expect_error(
    build_report_rmd(output_dir = file.path(out, "v2"), rmd_template_path = template_dir, steps = 2, resume = TRUE),
    "does not exist"
  )
})

test_that("build_report_rmd refuses the publication step", {
  out <- withr::local_tempdir()
  template_dir <- .setup_dummy_templates()
  withr::defer(unlink(template_dir, recursive = TRUE))

  expect_error(
    build_report_rmd(manifest = "manifest.xlsx", output_dir = out, rmd_template_path = template_dir, steps = 3:4),
    "steps 1 to 3 only"
  )
  expect_length(list.files(out), 0)
})

test_that("build_report_rmd removes the output directory it created when it fails", {
  out <- withr::local_tempdir()
  template_dir <- .setup_dummy_templates()
  withr::defer(unlink(template_dir, recursive = TRUE))
  unlink(file.path(template_dir, "1-data_import.Rmd"))
  long_table <- withr::local_tempfile(fileext = ".csv")
  writeLines("Gnumber,clid,Duration,Concentration,ReadoutValue", long_table)

  expect_error(
    build_report_rmd(long_table = long_table, output_dir = out, rmd_template_path = template_dir, steps = 1),
    "not available in this installation"
  )
  expect_false(dir.exists(file.path(out, "v1")))
})

test_that("build_report_rmd uses the templates shipped with gDR by default", {
  out_default <- withr::local_tempdir()
  out_explicit <- withr::local_tempdir()
  long_table <- withr::local_tempfile(fileext = ".csv")
  writeLines("Gnumber,clid,Duration,Concentration,ReadoutValue", long_table)
  local_mocked_bindings(run_report_data_step = function(...) NULL)

  rmd_default <- build_report_rmd(long_table = long_table, output_dir = out_default, steps = 1)
  rmd_explicit <- build_report_rmd(
    long_table = long_table,
    output_dir = out_explicit,
    rmd_template_path = system.file("report_templates", package = "gDR"),
    steps = 1
  )
  expect_equal(
    gsub(out_default, "", readLines(rmd_default), fixed = TRUE),
    gsub(out_explicit, "", readLines(rmd_explicit), fixed = TRUE)
  )
})

test_that("warn_misspelled_render_params reports names close to a template parameter only", {
  template <- withr::local_tempfile(fileext = ".Rmd")
  writeLines(c("{{#MAE}}x <- '{{viz_format}}'{{/MAE}}", "{{{report_inputs_file}}}"), template)

  expect_warning(
    warn_misspelled_render_params(list(viz_fromat = "png", report_input_file = "f"), template),
    "'viz_fromat' \\(did you mean 'viz_format'\\?\\), 'report_input_file' \\(did you mean 'report_inputs_file'\\?\\)"
  )
  # read by a template, or far from every template parameter (read by the hooks of a deployment)
  expect_no_warning(
    warn_misspelled_render_params(list(viz_format = "png", push_to_store = TRUE, username = "u"), template)
  )
})

test_that("warn_misspelled_render_params allows fewer edits for a shorter name", {
  template <- withr::local_tempfile(fileext = ".Rmd")
  writeLines("{{dpi}} {{embed}} {{viz_format}}", template)

  expect_no_warning(warn_misspelled_render_params(list(api = 1), template))
  expect_warning(warn_misspelled_render_params(list(embd = 1), template), "'embd' \\(did you mean 'embed'\\?\\)")
  expect_no_warning(warn_misspelled_render_params(list(emb = 1), template))
  expect_no_warning(warn_misspelled_render_params(list(ebd = 1, embdd_x = 1), template))
  expect_warning(warn_misspelled_render_params(list(viz_fromat = 1), template), "viz_fromat")
})

test_that("warn_misspelled_render_params reports names close to a selection of the report", {
  template <- withr::local_tempfile(fileext = ".Rmd")
  writeLines("{{viz_format}}", template)

  expect_warning(
    warn_misspelled_render_params(list(drug_of_interest = "x", norm_type = "GR"), template),
    "'drug_of_interest' \\(did you mean 'drugs_of_interest'\\?\\), 'norm_type' \\(did you mean 'norm_types'\\?\\)"
  )
  expect_no_warning(warn_misspelled_render_params(list(drugs_of_interest = "x", norm_types = "GR"), template))
})

test_that("build_report_rmd warns about a misspelled entry of extra_render_params", {
  out <- withr::local_tempdir()
  long_table <- withr::local_tempfile(fileext = ".csv")
  writeLines("Gnumber,clid,Duration,Concentration,ReadoutValue", long_table)
  local_mocked_bindings(run_report_data_step = function(...) NULL)

  expect_warning(
    build_report_rmd(
      long_table = long_table,
      output_dir = out,
      steps = 1,
      extra_render_params = list(extra_section_import = "", username = "u")
    ),
    "did you mean 'extra_sections_import'"
  )
})

test_that("every shipped template sets the dpi of its figures from run_report()", {
  templates <- list.files(system.file("report_templates", package = "gDR"), pattern = "\\.Rmd$",
                          recursive = TRUE, full.names = TRUE)
  expect_length(templates, 8)
  for (template in templates) {
    rendered <- whisker::whisker.render(readLines(template), list(dpi = 150))
    chunk_opts <- paste(rendered[grep("opts_chunk\\$set", rendered) + 0:1], collapse = " ")
    expect_match(chunk_opts, "dpi = 150", info = basename(template))
  }
})

test_that("stage_and_update_paths stages an annotation file under the name the import reads", {
  out <- withr::local_tempdir()
  for (d in c("raw_data", "data_annotation")) {
    dir.create(file.path(out, d))
  }
  src <- withr::local_tempdir()
  drugs <- file.path(src, "my_drugs.csv")
  cell_lines <- file.path(src, "my_cell_lines.csv")
  writeLines("Gnumber,DrugName,drug_moa", drugs)
  writeLines("clid,CellLineName", cell_lines)

  res <- suppressMessages(
    stage_and_update_paths(list(drug_annotation_path = drugs, cell_line_annotation_path = cell_lines), out)
  )

  expect_equal(res$drug_annotation_path, file.path(out, "data_annotation", "drug_annotation.csv"))
  expect_equal(res$cell_line_annotation_path, file.path(out, "data_annotation", "cell_line_annotation.csv"))
  expect_equal(readLines(res$drug_annotation_path), "Gnumber,DrugName,drug_moa")
  expect_false(file.exists(file.path(out, "data_annotation", "my_drugs.csv")))

  writeLines("Gnumber,DrugName,drug_moa", file.path(src, "more_drugs.csv"))
  expect_error(
    suppressMessages(stage_and_update_paths(list(drug_annotation_path = file.path(src, "*drugs.csv")), out)),
    "'drug_annotation_path' must name one file"
  )
})

test_that("run_report saves an MAE passed with the publication step where steps 3 and 4 read it", {
  template_dir <- .setup_dummy_templates()
  withr::defer(unlink(template_dir, recursive = TRUE))
  mae <- gDRutils::get_synthetic_data("finalMAE_combo_matrix_small.qs2")

  for (steps in list(3, 3:4, 4)) {
    out <- withr::local_tempdir()
    suppressWarnings(.rmd_written_by_run_report(out, mae = mae, steps = steps, rmd_template_path = template_dir))
    saved <- file.path(out, "current", "gDR_data", "gDR_mae.qs2")
    expect_true(file.exists(saved), info = toString(steps))
    expect_false(file.exists(file.path(out, "current", "gDR_data", "gDR_mae_input.qs2")), info = toString(steps))
  }
})

test_that("prepare_dynamic_render_params reads an MAE input with the publication step too", {
  mae <- gDRutils::get_synthetic_data("finalMAE_combo_matrix_small.qs2")
  out <- withr::local_tempdir()
  dir.create(file.path(out, "gDR_data"))

  for (steps in list(3, 3:4)) {
    params <- prepare_dynamic_render_params("mae", mae, out, steps)
    expect_true(isTRUE(params$has_combo), info = toString(steps))
    expect_true(is.logical(params$plot_GR_values) && length(params$plot_GR_values) == 1, info = toString(steps))
  }
})

test_that("get_mae_combo_layouts and combo_layout_flags tell the drug pair layouts", {
  matrix_mae <- gDRutils::get_synthetic_data("finalMAE_combo_matrix_small")
  # a co-dilution screen processed as combination; gDRtestData before 1.13.5 stores it as a co-dilution experiment
  cd_data <- gDRutils::get_synthetic_data("finalMAE_combo_codilution_small")
  cd_exp <- intersect(c(gDRutils::get_supported_experiments("combo"), gDRutils::get_supported_experiments("cd")),
                      names(cd_data))[1]
  cd_se <- cd_data[[cd_exp]]
  cd_mae <- MultiAssayExperiment::MultiAssayExperiment(experiments = list(combination = cd_se))
  ct_mae <- gDRutils::get_synthetic_data("finalMAE_combo_2dose_nonoise")

  expect_identical(gDR:::get_mae_combo_layouts(matrix_mae), "matrix")
  expect_identical(gDR:::get_mae_combo_layouts(cd_mae), "codilution")
  expect_identical(gDR:::get_mae_combo_layouts(ct_mae), "cotreatment")
  expect_identical(gDR:::get_mae_combo_layouts(gDRutils::get_synthetic_data("finalMAE_small")), character(0))

  # with gDRplots 1.1.5 or later the flags follow the layouts, whatever gDRplots is installed
  flags_new <- gDR:::combo_layout_flags
  mockery::stub(flags_new, "utils::packageVersion", function(...) package_version("1.1.5"))
  expect_identical(flags_new(matrix_mae), list(has_codilution = FALSE, has_cotreatment = FALSE))
  expect_identical(flags_new(cd_mae), list(has_codilution = TRUE, has_cotreatment = FALSE))
  expect_identical(flags_new(ct_mae), list(has_codilution = FALSE, has_cotreatment = TRUE))

  # with an older gDRplots the sections are left out
  flags_old <- gDR:::combo_layout_flags
  mockery::stub(flags_old, "utils::packageVersion", function(...) package_version("1.1.4"))
  expect_message(flags <- flags_old(ct_mae), "need gDRplots >= 1.1.5")
  expect_identical(flags, list(has_codilution = FALSE, has_cotreatment = FALSE))
  # and without gDRplots
  flags_none <- gDR:::combo_layout_flags
  mockery::stub(flags_none, "utils::packageVersion", function(...) stop("there is no package called 'gDRplots'"))
  expect_message(flags <- flags_none(cd_mae), "need gDRplots >= 1.1.5")
  expect_identical(flags, list(has_codilution = FALSE, has_cotreatment = FALSE))
})
