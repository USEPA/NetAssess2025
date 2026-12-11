## Run from the repository root with Rscript --vanilla tests/test_refresh_geography.R.
## Add a path to a saved netassess.sqlite to compare all of its county assignments.
## The database is read only; this test does not run the refresh or contact AQS.
local({
  library(sf)
  source.expressions <- parse("scripts/updatedb.R")
  for (name in c("read.area.geometry","assign.county.areas")) {
    definition <- Filter(function(x) is.call(x) && identical(x[[1]],as.name("<-")) &&
      identical(x[[2]],as.name(name)),source.expressions)
    if (length(definition) != 1L) stop("Could not find geography function: ",name)
    eval(definition[[1]])
  }

  ## Check separate pieces, holes, and an island inside a hole.
  square <- function(x1,y1,x2,y2) {
    matrix(c(x1,y1,x2,y1,x2,y2,x1,y2,x1,y1),ncol=2,byrow=TRUE,
      dimnames=list(NULL,c("lng","lat")))
  }
  geometry <- function(...) paste(capture.output(dput(list(...))),collapse="\n")
  counties <- data.frame(code=c("shell","hole","island","separate"),
    name=c("Shell","Hole","Island","Separate"),
    geometry=c(geometry(square(1,1,2,2)),geometry(square(4,4,5,5)),
      geometry(square(3.3,3.3,3.5,3.5)),geometry(square(21,21,22,22))))
  cbsas <- data.frame(code="area",name="Area",geometry=geometry(
    square(0,0,10,10),square(3,3,7,7),square(3.2,3.2,3.8,3.8),
    square(20,20,30,30)))
  csas <- data.frame(code="combined",name="Combined",
    geometry=geometry(square(0,0,10,10)))
  result <- assign.county.areas(counties,cbsas,csas)
  stopifnot(identical(names(result),c("code","name","cbsa","csa","geometry")),
    identical(result$cbsa,c("Area","","Area","Area")),
    identical(result$csa,c("Combined","Combined","Combined","")))

  ## Overlapping areas must stop the refresh instead of choosing one silently.
  overlapping <- rbind(cbsas,transform(cbsas,code="other",name="Other"))
  failure <- tryCatch({ assign.county.areas(counties,overlapping,csas); NULL },
    error=function(e) conditionMessage(e))
  stopifnot(!is.null(failure),grepl("Multiple CBSA matches",failure,fixed=TRUE))
  invalid <- cbsas
  invalid$geometry <- geometry(matrix(c(0,0,2,2,0,2,2,0,0,0),ncol=2,byrow=TRUE,
    dimnames=list(NULL,c("lng","lat"))))
  failure <- tryCatch({ read.area.geometry(invalid); NULL },
    error=function(e) conditionMessage(e))
  stopifnot(!is.null(failure),grepl("Invalid area geometry",failure,fixed=TRUE))
  cat("Geography shape, ambiguity, and invalid geometry checks passed.\n")

  args <- commandArgs(trailingOnly=TRUE)
  if (length(args) > 1L) stop("Provide at most one reference database path.")
  if (!length(args)) {
    cat("Reference comparison skipped: no database path provided.\n")
    return(invisible(NULL))
  }
  path <- normalizePath(path.expand(args[1]),mustWork=TRUE)
  db <- DBI::dbConnect(RSQLite::SQLite(),path,flags=RSQLite::SQLITE_RO)
  on.exit(DBI::dbDisconnect(db),add=TRUE)
  reference <- DBI::dbReadTable(db,"counties")
  cbsas <- DBI::dbReadTable(db,"cbsas")
  csas <- DBI::dbReadTable(db,"csas")
  if (!nrow(reference)) stop("No counties in reference database.")
  if (anyDuplicated(reference$code)) stop("Duplicate county codes in reference database.")
  actual <- assign.county.areas(reference,cbsas,csas)
  for (area in c("cbsa","csa")) {
    expected <- reference[[area]]
    if (anyNA(expected)) stop("Missing ",area," assignment in reference database.")
    changed <- which(actual[[area]] != expected)
    if (length(changed)) {
      stop(length(changed)," ",area," assignments differ from the reference; county codes: ",
        paste(actual$code[changed],collapse=", "))
    }
  }
  cat("CBSA and CSA assignments match for all",nrow(reference),"reference counties.\n")
})
