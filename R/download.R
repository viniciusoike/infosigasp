# Archive download ----------------------------------------------------------

.infosiga_download <- function(refresh = FALSE, quiet = FALSE, timeout = 3600) {
  dest <- .infosiga_archive_path()

  if (file.exists(dest) && !refresh) {
    return(invisible(dest))
  }

  urls <- .infosiga_zip_url()
  if (!quiet) {
    cli::cli_alert_info("Downloading INFOSIGA-SP data (~120 MB).")
  }

  old_timeout <- getOption("timeout")
  on.exit(options(timeout = old_timeout), add = TRUE)
  options(timeout = max(timeout, old_timeout))

  tmp <- tempfile(fileext = ".zip")
  on.exit(unlink(tmp), add = TRUE)

  ok <- .infosiga_try_zip_sources(
    urls,
    destfile = tmp,
    quiet = quiet,
    fallback_action = "Trying an INFOSIGA-SP mirror at"
  )

  if (!ok) {
    cli::cli_abort(c(
      "Failed to download the INFOSIGA-SP archive from {length(urls)} source{?s}.",
      "i" = "Check your internet connection or try again later.",
      "i" = "You can supply a mirror with {.code options(infosigasp.zip_url = ...)}."
    ))
  }

  .infosiga_install_archive(tmp, dest)

  if (!quiet) {
    size_mb <- round(file.size(dest) / 1024^2, 1)
    cli::cli_alert_success(
      "Downloaded INFOSIGA-SP data ({size_mb} MB)."
    )
  }
  invisible(dest)
}

# Replace the cached archive with a validated download. The copy goes to a
# temporary file next to `dest`, and only a complete copy is renamed over it, so
# an interrupted or failed write leaves the existing archive as it was. The
# cache directory is created lazily here, at the first actual write.
.infosiga_install_archive <- function(path, dest) {
  dir <- .infosiga_ensure_cache_dir()
  staged <- tempfile(".dados_infosiga-", tmpdir = dir, fileext = ".zip")
  on.exit(unlink(staged), add = TRUE)

  # Base R reports these failures as warnings; the error below replaces them.
  installed <- suppressWarnings(
    file.copy(path, staged) &&
      identical(file.size(staged), file.size(path)) &&
      file.rename(staged, dest)
  )

  if (!installed) {
    cli::cli_abort(c(
      "Could not save the INFOSIGA-SP archive to {.path {dest}}.",
      "i" = "Check that the directory is writable and has enough free space.",
      "i" = "You can use another directory with {.code options(infosigasp.cache_dir = ...)}."
    ))
  }
  invisible(dest)
}

# Timestamp of the CSVs inside a cached archive, or NA if the listing cannot be
# read. This dates the data itself; the file's own mtime records only when this
# machine downloaded it, and so understates the age of the data by however long
# the archive had already been published. Reading the ZIP central directory
# decompresses nothing, so this stays cheap on the ~115 MB archive.
.infosiga_archive_date <- function(path) {
  listing <- tryCatch(utils::unzip(path, list = TRUE), error = function(e) NULL)
  if (is.null(listing) || nrow(listing) == 0 || !"Date" %in% names(listing)) {
    return(NA)
  }
  built <- suppressWarnings(max(listing$Date, na.rm = TRUE))
  if (!is.finite(as.numeric(built))) NA else built
}

# Cheap integrity check: is the file a complete, readable ZIP archive? It must
# start with the local-file-header magic bytes "PK\3\4", which an HTML error page
# served with a 200 status does not, and must have an intact central directory,
# which sits at the end of the file and so is lost when a download is truncated.
# Nothing is decompressed, so this stays cheap on the ~120 MB archive.
.infosiga_is_zip <- function(path) {
  if (!file.exists(path) || file.size(path) < 4L) {
    return(FALSE)
  }
  con <- file(path, "rb")
  on.exit(close(con), add = TRUE)
  magic <- readBin(con, "raw", n = 4L)
  if (!identical(magic, as.raw(c(0x50, 0x4b, 0x03, 0x04)))) {
    return(FALSE)
  }

  listing <- tryCatch(utils::unzip(path, list = TRUE), error = \(e) NULL)
  .infosiga_has_zip_end(con, file.size(path)) && NROW(listing) > 0
}

# Does the archive open on `con` finish with a complete end-of-central-directory
# record? `utils::unzip()` can accept an archive that lost its last few bytes.
# The record starts with "PK\5\6" and takes 22 bytes plus a comment of up to
# 65535 bytes, whose length is stored in the last two of those 22. Only the last
# signature counts, since the same bytes can also occur in an entry's comment.
.infosiga_has_zip_end <- function(con, size) {
  n <- min(size, 22 + 65535)
  seek(con, size - n)
  tail <- readBin(con, "raw", n = n)

  signature <- as.raw(c(0x50, 0x4b, 0x05, 0x06))
  start <- grepRaw(signature, tail, fixed = TRUE, all = TRUE)
  if (length(start) == 0 || max(start) + 21 > n) {
    return(FALSE)
  }
  start <- max(start)
  comment <- as.integer(tail[start + 20]) + 256 * as.integer(tail[start + 21])
  start + 21 + comment <= n
}

# Try ZIP sources in order, leaving the first valid archive at `destfile`.
# Download errors and unreadable archives fall through to the next source.
.infosiga_try_zip_sources <- function(
  urls,
  destfile,
  quiet,
  first_action = NULL,
  fallback_action = "Previous source failed; trying mirror"
) {
  for (i in seq_along(urls)) {
    url <- urls[[i]]
    action <- if (i == 1L) first_action else fallback_action

    if (!quiet && !is.null(action)) {
      cli::cli_alert_info("{action} {.url {url}}")
    }

    downloaded <- tryCatch(
      {
        utils::download.file(
          url,
          destfile = destfile,
          mode = "wb",
          quiet = quiet
        )
        TRUE
      },
      error = function(error) {
        if (!quiet) {
          cli::cli_alert_warning(
            "Source {.url {url}} failed: {conditionMessage(error)}"
          )
        }
        FALSE
      }
    )

    if (isTRUE(downloaded) && .infosiga_is_zip(destfile)) {
      return(TRUE)
    }

    if (isTRUE(downloaded) && !quiet) {
      cli::cli_alert_warning(
        "Source {.url {url}} did not return a valid ZIP archive."
      )
    }

    unlink(destfile)
  }

  FALSE
}
