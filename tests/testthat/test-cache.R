test_that(".infosiga_cache_dir is a pure accessor with no side effects", {
  tmp <- file.path(withr::local_tempdir(), "nested", "cache")
  withr::local_options(list(infosigasp.cache_dir = tmp))
  expect_identical(.infosiga_cache_dir(), tmp)
  # Merely querying the location must not touch the filesystem (CRAN policy).
  expect_false(dir.exists(tmp))
})

test_that(".infosiga_ensure_cache_dir creates the directory on demand", {
  tmp <- file.path(withr::local_tempdir(), "nested", "cache")
  withr::local_options(list(infosigasp.cache_dir = tmp))
  expect_identical(.infosiga_ensure_cache_dir(), tmp)
  expect_true(dir.exists(tmp))
})

test_that("cache paths are package-managed and predictable", {
  tmp <- withr::local_tempdir()
  withr::local_options(list(infosigasp.cache_dir = tmp))
  expect_identical(.infosiga_archive_path(), file.path(tmp, .infosiga_zip_name))
  expect_identical(.infosiga_processed_dir(), file.path(tmp, "processed"))
})

test_that("clean reads create and reuse one canonical processed artifact", {
  local_infosiga_fixture()

  first <- read_infosiga("sinistros", quiet = TRUE)
  files <- list.files(.infosiga_processed_dir(), full.names = TRUE)

  expect_length(files, 1L)
  expect_match(basename(files), "^sinistros-clean-v[0-9]+-[a-f0-9]+\\.rds$")

  modified <- file.info(files)$mtime
  second <- read_infosiga("sinistros", quiet = TRUE)

  expect_identical(second, first)
  expect_identical(file.info(files)$mtime, modified)
})

test_that("cache false never creates a processed artifact", {
  local_infosiga_fixture()

  read_infosiga("sinistros", cache = FALSE, quiet = TRUE)

  expect_false(dir.exists(.infosiga_processed_dir()))
})

test_that("standardisation reuses rather than duplicates the clean cache", {
  local_infosiga_fixture()

  clean <- read_infosiga("veiculos", quiet = TRUE)
  standardised <- read_infosiga(
    "veiculos",
    standardize = "cores",
    quiet = TRUE
  )

  files <- list.files(.infosiga_processed_dir(), full.names = TRUE)
  expect_length(files, 1L)
  expect_identical(
    standardised,
    .infosiga_standardize(clean, "veiculos", "cores")
  )
})

test_that("corrupt processed artifacts are replaced from the source", {
  local_infosiga_fixture()

  expected <- read_infosiga("pessoas", quiet = TRUE)
  path <- list.files(.infosiga_processed_dir(), full.names = TRUE)
  writeLines("not an RDS file", path)

  actual <- read_infosiga("pessoas", quiet = TRUE)

  expect_identical(actual, expected)
  expect_no_error(readRDS(path))
})

test_that("stale processed artifacts are pruned across datasets", {
  local_infosiga_fixture()
  directory <- .infosiga_processed_dir()
  dir.create(directory)
  stale <- file.path(
    directory,
    c(
      "sinistros-clean-v0-deadbeef.rds",
      "pessoas-clean-v1-deadbeef.rds"
    )
  )
  file.create(stale)

  read_infosiga("veiculos", quiet = TRUE)

  expect_false(any(file.exists(stale)))
  expect_length(list.files(directory), 1L)
})

test_that("cache information and clearing stay within the package cache", {
  tmp <- local_infosiga_fixture()
  unrelated <- file.path(tmp, "keep-me.txt")
  writeLines("user file", unrelated)

  read_infosiga("sinistros", quiet = TRUE)
  info <- infosiga_cache_info()

  expect_named(info, c("type", "dataset", "path", "size_mb", "modified"))
  expect_setequal(info$type, c("source", "processed"))

  clear_infosiga_cache(quiet = TRUE)

  expect_false(dir.exists(.infosiga_processed_dir()))
  expect_true(file.exists(.infosiga_archive_path()))
  expect_true(file.exists(unrelated))
})

test_that("cache clearing validates its controls", {
  expect_snapshot(clear_infosiga_cache(processed = NA), error = TRUE)
})

# Cache location ------------------------------------------------------------

test_that("without the option, files land in the R user cache directory", {
  user_cache <- withr::local_tempdir()
  withr::local_envvar(R_USER_CACHE_DIR = user_cache)
  withr::local_options(list(
    infosigasp.cache_dir = NULL,
    infosigasp.zip_url = fixture_url(),
    askYesNo = \(...) TRUE
  ))

  read_infosiga("sinistros", quiet = TRUE)

  expect_setequal(
    dirname(list.files(user_cache, recursive = TRUE)),
    c("R/infosigasp", "R/infosigasp/processed")
  )
})

test_that("raw and typed reads never create a processed artifact", {
  local_infosiga_fixture()

  read_infosiga("sinistros", processing = "raw", quiet = TRUE)
  read_infosiga("sinistros", processing = "typed", quiet = TRUE)

  expect_identical(infosiga_cache_info()$type, "source")
})

# Processed cache recovery --------------------------------------------------

test_that("a corrupt processed artifact is reported and rebuilt", {
  local_infosiga_fixture()
  expected <- read_infosiga("pessoas", quiet = TRUE)
  path <- list.files(.infosiga_processed_dir(), full.names = TRUE)
  writeLines("not an RDS file", path)

  messages <- capture_messages(actual <- read_infosiga("pessoas"))

  expect_match(messages, "Removed an invalid processed-cache file", all = FALSE)
  expect_identical(actual, expected)
})

test_that("a processed artifact holding another dataset is not returned", {
  local_infosiga_fixture()
  expected <- read_infosiga("sinistros", quiet = TRUE)
  sinistros_path <- list.files(.infosiga_processed_dir(), full.names = TRUE)
  read_infosiga("pessoas", quiet = TRUE)
  pessoas_path <- setdiff(
    list.files(.infosiga_processed_dir(), full.names = TRUE),
    sinistros_path
  )
  file.copy(pessoas_path, sinistros_path, overwrite = TRUE)

  expect_identical(read_infosiga("sinistros", quiet = TRUE), expected)
})

test_that("a processed cache that cannot be written does not block the read", {
  tmp <- local_infosiga_fixture()
  expected <- read_infosiga("sinistros", cache = FALSE, quiet = TRUE)
  # A regular file where the processed directory belongs makes the write fail
  # on every platform, unlike permission bits.
  blocker <- file.path(tmp, "processed")
  writeLines("user file", blocker)

  messages <- capture_messages(
    actual <- suppressWarnings(read_infosiga("sinistros"))
  )

  expect_match(messages, "Could not save the processed cache", all = FALSE)
  expect_identical(actual, expected)
  expect_identical(readLines(blocker), "user file")
})

# Cache inspection and clearing ---------------------------------------------

test_that("inspecting an empty cache returns no rows and creates nothing", {
  tmp <- file.path(withr::local_tempdir(), "cache")
  withr::local_options(list(infosigasp.cache_dir = tmp))

  empty <- infosiga_cache_info()

  expect_identical(nrow(empty), 0L)
  expect_false(dir.exists(tmp))

  # The empty result has the same columns and types as a populated one.
  local_infosiga_fixture()
  read_infosiga("sinistros", quiet = TRUE)
  expect_identical(empty, infosiga_cache_info()[0, ])
})

test_that("cache information describes the files on disk", {
  tmp <- local_infosiga_fixture()
  read_infosiga("sinistros", quiet = TRUE)
  read_infosiga("pessoas", quiet = TRUE)

  info <- infosiga_cache_info()

  expect_setequal(info$dataset, c(NA, "sinistros", "pessoas"))
  expect_identical(is.na(info$dataset), info$type == "source")
  processed <- info[info$type == "processed", ]
  expect_true(all(startsWith(basename(processed$path), processed$dataset)))
  expect_setequal(
    info$path,
    normalizePath(
      list.files(tmp, recursive = TRUE, full.names = TRUE),
      winslash = "/"
    )
  )
  expect_equal(info$size_mb * 1024^2, file.size(info$path))
  expect_equal(info$modified, file.mtime(info$path))
})

test_that("clearing the source removes only the downloaded archive", {
  tmp <- local_infosiga_fixture()
  unrelated <- file.path(tmp, "keep-me.txt")
  writeLines("user file", unrelated)
  read_infosiga("sinistros", quiet = TRUE)
  archive <- .infosiga_archive_path()

  removed <- clear_infosiga_cache(
    processed = FALSE,
    source = TRUE,
    quiet = TRUE
  )

  expect_identical(removed, archive)
  expect_false(file.exists(archive))
  expect_identical(infosiga_cache_info()$type, "processed")
  expect_true(file.exists(unrelated))
})

test_that("clearing reports how many cache entries were removed", {
  local_infosiga_fixture()
  read_infosiga("sinistros", quiet = TRUE)

  expect_message(clear_infosiga_cache(source = TRUE), "Cleared 2 .* entries")
  expect_message(clear_infosiga_cache(source = TRUE), "Cleared 0 .* entries")
})
