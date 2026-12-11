get.aqs.data <- function(sql,dbname,userid,passwd) {
  if (missing(userid)) { userid <- Sys.getenv("AQS_USER") }
  if (missing(passwd)) { passwd <- Sys.getenv("AQS_PASSWORD") }
  if (dir.exists("C:/")) {
    if (missing(dbname)) { dbname <- "aqsprod" }
    package <- "ROracle"
  }
  if (dir.exists("/home/")) {
    if (missing(dbname)) { dbname <- "aqsprod.ncceastdb02" }
    package <- "ROracle"
  }
  configured.dbname <- trimws(Sys.getenv("AQS_DBNAME"))
  if (nzchar(configured.dbname)) { dbname <- configured.dbname }
  if (package == "ROracle") {
    require(ROracle)
    driver <- dbDriver("Oracle")
    con <- dbConnect(driver,username=userid,password=passwd,dbname=dbname)
    aqs.data <- dbGetQuery(con,sql)
    colnames(aqs.data) <- tolower(colnames(aqs.data))
    dbDisconnect(con)
    return(aqs.data)
  }
  if (package == "RODBC") {
    require(RODBC)
    con <- odbcConnect(dbname,uid=userid,pwd=passwd)
    aqs.data <- sqlQuery(con,sql,as.is=TRUE)
    colnames(aqs.data) <- tolower(colnames(aqs.data))
    odbcClose(con)
    return(aqs.data)
  }
}