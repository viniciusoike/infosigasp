# Point the cache at a temporary directory seeded with the test fixture
# archive, so tests exercise the real read path without any network access.
local_infosiga_fixture <- function(env = parent.frame()) {
  tmp <- withr::local_tempdir(.local_envir = env)
  fixture <- test_path("fixtures", "dados_infosiga.zip")
  stopifnot(file.copy(fixture, file.path(tmp, "dados_infosiga.zip")))
  # Seeded tests must not download; an unexpected attempt fails locally.
  withr::local_options(
    list(infosigasp.cache_dir = tmp, infosigasp.zip_url = "file:///nope/a.zip"),
    .local_envir = env
  )
  tmp
}

# `file://` URL of a fixture, to stand in for a download source.
fixture_url <- function(name = "dados_infosiga.zip") {
  file_url(test_path("fixtures", name))
}

file_url <- function(path) {
  paste0("file://", normalizePath(path, winslash = "/"))
}

# Path to a copy of the fixture archive cut after its first `n` bytes.
local_truncated_zip <- function(n, env = parent.frame()) {
  fixture <- test_path("fixtures", "dados_infosiga.zip")
  path <- withr::local_tempfile(fileext = ".zip", .local_envir = env)
  writeBin(readBin(fixture, "raw", n), path)
  path
}
