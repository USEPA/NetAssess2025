## Run from the repository root with Rscript --vanilla tests/test_refresh_settings.R.
local({
  repo <- normalizePath(".",mustWork=TRUE)
  scratch <- tempfile("netassess-refresh-settings-")
  dir.create(scratch)
  old.dir <- getwd()
  on.exit({ setwd(old.dir); unlink(scratch,recursive=TRUE) },add=TRUE)
  dir.create(file.path(scratch,"home"))
  dir.create(file.path(scratch,"www","data"),recursive=TRUE)
  dir.create(file.path(scratch,"inputs"))
  stopifnot(file.copy(file.path(repo,"updatedb.R"),file.path(scratch,"updatedb.R")))
  helper <- file.path(scratch,"helper.R")
  writeLines('get.aqs.data <- function(sql,dbname) if (missing(dbname)) "helper default" else dbname',helper)
  probability.file <- file.path(scratch,"inputs","excprob_2020_2022.Rdata")
  file.create(probability.file)
  Sys.setenv(HOME=file.path(scratch,"home"))
  writeLines(c(
    paste0('NETASSESS_WORKDIR="',scratch,'"'),
    paste0('AQS_HELPER_PATH="',helper,'"'),
    'AQS_userid="test-user"', 'AQS_passwd="test-password"',
    'AQS_DB_NAME="home-db"',
    paste0('EXCPROB_DATA_DIR="',file.path(scratch,"inputs"),'"')
  ),file.path(scratch,"home",".Renviron"))
  writeLines('AQS_DB_NAME="project-db"',file.path(scratch,".Renviron"))
  setwd(scratch)

  ## Evaluate only the preflight, before libraries, database writes, or downloads.
  expressions <- parse("updatedb.R")
  preflight <- expressions[1:22]
  eval(preflight,envir=.GlobalEnv)
  stopifnot(identical(aqs.db.name,"project-db"),
    identical(excprob.path,probability.file),
    identical(get.refresh.data("query"),"project-db"),
    identical(get.refresh.data("query",dbname="aqsprod"),"project-db"),
    identical(get.refresh.data("query",dbname="aqsprod.world"),"project-db"))

  writeLines('AQS_DB_NAME=""',file.path(scratch,".Renviron"))
  eval(preflight,envir=.GlobalEnv)
  stopifnot(identical(aqs.db.name,""),
    identical(get.refresh.data("query"),"helper default"),
    identical(get.refresh.data("query",dbname="aqsprod"),"aqsprod"),
    identical(get.refresh.data("query",dbname="aqsprod.world"),"aqsprod.world"))

  home.file <- file.path(scratch,"home",".Renviron")
  writeLines(readLines(home.file)[!grepl("^AQS_DB_NAME=",readLines(home.file))],home.file)
  writeLines(character(),file.path(scratch,".Renviron"))
  Sys.unsetenv("AQS_DB_NAME")
  eval(preflight,envir=.GlobalEnv)
  stopifnot(identical(get.refresh.data("query"),"helper default"),
    identical(get.refresh.data("query",dbname="aqsprod"),"aqsprod"),
    identical(get.refresh.data("query",dbname="aqsprod.world"),"aqsprod.world"))

  unlink(probability.file)
  failure <- tryCatch({
    eval(preflight,envir=.GlobalEnv)
    NULL
  },error=function(e) conditionMessage(e))
  stopifnot(!is.null(failure),
    grepl("Missing or unreadable exceedance probability file",failure,fixed=TRUE))
  cat("Refresh settings tests passed.\n")
})
