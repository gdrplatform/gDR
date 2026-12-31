# Checks one gDR package against the other gDR packages it depends on.
#
# Runs inside bioconductor/bioconductor_docker:devel (see .github/workflows/integration.yaml).
# The mode says where the gDR dependencies of the package come from:
#   main    every gDR package from the main branch of github.com/gdrplatform. Proves that the main
#           branches work together before they reach Bioconductor.
#   floors  each gDR dependency at the oldest commit of its main branch whose version meets the
#           floor that the DESCRIPTION of the package declares (versions on main are not
#           consecutive, so the floor itself may never have existed). Proves that the floors are
#           true: a floor that is too low fails here.
# The package itself is always taken from main (or from the checkout given as the third argument),
# built without vignettes and checked with R CMD check --no-manual --ignore-vignettes.
# gDRstyle is taken from main in both modes: it is only a lint helper, and its version went
# backwards on main once, so "the oldest commit that meets the floor" does not mean anything there.
#
# Usage: Rscript check_stack.R <package> <main|floors> [package_dir] [work_dir]
# Writes <work_dir>/summary.md; exits non-zero if an install or the check failed.

args <- commandArgs(trailingOnly = TRUE)
pkg <- args[[1]]
mode <- args[[2]]
pkg_dir <- if (length(args) >= 3 && nzchar(args[[3]])) normalizePath(args[[3]]) else NULL
work_dir <- if (length(args) >= 4) args[[4]] else file.path(tempdir(), "gdr-integration")
stopifnot(mode %in% c("main", "floors"))
options(warn = 1, repos = c(CRAN = "https://cloud.r-project.org"))
dir.create(work_dir, recursive = TRUE, showWarnings = FALSE)
work_dir <- normalizePath(work_dir)

GDR <- c("gDRstyle", "gDRtestData", "gDRutils", "gDRimport", "gDRcore", "gDRplots", "gDR")
.log <- function(...) cat(format(Sys.time(), "%H:%M:%S"), " ", ..., "\n", sep = "")
.git <- function(repo, ...) system2("git", c("-C", repo, ...), stdout = TRUE)

repos <- file.path(work_dir, "repos")
dir.create(repos, showWarnings = FALSE)
.clone <- function(name) {
  dest <- file.path(repos, name)
  if (!dir.exists(dest)) {
    status <- system2("git", c("clone", "-q", sprintf("https://github.com/gdrplatform/%s.git", name), dest))
    if (status != 0L) stop("cannot clone ", name)
  }
  dest
}

.version_at <- function(repo, sha) {
  desc <- .git(repo, "show", paste0(sha, ":DESCRIPTION"))
  sub("^Version:\\s*", "", grep("^Version:", desc, value = TRUE)[1L])
}

# the oldest state of main (first-parent history, so not commits of merged branches) whose version is
# at least `floor`
.floor_commit <- function(repo, floor) {
  shas <- .git(repo, "log", "origin/main", "--first-parent", "--reverse", "--format=%H", "--", "DESCRIPTION")
  for (sha in shas) {
    v <- .version_at(repo, sha)
    if (!is.na(v) && package_version(v) >= package_version(floor)) return(sha)
  }
  stop("no commit of ", basename(repo), " has a version of at least ", floor)
}

.gdr_floors <- function(desc_file) {
  d <- read.dcf(desc_file, fields = c("Depends", "Imports", "Suggests"))
  deps <- trimws(unlist(strsplit(paste(d[!is.na(d)], collapse = ","), ",")))
  deps <- deps[grepl("^gDR", deps)]
  name <- sub("\\s*\\(.*$", "", deps)
  floor <- ifelse(grepl(">=", deps), sub(".*>=\\s*([0-9.]+).*", "\\1", deps), NA_character_)
  stats::setNames(floor, name)
}

if (is.null(pkg_dir)) {
  pkg_dir <- file.path(work_dir, "src", pkg)
  dir.create(pkg_dir, recursive = TRUE, showWarnings = FALSE)
  system(sprintf("git -C %s archive origin/main | tar -x -C %s", .clone(pkg), pkg_dir))
}
floors <- .gdr_floors(file.path(pkg_dir, "DESCRIPTION"))
deps <- intersect(GDR, names(floors))
.log(pkg, " (", mode, "): gDR dependencies ", toString(paste0(deps, ifelse(is.na(floors[deps]), "", paste0(" >= ", floors[deps])))))

# the source of each gDR dependency
plan <- do.call(rbind, lapply(deps, function(d) {
  repo <- .clone(d)
  sha <- if (mode == "floors" && d != "gDRstyle" && !is.na(floors[[d]])) {
    .floor_commit(repo, floors[[d]])
  } else {
    .git(repo, "rev-parse", "origin/main")
  }
  src <- file.path(work_dir, "src", d)
  unlink(src, recursive = TRUE)
  dir.create(src, recursive = TRUE)
  system(sprintf("git -C %s archive %s | tar -x -C %s", repo, sha, src))
  data.frame(package = d, floor = floors[[d]], commit = substr(sha, 1, 8), version = .version_at(repo, sha),
             src = src, stringsAsFactors = FALSE)
}))

lib <- file.path(work_dir, "lib")
dir.create(lib, showWarnings = FALSE)
.libPaths(c(lib, .libPaths()))

# the packages from CRAN and Bioconductor that the gDR packages need, tests included
others <- unique(unlist(lapply(c(plan$src, pkg_dir), function(s) {
  d <- read.dcf(file.path(s, "DESCRIPTION"), fields = c("Depends", "Imports", "LinkingTo", "Suggests"))
  x <- trimws(sub("\\s*\\(.*$", "", unlist(strsplit(paste(d[!is.na(d)], collapse = ","), ","))))
  x[nzchar(x) & !x %in% c("R", GDR, rownames(installed.packages(priority = "base")))]
})))
if (!requireNamespace("BiocManager", quietly = TRUE)) install.packages("BiocManager")
missing <- others[!vapply(others, requireNamespace, logical(1), quietly = TRUE)]
if (length(missing)) {
  .log("Installing from CRAN and Bioconductor: ", toString(missing))
  BiocManager::install(missing, lib = lib, ask = FALSE, update = FALSE, Ncpus = parallel::detectCores())
}

plan$installed <- vapply(seq_len(nrow(plan)), function(i) {
  log <- file.path(work_dir, sprintf("install_%s.log", plan$package[i]))
  status <- system2("R", c("CMD", "INSTALL", "--no-test-load", paste0("--library=", lib), plan$src[i]),
                    stdout = log, stderr = log)
  .log("install ", plan$package[i], " ", plan$version[i], " (", plan$commit[i], "): ",
       if (status == 0L) "ok" else "FAILED")
  status == 0L
}, logical(1))

setwd(work_dir)
Sys.setenv(R_LIBS = paste(.libPaths(), collapse = .Platform$path.sep), NOT_CRAN = "true",
           `_R_CHECK_FORCE_SUGGESTS_` = "false")
system2("R", c("CMD", "build", "--no-build-vignettes", "--no-manual", pkg_dir), stdout = "build.log", stderr = "build.log")
tarball <- list.files(work_dir, pattern = sprintf("^%s_.*\\.tar\\.gz$", pkg), full.names = TRUE)[1L]
check_ok <- !is.na(tarball) && system2("R", c("CMD", "check", "--no-manual", "--ignore-vignettes",
                                              "--no-build-vignettes", tarball),
                                       stdout = "check.log", stderr = "check.log") == 0L
check_log <- if (file.exists("check.log")) readLines("check.log") else character()
status <- grep("^Status:", check_log, value = TRUE)
.log("check ", pkg, ": ", if (check_ok) "ok" else "FAILED", " ", toString(status))

summary <- c(
  sprintf("## %s (%s)", pkg, mode), "",
  "| package | floor | commit | version | installed |", "|---|---|---|---|---|",
  sprintf("| %s | %s | %s | %s | %s |", plan$package, ifelse(is.na(plan$floor), "", plan$floor), plan$commit,
          plan$version, ifelse(plan$installed, "yes", "**no**")),
  "", sprintf("R CMD check: %s %s", if (check_ok) "passed" else "**failed**", toString(status)), "",
  "```", grep("ERROR|WARNING|\\[ FAIL", check_log, value = TRUE), "```"
)
writeLines(summary, file.path(work_dir, "summary.md"))
fail <- file.path(work_dir, paste0(pkg, ".Rcheck"), "tests", "testthat.Rout.fail")
if (file.exists(fail)) writeLines(utils::tail(readLines(fail), 60))
quit(status = if (all(plan$installed) && check_ok) 0L else 1L)
