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

  checkout <- file.path(scratch,"checkout")
  dir.create(checkout)
  dir.create(file.path(checkout,"scripts"))
  dir.create(file.path(checkout,"www"))
  stopifnot(file.copy(file.path(repo,"scripts","updatedb.R"),
    file.path(checkout,"scripts")))
  file.create(file.path(checkout,"scripts","excprobs.R"))
  writeLines('stop("REFRESH_PREFLIGHT_PASSED")',
    file.path(checkout,"scripts","get_aqs_data.R"))
  writeLines("database before refresh",file.path(checkout,"netassess.sqlite"))
  writeLines(c(paste0('NETASSESS_DIR="',checkout,'"'),
    'AQS_USER="test-user"', 'AQS_PASSWORD="test-password"'),
    file.path(checkout,".Renviron"))
  setwd(checkout)
  run.refresh <- function() {
    result <- suppressWarnings(system2(file.path(R.home("bin"),"Rscript"),
      c("--vanilla",shQuote(file.path(checkout,"scripts","updatedb.R"))),
      stdout=TRUE,stderr=TRUE))
    stopifnot(!is.null(attr(result,"status")),attr(result,"status") != 0,
      identical(readLines(file.path(checkout,"netassess.sqlite")),"database before refresh"))
    paste(result,collapse="\n")
  }
  stopifnot(grepl("Missing or unreadable probability file",run.refresh(),fixed=TRUE))
  dir.create(file.path(checkout,"data"))
  prob.file <- file.path(checkout,"data","excprob_2020_2022.Rdata")
  prob.out <- data.frame(CTFIPS=as.character(1:11),ozone_prob=0)
  save(prob.out,file=prob.file)
  stopifnot(grepl("Probability file must contain full results",run.refresh(),fixed=TRUE))
  prob.out <- data.frame(CTFIPS=as.character(1:10),ozone_prob=0,pm25_prob=0)
  save(prob.out,file=prob.file)
  stopifnot(grepl("Probability file must contain full results",run.refresh(),fixed=TRUE))
  prob.out <- data.frame(CTFIPS=as.character(1:11),ozone_prob="invalid",pm25_prob=0)
  save(prob.out,file=prob.file)
  stopifnot(grepl("Probability file must contain full results",run.refresh(),fixed=TRUE))
  for (column in c("ozone_prob","pm25_prob")) {
    for (value in c(NA_real_,NaN,Inf,-Inf,-0.01,1.01)) {
      prob.out <- data.frame(CTFIPS=as.character(1:11),ozone_prob=0,pm25_prob=0)
      prob.out[[column]][5] <- value
      save(prob.out,file=prob.file)
      stopifnot(grepl(paste0("Invalid probabilities in ",column),
        run.refresh(),fixed=TRUE))
    }
  }
  prob.out <- data.frame(CTFIPS=as.character(1:11),
    ozone_prob=rep(c(0,1),length.out=11),pm25_prob=rep(c(1,0),length.out=11))
  save(prob.out,file=prob.file)
  stopifnot(grepl("REFRESH_PREFLIGHT_PASSED",run.refresh(),fixed=TRUE))

  refresh.end <- tail(expressions,3)
  logger.index <- which(vapply(expressions,function(expr) {
    is.call(expr) && identical(expr[[1]],as.name("<-")) &&
      identical(expr[[2]],as.name("log.progress"))
  },logical(1)))
  end.env <- new.env(parent=globalenv())
  eval(expressions[[logger.index]],envir=end.env)
  end.env$db <- NULL
  end.env$createSites <- function() NULL
  end.env$dbDisconnect <- function(db) TRUE
  run.end <- function() capture.output(tryCatch({
    for (expr in refresh.end) eval(expr,envir=end.env)
  },error=function(e) cat("ERROR:",conditionMessage(e),"\n")))
  stopifnot(any(grepl("Database refresh completed successfully.",run.end(),fixed=TRUE)))
  end.env$createSites <- function() stop("site output failed")
  stopifnot(!any(grepl("Database refresh completed successfully.",run.end(),fixed=TRUE)))
  end.env$createSites <- function() NULL
  end.env$dbDisconnect <- function(db) stop("disconnect failed")
  stopifnot(!any(grepl("Database refresh completed successfully.",run.end(),fixed=TRUE)))
  cat("Refresh settings tests passed.\n")
})
