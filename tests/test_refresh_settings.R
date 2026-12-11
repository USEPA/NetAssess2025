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

  helper <- new.env(parent=globalenv())
  helper$dir.exists <- function(path) identical(path,"/home/")
  helper$require <- function(...) TRUE
  helper$dbDriver <- function(...) NULL
  helper$dbConnect <- function(driver,username,password,dbname) {
    helper$connected.dbname <- dbname
    NULL
  }
  helper$dbGetQuery <- function(...) data.frame(result=1)
  helper$dbDisconnect <- function(...) NULL
  sys.source(file.path(repo,"scripts","get_aqs_data.R"),envir=helper)
  Sys.setenv(AQS_DBNAME="custom-db")
  helper$get.aqs.data("query",dbname="aqsprod",userid="test",passwd="test")
  stopifnot(identical(helper$connected.dbname,"custom-db"))
  Sys.setenv(AQS_DBNAME="")
  helper$get.aqs.data("query",dbname="aqsprod",userid="test",passwd="test")
  stopifnot(identical(helper$connected.dbname,"aqsprod"))
  helper$get.aqs.data("query",userid="test",passwd="test")
  stopifnot(identical(helper$connected.dbname,"aqsprod.ncceastdb02"))
  cat("Refresh settings tests passed.\n")
})
