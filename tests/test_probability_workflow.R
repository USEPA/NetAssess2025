## Check that the probability calculation still matches a saved full result.
## The script calculates ozone and PM2.5 probabilities for 10 tracts using
## 2020-2022 inputs and 1,000 simulations, then compares them by tract ID.
## Testing 10 tracts is faster than a nationwide run, but does not check every
## tract. Both pollutants must match exactly for the test to pass.
##
## In .Renviron, set EXCPROB_DATA_DIR to the folder containing
## excprob_2020_2022.Rdata and the six cached DSoutput_*_v2.Rdata files
## for ozone and PM2.5 in 2020, 2021, and 2022. Use the same inputs that
## produced the saved result. If the setting is blank, the test is skipped.
## The test does not download inputs or replace existing results. It writes
## temporary files and removes them afterward. Reading the cached inputs can
## still take time and substantial memory.
##
## Run from the repository root: Rscript tests/test_probability_workflow.R
## Look for "Both pollutants match exactly for 10/10 tracts" and
## "Reference probability test passed." A difference or missing file stops
## the test with an error.
local({
  repo <- normalizePath(".",winslash="/",mustWork=TRUE)
  reference.dir <- trimws(Sys.getenv("EXCPROB_DATA_DIR"))
  if (!nzchar(reference.dir)) {
    cat("Reference probability test skipped: EXCPROB_DATA_DIR is not set.\n")
    return(invisible(NULL))
  }
  reference.dir <- normalizePath(path.expand(reference.dir),winslash="/",mustWork=TRUE)
  reference.file <- file.path(reference.dir,"excprob_2020_2022.Rdata")
  input.files <- unlist(lapply(2020:2022,function(year) {
    file.path(reference.dir,paste0(c("DSoutput_ozone_","DSoutput_PM25_"),
      year,"_v2.Rdata"))
  }))
  missing.files <- c(reference.file,input.files)[!file.exists(c(reference.file,input.files))]
  if (length(missing.files)) {
    stop("Reference probability test is missing files: ",paste(missing.files,collapse=", "))
  }

  ## Work in a temporary copy so the test cannot replace saved results.
  scratch <- tempfile("netassess-probability-test-")
  dir.create(scratch)
  old.dir <- getwd()
  on.exit({ setwd(old.dir); unlink(scratch,recursive=TRUE) },add=TRUE)
  dir.create(file.path(scratch,"www","images"),recursive=TRUE)
  for (file in c("excprobs.R","updatedb.R","compare_excprobs.R")) {
    stopifnot(file.copy(file.path(repo,file),file.path(scratch,file)))
  }
  setwd(scratch)
  Sys.setenv(EXCPROB_WORK_DIR=reference.dir)
  Sys.unsetenv("EXCPROB_TEST_SIMULATIONS")

  ## Stop and show the output if either command fails.
  run <- function(args) {
    output <- suppressWarnings(system2(file.path(R.home("bin"),"Rscript"),
      c("--vanilla",vapply(args,shQuote,character(1))),stdout=TRUE,stderr=TRUE))
    status <- attr(output,"status")
    if (!is.null(status) && status != 0) {
      stop("Test command failed:\n",paste(output,collapse="\n"))
    }
    output
  }

  ## Compare 10 tracts at 1,000 simulations with the saved full result.
  run(c("excprobs.R","test","2022"))
  comparison <- run(c("compare_excprobs.R",
    "data/excprobs_test/excprob_test_2020_2022.Rdata",reference.file))
  cat(paste(comparison,collapse="\n"),"\n")
  if (!any(grepl("Both pollutants match exactly for 10/10 tracts.",
      comparison,fixed=TRUE))) {
    stop("The 2020-2022 test did not exactly match the reference.")
  }
  cat("Reference probability test passed.\n")
})
