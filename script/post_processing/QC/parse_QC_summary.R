#!/usr/bin/env Rscript

suppressPackageStartupMessages({
    library(R.utils)
    library(dplyr)
})

parse_bowtie2_qc <- function(path, sample_name) {
    align_res <- read.table(path, header = FALSE, fill = TRUE, stringsAsFactors = FALSE)
    if (nrow(align_res) < 6) {
        stop(sprintf("Bowtie2 log has fewer than six rows: %s", path))
    }

    alignment_rate <- sub("%$", "", as.character(align_res$V1[6]))
    data.frame(
        Sample = sample_name,
        Sequencing_Depth = as.numeric(align_res$V1[1]),
        Mapped_Frag_Num_hg38_bowtie = as.numeric(align_res$V1[4]) + as.numeric(align_res$V1[5]),
        Alignment_Rate_hg38_bowtie = as.numeric(alignment_rate),
        check.names = FALSE
    )
}

parse_picard <- function(path, sample_name) {
    metrics <- read.table(
        path,
        header = TRUE,
        fill = TRUE,
        comment.char = "#",
        stringsAsFactors = FALSE,
        check.names = FALSE
    )
    if (nrow(metrics) < 1) {
        stop(sprintf("No Picard metrics found in %s", path))
    }

    mapped <- as.numeric(metrics$READ_PAIRS_EXAMINED[1])
    duplication_rate <- as.numeric(metrics$PERCENT_DUPLICATION[1]) * 100
    data.frame(
        Sample = sample_name,
        Mapped_Frag_Num_hg38_picard = mapped,
        Duplication_Rate = duplication_rate,
        Estimated_Library_Size = as.numeric(metrics$ESTIMATED_LIBRARY_SIZE[1]),
        Unique_Frag_Num = mapped * (1 - duplication_rate / 100),
        check.names = FALSE
    )
}

parse_fragment_stats <- function(path, sample_name) {
    fragments <- read.table(path, header = FALSE, stringsAsFactors = FALSE)
    if (nrow(fragments) == 0) {
        return(data.frame(Sample = sample_name, Fragment_Length_Mean = NA_real_))
    }

    lengths <- as.numeric(fragments$V1)
    counts <- as.numeric(fragments$V2)
    weighted_mean <- if (sum(counts, na.rm = TRUE) > 0) {
        weighted.mean(lengths, counts, na.rm = TRUE)
    } else {
        NA_real_
    }
    data.frame(Sample = sample_name, Fragment_Length_Mean = weighted_mean)
}

parse_scale_factor <- function(path, sample_name) {
    values <- scan(path, what = numeric(), quiet = TRUE)
    value <- if (length(values)) values[1] else NA_real_
    data.frame(Sample = sample_name, Scale_Factor = value)
}

parse_frip <- function(path, sample_name) {
    values <- scan(path, what = numeric(), quiet = TRUE)
    value <- if (length(values)) values[1] else NA_real_
    data.frame(Sample = sample_name, FRiP = value)
}

main <- function() {
    args <- R.utils::commandArgs(asValues = TRUE)
    required <- c(
        "bowtie2_log_path",
        "picard_log_path",
        "fragmentLen_list_path",
        "scale_factor",
        "frip_path",
        "sample",
        "output_file"
    )
    missing <- required[!required %in% names(args)]
    if (length(missing)) {
        stop(sprintf("Missing arguments: %s", paste(missing, collapse = ", ")), call. = FALSE)
    }

    sample_name <- args[["sample"]]
    frames <- list(
        parse_bowtie2_qc(args[["bowtie2_log_path"]], sample_name),
        parse_picard(args[["picard_log_path"]], sample_name),
        parse_fragment_stats(args[["fragmentLen_list_path"]], sample_name),
        parse_scale_factor(args[["scale_factor"]], sample_name),
        parse_frip(args[["frip_path"]], sample_name)
    )

    final <- Reduce(function(left, right) merge(left, right, by = "Sample", all = TRUE), frames)
    write.csv(final, args[["output_file"]], row.names = FALSE)
}

main()
