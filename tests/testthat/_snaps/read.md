# invalid arguments are rejected

    Code
      read_infosiga("foo", quiet = TRUE)
    Condition
      Error in `match.arg()`:
      ! 'arg' should be one of "sinistros", "pessoas", "veiculos"

---

    Code
      read_infosiga("sinistros", processing = "other", quiet = TRUE)
    Condition
      Error in `match.arg()`:
      ! 'arg' should be one of "clean", "typed", "raw"

---

    Code
      read_infosiga("sinistros", refresh = NA, quiet = TRUE)
    Condition
      Error in `read_infosiga()`:
      ! `refresh` must be `TRUE` or `FALSE`.

---

    Code
      read_infosiga("sinistros", cache = NA, quiet = TRUE)
    Condition
      Error in `read_infosiga()`:
      ! `cache` must be `TRUE` or `FALSE`.

---

    Code
      read_infosiga("sinistros", processing = "typed", standardize = "municipios",
        quiet = TRUE)
    Condition
      Error in `read_infosiga()`:
      ! `standardize` requires the "clean" processing mode.

# the first interactive download asks for confirmation

    Code
      .infosiga_confirm_download(is_interactive = TRUE, ask = function(...) FALSE)
    Message
      INFOSIGA-SP data are not available locally.
      i The download is approximately 120 MB and will be stored in your user cache.
    Condition
      Error in `.infosiga_confirm_download()`:
      ! Download cancelled; no files were added to your cache.

# an archive without the dataset files suggests a refresh

    Code
      read_infosiga("sinistros", quiet = TRUE)
    Condition
      Error in `read_infosiga()`:
      ! No "sinistros" files were found inside the cached archive.
      i The local copy may be corrupted; try `read_infosiga(refresh = TRUE)`.

# reads report where the data came from and what was imported

    Code
      x <- read_infosiga("veiculos")
    Message
      i Reading "veiculos" from the local infosigasp cache (data dated 2026-06-12) 
      (2 source files).
      v Imported 30 rows and 12 columns of clean "veiculos".
    Code
      x <- read_infosiga("veiculos")
    Message
      i Reading canonical clean "veiculos" from the processed cache.
      v Imported 30 rows and 12 columns of clean "veiculos".
    Code
      x <- read_infosiga("veiculos", standardize = "cores")
    Message
      i Reading canonical clean "veiculos" from the processed cache.
      v Imported 30 rows and 12 columns of clean and standardised "veiculos".
    Code
      x <- read_infosiga("veiculos", processing = "raw")
    Message
      i Reading "veiculos" from the local infosigasp cache (data dated 2026-06-12) 
      (2 source files).
      v Imported 30 rows and 12 columns of raw "veiculos".
    Code
      x <- read_infosiga("veiculos", standardize = "cores", cache = FALSE)
    Message
      i Reading "veiculos" from the local infosigasp cache (data dated 2026-06-12) 
      (2 source files).
      v Imported 30 rows and 12 columns of clean and standardised "veiculos".

