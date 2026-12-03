# Code review tests (fork only, never for upstream), 2026-12-03.
# Notes: code-review/NOTES.md. Issue numbers = this fork's issues.
# - "known bug" tests assert the behaviour we want. They are skipped unless
#   CR_KNOWN_BUGS=true, so the normal suite stays green:
#     CR_KNOWN_BUGS=true TAR_NOT_CRAN=true NOT_CRAN=true Rscript -e \
#       'testthat::test_local(".", filter = "zz-code-review")'
# - "pin" tests document current behaviour (gotchas). If one fails after an
#   upstream change, the gotcha changed: update the notes, then the test.

skip_known_bug <- function(issue) {
  skip_if_not(
    identical(Sys.getenv("CR_KNOWN_BUGS"), "true"),
    paste("known bug, fork issue", issue, "(set CR_KNOWN_BUGS=true)")
  )
}

why_file <- normalizePath(
  test_path("..", "..", "code-review", "tar_why.R"),
  mustWork = FALSE
)

# options ------------------------------------------------------------------

tar_test("cr known bug: NA options are rejected by tar_option_set()", {
  skip_known_bug("#1")
  bad <- list(
    list(debug = NA_character_),
    list(workspaces = NA_character_),
    list(workspace_on_error = NA),
    list(tidy_eval = NA)
  )
  for (args in bad) {
    expect_error(
      do.call(tar_option_set, args),
      class = "tar_condition_validate",
      label = names(args)
    )
    tar_option_reset()
  }
})

tar_test("cr pin: NA workspace_on_error fails late with a cryptic error", {
  skip_cran()
  tar_script({
    tar_option_set(workspace_on_error = NA)
    list(tar_target(x, stop("boom")))
  })
  expect_error(
    tar_make(callr_function = NULL, reporter = "silent"),
    regexp = "missing value where TRUE/FALSE needed"
  )
})

tar_test("cr pin: seed is silently coerced (2^31 -> NA = no seeds, 1.5 -> 1)", {
  expect_warning(tar_option_set(seed = 2^31), "integer range")
  expect_true(is.na(tar_option_get("seed")))
  tar_option_reset()
  tar_option_set(seed = 1.5)
  expect_identical(tar_option_get("seed"), 1L)
})

tar_test("cr pin: tar_target(garbage_collection = 1) silently becomes FALSE", {
  # documented, but the option of the same name is an integer interval
  expect_false(tar_target(x, 1, garbage_collection = 1)$settings$garbage_collection)
  tar_option_set(garbage_collection = 1)
  expect_false(tar_target(x, 1)$settings$garbage_collection)
})

tar_test("cr known bug: tar_option_unset() of a deprecated option", {
  skip_known_bug("#7")
  expect_no_error(suppressWarnings(tar_option_unset("trust_object_timestamps")))
})

# tar_destroy ---------------------------------------------------------------

tar_test("cr known bug: tar_destroy() leaves a non-store directory alone", {
  skip_known_bug("#2")
  dir.create("not_a_store")
  writeLines("keep me", file.path("not_a_store", "important.csv"))
  try(tar_destroy(store = "not_a_store", ask = FALSE), silent = TRUE)
  expect_true(file.exists(file.path("not_a_store", "important.csv")))
})

tar_test("cr: tar_destroy() deletes a real store", {
  skip_cran()
  tar_script(list(tar_target(x, 1)))
  tar_make(callr_function = NULL, reporter = "silent")
  expect_true(file.exists(path_meta(path_store_default())))
  tar_destroy(ask = FALSE)
  expect_false(file.exists(path_store_default()))
})

# AWS -----------------------------------------------------------------------

tar_test("cr known bug: aws_s3_exists() passes client settings on", {
  skip_known_bug("#3")
  captured <- NULL
  local_mocked_bindings(
    aws_s3_head = function(...) {
      captured <<- list(...)
      NULL
    }
  )
  aws_s3_exists(
    key = "k",
    bucket = "b",
    seconds_timeout = 5,
    close_connection = TRUE,
    s3_force_path_style = TRUE
  )
  expect_identical(captured$s3_force_path_style, TRUE)
  expect_identical(captured$seconds_timeout, 5)
  expect_identical(captured$close_connection, TRUE)
})

# trust gate (1.12.1) ------------------------------------------------------

tar_test("cr pin: trust gate blocks non-interactive reads of tarchetypes formats", {
  skip_cran()
  skip_if_not_installed("tarchetypes")
  skip_if_not_installed("nanoparquet")
  skip_if(nzchar(Sys.getenv("_R_CHECK_PACKAGE_NAME_")), "exempt in R CMD check")
  skip_if(interactive())
  tar_script(list(tarchetypes::tar_nanoparquet(x, data.frame(a = 1:2))))
  tar_make(callr_function = NULL, reporter = "silent")
  Sys.unsetenv("TAR_ASK") # tar_test() sets it to "false"; restored on exit
  expect_error(tar_read(x), class = "tar_condition_run")
  Sys.setenv(TAR_ASK = "false")
  expect_equal(nrow(tar_read(x)), 2L)
})

# config ---------------------------------------------------------------------

tar_test("cr pin: unknown TAR_PROJECT silently falls back to default settings", {
  writeLines(
    c("main:", "  store: _targets_main", "prod:", "  store: _targets_prod"),
    "_targets.yaml"
  )
  expect_equal(tar_config_get("store", project = "prod"), "_targets_prod")
  # a typo does not even fall back to main's store:
  expect_equal(tar_config_get("store", project = "prdo"), "_targets")
})

tar_test("cr known bug: unknown TAR_PROJECT warns", {
  skip_known_bug("#5")
  writeLines(c("prod:", "  store: _targets_prod"), "_targets.yaml")
  expect_warning(tar_config_get("store", project = "prdo"))
})

tar_test("cr pin: YAML 1.1 'Norway problem' in _targets.yaml project names", {
  writeLines(c("no:", "  store: _targets_no"), "_targets.yaml")
  expect_equal(names(tar_config_yaml()), "FALSE")
  expect_equal(tar_config_get("store", project = "no"), "_targets")
})

# errors ---------------------------------------------------------------------

tar_test("cr pin: target errors are in tar_meta() but not in the condition", {
  skip_cran()
  tar_script(list(tar_target(tbl_census, stop("ORA-12541"))))
  err <- tryCatch(
    tar_make(callr_function = NULL, reporter = "silent"),
    error = function(e) e
  )
  expect_match(conditionMessage(err), "ORA-12541")
  expect_equal(tar_meta(tbl_census, fields = error)$error, "ORA-12541")
})

tar_test("cr pin: non-stop error modes return normally from tar_make()", {
  skip_cran()
  for (mode in c("trim", "continue", "abridge", "null")) {
    tar_option_reset()
    writeLines(
      sprintf(
        "library(targets); list(tar_target(bad, stop('boom'), error = '%s'), tar_target(ok, 1))",
        mode
      ),
      "_targets.R"
    )
    unlink("_targets", recursive = TRUE)
    # no error: a scheduled Rscript run exits 0
    expect_no_error(tar_make(callr_function = NULL, reporter = "silent"))
    expect_equal(tar_errored(), "bad", label = mode)
  }
})

tar_test("cr known bug: tar_make() error names the failing target", {
  skip_known_bug("#6")
  tar_script(list(tar_target(tbl_census, stop("ORA-12541"))))
  expect_error(
    tar_make(callr_function = NULL, reporter = "silent"),
    regexp = "tbl_census"
  )
})

# dependency tracking gotchas -----------------------------------------------

tar_test("cr pin: a target named like a global function hides it from tracking", {
  skip_cran()
  tar_script({
    clean <- function(x) x + 1
    list(tar_target(clean, 1), tar_target(y, clean(2)))
  })
  suppressWarnings(tar_make(callr_function = NULL, reporter = "silent"))
  expect_equal(tar_read(y), 3)
  tar_script({
    clean <- function(x) x + 100
    list(tar_target(clean, 1), tar_target(y, clean(2)))
  })
  # y really calls the function, but only depends on the target: stale
  expect_false("y" %in% suppressWarnings(tar_outdated(callr_function = NULL)))
})

# formats --------------------------------------------------------------------

tar_test("cr pin: format = 'parquet' turns a data.frame into a tibble", {
  skip_cran()
  skip_if_not_installed("arrow")
  tar_script(
    list(
      tar_target(df, data.frame(a = 1:2), format = "parquet"),
      tar_target(lst, tibble::tibble(l = list(1, "a")), format = "qs")
    )
  )
  tar_make(callr_function = NULL, reporter = "silent")
  expect_s3_class(tar_read(df), "tbl_df")
  expect_equal(tar_read(lst)$l, list(1, "a"))
})

tar_test("cr pin: format = 'auto' picks only file or qs, never parquet", {
  skip_cran()
  skip_if_not_installed("qs2")
  tar_script(list(tar_target(df, data.frame(a = 1:2), format = "auto")))
  tar_make(callr_function = NULL, reporter = "silent")
  expect_equal(tar_meta(df, fields = format)$format, "qs")
})

# helper prototype -----------------------------------------------------------

tar_test("cr: tar_why() prototype explains reruns", {
  skip_cran()
  skip_if_not_installed("dplyr")
  skip_if_not_installed("tidyr")
  skip_if_not(file.exists(why_file))
  source(why_file, local = TRUE)
  script <- function(mult) {
    c(
      "library(targets)",
      "f <- function(x) x + 1",
      sprintf("g <- function(x) x * %s", mult),
      "list(tar_target(a, f(1)), tar_target(b, g(a)), tar_target(c, b + 1))"
    )
  }
  writeLines(script(2), "_targets.R")
  tar_make(reporter = "silent")
  writeLines(script(3), "_targets.R")
  out <- tar_why()
  expect_equal(out$name, c("b", "c"))
  expect_equal(out$cues, c("depend", NA))
  expect_equal(out$changed_deps, c("g", "b"))
})
