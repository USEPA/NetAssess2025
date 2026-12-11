## Compare a 10-tract calculation with a saved full result.
## Run from the repository root: Rscript tests/test_probability_workflow.R
## Set EXCPROB_REFERENCE_DIR to a directory containing:
##   excprob_2020_2022.Rdata
##   DSoutput_ozone_<year>.Rdata and DSoutput_PM25_<year>.Rdata for 2020-2022
local({
  repo <- normalizePath(".",winslash="/",mustWork=TRUE)
  scratch <- tempfile("netassess-probability-setup-")
  dir.create(scratch)
  old.dir <- getwd()
  old.work.dir <- Sys.getenv("NETASSESS_DIR",unset=NA_character_)
  old.options <- options(c("stringsAsFactors","timeout"))
  on.exit({
    setwd(old.dir)
    if (is.na(old.work.dir)) Sys.unsetenv("NETASSESS_DIR")
    else Sys.setenv(NETASSESS_DIR=old.work.dir)
    options(old.options)
    unlink(scratch,recursive=TRUE)
  },add=TRUE)
  Sys.setenv(NETASSESS_DIR=scratch)
  setup <- new.env(parent=globalenv())
  setup$commandArgs <- function(trailingOnly) c("test","2022")
  expressions <- parse(file.path(repo,"scripts","excprobs.R"))
  eval(expressions[1:8],envir=setup)
  stopifnot(dir.exists(file.path(scratch,"data")))
  eval(expressions[1:8],envir=setup)
  blocked <- file.path(scratch,"blocked")
  dir.create(blocked)
  file.create(file.path(blocked,"data"))
  Sys.setenv(NETASSESS_DIR=blocked)
  failure <- suppressWarnings(tryCatch({
    eval(expressions[1:8],envir=setup)
    NULL
  },error=function(e) conditionMessage(e)))
  stopifnot(!is.null(failure),
    grepl("Unable to access or create the data directory",failure,fixed=TRUE))
  cat("Probability data directory setup passed.\n")
})

local({
  repo <- normalizePath(".",winslash="/",mustWork=TRUE)
  reference.dir <- trimws(Sys.getenv("EXCPROB_REFERENCE_DIR"))
  if (!nzchar(reference.dir)) {
    cat("Reference probability test skipped: EXCPROB_REFERENCE_DIR is not set.\n")
    return(invisible(NULL))
  }
  reference.dir <- normalizePath(path.expand(reference.dir),winslash="/",mustWork=TRUE)
  reference.file <- file.path(reference.dir,"excprob_2020_2022.Rdata")
  input.files <- unlist(lapply(2020:2022,function(year) {
    file.path(reference.dir,paste0(c("DSoutput_ozone_","DSoutput_PM25_"),
      year,".Rdata"))
  }))
  required.files <- c(reference.file,input.files)
  missing.files <- required.files[!file.exists(required.files)]
  if (length(missing.files)) {
    stop("Reference probability test is missing files: ",
      paste(missing.files,collapse=", "))
  }

  scratch <- tempfile("netassess-probability-test-")
  dir.create(scratch)
  dir.create(file.path(scratch,"data"))
  on.exit(unlink(scratch,recursive=TRUE),add=TRUE)
  if (!all(file.copy(input.files,file.path(scratch,"data")))) {
    stop("Unable to copy the cached Downscaler inputs to the temporary directory.")
  }

  old.work.dir <- Sys.getenv("NETASSESS_DIR",unset=NA_character_)
  on.exit({
    if (is.na(old.work.dir)) Sys.unsetenv("NETASSESS_DIR")
    else Sys.setenv(NETASSESS_DIR=old.work.dir)
  },add=TRUE)
  Sys.setenv(NETASSESS_DIR=scratch)

  run <- function(args) {
    output <- suppressWarnings(system2(file.path(R.home("bin"),"Rscript"),
      c("--vanilla",vapply(args,shQuote,character(1))),stdout=TRUE,stderr=TRUE))
    status <- attr(output,"status")
    if (!is.null(status) && status != 0) {
      stop("Test command failed:\n",paste(output,collapse="\n"))
    }
    output
  }

  run(c(file.path(repo,"scripts","excprobs.R"),"test","2022"))
  test.file <- file.path(scratch,"excprobs_test","excprob_2020_2022.Rdata")
  comparison <- run(c(file.path(repo,"tests","test_compare_excprobs.R"),
    test.file,reference.file))
  cat(paste(comparison,collapse="\n"),"\n")
  if (!any(grepl("Both pollutants match exactly for 10/10 tracts.",
      comparison,fixed=TRUE))) {
    stop("The 2020-2022 test did not exactly match the reference.")
  }
  cat("Reference probability test passed.\n")
})
