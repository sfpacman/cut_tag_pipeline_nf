#!/usr/bin/env nextflow

nextflow.enable.dsl = 2

/*
 * Stage 3 DSL2 driver for the CUT&Tag pipeline.
 *
 * Sample metadata can be supplied either as a YAML `samples:` list loaded
 * through Nextflow's `-params-file` option or as a CSV samplesheet supplied
 * with `--input`. Output directories, filename templates, reference assets, and analysis settings
 * are resolved once. Each sample receives a generated run manifest that records
 * its exact paths, so the workflow and shell entry points do not guess them.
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


def parseInteger(value, defaultValue, fieldName, minimum) {
    def candidate = value == null || value.toString().trim().isEmpty() ? defaultValue : value
    def parsed = null
    try {
        // Effective genome sizes can exceed Java's signed 32-bit integer range.
        parsed = candidate.toString().toLong()
    }
    catch (Exception ignored) {
        throw new IllegalArgumentException("${fieldName} must be an integer; received '${value}'")
    }
    if (parsed < minimum) {
        throw new IllegalArgumentException("${fieldName} must be >= ${minimum}; received '${parsed}'")
    }
    return parsed
}


def parseDecimal(value, defaultValue, fieldName, minimum, maximum) {
    def candidate = value == null || value.toString().trim().isEmpty() ? defaultValue : value
    def parsed = null
    try {
        parsed = new BigDecimal(candidate.toString())
    }
    catch (Exception ignored) {
        throw new IllegalArgumentException("${fieldName} must be numeric; received '${value}'")
    }
    if (parsed < minimum || parsed > maximum) {
        throw new IllegalArgumentException(
            "${fieldName} must be between ${minimum} and ${maximum}; received '${parsed}'"
        )
    }
    return parsed.toPlainString()
}


def firstPresent(raw, fieldNames, canonicalFieldName) {
    def populatedFields = fieldNames.findAll { candidate ->
        def value = raw[candidate]
        value != null && !value.toString().trim().isEmpty()
    }
    if (populatedFields.size() > 1) {
        throw new IllegalArgumentException(
            "${canonicalFieldName} was supplied through multiple columns/keys: " +
            populatedFields.join(', ')
        )
    }
    return populatedFields ? raw[populatedFields[0]] : null
}


def asMap(value, fieldName) {
    if (value == null) {
        return [:]
    }
    if (!(value instanceof Map)) {
        throw new IllegalArgumentException("${fieldName} must be a mapping")
    }
    return value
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


def requireSafeToken(value, fieldName) {
    return requireSafeIdentifier(value, fieldName)
}


def requireRelativePath(value, fieldName) {
    def pathString = value?.toString()?.trim()?.replace('\\', '/')
    if (!pathString) {
        throw new IllegalArgumentException("Missing required output path '${fieldName}'")
    }
    if (pathString.contains('\t') || pathString.contains('\n') || pathString.contains('\r')) {
        throw new IllegalArgumentException("${fieldName} contains a tab or newline")
    }
    if (pathString.startsWith('/') || pathString ==~ /[A-Za-z]:\/.*/) {
        throw new IllegalArgumentException("${fieldName} must be relative to its configured output root")
    }

    def segments = pathString.split('/') as List
    if (segments.any { segment ->
        !segment || segment in ['.', '..'] || !(segment ==~ /[A-Za-z0-9][A-Za-z0-9_.{}-]*/)
    }) {
        throw new IllegalArgumentException(
            "${fieldName} '${pathString}' must contain only safe relative path segments"
        )
    }
    return segments.join('/')
}


def requireFileTemplate(value, fieldName) {
    def template = value?.toString()?.trim()
    if (!template) {
        throw new IllegalArgumentException("Missing required filename template '${fieldName}'")
    }
    if (template.contains('/') || template.contains('\\') || template.contains('\t') ||
        template.contains('\n') || template.contains('\r')) {
        throw new IllegalArgumentException("${fieldName} must render to a filename, not a path")
    }
    if (!(template ==~ /[A-Za-z0-9_.{}-]+/)) {
        throw new IllegalArgumentException("${fieldName} contains unsupported characters")
    }
    return template
}


def renderTemplate(template, tokens, fieldName, allowPath) {
    def rendered = template.toString()
    tokens.each { key, value ->
        rendered = rendered.replace("{${key}}", value.toString())
    }
    if (rendered ==~ /.*\{[^{}]+\}.*/) {
        throw new IllegalArgumentException(
            "${fieldName} contains an unknown or unresolved placeholder after rendering: '${rendered}'"
        )
    }
    return allowPath ? requireRelativePath(rendered, fieldName) :
        requireSafeIdentifier(rendered, fieldName)
}


def joinRelativePath(parent, child) {
    return "${parent}/${child}"
}


def parentDirectories(relativeFiles) {
    return relativeFiles.collect { relativeFile ->
        def parent = java.nio.file.Paths.get(relativeFile).getParent()
        parent == null ? null : parent.toString().replace('\\', '/')
    }.findAll { parent -> parent != null }.unique().sort()
}


def validateOutputPathTopology(filePaths, directoryPaths, context) {
    def duplicatePaths = filePaths
        .groupBy { key, value -> value }
        .findAll { path, entries -> entries.size() > 1 }
    if (duplicatePaths) {
        throw new IllegalArgumentException(
            "${context} output templates render to duplicate file paths: " +
            duplicatePaths.keySet().sort()
        )
    }

    def blockingPaths = []
    filePaths.each { fileKey, filePath ->
        filePaths.each { otherFileKey, otherFilePath ->
            if (fileKey != otherFileKey && otherFilePath.startsWith("${filePath}/")) {
                blockingPaths.add(
                    "${fileKey} (${filePath}) blocks ${otherFileKey} (${otherFilePath})"
                )
            }
        }
        directoryPaths.each { directoryKey, directoryPath ->
            if (directoryPath == filePath || directoryPath.startsWith("${filePath}/")) {
                blockingPaths.add(
                    "${fileKey} (${filePath}) blocks ${directoryKey} (${directoryPath})"
                )
            }
        }
    }
    if (blockingPaths) {
        throw new IllegalArgumentException(
            "${context} output paths contain blocking file conflicts: " +
            blockingPaths.unique().sort().join('; ')
        )
    }
}


def mergeConfigSection(rawDefaults, rawOverrides, fieldName, expectedKeys) {
    def defaults = asMap(rawDefaults, "${fieldName}_defaults")
    def overrides = asMap(rawOverrides, fieldName)

    def missingDefaults = expectedKeys.findAll { key -> !defaults.containsKey(key) }
    if (missingDefaults) {
        throw new IllegalArgumentException(
            "${fieldName}_defaults is missing required keys: ${missingDefaults.sort().join(', ')}"
        )
    }

    def unknownDefaults = defaults.keySet().findAll { key -> !(key in expectedKeys) }
    if (unknownDefaults) {
        throw new IllegalArgumentException(
            "${fieldName}_defaults contains unknown keys: ${unknownDefaults.sort().join(', ')}"
        )
    }

    def unknownOverrides = overrides.keySet().findAll { key -> !(key in expectedKeys) }
    if (unknownOverrides) {
        throw new IllegalArgumentException(
            "${fieldName} contains unknown keys: ${unknownOverrides.sort().join(', ')}"
        )
    }

    def merged = [:]
    expectedKeys.each { key ->
        def value = overrides.containsKey(key) ? overrides[key] : defaults[key]
        if (value == null || value.toString().trim().isEmpty()) {
            throw new IllegalArgumentException("${fieldName}.${key} must not be empty")
        }
        merged[key] = value
    }
    return merged
}


def resolvePipelineConfig(
    rawDirectoryDefaults,
    rawFilenameTemplateDefaults,
    rawReferenceAssetDefaults,
    rawAnalysisDefaults,
    rawDirectories,
    rawFilenameTemplates,
    rawReferenceAssets,
    rawAnalysis
) {
    def directoryKeys = [
        'sample_results_dir',
        'pooled_results_dir',
        'idr_results_dir',
        'post_processing_dir',
        'post_processing_samples_dir',
        'final_results_dir',
        'sample_dir_template',
        'replicate_group_dir_template',
        'fastqc_dir',
        'trimmed_reads_dir',
        'bam_dir',
        'bedgraph_dir',
        'alignment_log_dir',
        'duplicate_metrics_dir',
        'macs2_dir',
        'seacr_dir',
        'rose2_dir',
        'qc_summary_dir',
        'final_bam_dir',
        'final_cpm_dir',
        'final_macs2_peak_dir',
        'final_seacr_peak_dir',
        'final_alignment_log_dir',
        'final_duplicate_metrics_dir',
        'final_fastqc_dir',
        'final_fragment_length_dir'
    ]
    def filenameTemplateKeys = [
        'sample_manifest',
        'alignment_stem',
        'trimmed_r1_paired',
        'trimmed_r1_unpaired',
        'trimmed_r2_paired',
        'trimmed_r2_unpaired',
        'raw_bam',
        'sequence_depth',
        'sorted_bam',
        'rmdup_bam',
        'filtered_bam',
        'filtered_bai',
        'name_fixed_bam',
        'cpm_bigwig',
        'scale_factor',
        'fragment_length',
        'aligner_log',
        'duplicate_metrics',
        'bedgraph',
        'fastqc_r1',
        'fastqc_r2',
        'qc_summary',
        'no_peak_frip',
        'macs2_peak',
        'macs2_sorted_peak',
        'macs2_summary',
        'seacr_control_peak',
        'seacr_no_control_peak',
        'spike_bam',
        'spike_sequence_depth',
        'spike_aligner_log',
        'pooled_peak',
        'pooled_summary',
        'idr_peak',
        'idr_summary',
        'final_qc_summary',
        'final_frip_summary',
        'run_summary'
    ]
    def referenceAssetKeys = [
        'adapter_fasta',
        'bowtie2_index_prefix',
        'included_regions_bed',
        'chromosome_sizes',
        'spike_in_index_prefix'
    ]
    def analysisKeys = [
        'genome_id',
        'min_mapq',
        'effective_genome_size',
        'macs2_genome_size',
        'idr_threshold',
        'rose2_genome'
    ]

    def directoryValues = mergeConfigSection(
        rawDirectoryDefaults,
        rawDirectories,
        'output_directories',
        directoryKeys
    )
    def filenameTemplateValues = mergeConfigSection(
        rawFilenameTemplateDefaults,
        rawFilenameTemplates,
        'output_filename_templates',
        filenameTemplateKeys
    )
    def referenceAssetValues = mergeConfigSection(
        rawReferenceAssetDefaults,
        rawReferenceAssets,
        'reference_assets',
        referenceAssetKeys
    )
    def analysisValues = mergeConfigSection(
        rawAnalysisDefaults,
        rawAnalysis,
        'analysis',
        analysisKeys
    )

    if (!directoryValues.replicate_group_dir_template.toString().contains('{replicate_group}')) {
        throw new IllegalArgumentException(
            "output_directories.replicate_group_dir_template must contain the " +
            "'{replicate_group}' placeholder"
        )
    }
    if (!filenameTemplateValues.alignment_stem.toString().contains('{sample}')) {
        throw new IllegalArgumentException(
            "output_filename_templates.alignment_stem must contain the '{sample}' placeholder"
        )
    }

    def flattenedSampleOutputs = [
        'filtered_bam',
        'filtered_bai',
        'cpm_bigwig',
        'fragment_length',
        'fastqc_r1',
        'fastqc_r2',
        'aligner_log',
        'duplicate_metrics',
        'macs2_peak',
        'seacr_control_peak',
        'seacr_no_control_peak'
    ]
    def nonUniqueFinalNames = flattenedSampleOutputs.findAll { key ->
        def template = filenameTemplateValues[key].toString()
        !(template.contains('{sample}') || template.contains('{alignment_stem}'))
    }
    if (nonUniqueFinalNames) {
        throw new IllegalArgumentException(
            'The following output_filename_templates are flattened into final-results directories ' +
            "and must contain '{sample}' or '{alignment_stem}': " +
            nonUniqueFinalNames.sort().join(', ')
        )
    }

    def directories = [:]
    directoryKeys.each { key ->
        directories[key] = requireRelativePath(
            directoryValues[key],
            "output_directories.${key}"
        )
    }

    def stagedSampleDirName = java.nio.file.Paths
        .get(directories.sample_dir_template)
        .getFileName()
        .toString()
    if (!stagedSampleDirName.contains('{sample}')) {
        throw new IllegalArgumentException(
            "output_directories.sample_dir_template must contain the '{sample}' placeholder " +
            'in its final path segment so post-processing can stage sample directories uniquely'
        )
    }

    def filenameTemplates = [:]
    filenameTemplateKeys.each { key ->
        filenameTemplates[key] = requireFileTemplate(
            filenameTemplateValues[key],
            "output_filename_templates.${key}"
        )
    }

    def staticFilenameKeys = [
        'sample_manifest',
        'final_qc_summary',
        'final_frip_summary',
        'run_summary'
    ]
    def templatedStaticNames = staticFilenameKeys.findAll { key ->
        filenameTemplates[key].contains('{') || filenameTemplates[key].contains('}')
    }
    if (templatedStaticNames) {
        throw new IllegalArgumentException(
            'The following run-level output filenames must not contain placeholders: ' +
            templatedStaticNames.sort().join(', ')
        )
    }

    def referenceAssets = [:]
    referenceAssetKeys.each { key ->
        referenceAssets[key] = requireRelativePath(
            referenceAssetValues[key],
            "reference_assets.${key}"
        )
    }

    def analysis = [
        genome_id             : requireSafeToken(analysisValues.genome_id, 'analysis.genome_id'),
        min_mapq              : parseInteger(analysisValues.min_mapq, null, 'analysis.min_mapq', 0),
        effective_genome_size : parseInteger(
            analysisValues.effective_genome_size,
            null,
            'analysis.effective_genome_size',
            1
        ),
        macs2_genome_size     : requireSafeToken(
            analysisValues.macs2_genome_size,
            'analysis.macs2_genome_size'
        ),
        idr_threshold         : parseDecimal(
            analysisValues.idr_threshold,
            null,
            'analysis.idr_threshold',
            new BigDecimal('0'),
            new BigDecimal('1')
        ),
        rose2_genome          : requireSafeToken(
            analysisValues.rose2_genome,
            'analysis.rose2_genome'
        )
    ]

    return [
        directories      : directories,
        filename_templates: filenameTemplates,
        reference_assets : referenceAssets,
        analysis         : analysis,
        software         : [aligner: 'bowtie2']
    ]
}


def buildSampleOutputPaths(sampleId, resolvedConfig) {
    def tokens = [
        sample   : sampleId,
        genome_id: resolvedConfig.analysis.genome_id,
        aligner  : resolvedConfig.software.aligner,
        mapq     : resolvedConfig.analysis.min_mapq.toString()
    ]

    def alignmentStem = renderTemplate(
        resolvedConfig.filename_templates.alignment_stem,
        tokens,
        'output_filename_templates.alignment_stem',
        false
    )
    tokens.alignment_stem = alignmentStem

    def sampleDir = renderTemplate(
        resolvedConfig.directories.sample_dir_template,
        tokens,
        'output_directories.sample_dir_template',
        true
    )

    def names = [:]
    resolvedConfig.filename_templates.each { key, template ->
        if (!(key in ['alignment_stem', 'pooled_peak', 'pooled_summary', 'idr_peak', 'idr_summary',
                      'final_qc_summary', 'final_frip_summary', 'run_summary'])) {
            names[key] = renderTemplate(
                template,
                tokens,
                "output_filename_templates.${key}",
                false
            )
        }
    }

    def files = [
        sample_manifest        : names.sample_manifest,
        trimmed_r1_paired      : joinRelativePath(resolvedConfig.directories.trimmed_reads_dir, names.trimmed_r1_paired),
        trimmed_r1_unpaired    : joinRelativePath(resolvedConfig.directories.trimmed_reads_dir, names.trimmed_r1_unpaired),
        trimmed_r2_paired      : joinRelativePath(resolvedConfig.directories.trimmed_reads_dir, names.trimmed_r2_paired),
        trimmed_r2_unpaired    : joinRelativePath(resolvedConfig.directories.trimmed_reads_dir, names.trimmed_r2_unpaired),
        raw_bam                : joinRelativePath(resolvedConfig.directories.bam_dir, names.raw_bam),
        sequence_depth         : joinRelativePath(resolvedConfig.directories.bam_dir, names.sequence_depth),
        sorted_bam             : joinRelativePath(resolvedConfig.directories.bam_dir, names.sorted_bam),
        rmdup_bam              : joinRelativePath(resolvedConfig.directories.bam_dir, names.rmdup_bam),
        filtered_bam           : joinRelativePath(resolvedConfig.directories.bam_dir, names.filtered_bam),
        filtered_bai           : joinRelativePath(resolvedConfig.directories.bam_dir, names.filtered_bai),
        name_fixed_bam         : joinRelativePath(resolvedConfig.directories.bam_dir, names.name_fixed_bam),
        cpm_bigwig             : joinRelativePath(resolvedConfig.directories.bam_dir, names.cpm_bigwig),
        scale_factor           : joinRelativePath(resolvedConfig.directories.bam_dir, names.scale_factor),
        fragment_length        : joinRelativePath(resolvedConfig.directories.bam_dir, names.fragment_length),
        aligner_log            : joinRelativePath(resolvedConfig.directories.alignment_log_dir, names.aligner_log),
        duplicate_metrics      : joinRelativePath(resolvedConfig.directories.duplicate_metrics_dir, names.duplicate_metrics),
        bedgraph               : joinRelativePath(resolvedConfig.directories.bedgraph_dir, names.bedgraph),
        fastqc_r1              : joinRelativePath(resolvedConfig.directories.fastqc_dir, names.fastqc_r1),
        fastqc_r2              : joinRelativePath(resolvedConfig.directories.fastqc_dir, names.fastqc_r2),
        qc_summary             : joinRelativePath(resolvedConfig.directories.qc_summary_dir, names.qc_summary),
        no_peak_frip           : joinRelativePath(resolvedConfig.directories.qc_summary_dir, names.no_peak_frip),
        macs2_peak             : joinRelativePath(resolvedConfig.directories.macs2_dir, names.macs2_peak),
        macs2_sorted_peak      : joinRelativePath(resolvedConfig.directories.macs2_dir, names.macs2_sorted_peak),
        macs2_summary          : joinRelativePath(resolvedConfig.directories.macs2_dir, names.macs2_summary),
        seacr_control_peak     : joinRelativePath(resolvedConfig.directories.seacr_dir, names.seacr_control_peak),
        seacr_no_control_peak  : joinRelativePath(resolvedConfig.directories.seacr_dir, names.seacr_no_control_peak),
        spike_bam              : joinRelativePath(resolvedConfig.directories.bam_dir, names.spike_bam),
        spike_sequence_depth   : joinRelativePath(resolvedConfig.directories.bam_dir, names.spike_sequence_depth),
        spike_aligner_log      : joinRelativePath(resolvedConfig.directories.alignment_log_dir, names.spike_aligner_log)
    ]

    def sampleDirectories = [
        fastqc            : resolvedConfig.directories.fastqc_dir,
        trimmed_reads     : resolvedConfig.directories.trimmed_reads_dir,
        bam               : resolvedConfig.directories.bam_dir,
        bedgraph          : resolvedConfig.directories.bedgraph_dir,
        alignment_logs    : resolvedConfig.directories.alignment_log_dir,
        duplicate_metrics : resolvedConfig.directories.duplicate_metrics_dir,
        macs2             : resolvedConfig.directories.macs2_dir,
        seacr             : resolvedConfig.directories.seacr_dir,
        rose2             : resolvedConfig.directories.rose2_dir,
        qc_summary        : resolvedConfig.directories.qc_summary_dir
    ]
    validateOutputPathTopology(files, sampleDirectories, "Sample '${sampleId}'")

    return [
        sample_dir : sampleDir,
        directories: sampleDirectories,
        files      : files
    ]
}


def buildReplicateGroupOutputPaths(replicateGroup, resolvedConfig) {
    def tokens = [replicate_group: replicateGroup]
    def replicateGroupDir = renderTemplate(
        resolvedConfig.directories.replicate_group_dir_template,
        tokens,
        'output_directories.replicate_group_dir_template',
        true
    )
    def files = [
        pooled_peak   : renderTemplate(
            resolvedConfig.filename_templates.pooled_peak,
            tokens,
            'output_filename_templates.pooled_peak',
            false
        ),
        pooled_summary: renderTemplate(
            resolvedConfig.filename_templates.pooled_summary,
            tokens,
            'output_filename_templates.pooled_summary',
            false
        ),
        idr_peak      : renderTemplate(
            resolvedConfig.filename_templates.idr_peak,
            tokens,
            'output_filename_templates.idr_peak',
            false
        ),
        idr_summary   : renderTemplate(
            resolvedConfig.filename_templates.idr_summary,
            tokens,
            'output_filename_templates.idr_summary',
            false
        )
    ]
    validateOutputPathTopology(files, [:], "Replicate group '${replicateGroup}'")

    return [
        replicate_group_dir: replicateGroupDir,
        files              : files
    ]
}


def buildRunOutputPaths(resolvedConfig) {
    def postProcessingDir = resolvedConfig.directories.post_processing_dir
    def sampleResultsDir = joinRelativePath(
        postProcessingDir,
        resolvedConfig.directories.post_processing_samples_dir
    )
    def finalResultsDir = joinRelativePath(
        postProcessingDir,
        resolvedConfig.directories.final_results_dir
    )
    def paths = [
        post_processing_dir        : postProcessingDir,
        sample_results_dir         : sampleResultsDir,
        final_results_dir          : finalResultsDir,
        final_bam_dir              : joinRelativePath(finalResultsDir, resolvedConfig.directories.final_bam_dir),
        final_cpm_dir              : joinRelativePath(finalResultsDir, resolvedConfig.directories.final_cpm_dir),
        final_macs2_peak_dir       : joinRelativePath(finalResultsDir, resolvedConfig.directories.final_macs2_peak_dir),
        final_seacr_peak_dir       : joinRelativePath(finalResultsDir, resolvedConfig.directories.final_seacr_peak_dir),
        final_alignment_log_dir    : joinRelativePath(finalResultsDir, resolvedConfig.directories.final_alignment_log_dir),
        final_duplicate_metrics_dir: joinRelativePath(finalResultsDir, resolvedConfig.directories.final_duplicate_metrics_dir),
        final_fastqc_dir           : joinRelativePath(finalResultsDir, resolvedConfig.directories.final_fastqc_dir),
        final_fragment_length_dir  : joinRelativePath(finalResultsDir, resolvedConfig.directories.final_fragment_length_dir),
        final_qc_summary           : joinRelativePath(finalResultsDir, resolvedConfig.filename_templates.final_qc_summary),
        final_frip_summary         : joinRelativePath(finalResultsDir, resolvedConfig.filename_templates.final_frip_summary),
        run_summary                : joinRelativePath(postProcessingDir, resolvedConfig.filename_templates.run_summary),
        sample_manifest_name       : resolvedConfig.filename_templates.sample_manifest
    ]
    def runFiles = [
        final_qc_summary  : paths.final_qc_summary,
        final_frip_summary: paths.final_frip_summary,
        run_summary       : paths.run_summary
    ]
    def runDirectories = paths.findAll { key, value -> key.toString().endsWith('_dir') }
    validateOutputPathTopology(runFiles, runDirectories, 'Run-level')
    return paths
}


def normaliseSamples(rawSamples, defaults) {
    if (!(rawSamples instanceof List) || rawSamples.isEmpty()) {
        throw new IllegalArgumentException(
            'No sample records were supplied by the YAML samples list or CSV samplesheet.'
        )
    }

    def sampleFieldAliases = [
        id                            : ['id', 'sample', 'sample_name'],
        role                          : ['role', 'sample_role'],
        replicate_group               : ['replicate_group', 'group', 'sample_group_name'],
        replicate_number              : ['replicate_number', 'replicate', 'rep'],
        fastq_1                       : ['fastq_1', 'fastq1', 'r1'],
        fastq_2                       : ['fastq_2', 'fastq2', 'r2'],
        peak_caller                   : ['peak_caller', 'peakcaller'],
        control_id                    : ['control_id', 'control'],
        is_transcription_factor       : ['is_transcription_factor', 'is_tf'],
        skip_trimming                 : ['skip_trimming', 'skip_trimmed'],
        run_rose2                     : ['run_rose2'],
        use_spike_in                  : ['use_spike_in', 'spikein'],
        include_in_pooled_peak_calling: [
            'include_in_pooled_peak_calling',
            'pool_replicates'
        ]
    ]
    def allowedSampleFields = sampleFieldAliases.values().flatten().toSet()

    def seenIds = new java.util.LinkedHashSet()
    def records = rawSamples.collectWithIndex { raw, index ->
        if (!(raw instanceof Map)) {
            throw new IllegalArgumentException(
                "samples[${index}] must be a mapping produced by a YAML object or CSV row"
            )
        }

        def unknownFields = raw.keySet()
            .collect { key -> key == null ? '<unnamed>' : key.toString().trim() }
            .findAll { key -> !key || !(key in allowedSampleFields) }
            .unique()
            .sort()
        if (unknownFields) {
            throw new IllegalArgumentException(
                "samples[${index}] contains unknown columns/keys: ${unknownFields.join(', ')}"
            )
        }

        def idValue = firstPresent(raw, sampleFieldAliases.id, "samples[${index}].id")
        def id = requireSafeIdentifier(idValue, "samples[${index}].id")
        if (!seenIds.add(id)) {
            throw new IllegalArgumentException("Duplicate sample id '${id}'")
        }

        def roleValue = firstPresent(raw, sampleFieldAliases.role, "samples[${index}].role")
        def role = (roleValue ?: 'sample').toString().trim().toLowerCase()
        if (!(role in ['control', 'sample'])) {
            throw new IllegalArgumentException("Sample '${id}' role must be 'control' or 'sample'")
        }

        def replicateGroupValue = firstPresent(
            raw,
            sampleFieldAliases.replicate_group,
            "samples[${index}].replicate_group"
        )
        def replicateGroup = requireSafeIdentifier(
            replicateGroupValue ?: id,
            "samples[${index}].replicate_group"
        )

        def replicateNumberValue = firstPresent(
            raw,
            sampleFieldAliases.replicate_number,
            "samples[${index}].replicate_number"
        )
        def replicateNumber = parseInteger(
            replicateNumberValue,
            1,
            "samples[${index}].replicate_number",
            1
        )

        def fastq1 = firstPresent(
            raw,
            sampleFieldAliases.fastq_1,
            "samples[${index}].fastq_1"
        )?.toString()?.trim()
        def fastq2 = firstPresent(
            raw,
            sampleFieldAliases.fastq_2,
            "samples[${index}].fastq_2"
        )?.toString()?.trim()
        if (!fastq1 || !fastq2) {
            throw new IllegalArgumentException("Sample '${id}' requires fastq_1 and fastq_2")
        }

        def peakCallerValue = firstPresent(
            raw,
            sampleFieldAliases.peak_caller,
            "samples[${index}].peak_caller"
        )
        def peakCaller = (peakCallerValue ?: defaults.peak_caller).toString().trim().toLowerCase()
        if (!(peakCaller in ['macs2', 'seacr'])) {
            throw new IllegalArgumentException("Sample '${id}' peak_caller must be 'macs2' or 'seacr'")
        }

        def controlId = firstPresent(
            raw,
            sampleFieldAliases.control_id,
            "samples[${index}].control_id"
        )?.toString()?.trim()
        if (role == 'sample' && !controlId) {
            throw new IllegalArgumentException("Sample '${id}' requires control_id")
        }
        if (role == 'control' && controlId) {
            throw new IllegalArgumentException("Control '${id}' must not define control_id")
        }

        def meta = [
            id                              : id,
            single_end                      : false,
            role                            : role,
            replicate_group                 : replicateGroup,
            replicate_number                : replicateNumber,
            control_id                      : controlId,
            peak_caller                     : peakCaller,
            is_transcription_factor         : parseBoolean(
                firstPresent(
                    raw,
                    sampleFieldAliases.is_transcription_factor,
                    "samples[${index}].is_transcription_factor"
                ),
                defaults.is_transcription_factor,
                "samples[${index}].is_transcription_factor"
            ),
            skip_trimming                   : parseBoolean(
                firstPresent(
                    raw,
                    sampleFieldAliases.skip_trimming,
                    "samples[${index}].skip_trimming"
                ),
                defaults.skip_trimming,
                "samples[${index}].skip_trimming"
            ),
            run_rose2                       : parseBoolean(
                firstPresent(
                    raw,
                    sampleFieldAliases.run_rose2,
                    "samples[${index}].run_rose2"
                ),
                defaults.run_rose2,
                "samples[${index}].run_rose2"
            ),
            use_spike_in                    : parseBoolean(
                firstPresent(
                    raw,
                    sampleFieldAliases.use_spike_in,
                    "samples[${index}].use_spike_in"
                ),
                defaults.use_spike_in,
                "samples[${index}].use_spike_in"
            ),
            include_in_pooled_peak_calling  : parseBoolean(
                firstPresent(
                    raw,
                    sampleFieldAliases.include_in_pooled_peak_calling,
                    "samples[${index}].include_in_pooled_peak_calling"
                ),
                defaults.include_in_pooled_peak_calling,
                "samples[${index}].include_in_pooled_peak_calling"
            )
        ]

        return [meta: meta, fastq_1: fastq1, fastq_2: fastq2]
    }

    def controls = records.findAll { record -> record.meta.role == 'control' }
    def sampleRecords = records.findAll { record -> record.meta.role == 'sample' }
    if (controls.isEmpty()) {
        throw new IllegalArgumentException('At least one control sample is required')
    }
    if (sampleRecords.isEmpty()) {
        throw new IllegalArgumentException('At least one non-control sample is required')
    }

    def controlIds = controls.collect { record -> record.meta.id }.toSet()
    sampleRecords.each { record ->
        if (!(record.meta.control_id in controlIds)) {
            throw new IllegalArgumentException(
                "Sample '${record.meta.id}' references unknown control_id '${record.meta.control_id}'"
            )
        }
    }

    sampleRecords.groupBy { record -> record.meta.replicate_group }.each {
        replicateGroup, groupRecords ->
        def duplicateReplicateNumbers = groupRecords
            .groupBy { record -> record.meta.replicate_number }
            .findAll { replicateNumber, members -> members.size() > 1 }
        if (duplicateReplicateNumbers) {
            throw new IllegalArgumentException(
                "Replicate group '${replicateGroup}' contains duplicate replicate numbers: " +
                duplicateReplicateNumbers.keySet().sort()
            )
        }

        def pooledMembers = groupRecords.findAll {
            record -> record.meta.include_in_pooled_peak_calling
        }
        if (pooledMembers) {
            def callers = pooledMembers.collect { record -> record.meta.peak_caller }.unique()
            def groupControls = pooledMembers.collect { record -> record.meta.control_id }.unique()
            if (callers.size() != 1) {
                throw new IllegalArgumentException(
                    "Pooled replicate group '${replicateGroup}' must use one peak caller"
                )
            }
            if (groupControls.size() != 1) {
                throw new IllegalArgumentException(
                    "Pooled replicate group '${replicateGroup}' must use one control_id"
                )
            }
        }
    }

    return records
}


def renderSampleManifest(meta, referenceDir, threads) {
    def entries = new java.util.LinkedHashMap()
    entries['manifest.schema_version'] = '1'
    entries['sample.id'] = meta.id
    entries['sample.role'] = meta.role
    entries['sample.replicate_group'] = meta.replicate_group
    entries['sample.replicate_number'] = meta.replicate_number.toString()
    entries['sample.peak_caller'] = meta.peak_caller
    entries['analysis.genome_id'] = meta.analysis.genome_id
    entries['software.aligner'] = meta.software.aligner
    entries['analysis.min_mapq'] = meta.analysis.min_mapq.toString()
    entries['execution.threads'] = threads.toString()
    entries['analysis.effective_genome_size'] = meta.analysis.effective_genome_size.toString()
    entries['analysis.macs2_genome_size'] = meta.analysis.macs2_genome_size
    entries['analysis.rose2_genome'] = meta.analysis.rose2_genome

    meta.reference_assets.each { key, relativePath ->
        entries["reference_assets.${key}"] = referenceDir.resolve(relativePath).toString()
    }
    meta.output.directories.each { key, relativePath ->
        entries["dir.${key}"] = relativePath
    }
    meta.output.files.each { key, relativePath ->
        entries["file.${key}"] = relativePath
    }

    return entries.collect { key, value -> "${key}\t${value}" }.join('\n')
}


def sampleProcessFiles(meta) {
    def files = [
        meta.output.files.raw_bam,
        meta.output.files.sequence_depth,
        meta.output.files.sorted_bam,
        meta.output.files.rmdup_bam,
        meta.output.files.filtered_bam,
        meta.output.files.filtered_bai,
        meta.output.files.name_fixed_bam,
        meta.output.files.cpm_bigwig,
        meta.output.files.scale_factor,
        meta.output.files.aligner_log,
        meta.output.files.duplicate_metrics,
        meta.output.files.bedgraph,
        meta.output.files.fastqc_r1,
        meta.output.files.fastqc_r2
    ]
    if (!meta.skip_trimming) {
        files.addAll([
            meta.output.files.trimmed_r1_paired,
            meta.output.files.trimmed_r1_unpaired,
            meta.output.files.trimmed_r2_paired,
            meta.output.files.trimmed_r2_unpaired
        ])
    }
    if (meta.use_spike_in) {
        files.addAll([
            meta.output.files.spike_bam,
            meta.output.files.spike_sequence_depth,
            meta.output.files.spike_aligner_log
        ])
    }
    if (meta.peak_caller == 'macs2') {
        files.addAll([
            meta.output.files.macs2_peak,
            meta.output.files.macs2_sorted_peak,
            meta.output.files.macs2_summary
        ])
    }
    else {
        files.add(meta.role == 'control' ?
            meta.output.files.seacr_no_control_peak :
            meta.output.files.seacr_control_peak)
    }
    return files.unique()
}


def primaryPeakPath(meta) {
    if (meta.peak_caller == 'macs2') {
        return meta.output.files.macs2_peak
    }
    return meta.role == 'control' ?
        meta.output.files.seacr_no_control_peak :
        meta.output.files.seacr_control_peak
}


process RUN_CONTROL {
    tag "${meta.id}"
    label 'process_high'

    publishDir "${params.outdir}/${sample_results_dir}", mode: params.publish_dir_mode, overwrite: true,
        saveAs: { ignored -> meta.output.sample_dir }

    input:
    tuple val(meta), path(reads)
    path main_scripts
    path common_scripts
    path reference_dir
    val sample_results_dir

    output:
    tuple val(meta), path("${meta.output.sample_dir}"), emit: sample_dir

    script:
    def sampleManifestText = renderSampleManifest(meta, reference_dir, task.cpus)
    def sampleManifestPath = "${meta.output.sample_dir}/${meta.output.files.sample_manifest}"
    """
    mkdir -p "$(dirname "${sampleManifestPath}")"
    cat > "${sampleManifestPath}" <<'SAMPLE_MANIFEST_EOF'
    ${sampleManifestText}
    SAMPLE_MANIFEST_EOF

    bash "${main_scripts}/run_cut_tag.sh" \
        --fastq1 "${reads[0]}" \
        --fastq2 "${reads[1]}" \
        --output-root "${meta.output.sample_dir}" \
        --sample "${meta.id}" \
        --script-dir "${main_scripts}" \
        --common-dir "${common_scripts}" \
        --sample-manifest "${sampleManifestPath}" \
        --skip-trimming "${meta.skip_trimming}" \
        --run-rose2 "${meta.run_rose2}" \
        --use-spike-in "${meta.use_spike_in}" \
        --peak-caller "${meta.peak_caller}" \
        --control-bedgraph '' \
        --control-bam '' \
        --is-transcription-factor "${meta.is_transcription_factor}"
    """

    stub:
    def sampleManifestText = renderSampleManifest(meta, reference_dir, task.cpus)
    def sampleManifestPath = "${meta.output.sample_dir}/${meta.output.files.sample_manifest}"
    def outputFiles = sampleProcessFiles(meta)
    def mkdirCommands = parentDirectories(outputFiles)
        .collect { path -> "mkdir -p \"${meta.output.sample_dir}/${path}\"" }
        .join('\n')
    def touchCommands = outputFiles
        .collect { path -> "touch \"${meta.output.sample_dir}/${path}\"" }
        .join('\n')
    """
    mkdir -p "${meta.output.sample_dir}"
    ${mkdirCommands}
    cat > "${sampleManifestPath}" <<'SAMPLE_MANIFEST_EOF'
    ${sampleManifestText}
    SAMPLE_MANIFEST_EOF
    ${touchCommands}
    """
}


process RUN_SAMPLE_WITH_CONTROL {
    tag "${meta.id}"
    label 'process_high'

    publishDir "${params.outdir}/${sample_results_dir}", mode: params.publish_dir_mode, overwrite: true,
        saveAs: { ignored -> meta.output.sample_dir }

    input:
    tuple val(meta), path(reads), val(control_meta), path(control_bam), path(control_bedgraph)
    path main_scripts
    path common_scripts
    path reference_dir
    val sample_results_dir

    output:
    tuple val(meta), path("${meta.output.sample_dir}"), emit: sample_dir

    script:
    def sampleManifestText = renderSampleManifest(meta, reference_dir, task.cpus)
    def sampleManifestPath = "${meta.output.sample_dir}/${meta.output.files.sample_manifest}"
    """
    mkdir -p "$(dirname "${sampleManifestPath}")"
    cat > "${sampleManifestPath}" <<'SAMPLE_MANIFEST_EOF'
    ${sampleManifestText}
    SAMPLE_MANIFEST_EOF

    bash "${main_scripts}/run_cut_tag.sh" \
        --fastq1 "${reads[0]}" \
        --fastq2 "${reads[1]}" \
        --output-root "${meta.output.sample_dir}" \
        --sample "${meta.id}" \
        --script-dir "${main_scripts}" \
        --common-dir "${common_scripts}" \
        --sample-manifest "${sampleManifestPath}" \
        --skip-trimming "${meta.skip_trimming}" \
        --run-rose2 "${meta.run_rose2}" \
        --use-spike-in "${meta.use_spike_in}" \
        --peak-caller "${meta.peak_caller}" \
        --control-bedgraph "${control_bedgraph}" \
        --control-bam "${control_bam}" \
        --is-transcription-factor "${meta.is_transcription_factor}"
    """

    stub:
    def sampleManifestText = renderSampleManifest(meta, reference_dir, task.cpus)
    def sampleManifestPath = "${meta.output.sample_dir}/${meta.output.files.sample_manifest}"
    def outputFiles = sampleProcessFiles(meta)
    def mkdirCommands = parentDirectories(outputFiles)
        .collect { path -> "mkdir -p \"${meta.output.sample_dir}/${path}\"" }
        .join('\n')
    def touchCommands = outputFiles
        .collect { path -> "touch \"${meta.output.sample_dir}/${path}\"" }
        .join('\n')
    """
    mkdir -p "${meta.output.sample_dir}"
    ${mkdirCommands}
    cat > "${sampleManifestPath}" <<'SAMPLE_MANIFEST_EOF'
    ${sampleManifestText}
    SAMPLE_MANIFEST_EOF
    ${touchCommands}
    """
}


process RUN_POOLED_MACS2 {
    tag "${meta.id}"
    label 'process_high'

    publishDir "${params.outdir}/${pooled_results_dir}", mode: params.publish_dir_mode, overwrite: true,
        saveAs: { filename ->
            def basename = java.nio.file.Paths.get(filename.toString()).getFileName().toString()
            "${meta.output.replicate_group_dir}/${basename}"
        }

    input:
    tuple val(meta), val(replicate_metadata_list), path(replicate_bams), path(control_bam)
    path pooled_scripts
    val pooled_results_dir

    output:
    tuple val(meta), path("${meta.output.replicate_group_dir}/${meta.output.files.pooled_peak}"), emit: peak
    tuple val(meta), path("${meta.output.replicate_group_dir}/${meta.output.files.pooled_summary}"), emit: summary

    script:
    def bamArgs = replicate_bams.collect { bam -> "--replicate-bam \"${bam}\"" }.join(' ')
    """
    mkdir -p "${meta.output.replicate_group_dir}"
    bash "${pooled_scripts}/pooled_run_macs2.sh" \
        --output-peak "${meta.output.replicate_group_dir}/${meta.output.files.pooled_peak}" \
        --output-summary "${meta.output.replicate_group_dir}/${meta.output.files.pooled_summary}" \
        --control-bam "${control_bam}" \
        --genome-size "${meta.analysis.macs2_genome_size}" \
        ${bamArgs}
    """

    stub:
    """
    mkdir -p "${meta.output.replicate_group_dir}"
    touch "${meta.output.replicate_group_dir}/${meta.output.files.pooled_peak}"
    touch "${meta.output.replicate_group_dir}/${meta.output.files.pooled_summary}"
    """
}


process RUN_IDR {
    tag "${meta.id}"
    label 'process_medium'

    publishDir "${params.outdir}/${idr_results_dir}", mode: params.publish_dir_mode, overwrite: true,
        saveAs: { filename ->
            def basename = java.nio.file.Paths.get(filename.toString()).getFileName().toString()
            "${meta.output.replicate_group_dir}/${basename}"
        }

    input:
    tuple val(meta), path(replicate_peaks), path(pooled_peak)
    path pooled_scripts
    val idr_results_dir

    output:
    tuple val(meta), path("${meta.output.replicate_group_dir}/${meta.output.files.idr_peak}"), emit: peak
    tuple val(meta), path("${meta.output.replicate_group_dir}/${meta.output.files.idr_summary}"), emit: summary

    script:
    """
    mkdir -p "${meta.output.replicate_group_dir}"
    bash "${pooled_scripts}/run_idr.sh" \
        --replicate-peak "${replicate_peaks[0]}" \
        --replicate-peak "${replicate_peaks[1]}" \
        --pooled-peak "${pooled_peak}" \
        --output-peak "${meta.output.replicate_group_dir}/${meta.output.files.idr_peak}" \
        --output-summary "${meta.output.replicate_group_dir}/${meta.output.files.idr_summary}" \
        --threshold "${meta.analysis.idr_threshold}"
    """

    stub:
    """
    mkdir -p "${meta.output.replicate_group_dir}"
    touch "${meta.output.replicate_group_dir}/${meta.output.files.idr_peak}"
    touch "${meta.output.replicate_group_dir}/${meta.output.files.idr_summary}"
    """
}


process RUN_POST_PROCESSING {
    tag 'all_samples'
    label 'process_medium'

    publishDir "${params.outdir}", mode: params.publish_dir_mode, overwrite: true,
        saveAs: { ignored -> run_output_paths.post_processing_dir }

    input:
    tuple val(sample_metadata_list), path(sample_dirs)
    path post_scripts
    path common_scripts
    path qc_scripts
    val run_output_paths

    output:
    path "${run_output_paths.post_processing_dir}", emit: results

    script:
    def sampleDirArgs = sample_dirs.collect { sampleDir -> "\"${sampleDir}\"" }.join(' ')
    """
    mkdir -p "${run_output_paths.sample_results_dir}"

    for source_dir in ${sampleDirArgs}; do
        sample_name=\$(basename "\${source_dir}")
        destination="${run_output_paths.sample_results_dir}/\${sample_name}"

        if ! cp -aL --link "\${source_dir}" "\${destination}" 2>/dev/null; then
            rm -rf "\${destination}"
            cp -aL "\${source_dir}" "\${destination}"
        fi
    done

    bash "${post_scripts}/run_QC.sh" \
        --qc-script-dir "${qc_scripts}" \
        --common-dir "${common_scripts}" \
        --sample-results-root "${run_output_paths.sample_results_dir}" \
        --sample-manifest-name "${run_output_paths.sample_manifest_name}"

    bash "${post_scripts}/symlink_final_result.sh" \
        --common-dir "${common_scripts}" \
        --sample-results-root "\$PWD/${run_output_paths.sample_results_dir}" \
        --final-results-dir "\$PWD/${run_output_paths.final_results_dir}" \
        --sample-manifest-name "${run_output_paths.sample_manifest_name}" \
        --bam-dir "\$PWD/${run_output_paths.final_bam_dir}" \
        --cpm-dir "\$PWD/${run_output_paths.final_cpm_dir}" \
        --macs2-peak-dir "\$PWD/${run_output_paths.final_macs2_peak_dir}" \
        --seacr-peak-dir "\$PWD/${run_output_paths.final_seacr_peak_dir}" \
        --alignment-log-dir "\$PWD/${run_output_paths.final_alignment_log_dir}" \
        --duplicate-metrics-dir "\$PWD/${run_output_paths.final_duplicate_metrics_dir}" \
        --fastqc-dir "\$PWD/${run_output_paths.final_fastqc_dir}" \
        --fragment-length-dir "\$PWD/${run_output_paths.final_fragment_length_dir}" \
        --qc-summary "\$PWD/${run_output_paths.final_qc_summary}" \
        --frip-summary "\$PWD/${run_output_paths.final_frip_summary}"

    source "${common_scripts}/sample_manifest.sh"
    printf 'sample\trole\treplicate_group\treplicate_number\n' > "${run_output_paths.run_summary}"
    for sample_dir in "${run_output_paths.sample_results_dir}"/*; do
        [[ -d "\${sample_dir}" ]] || continue
        sample_manifest="\${sample_dir}/${run_output_paths.sample_manifest_name}"
        printf '%s\t%s\t%s\t%s\n' \
            "\$(manifest_require "\${sample_manifest}" sample.id)" \
            "\$(manifest_require "\${sample_manifest}" sample.role)" \
            "\$(manifest_require "\${sample_manifest}" sample.replicate_group)" \
            "\$(manifest_require "\${sample_manifest}" sample.replicate_number)" \
            >> "${run_output_paths.run_summary}"
    done
    """

    stub:
    def finalFiles = sample_metadata_list.collectMany { meta ->
        def peakSource = primaryPeakPath(meta)
        return [
            joinRelativePath(run_output_paths.final_bam_dir, java.nio.file.Paths.get(meta.output.files.filtered_bam).getFileName().toString()),
            joinRelativePath(run_output_paths.final_bam_dir, java.nio.file.Paths.get(meta.output.files.filtered_bai).getFileName().toString()),
            joinRelativePath(run_output_paths.final_cpm_dir, java.nio.file.Paths.get(meta.output.files.cpm_bigwig).getFileName().toString()),
            joinRelativePath(run_output_paths.final_fragment_length_dir, java.nio.file.Paths.get(meta.output.files.fragment_length).getFileName().toString()),
            joinRelativePath(run_output_paths.final_fastqc_dir, java.nio.file.Paths.get(meta.output.files.fastqc_r1).getFileName().toString()),
            joinRelativePath(run_output_paths.final_fastqc_dir, java.nio.file.Paths.get(meta.output.files.fastqc_r2).getFileName().toString()),
            joinRelativePath(run_output_paths.final_alignment_log_dir, java.nio.file.Paths.get(meta.output.files.aligner_log).getFileName().toString()),
            joinRelativePath(run_output_paths.final_duplicate_metrics_dir, java.nio.file.Paths.get(meta.output.files.duplicate_metrics).getFileName().toString()),
            joinRelativePath(
                meta.peak_caller == 'macs2' ? run_output_paths.final_macs2_peak_dir : run_output_paths.final_seacr_peak_dir,
                java.nio.file.Paths.get(peakSource).getFileName().toString()
            )
        ]
    }.unique()
    finalFiles.addAll([
        run_output_paths.final_qc_summary,
        run_output_paths.final_frip_summary,
        run_output_paths.run_summary
    ])
    def mkdirCommands = parentDirectories(finalFiles)
        .collect { path -> "mkdir -p \"${path}\"" }
        .join('\n')
    def touchCommands = finalFiles
        .collect { path -> "touch \"${path}\"" }
        .join('\n')
    """
    ${mkdirCommands}
    ${touchCommands}
    """
}


workflow {
    def defaults = [
        peak_caller                    : params.peak_caller ?: 'macs2',
        is_transcription_factor        : parseBoolean(
            params.is_transcription_factor,
            false,
            'is_transcription_factor'
        ),
        skip_trimming                  : parseBoolean(
            params.skip_trimming,
            false,
            'skip_trimming'
        ),
        run_rose2                      : parseBoolean(params.run_rose2, false, 'run_rose2'),
        use_spike_in                   : parseBoolean(
            params.use_spike_in,
            false,
            'use_spike_in'
        ),
        include_in_pooled_peak_calling : parseBoolean(
            params.include_in_pooled_peak_calling,
            true,
            'include_in_pooled_peak_calling'
        )
    ]

    def resolvedConfig = resolvePipelineConfig(
        params.output_directory_defaults,
        params.output_filename_template_defaults,
        params.reference_asset_defaults,
        params.analysis_defaults,
        params.output_directories,
        params.output_filename_templates,
        params.reference_assets,
        params.analysis
    )
    def runOutputPaths = buildRunOutputPaths(resolvedConfig)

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

        ch_records = channel
            .value(csvFile)
            .splitCsv(header: true, strip: true)
            .collect()
            .flatMap { rawRows -> normaliseSamples(rawRows, defaults) }
    }
    else {
        ch_records = channel.fromList(normaliseSamples(params.samples, defaults))
    }

    ch_main_scripts        = channel.value(file(params.main_script_dir, checkIfExists: true))
    ch_common_scripts      = channel.value(file(params.common_script_dir, checkIfExists: true))
    ch_pooled_scripts      = channel.value(file(params.pooled_script_dir, checkIfExists: true))
    ch_post_scripts        = channel.value(file(params.postprocess_script_dir, checkIfExists: true))
    ch_qc_scripts          = channel.value(file(params.qc_script_dir, checkIfExists: true))
    ch_reference_dir       = channel.value(file(params.ref_dir, checkIfExists: true))
    ch_sample_results_dir  = channel.value(resolvedConfig.directories.sample_results_dir)
    ch_pooled_results_dir  = channel.value(resolvedConfig.directories.pooled_results_dir)
    ch_idr_results_dir     = channel.value(resolvedConfig.directories.idr_results_dir)
    ch_run_output_paths    = channel.value(runOutputPaths)

    ch_samples = ch_records.map { record ->
        def meta = record.meta + [
            output          : buildSampleOutputPaths(record.meta.id, resolvedConfig),
            analysis        : resolvedConfig.analysis,
            software        : resolvedConfig.software,
            reference_assets: resolvedConfig.reference_assets
        ]
        def reads = [
            file(resolveSamplePath(record.fastq_1, samplePathBase), checkIfExists: true),
            file(resolveSamplePath(record.fastq_2, samplePathBase), checkIfExists: true)
        ]
        tuple(meta, reads)
    }

    ch_by_role = ch_samples.branch { item ->
        control: item[0].role == 'control'
        sample : item[0].role == 'sample'
    }

    RUN_CONTROL(
        ch_by_role.control,
        ch_main_scripts,
        ch_common_scripts,
        ch_reference_dir,
        ch_sample_results_dir
    )

    ch_control_files = RUN_CONTROL.out.sample_dir.map { meta, sample_dir ->
        def bam = sample_dir.resolve(meta.output.files.filtered_bam)
        def bedgraph = sample_dir.resolve(meta.output.files.bedgraph)
        tuple(meta.id, meta, bam, bedgraph)
    }

    ch_sample_keyed = ch_by_role.sample.map { meta, reads ->
        tuple(meta.control_id, meta, reads)
    }

    ch_samples_with_control = ch_sample_keyed
        .combine(ch_control_files, by: 0)
        .map { control_id, meta, reads, control_meta, control_bam, control_bedgraph ->
            tuple(meta, reads, control_meta, control_bam, control_bedgraph)
        }

    RUN_SAMPLE_WITH_CONTROL(
        ch_samples_with_control,
        ch_main_scripts,
        ch_common_scripts,
        ch_reference_dir,
        ch_sample_results_dir
    )

    ch_grouped_replicates = RUN_SAMPLE_WITH_CONTROL.out.sample_dir
        .filter { meta, sample_dir ->
            meta.include_in_pooled_peak_calling && meta.peak_caller == 'macs2'
        }
        .map { meta, sample_dir ->
            def replicate_group_meta = [
                id             : meta.replicate_group,
                single_end     : false,
                control_id     : meta.control_id,
                peak_caller    : meta.peak_caller,
                analysis       : meta.analysis,
                output         : buildReplicateGroupOutputPaths(
                    meta.replicate_group,
                    resolvedConfig
                )
            ]
            def bam = sample_dir.resolve(meta.output.files.filtered_bam)
            def peak = sample_dir.resolve(meta.output.files.macs2_peak)
            tuple(replicate_group_meta, meta, bam, peak)
        }
        .groupTuple(by: 0)
        .map {
            replicate_group_meta, replicate_metadata_list, replicate_bams, replicate_peaks ->
            def ordered = [replicate_metadata_list, replicate_bams, replicate_peaks]
                .transpose()
                .sort { left, right ->
                    left[0].replicate_number <=> right[0].replicate_number
                }
            tuple(
                replicate_group_meta,
                ordered.collect { item -> item[0] },
                ordered.collect { item -> item[1] },
                ordered.collect { item -> item[2] }
            )
        }
        .filter {
            replicate_group_meta, replicate_metadata_list, replicate_bams, replicate_peaks ->
            replicate_metadata_list.size() >= 2
        }

    if (parseBoolean(params.run_pooled_peak_calling, true, 'run_pooled_peak_calling')) {
        ch_pooled_keyed = ch_grouped_replicates.map {
            replicate_group_meta, replicate_metadata_list, replicate_bams, replicate_peaks ->
            tuple(
                replicate_group_meta.control_id,
                replicate_group_meta,
                replicate_metadata_list,
                replicate_bams
            )
        }

        ch_pooled_inputs = ch_pooled_keyed
            .combine(ch_control_files, by: 0)
            .map {
                control_id, replicate_group_meta, replicate_metadata_list, replicate_bams,
                control_meta, control_bam, control_bedgraph ->
                tuple(
                    replicate_group_meta,
                    replicate_metadata_list,
                    replicate_bams,
                    control_bam
                )
            }

        RUN_POOLED_MACS2(ch_pooled_inputs, ch_pooled_scripts, ch_pooled_results_dir)

        if (parseBoolean(params.run_idr, true, 'run_idr')) {
            ch_idr_groups = ch_grouped_replicates
                .filter {
                    replicate_group_meta, replicate_metadata_list, replicate_bams,
                    replicate_peaks ->
                    replicate_metadata_list.size() == 2
                }
                .map {
                    replicate_group_meta, replicate_metadata_list, replicate_bams,
                    replicate_peaks ->
                    tuple(replicate_group_meta.id, replicate_group_meta, replicate_peaks)
                }

            ch_pooled_peaks_keyed = RUN_POOLED_MACS2.out.peak.map {
                replicate_group_meta, pooled_peak ->
                tuple(replicate_group_meta.id, pooled_peak)
            }

            ch_idr_inputs = ch_idr_groups
                .combine(ch_pooled_peaks_keyed, by: 0)
                .map { replicate_group_id, replicate_group_meta, replicate_peaks, pooled_peak ->
                    tuple(replicate_group_meta, replicate_peaks, pooled_peak)
                }

            RUN_IDR(ch_idr_inputs, ch_pooled_scripts, ch_idr_results_dir)
        }
    }

    if (parseBoolean(params.run_post_processing, true, 'run_post_processing')) {
        ch_all_samples = RUN_CONTROL.out.sample_dir
            .mix(RUN_SAMPLE_WITH_CONTROL.out.sample_dir)
            .collect()
            .map { sampleRows ->
                def orderedRows = sampleRows.sort { left, right -> left[0].id <=> right[0].id }
                tuple(
                    orderedRows.collect { row -> row[0] },
                    orderedRows.collect { row -> row[1] }
                )
            }

        RUN_POST_PROCESSING(
            ch_all_samples,
            ch_post_scripts,
            ch_common_scripts,
            ch_qc_scripts,
            ch_run_output_paths
        )
    }
}
