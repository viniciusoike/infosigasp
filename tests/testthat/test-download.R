# Mirror fallback ------------------------------------------------------------

test_that(".infosiga_download falls back to a mirror when a source fails", {
  tmp <- withr::local_tempdir()
  withr::local_options(list(infosigasp.cache_dir = tmp))

  fixture <- test_path("fixtures", "dados_infosiga.zip")
  good <- paste0("file://", normalizePath(fixture, winslash = "/"))
  bad <- "file:///infosigasp/does/not/exist.zip"
  withr::local_options(list(infosigasp.zip_url = c(bad, good)))

  path <- suppressWarnings(.infosiga_download(quiet = TRUE))
  expect_true(file.exists(path))
  expect_identical(basename(path), .infosiga_zip_name)
  # The mirror's bytes reached the cache intact.
  expect_identical(file.size(path), file.size(fixture))
})

test_that("a source that returns a non-ZIP response falls back to a mirror", {
  tmp <- withr::local_tempdir()
  withr::local_options(list(infosigasp.cache_dir = tmp))

  # A reachable source that serves an HTML error page rather than the archive.
  not_a_zip <- file.path(tmp, "error.html")
  writeLines("<html><body>503 Service Unavailable</body></html>", not_a_zip)
  bad <- paste0("file://", normalizePath(not_a_zip, winslash = "/"))

  fixture <- test_path("fixtures", "dados_infosiga.zip")
  good <- paste0("file://", normalizePath(fixture, winslash = "/"))
  withr::local_options(list(infosigasp.zip_url = c(bad, good)))

  path <- suppressWarnings(.infosiga_download(quiet = TRUE))
  expect_true(file.exists(path))
  # The valid ZIP mirror, not the HTML page, reached the cache.
  expect_identical(file.size(path), file.size(fixture))
})

test_that(".infosiga_is_zip accepts ZIP archives and rejects other files", {
  tmp <- withr::local_tempdir()
  zip <- test_path("fixtures", "dados_infosiga.zip")
  expect_true(.infosiga_is_zip(zip))

  html <- file.path(tmp, "page.html")
  writeLines("<html></html>", html)
  expect_false(.infosiga_is_zip(html))

  expect_false(.infosiga_is_zip(file.path(tmp, "missing.zip")))
})

test_that(".infosiga_download errors when every source fails", {
  tmp <- withr::local_tempdir()
  withr::local_options(list(infosigasp.cache_dir = tmp))
  withr::local_options(list(
    infosigasp.zip_url = c("file:///nope/a.zip", "file:///nope/b.zip")
  ))

  expect_error(
    suppressWarnings(.infosiga_download(quiet = TRUE)),
    "Failed to download"
  )
})

# Refresh --------------------------------------------------------------------

test_that("a failed refresh leaves the cached archive intact", {
  tmp <- local_infosiga_fixture()
  before <- tools::md5sum(.infosiga_archive_path())
  html <- withr::local_tempfile(
    lines = "<html>503 Service Unavailable</html>",
    fileext = ".html"
  )
  withr::local_options(list(
    infosigasp.zip_url = c(
      "file:///nope/a.zip",
      paste0("file://", normalizePath(html, winslash = "/"))
    )
  ))

  expect_error(
    suppressWarnings(.infosiga_download(refresh = TRUE, quiet = TRUE)),
    "Failed to download"
  )

  expect_identical(tools::md5sum(.infosiga_archive_path()), before)
  expect_identical(list.files(tmp), .infosiga_zip_name)
})

test_that("a failed first download leaves nothing in the cache", {
  tmp <- file.path(withr::local_tempdir(), "cache")
  withr::local_options(list(
    infosigasp.cache_dir = tmp,
    infosigasp.zip_url = "file:///nope/a.zip",
    askYesNo = \(...) TRUE
  ))

  expect_error(
    suppressWarnings(read_infosiga("sinistros", quiet = TRUE)),
    "Failed to download"
  )

  expect_false(dir.exists(tmp))
})

# Progress messages ----------------------------------------------------------

test_that("downloads report each failed source and the mirror used", {
  withr::local_options(list(infosigasp.cache_dir = withr::local_tempdir()))
  html <- withr::local_tempfile(lines = "<html></html>", fileext = ".html")
  html_url <- paste0("file://", normalizePath(html, winslash = "/"))
  withr::local_options(list(
    infosigasp.zip_url = c("file:///nope/a.zip", html_url, fixture_url())
  ))

  messages <- capture_messages(
    suppressWarnings(.infosiga_download(quiet = FALSE))
  )

  expect_length(messages, 6L)
  expect_match(messages[[1]], "Downloading INFOSIGA-SP data")
  expect_match(messages[[2]], "file:///nope/a.zip> failed:", fixed = TRUE)
  expect_match(messages[[3]], paste0("mirror at <", html_url), fixed = TRUE)
  expect_match(messages[[4]], "did not return a valid ZIP archive")
  expect_match(
    messages[[5]],
    paste0("mirror at <", fixture_url()),
    fixed = TRUE
  )
  expect_match(messages[[6]], "Downloaded INFOSIGA-SP data")
})
