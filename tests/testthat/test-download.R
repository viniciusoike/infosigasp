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

test_that(".infosiga_is_zip rejects an archive cut at any point", {
  size <- file.size(test_path("fixtures", "dados_infosiga.zip"))
  # Cuts inside the 22-byte end record are listed one by one, because
  # `unzip(list = TRUE)` accepts some of them.
  kept <- c(0, 4, 2000, size - 500, size - 22:1)

  accepted <- vapply(
    kept,
    \(n) .infosiga_is_zip(local_truncated_zip(n)),
    logical(1)
  )

  expect_identical(kept[accepted], numeric())
})

test_that(".infosiga_is_zip accepts an archive with a trailing comment", {
  fixture <- test_path("fixtures", "dados_infosiga.zip")
  bytes <- readBin(fixture, "raw", file.size(fixture))
  comment <- charToRaw("published by DETRAN-SP")
  bytes[length(bytes) - 1L] <- as.raw(length(comment))
  path <- withr::local_tempfile(fileext = ".zip")
  writeBin(c(bytes, comment), path)

  expect_true(.infosiga_is_zip(path))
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

test_that(".infosiga_is_zip ignores an end signature inside an entry comment", {
  fixture <- test_path("fixtures", "dados_infosiga.zip")
  bytes <- readBin(fixture, "raw", file.size(fixture))
  # A complete but empty end record, stored as the comment of the last entry.
  comment <- c(as.raw(c(0x50, 0x4b, 0x05, 0x06)), raw(18))
  entry <- max(grepRaw(as.raw(c(0x50, 0x4b, 0x01, 0x02)), bytes, all = TRUE))
  end <- length(bytes) - 21L
  bytes[entry + 32L] <- as.raw(length(comment))
  directory_size <- readBin(bytes[end + 12:15], "integer", endian = "little")
  bytes[end + 12:15] <- writeBin(
    directory_size + length(comment),
    raw(),
    endian = "little"
  )
  bytes <- append(bytes, comment, after = end - 1L)

  path <- withr::local_tempfile(fileext = ".zip")
  writeBin(bytes, path)
  expect_true(.infosiga_is_zip(path))

  accepted <- vapply(
    1:22,
    \(cut) {
      writeBin(utils::head(bytes, -cut), path)
      .infosiga_is_zip(path)
    },
    logical(1)
  )
  expect_identical(which(accepted), integer())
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

test_that("a truncated refresh leaves the cached archive intact and readable", {
  tmp <- local_infosiga_fixture()
  before <- tools::md5sum(.infosiga_archive_path())
  withr::local_options(list(
    infosigasp.zip_url = file_url(local_truncated_zip(2000))
  ))

  expect_error(
    read_infosiga("sinistros", refresh = TRUE, quiet = TRUE),
    "Failed to download"
  )

  expect_identical(tools::md5sum(.infosiga_archive_path()), before)
  expect_identical(
    list.files(tmp, all.files = TRUE, no.. = TRUE),
    .infosiga_zip_name
  )
  expect_gt(nrow(read_infosiga("sinistros", quiet = TRUE)), 0)
})

test_that("a truncated source falls back to the next mirror", {
  withr::local_options(list(
    infosigasp.cache_dir = withr::local_tempdir(),
    infosigasp.zip_url = c(file_url(local_truncated_zip(2000)), fixture_url())
  ))

  path <- .infosiga_download(quiet = TRUE)

  expect_identical(
    unname(tools::md5sum(path)),
    unname(tools::md5sum(test_path("fixtures", "dados_infosiga.zip")))
  )
})

test_that("a refresh replaces the cached archive and leaves no other files", {
  tmp <- local_infosiga_fixture()
  withr::local_options(list(infosigasp.zip_url = fixture_url("dicionario.zip")))

  path <- .infosiga_download(refresh = TRUE, quiet = TRUE)

  expect_identical(
    unname(tools::md5sum(path)),
    unname(tools::md5sum(test_path("fixtures", "dicionario.zip")))
  )
  expect_identical(
    list.files(tmp, all.files = TRUE, no.. = TRUE),
    .infosiga_zip_name
  )
})

test_that("a refresh replaces a read-only cached archive", {
  skip_on_os("windows")
  local_infosiga_fixture()
  path <- .infosiga_archive_path()
  file.copy(test_path("fixtures", "dicionario.zip"), path, overwrite = TRUE)
  Sys.chmod(path, "444")
  withr::local_options(list(infosigasp.zip_url = fixture_url()))

  out <- read_infosiga("sinistros", refresh = TRUE, quiet = TRUE)

  expect_gt(nrow(out), 0)
})

# Saving failures ------------------------------------------------------------

test_that("Windows keeps a read-only cached archive and reports the error", {
  skip_if_not(.Platform$OS.type == "windows", "Windows only")
  tmp <- local_infosiga_fixture()
  path <- .infosiga_archive_path()
  before <- tools::md5sum(path)
  Sys.chmod(path, "444")
  withr::defer(Sys.chmod(path, "644"))
  withr::local_options(list(infosigasp.zip_url = fixture_url("dicionario.zip")))

  error <- expect_error(
    .infosiga_download(refresh = TRUE, quiet = TRUE),
    "Could not save"
  )

  expect_match(conditionMessage(error), path, fixed = TRUE)
  expect_identical(tools::md5sum(path), before)
  expect_identical(
    list.files(tmp, all.files = TRUE, no.. = TRUE),
    .infosiga_zip_name
  )
})

test_that("a cache directory that cannot be created is an error", {
  blocker <- withr::local_tempfile(lines = "not a directory")
  withr::local_options(list(
    infosigasp.cache_dir = file.path(blocker, "cache"),
    infosigasp.zip_url = fixture_url()
  ))

  messages <- capture_messages(
    error <- expect_error(.infosiga_download(quiet = FALSE), "Could not save")
  )

  expect_match(conditionMessage(error), .infosiga_archive_path(), fixed = TRUE)
  expect_no_match(messages, "Downloaded")
})

test_that("a cache directory that is not writable keeps the old archive", {
  skip_on_os("windows")
  tmp <- local_infosiga_fixture()
  before <- tools::md5sum(.infosiga_archive_path())
  Sys.chmod(tmp, "555")
  withr::defer(Sys.chmod(tmp, "755"))
  skip_if(file.access(tmp, 2) == 0, "permissions do not apply to this user")
  withr::local_options(list(infosigasp.zip_url = fixture_url("dicionario.zip")))

  messages <- capture_messages(
    error <- expect_error(
      .infosiga_download(refresh = TRUE, quiet = FALSE),
      "Could not save"
    )
  )

  expect_match(conditionMessage(error), .infosiga_archive_path(), fixed = TRUE)
  expect_no_match(messages, "Downloaded")
  expect_identical(tools::md5sum(.infosiga_archive_path()), before)
})

test_that("a failed replacement leaves no temporary file in the cache", {
  # A directory at the archive path lets the copy succeed and the rename fail.
  tmp <- withr::local_tempdir()
  withr::local_options(list(
    infosigasp.cache_dir = tmp,
    infosigasp.zip_url = fixture_url()
  ))
  dir.create(.infosiga_archive_path())

  expect_error(
    .infosiga_download(refresh = TRUE, quiet = TRUE),
    "Could not save"
  )

  expect_identical(
    list.files(tmp, all.files = TRUE, no.. = TRUE),
    .infosiga_zip_name
  )
  expect_length(
    list.files(.infosiga_archive_path(), all.files = TRUE, no.. = TRUE),
    0
  )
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
