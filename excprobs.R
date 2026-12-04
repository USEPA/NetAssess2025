##############################################################################
## Calculate ozone and PM2.5 exceedance probabilities using Downscaler outputs
## Run from the repository root:
##   Rscript excprobs.R test 2022
##   Rscript excprobs.R bootstrap 2022
##   Rscript excprobs.R maps 2022
## The test uses up to 10 tracts and 1000 simulations by default.
## Set EXCPROB_TEST_SIMULATIONS to change the test simulation count.
## Maps need RMAP_HELPER_PATH; EXCPROB_MAP_OUTPUT_DIR keeps test maps separate.
## For a long run in csh/tcsh with noclobber:
##   nohup Rscript excprobs.R test 2022 >&! excprobs_test.log &
##############################################################################
args <- commandArgs(trailingOnly=TRUE)
if (length(args) < 1 || length(args) > 2 ||
    !(args[1] %in% c("bootstrap","test","maps"))) {
  stop("Usage: Rscript excprobs.R bootstrap|test|maps [end-year]")
}
stage <- args[1]
project.dir <- normalizePath(".",winslash="/",mustWork=TRUE)
if (!file.exists(file.path(project.dir,"updatedb.R")) ||
    !dir.exists(file.path(project.dir,"www","images"))) {
  stop("Run this script from the NetAssess2025 repository root.")
}
options(stringsAsFactors=FALSE)

download.input <- function(url,path) {
  old.timeout <- getOption("timeout")
  on.exit(options(timeout=old.timeout),add=TRUE)
  options(timeout=max(7200,old.timeout))
  cat("Downloading",url,"\n"); flush.console()
  status <- download.file(url,destfile=path,mode="wb",quiet=TRUE)
  if (is.na(status) || status != 0 || !file.exists(path) ||
      is.na(file.info(path)$size) || file.info(path)$size == 0) {
    stop("Download failed or produced an empty file: ",url)
  }
}

## Get year of most recent Downscaler run from EPA website
get.latest.year <- function() {
  page.file <- tempfile()
  on.exit(unlink(page.file),add=TRUE)
  download.file("https://www.epa.gov/hesc/rsig-related-downloadable-data-files",
    destfile=page.file,quiet=TRUE)
  page <- paste(readLines(page.file,warn=FALSE),collapse=" ")
  page <- gsub("<[^>]*>"," ",page)
  page <- gsub("&nbsp;|&#160;"," ",page)
  candidates <- regmatches(page,gregexpr(
    "20[0-9]{2}[[:space:][:punct:]]{0,30}\\(CONUS\\)",page,perl=TRUE))[[1]]
  years <- as.integer(substr(candidates,1,4))
  years <- years[!is.na(years)]
  if (!length(years)) stop("Unable to determine the latest Downscaler year; pass an end year.")
  max(years)
}
end.year <- if (length(args) == 2) args[2] else Sys.getenv("EXCPROB_END_YEAR")
if (nzchar(trimws(end.year))) {
  if (!grepl("^20[0-9]{2}$",trimws(end.year)) || as.integer(end.year) < 2002) {
    stop("The end year must be a four-digit year of 2002 or later.")
  }
  curr.year <- as.integer(end.year)
} else {
  curr.year <- get.latest.year()
}

## Download and process daily ozone and PM2.5 outputs from RSIG website
get.ds.output <- function(year) {
  old.dir <- getwd()
  on.exit(setwd(old.dir),add=TRUE)
  setwd(work.dir)
  base.url <- "https://ofmpub.epa.gov/rsig/rsigserver?data/FAQSD/outputs/"
  if (!file.exists(paste("DSoutput_ozone_",year,"_v2.Rdata",sep=""))) {
  download.input(paste(base.url,year,"_ozone_daily_8hour_maximum.txt.gz",sep=""),
    path=paste("DSoutput_ozone_",year,".txt.gz",sep=""))
  ozone <- read.csv(gzfile(paste("DSoutput_ozone_",year,".txt.gz",sep="")),
    colClasses=c(rep("character",2),rep("numeric",4)))
  colnames(ozone) <- c("date","fips","lon","lat","pred","stderr")
  dates <- gsub("/","-",unique(ozone$date)); tracts <- unique(ozone$fips);
  ozone.pred <- matrix(ozone$pred,nrow=length(tracts),ncol=length(dates),dimnames=list(tracts,dates))
  ozone.stderr <- matrix(ozone$stderr,nrow=length(tracts),ncol=length(dates),dimnames=list(tracts,dates))
  ozone.pred <- ozone.pred[order(rownames(ozone.pred)),]
  ozone.stderr <- ozone.stderr[order(rownames(ozone.stderr)),]
  colnames(ozone.pred) <- colnames(ozone.stderr) <- as.character(seq(as.Date(paste(year,"01-01",sep="-")),
    as.Date(paste(year,"12-31",sep="-")),1))
  save(list=c("ozone.pred","ozone.stderr"),file=paste("DSoutput_ozone_",year,"_v2.Rdata",sep=""))
  unlink(paste("DSoutput_ozone_",year,".txt.gz",sep=""))
  }
  if (!file.exists(paste("DSoutput_PM25_",year,"_v2.Rdata",sep=""))) {
  download.input(paste(base.url,year,"_pm25_daily_average.txt.gz",sep=""),
    path=paste("DSoutput_PM25_",year,".txt.gz",sep=""))
  pm25 <- read.csv(gzfile(paste("DSoutput_PM25_",year,".txt.gz",sep="")),
    colClasses=c(rep("character",2),rep("numeric",4)))
  colnames(pm25) <- c("date","fips","lon","lat","pred","stderr")
  dates <- gsub("/","-",unique(pm25$date)); tracts <- unique(pm25$fips);
  pm25.pred <- matrix(pm25$pred,nrow=length(tracts),ncol=length(dates),dimnames=list(tracts,dates))
  pm25.stderr <- matrix(pm25$stderr,nrow=length(tracts),ncol=length(dates),dimnames=list(tracts,dates))
  pm25.pred <- pm25.pred[order(rownames(pm25.pred)),]
  pm25.stderr <- pm25.stderr[order(rownames(pm25.stderr)),]
  colnames(pm25.pred) <- colnames(pm25.stderr) <- as.character(seq(as.Date(paste(year,"01-01",sep="-")),
    as.Date(paste(year,"12-31",sep="-")),1))
  save(list=c("pm25.pred","pm25.stderr"),file=paste("DSoutput_PM25_",year,"_v2.Rdata",sep=""))
  unlink(paste("DSoutput_PM25_",year,".txt.gz",sep=""))
  }
}

if (stage %in% c("bootstrap","test")) {
test.mode <- stage == "test"
n.simulations <- 1000L
if (test.mode && nzchar(trimws(Sys.getenv("EXCPROB_TEST_SIMULATIONS")))) {
  simulation.value <- trimws(Sys.getenv("EXCPROB_TEST_SIMULATIONS"))
  if (!grepl("^[0-9]+$",simulation.value)) {
    stop("EXCPROB_TEST_SIMULATIONS must be a positive integer.")
  }
  simulation.count <- as.double(simulation.value)
  if (!is.finite(simulation.count) || simulation.count < 1 ||
      simulation.count > .Machine$integer.max) {
    stop("EXCPROB_TEST_SIMULATIONS must be a positive integer no greater than ",
      .Machine$integer.max,".")
  }
  n.simulations <- as.integer(simulation.count)
}
work.dir <- trimws(Sys.getenv("EXCPROB_WORK_DIR"))
if (!nzchar(work.dir)) work.dir <- file.path(project.dir,"data","excprobs_work")
work.dir <- path.expand(work.dir)
if (!dir.exists(work.dir) && !dir.create(work.dir,recursive=TRUE,showWarnings=FALSE)) {
  stop("Unable to create the Downscaler work directory: ",work.dir)
}
work.dir <- normalizePath(work.dir,winslash="/",mustWork=TRUE)
output.dir <- file.path(project.dir,"data")
if (test.mode) output.dir <- file.path(output.dir,"excprobs_test")
if (!dir.exists(output.dir) && !dir.create(output.dir,recursive=TRUE,showWarnings=FALSE)) {
  stop("Unable to create the probability output directory: ",output.dir)
}
output.name <- paste0(if (test.mode) "excprob_test_" else "excprob_",
  curr.year-2,"_",curr.year,
  if (test.mode && n.simulations != 1000L) paste0("_",n.simulations,"sim") else "",
  ".Rdata")
output.file <- file.path(output.dir,output.name)
checkpoint.file <- sub("\\.Rdata$","_checkpoint.Rdata",output.file)

## Use bootstrapping to estimate ozone and PM2.5 exceedance probabilities
## Note: this part of the script takes several hours to run
for (y in (curr.year-2):(curr.year)) {
  get.ds.output(y)
  cat("Loading Downscaler inputs for",y,"\n"); flush.console()
  load(file.path(work.dir,paste("DSoutput_ozone_",y,"_v2.Rdata",sep="")))
  load(file.path(work.dir,paste("DSoutput_PM25_",y,"_v2.Rdata",sep="")))
  if (y == curr.year-2) {
    tract.ids <- rownames(ozone.pred)
    if (test.mode) tract.ids <- head(tract.ids,10L)
    if (!length(tract.ids)) stop("No tracts were found in Downscaler data.")
  }
  for (input.name in c("ozone.pred","ozone.stderr","pm25.pred","pm25.stderr")) {
    input <- get(input.name)
    if (!is.matrix(input) || !identical(rownames(input),rownames(ozone.pred)) ||
        !all(tract.ids %in% rownames(input))) {
      stop("Tract IDs do not match across years and pollutants: ",input.name," ",y)
    }
    if (!test.mode && !identical(tract.ids,rownames(input))) {
      stop("Tract IDs do not match across years: ",y)
    }
  }
  if (test.mode) {
    ozone.pred <- ozone.pred[tract.ids,,drop=FALSE]
    ozone.stderr <- ozone.stderr[tract.ids,,drop=FALSE]
    pm25.pred <- pm25.pred[tract.ids,,drop=FALSE]
    pm25.stderr <- pm25.stderr[tract.ids,,drop=FALSE]
  }
  assign(paste("ozone.pred",y,sep="."),ozone.pred)
  assign(paste("ozone.stderr",y,sep="."),ozone.stderr)
  assign(paste("pm25.pred",y,sep="."),pm25.pred)
  assign(paste("pm25.stderr",y,sep="."),pm25.stderr)
  rm(ozone.pred,pm25.pred,ozone.stderr,pm25.stderr,input)
  cat(y,"\n"); gc(); 
}
ctfips <- eval(parse(text=paste("rownames(ozone.pred.",curr.year,")",sep="")))
prob.out <- data.frame(CTFIPS=ctfips,ozone_prob=NA,pm25_prob=NA)
set.seed(8675309)
for (i in 1:nrow(prob.out)) {
  assign(paste("ozone.boot",(curr.year-2),sep="."),
    mapply(function(pred,stderr) pmax(rnorm(n.simulations,pred,stderr),0),
    pred=eval(parse(text=paste("ozone.pred.",(curr.year-2),"[i,]",sep=""))),
    stderr=eval(parse(text=paste("ozone.stderr.",(curr.year-2),"[i,]",sep="")))))
  assign(paste("ozone.boot",(curr.year-1),sep="."),
    mapply(function(pred,stderr) pmax(rnorm(n.simulations,pred,stderr),0),
    pred=eval(parse(text=paste("ozone.pred.",(curr.year-1),"[i,]",sep=""))),
    stderr=eval(parse(text=paste("ozone.stderr.",(curr.year-1),"[i,]",sep="")))))
  assign(paste("ozone.boot",curr.year,sep="."),
    mapply(function(pred,stderr) pmax(rnorm(n.simulations,pred,stderr),0),
    pred=eval(parse(text=paste("ozone.pred.",curr.year,"[i,]",sep=""))),
    stderr=eval(parse(text=paste("ozone.stderr.",curr.year,"[i,]",sep="")))))
  if (n.simulations == 1L) {
    for (y in (curr.year-2):curr.year) {
      name <- paste("ozone.boot",y,sep=".")
      assign(name,matrix(get(name),nrow=1))
    }
  }
  assign(paste("ozone.max4",(curr.year-2),sep="."),
    apply(eval(parse(text=paste("ozone.boot",(curr.year-2),sep="."))),1,
    function(x) x[order(x,decreasing=TRUE)][4]))
  assign(paste("ozone.max4",(curr.year-1),sep="."),
    apply(eval(parse(text=paste("ozone.boot",(curr.year-1),sep="."))),1,
    function(x) x[order(x,decreasing=TRUE)][4]))
  assign(paste("ozone.max4",curr.year,sep="."),
    apply(eval(parse(text=paste("ozone.boot",curr.year,sep="."))),1,
    function(x) x[order(x,decreasing=TRUE)][4]))
  ozone.dv <- (eval(parse(text=paste("ozone.max4",(curr.year-2),sep="."))) + 
    eval(parse(text=paste("ozone.max4",(curr.year-1),sep="."))) + 
    eval(parse(text=paste("ozone.max4",curr.year,sep="."))))/3
  prob.out$ozone_prob[i] <- sum(ozone.dv >= 71)/n.simulations
  assign(paste("pm25.boot",(curr.year-2),sep="."),
    mapply(function(pred,stderr) pmax(rnorm(n.simulations,pred,stderr),0),
    pred=eval(parse(text=paste("pm25.pred.",(curr.year-2),"[i,]",sep=""))),
    stderr=eval(parse(text=paste("pm25.stderr.",(curr.year-2),"[i,]",sep="")))))
  assign(paste("pm25.boot",(curr.year-1),sep="."),
    mapply(function(pred,stderr) pmax(rnorm(n.simulations,pred,stderr),0),
    pred=eval(parse(text=paste("pm25.pred.",(curr.year-1),"[i,]",sep=""))),
    stderr=eval(parse(text=paste("pm25.stderr.",(curr.year-1),"[i,]",sep="")))))
  assign(paste("pm25.boot",curr.year,sep="."),
    mapply(function(pred,stderr) pmax(rnorm(n.simulations,pred,stderr),0),
    pred=eval(parse(text=paste("pm25.pred.",curr.year,"[i,]",sep=""))),
    stderr=eval(parse(text=paste("pm25.stderr.",curr.year,"[i,]",sep="")))))
  if (n.simulations == 1L) {
    for (y in (curr.year-2):curr.year) {
      name <- paste("pm25.boot",y,sep=".")
      assign(name,matrix(get(name),nrow=1))
    }
  }
  ly <- as.numeric(c((curr.year-2):curr.year) %% 4 == 0)
  q <- data.frame(b=rep(c(1,91,182,274),times=3)+rep(ly,each=4),
    e=rep(c(90,181,273,365),times=3)+rep(ly,each=4)); q$b[c(1,5,9)] <- 1;
  assign(paste("pm25.mean",(curr.year-2),sep="."),
    apply(eval(parse(text=paste("pm25.boot",(curr.year-2),sep="."))),1,
    function(x) (mean(x[q$b[1]:q$e[1]]) + mean(x[q$b[2]:q$e[2]]) + 
      mean(x[q$b[3]:q$e[3]]) + mean(x[q$b[4]:q$e[4]]))/4))
  assign(paste("pm25.mean",(curr.year-1),sep="."),
    apply(eval(parse(text=paste("pm25.boot",(curr.year-1),sep="."))),1,
    function(x) (mean(x[q$b[5]:q$e[5]]) + mean(x[q$b[6]:q$e[6]]) + 
      mean(x[q$b[7]:q$e[7]]) + mean(x[q$b[8]:q$e[8]]))/4))
  assign(paste("pm25.mean",curr.year,sep="."),
    apply(eval(parse(text=paste("pm25.boot",curr.year,sep="."))),1,
    function(x) (mean(x[q$b[9]:q$e[9]]) + mean(x[q$b[10]:q$e[10]]) + 
      mean(x[q$b[11]:q$e[11]]) + mean(x[q$b[12]:q$e[12]]))/4))
  pm25.annual <- (eval(parse(text=paste("pm25.mean",(curr.year-2),sep="."))) + 
    eval(parse(text=paste("pm25.mean",(curr.year-1),sep="."))) + 
    eval(parse(text=paste("pm25.mean",curr.year,sep="."))))/3
  assign(paste("pm25.p98",(curr.year-2),sep="."),
    apply(eval(parse(text=paste("pm25.boot",(curr.year-2),sep="."))),1,
    function(x) x[order(x,decreasing=TRUE)][8]))
  assign(paste("pm25.p98",(curr.year-1),sep="."),
    apply(eval(parse(text=paste("pm25.boot",(curr.year-1),sep="."))),1,
    function(x) x[order(x,decreasing=TRUE)][8]))
  assign(paste("pm25.p98",curr.year,sep="."),
    apply(eval(parse(text=paste("pm25.boot",curr.year,sep="."))),1,
    function(x) x[order(x,decreasing=TRUE)][8]))
  pm25.daily <- (eval(parse(text=paste("pm25.p98",(curr.year-2),sep="."))) + 
    eval(parse(text=paste("pm25.p98",(curr.year-1),sep="."))) + 
    eval(parse(text=paste("pm25.p98",curr.year,sep="."))))/3
  prob.out$pm25_prob[i] <- sum(pm25.annual >= 9.05 | pm25.daily >= 35.5)/n.simulations
  if (i %% 1000 == 0) {
    save(prob.out,file=checkpoint.file)
    cat(i,as.character(round(Sys.time())),"\n") 
  }
}
save(prob.out,file=output.file)
if (file.exists(checkpoint.file)) unlink(checkpoint.file)
cat("Saved probability data to",output.file,"\n")
}

## Draw maps using Ben's helper and the saved probability file.
if (stage == "maps") {
library(sf)
library(fields)
helper.path <- trimws(Sys.getenv("RMAP_HELPER_PATH"))
if (!nzchar(helper.path)) stop("Set RMAP_HELPER_PATH to Ben's rmapfuns.r file.")
helper.path <- path.expand(helper.path)
if (!file.exists(helper.path) || dir.exists(helper.path) || file.access(helper.path,4) != 0) {
  stop("RMAP_HELPER_PATH must point to a readable rmapfuns.r file.")
}
source(helper.path)
if (!exists("assign.colors",mode="function") || !exists("add.layer",mode="function")) {
  stop("The map helper must provide assign.colors() and add.layer().")
}
prob.dir <- trimws(Sys.getenv("EXCPROB_DATA_DIR"))
if (!nzchar(prob.dir)) prob.dir <- file.path(project.dir,"data")
prob.file <- file.path(path.expand(prob.dir),paste0("excprob_",curr.year-2,"_",curr.year,".Rdata"))
if (!file.exists(prob.file) || dir.exists(prob.file) || file.access(prob.file,4) != 0) {
  stop("Missing or unreadable probability file: ",prob.file)
}
output.dir <- trimws(Sys.getenv("EXCPROB_MAP_OUTPUT_DIR"))
if (!nzchar(output.dir)) output.dir <- file.path(project.dir,"www","images")
output.dir <- path.expand(output.dir)
if (!dir.exists(output.dir) && !dir.create(output.dir,recursive=TRUE,showWarnings=FALSE)) {
  stop("Unable to create the map output directory: ",output.dir)
}

## Reuse the downloaded Census boundaries when they are already available.
shape.name <- "cb_2021_us_tract_500k"
shape.dir <- file.path(project.dir,"data",shape.name)
shape.zip <- file.path(project.dir,"data",paste0(shape.name,".zip"))
shape.files <- file.path(shape.dir,paste0(shape.name,c(".shp",".shx",".dbf")))
if (!all(file.exists(shape.files))) {
  if (!dir.exists(shape.dir) && !dir.create(shape.dir,recursive=TRUE,showWarnings=FALSE)) {
    stop("Unable to create the Census boundary directory: ",shape.dir)
  }
  if (!file.exists(shape.zip)) {
    download.input(paste0("https://www2.census.gov/geo/tiger/GENZ2021/shp/",
      shape.name,".zip"),shape.zip)
  }
  unzip(shape.zip,exdir=shape.dir)
  if (!all(file.exists(shape.files))) stop("Unable to extract Census boundaries from: ",shape.zip)
}
temp <- st_read(dsn=shape.dir,layer=shape.name)
coord <- subset(as.data.frame(st_coordinates(temp)),L1 == 1)
tract.shape <- data.frame(fips=temp$GEOID[coord$L3],id=coord$L2,lon=coord$X,lat=coord$Y)
tract.shape <- tract.shape[order(tract.shape$fips,tract.shape$id),]
coord <- sf_project(pts=tract.shape[,c("lon","lat")],from=st_crs(4269),
  to="+proj=merc +a=6378137 +b=6378137 +lat_ts=0.0 +lon_0=0.0 +x_0=0.0 +y_0=0")
tract.shape$X <- coord[,1]; tract.shape$Y <- coord[,2];
save(tract.shape,file=file.path(project.dir,"data","census_tract_shape_2020.Rdata"))

## Generate ozone and PM2.5 exceedance probability maps for the network assessment app overlays
load(prob.file)
conus.tracts <- subset(tract.shape,fips %in% prob.out$CTFIPS)
tracts <- split(conus.tracts,conus.tracts$fips)
ozone.col <- assign.colors(prob.out$ozone_prob,range=c(0,1),palette=tim.colors(16)[4:13])
pm25.col <- assign.colors(prob.out$pm25_prob,range=c(0,1),palette=tim.colors(16)[4:13])
ctfips <- names(tracts)

## Ozone exceedance probability map
png(file=file.path(output.dir,"ozone_prob.png"),width=10000,height=5000,bg="transparent")
par(mar=c(0,0,0,0))
plot(x=NULL,y=NULL,type='n',axes=FALSE,xaxs='i',xlab="",xlim=range(conus.tracts$X),
  yaxs='i',ylab="",ylim=range(conus.tracts$Y),main="")
for (i in 1:length(tracts)) {
  k <- match(ctfips[i],prob.out$CTFIPS)
  add.layer(type="polygon",x=tracts[[i]]$X,y=tracts[[i]]$Y,
    id=tracts[[i]]$id,rescale=FALSE,border=NA,col=ozone.col[k])
}
dev.off()

## PM2.5 exceedance probability map
png(file=file.path(output.dir,"pm25_prob.png"),width=10000,height=5000,bg="transparent")
par(mar=c(0,0,0,0))
plot(x=NULL,y=NULL,type='n',axes=FALSE,xaxs='i',xlab="",xlim=range(conus.tracts$X),
  yaxs='i',ylab="",ylim=range(conus.tracts$Y),main="")
for (i in 1:length(tracts)) {
  k <- match(ctfips[i],prob.out$CTFIPS)
  add.layer(type="polygon",x=tracts[[i]]$X,y=tracts[[i]]$Y,
    id=tracts[[i]]$id,border=NA,col=pm25.col[k],rescale=FALSE)
}
dev.off()

## Create the probability bar for the app legend
png(file=file.path(output.dir,"probLegend.png"),width=350,height=70)
par(mar=c(2.5,1.5,0.5,1.5),cex.axis=1.5,cex.lab=1.5)
image(x=c(1:10)-0.5,y=1,z=matrix(c(1:10),10,1),xlim=c(0,10),ylim=c(0,1),zlim=c(0,10),
  axes=FALSE,col=tim.colors(16)[4:13])
axis(side=1,at=seq(0,10,2),labels=paste(seq(0,100,20),"%",sep=""))
box(); dev.off();
cat("Saved probability maps to",output.dir,"\n")
}
