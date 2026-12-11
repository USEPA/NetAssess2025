## Run from the repository root with Rscript --vanilla tests/test_refresh_settings.R.
local({
  repo <- normalizePath(".",mustWork=TRUE)
  scratch <- tempfile("netassess-refresh-settings-")
  dir.create(scratch)
  old.dir <- getwd()
  old.home <- Sys.getenv("HOME",unset=NA_character_)
  old.dbname <- Sys.getenv("AQS_DBNAME",unset=NA_character_)
  on.exit({
    setwd(old.dir)
    if (is.na(old.home)) Sys.unsetenv("HOME") else Sys.setenv(HOME=old.home)
    if (is.na(old.dbname)) Sys.unsetenv("AQS_DBNAME") else Sys.setenv(AQS_DBNAME=old.dbname)
    unlink(scratch,recursive=TRUE)
  },add=TRUE)

  home <- file.path(scratch,"home")
  dir.create(home)
  Sys.setenv(HOME=home)
  writeLines('AQS_DBNAME="home-db"',file.path(home,".Renviron"))
  writeLines('AQS_DBNAME="project-db"',file.path(scratch,".Renviron"))
  setwd(scratch)

  expressions <- parse(file.path(repo,"scripts","updatedb.R"))
  settings.expressions <- expressions[1:2]
  settings <- new.env(parent=globalenv())
  read.dbname <- function() {
    eval(settings.expressions,envir=settings)
    settings$aqs.dbname
  }

  stopifnot(identical(read.dbname(),"project-db"))
  writeLines('AQS_DBNAME=""',file.path(scratch,".Renviron"))
  stopifnot(identical(read.dbname(),""))
  unlink(file.path(scratch,".Renviron"))
  stopifnot(identical(read.dbname(),"home-db"))
  cat("Refresh settings tests passed.\n")
})
