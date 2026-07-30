#!/usr/bin/env nextflow

nextflow.enable.dsl = 2

/*
 * Stage 2 DSL2 driver for the CUT&Tag pipeline.
 *
 * Sample metadata can be supplied either as a YAML `samples:` list loaded
 * through Nextflow's `-params-file` option or as a CSV samplesheet supplied
 * with `--input`. Both formats are normalised into the same metadata model
 * before any process is invoked.
 *
 * Current implementation deliberately wraps the legacy shell entry points.
 * The wrappers give us explicit data dependencies now; each shell stage can
 * subsequently be replaced by an nf-core module without changing this flow.
 */


def parseBoolean(value, defaultValue, fieldName) {
    if (value == null || value.toString().trim().isEmpty()) {
        return defaultValue
    }
    if (value instanceof Boolean) {
        return value
    }

    def normalised = value.toString().trim().toLowerCase()
    if (normalised in ['true', 'yes', 'y', '1']) {
        return true
    }
    if (normalised in ['false', 'no', 'n', '0']) {
        return false
    }

    throw new IllegalArgumentException("${fieldName} must be true or false; received '${value}'")
}


def firstPresent(raw, fieldNames) {
    def fieldName = fieldNames.find { candidate ->
        def value = raw[candidate]
        value != null && !value.toString().trim().isEmpty()
    }
    return fieldName == null ? null : raw[fieldName]
}


def resolveSamplePath(value, baseDir) {
    def pathString = value?.toString()?.trim()
    if (!pathString || baseDir == null || pathString ==~ /[A-Za-z][A-Za-z0-9+.-]*:\/\/.*/) {
        return pathString
    }

    def inputPath = java.nio.file.Paths.get(pathString)
    return inputPath.isAbsolute() ? pathString : baseDir.resolve(pathString).normalize().toString()
}


def requireSafeIdentifier(value, fieldName) {
    def identifier = value?.toString()?.trim()
    if (!identifier) {
        throw new IllegalArgumentException("Missing required field '${fieldName}'")
    }
    if (!(identifier ==~ /[A-Za-z0-9][A-Za-z0-9_.-]*/)) {
        throw new IllegalArgumentException(
            "${fieldName} '${identifier}' contains unsupported characters. " +
            'Use letters, numbers, dot, underscore, or dash.'
        )
    }
    return identifier
}


def normaliseSamples(rawSamples, defaults) {
    if (!(rawSamples instanceof List) || rawSamples.isEmpty()) {
        throw new IllegalArgumentException(
            "No sample records were supplied by the YAML samples list or CSV samplesheet."
        )
    }

    def seenIds = new java.util.LinkedHashSet()
    def records = rawSamples.collectWithIndex { raw, index ->
        if (!(raw instanceof Map)) {
            throw new IllegalArgumentException(
                "samples[${index}] must be a mapping produced by a YAML object or CSV row"
            )
        }

        def idValue = firstPresent(raw, ['id', 'sample', 'sample_name'])
        def id = requireSafeIdentifier(idValue, "samples[${index}].id")
        if (!seenIds.add(id)) {
            throw new IllegalArgumentException("Duplicate sample id '${id}'")
        }

        def roleValue = firstPresent(raw, ['role', 'sample_role'])
        def role = (roleValue ?: 'sample').toString().trim().toLowerCase()
        if (!(role in ['control', 'sample'])) {
            throw new IllegalArgumentException("Sample '${id}' role must be 'control' or 'sample'")
        }

        def groupValue = firstPresent(raw, ['group', 'sample_group_name'])
        def group = requireSafeIdentifier(groupValue ?: id, "samples[${index}].group")

        def replicateValue = firstPresent(raw, ['replicate', 'rep'])
        def replicate = null
        try {
            replicate = (replicateValue == null ? '1' : replicateValue.toString()).toInteger()
        }
        catch (Exception ignored) {
            throw new IllegalArgumentException("Sample '${id}' replicate must be a positive integer")
        }
        if (replicate < 1) {
            throw new IllegalArgumentException("Sample '${id}' replicate must be >= 1")
        }

        def fastq1 = firstPresent(raw, ['fastq_1', 'fastq1', 'r1'])?.toString()?.trim()
        def fastq2 = firstPresent(raw, ['fastq_2', 'fastq2', 'r2'])?.toString()?.trim()
        if (!fastq1 || !fastq2) {
            throw new IllegalArgumentException("Sample '${id}' requires fastq_1 and fastq_2")
        }

        def peakCallerValue = firstPresent(raw, ['peak_caller', 'peakcaller'])
        def peakCaller = (peakCallerValue ?: defaults.peak_caller).toString().trim().toLowerCase()
        if (!(peakCaller in ['macs2', 'seacr'])) {
            throw new IllegalArgumentException("Sample '${id}' peak_caller must be 'macs2' or 'seacr'")
        }

        def controlId = firstPresent(raw, ['control_id', 'control'])?.toString()?.trim()
        if (role == 'sample' && !controlId) {
            throw new IllegalArgumentException("Sample '${id}' requires control_id")
        }
        if (role == 'control' && controlId) {
            throw new IllegalArgumentException("Control '${id}' must not define control_id")
        }

        def meta = [
            id              : id,
            single_end      : false,
            role            : role,
            group           : group,
            replicate       : replicate,
            control_id      : controlId,
            peak_caller     : peakCaller,
            is_tf           : parseBoolean(raw.is_tf, defaults.is_tf, "samples[${index}].is_tf"),
            skip_trimmed    : parseBoolean(raw.skip_trimmed, defaults.skip_trimmed, "samples[${index}].skip_trimmed"),
            run_rose2       : parseBoolean(raw.run_rose2, defaults.run_rose2, "samples[${index}].run_rose2"),
            spikein         : parseBoolean(raw.spikein, defaults.spikein, "samples[${index}].spikein"),
            pool_replicates : parseBoolean(raw.pool_replicates, defaults.pool_replicates, "samples[${index}].pool_replicates")
        ]

        return [meta: meta, fastq_1: fastq1, fastq_2: fastq2]
    }

    def controls = records.findAll { record -> record.meta.role == 'control' }
    def treatments = records.findAll { record -> record.meta.role == 'sample' }
    if (controls.isEmpty()) {
        throw new IllegalArgumentException('At least one control sample is required')
    }
    if (treatments.isEmpty()) {
        throw new IllegalArgumentException('At least one non-control sample is required')
    }

    def controlIds = controls.collect { record -> record.meta.id }.toSet()
    treatments.each { record ->
        if (!(record.meta.control_id in controlIds)) {
            throw new IllegalArgumentException(
                "Sample '${record.meta.id}' references unknown control_id '${record.meta.control_id}'"
            )
        }
    }

    treatments.groupBy { record -> record.meta.group }.each { groupName, groupRecords ->
        def duplicateReplicates = groupRecords
            .groupBy { record -> record.meta.replicate }
            .findAll { replicate, members -> members.size() > 1 }
        if (duplicateReplicates) {
            throw new IllegalArgumentException(
                "Group '${groupName}' contains duplicate replicate numbers: ${duplicateReplicates.keySet().sort()}"
            )
        }

        def pooledMembers = groupRecords.findAll { record -> record.meta.pool_replicates }
        if (pooledMembers) {
            def callers = pooledMembers.collect { record -> record.meta.peak_caller }.unique()
            def groupControls = pooledMembers.collect { record -> record.meta.control_id }.unique()
            if (callers.size() != 1) {
                throw new IllegalArgumentException("Pooled group '${groupName}' must use one peak caller")
            }
            if (groupControls.size() != 1) {
                throw new IllegalArgumentException("Pooled group '${groupName}' must use one control_id")
            }
        }
    }

    return records
}


process RUN_CONTROL {
    tag "${meta.id}"
    label 'process_high'

    publishDir "${params.outdir}/samples", mode: params.publish_dir_mode, overwrite: true

    input:
    tuple val(meta), path(reads)
    path main_scripts
    path reference_dir

    output:
    tuple val(meta), path("${meta.id}"), emit: sample_dir

    script:
    def skipTrimmed = meta.skip_trimmed.toString()
    def noRose2     = (!meta.run_rose2).toString()
    def noSpikein   = (!meta.spikein).toString()
    """
    bash "${main_scripts}/run_cut_tag.sh" \
        "${reads[0]}" \
        "${reads[1]}" \
        "${meta.id}" \
        "${meta.id}" \
        "${main_scripts}" \
        "${reference_dir}" \
        "${skipTrimmed}" \
        "${noRose2}" \
        "${noSpikein}" \
        "${meta.peak_caller}" \
        "" \
        "" \
        "${meta.is_tf}"
    """

    stub:
    def peakStub = meta.peak_caller == 'macs2' ?
        "touch ${meta.id}/peak_calling/macs2/${meta.id}_hg38_peaks.narrowPeak" :
        "touch ${meta.id}/peak_calling/SEACR/${meta.id}_hg38_seacr_top0.01.peak.stringent.bed"
    """
    mkdir -p \
        ${meta.id}/alignment/bam/bowtie2_summary \
        ${meta.id}/alignment/bam/picard_summary \
        ${meta.id}/alignment/bed \
        ${meta.id}/fastqc \
        ${meta.id}/peak_calling/macs2 \
        ${meta.id}/peak_calling/SEACR \
        ${meta.id}/QC_summary

    touch ${meta.id}/alignment/bam/${meta.id}_hg38_bowtie2.bam
    touch ${meta.id}/alignment/bam/${meta.id}_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted.bam
    touch ${meta.id}/alignment/bam/${meta.id}_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted.bam.bai
    touch ${meta.id}/alignment/bam/${meta.id}_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted_by_name_fixed.bam
    touch ${meta.id}/alignment/bam/${meta.id}_hg38_bowtie2_sorted_CPM.bw
    touch ${meta.id}/alignment/bam/${meta.id}_fragmentLen.txt
    touch ${meta.id}/alignment/bam/${meta.id}.scaleFactor
    touch ${meta.id}/alignment/bam/bowtie2_summary/${meta.id}_bowtie2.log
    touch ${meta.id}/alignment/bam/picard_summary/${meta.id}_hg38_bowtie2_picard_rmDup.txt
    touch ${meta.id}/alignment/bed/${meta.id}_hg38_bowtie2_fragments_normalized.bedgraph
    touch ${meta.id}/fastqc/${meta.id}_R1_fastqc.html
    touch ${meta.id}/fastqc/${meta.id}_R2_fastqc.html
    touch ${meta.id}/QC_summary/${meta.id}_qc_summary.csv
    ${peakStub}
    """
}


process RUN_SAMPLE_WITH_CONTROL {
    tag "${meta.id}"
    label 'process_high'

    publishDir "${params.outdir}/samples", mode: params.publish_dir_mode, overwrite: true

    input:
    tuple val(meta), path(reads), val(control_meta), path(control_bam), path(control_bedgraph)
    path main_scripts
    path reference_dir

    output:
    tuple val(meta), path("${meta.id}"), emit: sample_dir

    script:
    def skipTrimmed = meta.skip_trimmed.toString()
    def noRose2     = (!meta.run_rose2).toString()
    def noSpikein   = (!meta.spikein).toString()
    """
    bash "${main_scripts}/run_cut_tag.sh" \
        "${reads[0]}" \
        "${reads[1]}" \
        "${meta.id}" \
        "${meta.id}" \
        "${main_scripts}" \
        "${reference_dir}" \
        "${skipTrimmed}" \
        "${noRose2}" \
        "${noSpikein}" \
        "${meta.peak_caller}" \
        "${control_bedgraph}" \
        "${control_bam}" \
        "${meta.is_tf}"
    """

    stub:
    def peakStub = meta.peak_caller == 'macs2' ?
        "touch ${meta.id}/peak_calling/macs2/${meta.id}_hg38_peaks.narrowPeak" :
        "touch ${meta.id}/peak_calling/SEACR/${meta.id}_hg38_seacr_ctrl.peak.stringent.bed"
    """
    mkdir -p \
        ${meta.id}/alignment/bam/bowtie2_summary \
        ${meta.id}/alignment/bam/picard_summary \
        ${meta.id}/alignment/bed \
        ${meta.id}/fastqc \
        ${meta.id}/peak_calling/macs2 \
        ${meta.id}/peak_calling/SEACR \
        ${meta.id}/QC_summary

    touch ${meta.id}/alignment/bam/${meta.id}_hg38_bowtie2.bam
    touch ${meta.id}/alignment/bam/${meta.id}_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted.bam
    touch ${meta.id}/alignment/bam/${meta.id}_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted.bam.bai
    touch ${meta.id}/alignment/bam/${meta.id}_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted_by_name_fixed.bam
    touch ${meta.id}/alignment/bam/${meta.id}_hg38_bowtie2_sorted_CPM.bw
    touch ${meta.id}/alignment/bam/${meta.id}_fragmentLen.txt
    touch ${meta.id}/alignment/bam/${meta.id}.scaleFactor
    touch ${meta.id}/alignment/bam/bowtie2_summary/${meta.id}_bowtie2.log
    touch ${meta.id}/alignment/bam/picard_summary/${meta.id}_hg38_bowtie2_picard_rmDup.txt
    touch ${meta.id}/alignment/bed/${meta.id}_hg38_bowtie2_fragments_normalized.bedgraph
    touch ${meta.id}/fastqc/${meta.id}_R1_fastqc.html
    touch ${meta.id}/fastqc/${meta.id}_R2_fastqc.html
    touch ${meta.id}/QC_summary/${meta.id}_qc_summary.csv
    ${peakStub}
    """
}


process RUN_POOLED_MACS2 {
    tag "${meta.id}"
    label 'process_high'

    publishDir "${params.outdir}/pooled_peaks", mode: params.publish_dir_mode, overwrite: true

    input:
    tuple val(meta), val(replicate_meta), path(replicate_bams), path(control_bam)
    path pooled_scripts

    output:
    tuple val(meta), path("${meta.id}/${meta.id}_pooled_sorted_peaks.narrowPeak"), emit: peak

    script:
    def bamArgs = replicate_bams.collect { bam -> "\"${bam}\"" }.join(' ')
    """
    mkdir -p "${meta.id}"
    bash "${pooled_scripts}/pooled_run_macs2.sh" \
        "${meta.id}/${meta.id}" \
        "${control_bam}" \
        ${bamArgs}
    """

    stub:
    """
    mkdir -p ${meta.id}
    touch ${meta.id}/${meta.id}_pooled_sorted_peaks.narrowPeak
    """
}


process RUN_IDR {
    tag "${meta.id}"
    label 'process_medium'

    publishDir "${params.outdir}/idr", mode: params.publish_dir_mode, overwrite: true

    input:
    tuple val(meta), path(replicate_peaks), path(pooled_peak)
    path pooled_scripts

    output:
    tuple val(meta), path("${meta.id}/${meta.id}_pooled_sorted_peaks.idr.narrowPeak"), emit: peak

    script:
    """
    mkdir -p "${meta.id}"
    bash "${pooled_scripts}/run_idr.sh" \
        "${replicate_peaks[0]}" \
        "${replicate_peaks[1]}" \
        "${pooled_peak}" \
        "${meta.id}"
    """

    stub:
    """
    mkdir -p ${meta.id}
    touch ${meta.id}/${meta.id}_pooled_sorted_peaks.idr.narrowPeak
    """
}


process RUN_POST_PROCESSING {
    tag 'all_samples'
    label 'process_medium'

    publishDir "${params.outdir}", mode: params.publish_dir_mode, overwrite: true

    input:
    path sample_dirs
    path post_scripts
    path qc_scripts

    output:
    path 'post_processing', emit: results

    script:
    def sampleDirArgs = sample_dirs.collect { sampleDir -> "\"${sampleDir}\"" }.join(' ')
    """
    mkdir -p post_processing/sample_results

    for source_dir in ${sampleDirArgs}; do
        sample_name=\$(basename "\${source_dir}")
        destination="post_processing/sample_results/\${sample_name}"

        # Keep upstream task outputs immutable. Hard-link where possible and
        # fall back to a normal copy when the executor uses another filesystem.
        if ! cp -aL --link "\${source_dir}" "\${destination}" 2>/dev/null; then
            rm -rf "\${destination}"
            cp -aL "\${source_dir}" "\${destination}"
        fi
    done

    bash "${post_scripts}/run_QC.sh" \
        "${qc_scripts}" \
        "post_processing/sample_results"

    bash "${post_scripts}/symlink_final_result.sh" \
        "\$PWD/post_processing/sample_results" \
        "\$PWD/post_processing/final_results"
    """

    stub:
    def stubSampleDirArgs = sample_dirs.collect { sampleDir -> "\"${sampleDir}\"" }.join(' ')
    """
    shopt -s nullglob
    mkdir -p \
        post_processing/final_results/bam \
        post_processing/final_results/cpm \
        post_processing/final_results/peak \
        post_processing/final_results/QC/bowtie2 \
        post_processing/final_results/QC/picard \
        post_processing/final_results/fastqc \
        post_processing/final_results/fragment_length

    for source_dir in ${stubSampleDirArgs}; do
        sample_name=\$(basename "\${source_dir}")

        touch "post_processing/final_results/bam/\${sample_name}_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted.bam"
        touch "post_processing/final_results/bam/\${sample_name}_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted.bam.bai"
        touch "post_processing/final_results/cpm/\${sample_name}_hg38_bowtie2_sorted_CPM.bw"
        touch "post_processing/final_results/fragment_length/\${sample_name}_fragmentLen.txt"
        touch "post_processing/final_results/fastqc/\${sample_name}_R1_fastqc.html"
        touch "post_processing/final_results/fastqc/\${sample_name}_R2_fastqc.html"
        touch "post_processing/final_results/QC/bowtie2/\${sample_name}_bowtie2.log"
        touch "post_processing/final_results/QC/picard/\${sample_name}_hg38_bowtie2_picard_rmDup.txt"

        for source_peak in "\${source_dir}"/peak_calling/*/*; do
            peak_type=\$(basename "\$(dirname "\${source_peak}")")
            mkdir -p "post_processing/final_results/peak/\${peak_type}"
            touch "post_processing/final_results/peak/\${peak_type}/\$(basename "\${source_peak}")"
        done
    done

    touch post_processing/final_results/sample_results_QC_summary.csv
    touch post_processing/final_results/sample_results_frip_score_summary.txt
    touch post_processing/run_summary.tsv
    """
}


workflow {
    def defaults = [
        peak_caller     : params.peak_caller ?: 'macs2',
        is_tf           : parseBoolean(params.is_tf, false, 'is_tf'),
        skip_trimmed    : parseBoolean(params.skip_trimmed, false, 'skip_trimmed'),
        run_rose2       : parseBoolean(params.run_rose2, false, 'run_rose2'),
        spikein         : parseBoolean(params.spikein, false, 'spikein'),
        pool_replicates : parseBoolean(params.pool_replicates, true, 'pool_replicates')
    ]

    def csvInput = params.input?.toString()?.trim()
    def hasYamlSamples = params.samples instanceof List && !params.samples.isEmpty()

    if (csvInput && hasYamlSamples) {
        throw new IllegalArgumentException(
            "Supply samples with either '--input samplesheet.csv' or a YAML 'samples:' list, not both"
        )
    }
    if (!csvInput && !hasYamlSamples) {
        throw new IllegalArgumentException(
            "No samples were supplied. Use '--input samplesheet.csv' or '-params-file config/run.yaml'"
        )
    }

    def ch_records = null
    def samplePathBase = null
    if (csvInput) {
        def csvFile = file(csvInput, checkIfExists: true)
        def csvName = csvFile.getFileName().toString().toLowerCase()
        samplePathBase = csvFile.getParent()
        if (!(csvName.endsWith('.csv') || csvName.endsWith('.csv.gz'))) {
            throw new IllegalArgumentException(
                "--input must reference a .csv or .csv.gz samplesheet; received '${csvInput}'"
            )
        }

        // splitCsv(header: true) emits each CSV row as a map keyed by its
        // header. collect() permits cross-row validation (unique IDs,
        // control references, and replicate membership) before flatMap()
        // releases validated records into the sample channel.
        ch_records = channel
            .value(csvFile)
            .splitCsv(header: true, strip: true)
            .collect()
            .flatMap { rawRows -> normaliseSamples(rawRows, defaults) }
    }
    else {
        ch_records = channel.fromList(normaliseSamples(params.samples, defaults))
    }

    ch_main_scripts   = channel.value(file(params.main_script_dir, checkIfExists: true))
    ch_pooled_scripts = channel.value(file(params.pooled_script_dir, checkIfExists: true))
    ch_post_scripts   = channel.value(file(params.postprocess_script_dir, checkIfExists: true))
    ch_qc_scripts     = channel.value(file(params.qc_script_dir, checkIfExists: true))
    ch_reference_dir  = channel.value(file(params.ref_dir, checkIfExists: true))

    ch_samples = ch_records.map { record ->
        def reads = [
            file(resolveSamplePath(record.fastq_1, samplePathBase), checkIfExists: true),
            file(resolveSamplePath(record.fastq_2, samplePathBase), checkIfExists: true)
        ]
        tuple(record.meta, reads)
    }

    ch_by_role = ch_samples.branch { item ->
        control: item[0].role == 'control'
        sample : item[0].role == 'sample'
    }

    // 1. Controls run independently and first.
    RUN_CONTROL(
        ch_by_role.control,
        ch_main_scripts,
        ch_reference_dir
    )

    // Turn each completed control directory into the two files required by a
    // treatment. Their presence is now a real Nextflow dependency.
    ch_control_files = RUN_CONTROL.out.sample_dir.map { meta, sample_dir ->
        def bam = sample_dir.resolve(
            "alignment/bam/${meta.id}_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted.bam"
        )
        def bedgraph = sample_dir.resolve(
            "alignment/bed/${meta.id}_hg38_bowtie2_fragments_normalized.bedgraph"
        )
        tuple(meta.id, meta, bam, bedgraph)
    }

    // 2. A treatment is released only when its declared control has produced
    // both BAM and bedGraph files. combine(by: 0) supports one control feeding
    // multiple treatment samples.
    ch_treatment_keyed = ch_by_role.sample.map { meta, reads ->
        tuple(meta.control_id, meta, reads)
    }

    ch_treatments_with_control = ch_treatment_keyed
        .combine(ch_control_files, by: 0)
        .map { control_id, meta, reads, control_meta, control_bam, control_bedgraph ->
            tuple(meta, reads, control_meta, control_bam, control_bedgraph)
        }

    RUN_SAMPLE_WITH_CONTROL(
        ch_treatments_with_control,
        ch_main_scripts,
        ch_reference_dir
    )

    // 3. Build deterministic replicate groups from completed MACS2 samples.
    ch_grouped_replicates = RUN_SAMPLE_WITH_CONTROL.out.sample_dir
        .filter { meta, sample_dir ->
            meta.pool_replicates && meta.peak_caller == 'macs2'
        }
        .map { meta, sample_dir ->
            def group_meta = [
                id          : meta.group,
                single_end  : false,
                control_id  : meta.control_id,
                peak_caller : meta.peak_caller
            ]
            def bam = sample_dir.resolve(
                "alignment/bam/${meta.id}_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted.bam"
            )
            def peak = sample_dir.resolve(
                "peak_calling/macs2/${meta.id}_hg38_peaks.narrowPeak"
            )
            tuple(group_meta, meta, bam, peak)
        }
        .groupTuple(by: 0)
        .map { group_meta, replicate_meta, replicate_bams, replicate_peaks ->
            def ordered = [replicate_meta, replicate_bams, replicate_peaks]
                .transpose()
                .sort { left, right -> left[0].replicate <=> right[0].replicate }
            tuple(
                group_meta,
                ordered.collect { item -> item[0] },
                ordered.collect { item -> item[1] },
                ordered.collect { item -> item[2] }
            )
        }
        .filter { group_meta, replicate_meta, replicate_bams, replicate_peaks ->
            replicate_meta.size() >= 2
        }

    if (parseBoolean(params.run_pooled_peak_calling, true, 'run_pooled_peak_calling')) {
        ch_pooled_keyed = ch_grouped_replicates.map { group_meta, replicate_meta, replicate_bams, replicate_peaks ->
            tuple(group_meta.control_id, group_meta, replicate_meta, replicate_bams)
        }

        ch_pooled_inputs = ch_pooled_keyed
            .combine(ch_control_files, by: 0)
            .map { control_id, group_meta, replicate_meta, replicate_bams, control_meta, control_bam, control_bedgraph ->
                tuple(group_meta, replicate_meta, replicate_bams, control_bam)
            }

        RUN_POOLED_MACS2(ch_pooled_inputs, ch_pooled_scripts)

        // The legacy IDR wrapper accepts exactly two replicate peak files.
        if (parseBoolean(params.run_idr, true, 'run_idr')) {
            ch_idr_groups = ch_grouped_replicates
                .filter { group_meta, replicate_meta, replicate_bams, replicate_peaks ->
                    replicate_meta.size() == 2
                }
                .map { group_meta, replicate_meta, replicate_bams, replicate_peaks ->
                    tuple(group_meta.id, group_meta, replicate_peaks)
                }

            ch_pooled_peaks_keyed = RUN_POOLED_MACS2.out.peak.map { group_meta, pooled_peak ->
                tuple(group_meta.id, pooled_peak)
            }

            ch_idr_inputs = ch_idr_groups
                .combine(ch_pooled_peaks_keyed, by: 0)
                .map { group_id, group_meta, replicate_peaks, pooled_peak ->
                    tuple(group_meta, replicate_peaks, pooled_peak)
                }

            RUN_IDR(ch_idr_inputs, ch_pooled_scripts)
        }
    }

    // 4. collect() creates the intentional all-samples barrier required by the
    // current root-level QC and result-organisation scripts.
    if (parseBoolean(params.run_postprocessing, true, 'run_postprocessing')) {
        ch_all_sample_dirs = RUN_CONTROL.out.sample_dir
            .mix(RUN_SAMPLE_WITH_CONTROL.out.sample_dir)
            .map { meta, sample_dir -> sample_dir }
            .collect()

        RUN_POST_PROCESSING(
            ch_all_sample_dirs,
            ch_post_scripts,
            ch_qc_scripts
        )
    }
}
