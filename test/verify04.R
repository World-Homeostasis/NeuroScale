# Rscript verify04.R <sample directory>
args <- commandArgs(trailingOnly=TRUE)
if(length(args)) setwd(args[1])
readNS <- function(file) read.csv(file, fileEncoding="UTF-8-BOM", check.names=FALSE,
    colClasses="character", na.strings="", stringsAsFactors=FALSE)
ordered <- function(x) x[order(x$assessed_at), , drop=FALSE]
a <- ordered(readNS("sorting-wide.csv"))
b <- ordered(readNS("bench-wide.csv"))
items <- readNS("items.csv")
dict <- readNS("data_dictionary.csv")
stopifnot(nrow(a)==2, nrow(b)==2, nrow(items)==18, length(unique(items$assessment_id))==4,
    all(b$pid=="004"), all(a$patient_id==b$patient_id), all(a$encounter_id==b$encounter_id),
    length(unique(b$encounter_id))==2, all(a$followup_node==b$followup_node),
    identical(as.numeric(a$total),c(2.67,2.33)), identical(as.numeric(b$total),c(6,8)),
    identical(as.numeric(b[["bench@1.left.raw"]]),c(4.5,6.5)),
    all(b[["bench@1.left.unit"]]=="cm"), identical(as.numeric(b[["bench@1.left"]]),c(0,1)),
    all(is.na(items$answer[items$type=="text"])),
    all(paste0(items$version_id,".",items$variable) %in% dict$column))
for (x in list(a,b)) for(i in 1:nrow(x)){
  detail <- subset(items,assessment_id==x$assessment_id[i])
  stopifnot(all(detail$encounter_id==x$encounter_id[i]))
  for(j in seq_len(nrow(detail))){
    key <- paste0(detail$version_id[j],".",detail$variable[j])
    stopifnot(identical(x[[key]][i],detail$score[j]))
  }
}
print(data.frame(pid=b$pid,node=b$followup_node,assessed_at=b$assessed_at,
    sorting=a$total,bench=b$total,left_cm=b[["bench@1.left.raw"]],seconds=b[["bench@1.elapsed.raw"]]))
cat("PASS: 2 visits, 4 assessments, 18 items, totals, raw values, units, dictionary and identifiers.\n")
