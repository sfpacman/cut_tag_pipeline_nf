#!/usr/bin/env nextflow

nextflow.enable.dsl = 2

/*
 * Stage 3 DSL2 driver for the CUT&Tag pipeline.
 *
 * Sample metadata can be supplied either as a YAML `samples:` list loaded
 * through Nextflow's `-params-file` option or as a CSV samplesheet supplied
 * with `--input`. Output directories and filenames are normalised once into
 * an explicit per-sample contract. The workflow and shell entry points use
 * that same contract, so neither layer has to guess another layer's paths.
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
        parsed = candidate.toString().toInteger()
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


def firstPresent(raw, fieldNames) {
    def fieldName = fieldNames.find { candidate ->
        def value = raw[candidate]
        value != null && !value.toString().trim().isEmpty()
    }
    return fieldName == null ? null : raw[fieldName]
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


def mergeContractSection(rawDefaults, rawOverrides, fieldName, expectedKeys) {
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


def normaliseOutputContract(
    rawLayoutDefaults,
    rawNamingDefaults,
    rawReferenceDefaults,
    rawRuntimeDefaults,
    rawLayout,
    rawNaming,
    rawReference,
    rawRuntime
) {
    def layoutKeys = [
        'samples_publish',
        'pooled_publish',
        'idr_publish',
        'postprocess_root',
        'postprocess_samples',
        'final_results',
        'sample_dir',
        'group_dir',
        'fastqc',
        'trimmed',
        'bam',
        'bedgraph',
        'aligner_summary',
        'duplicate_summary',
        'macs2',
        'seacr',
        'rose2',
        'qc_summary',
        'final_bam',
        'final_cpm',
        'final_peak',
        'final_macs2_peak',
        'final_seacr_peak',
        'final_aligner_qc',
        'final_duplicate_qc',
        'final_fastqc',
        'final_fragment_length'
    ]
    def namingKeys = [
        'contract',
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
    def referenceKeys = [
        'adapters',
        'bowtie2_index',
        'target_bed',
        'chrom_sizes',
        'spikein_index'
    ]
    def runtimeKeys = [
        'genome',
        'aligner',
        'min_mapq',
        'effective_genome_size',
        'macs2_genome_size',
        'idr_threshold',
        'rose2_genome'
    ]

    def layoutValues = mergeContractSection(
        rawLayoutDefaults,
        rawLayout,
        'output_layout',
        layoutKeys
    )
    def namingValues = mergeContractSection(
        rawNamingDefaults,
        rawNaming,
        'output_naming',
        namingKeys
    )
    def referenceValues = mergeContractSection(
        rawReferenceDefaults,
        rawReference,
        'reference',
        referenceKeys
    )
    def runtimeValues = mergeContractSection(
        rawRuntimeDefaults,
        rawRuntime,
        'runtime',
        runtimeKeys
    )

    if (!layoutValues.sample_dir.toString().contains('{sample}')) {
        throw new IllegalArgumentException(
            "output_layout.sample_dir must contain the '{sample}' placeholder"
        )
    }
    if (!layoutValues.group_dir.toString().contains('{group}')) {
        throw new IllegalArgumentException(
            "output_layout.group_dir must contain the '{group}' placeholder"
        )
    }
    if (!namingValues.alignment_stem.toString().contains('{sample}')) {
        throw new IllegalArgumentException(
            "output_naming.alignment_stem must contain the '{sample}' placeholder"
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
        def template = namingValues[key].toString()
        !(template.contains('{sample}') || template.contains('{alignment_stem}'))
    }
    if (nonUniqueFinalNames) {
        throw new IllegalArgumentException(
            'The following output_naming templates are flattened into final-results directories ' +
            "and must contain '{sample}' or '{alignment_stem}': " +
            nonUniqueFinalNames.sort().join(', ')
        )
    }

    def layout = [:]
    layoutKeys.each { key ->
        layout[key] = requireRelativePath(layoutValues[key], "output_layout.${key}")
    }

    def naming = [:]
    namingKeys.each { key ->
        naming[key] = requireFileTemplate(namingValues[key], "output_naming.${key}")
    }

    def reference = [:]
    referenceKeys.each { key ->
        reference[key] = requireRelativePath(referenceValues[key], "reference.${key}")
    }

    def runtime = [
        genome               : requireSafeToken(runtimeValues.genome, 'runtime.genome'),
        aligner              : requireSafeToken(runtimeValues.aligner, 'runtime.aligner'),
        min_mapq             : parseInteger(runtimeValues.min_mapq, null, 'runtime.min_mapq', 0),
        effective_genome_size: parseInteger(
            runtimeValues.effective_genome_size,
            null,
            'runtime.effective_genome_size',
            1
        ),
        macs2_genome_size    : requireSafeToken(
            runtimeValues.macs2_genome_size,
            'runtime.macs2_genome_size'
        ),
        idr_threshold        : parseDecimal(
            runtimeValues.idr_threshold,
            null,
            'runtime.idr_threshold',
            new BigDecimal('0'),
            new BigDecimal('1')
        ),
        rose2_genome         : requireSafeToken(
            runtimeValues.rose2_genome,
            'runtime.rose2_genome'
        )
    ]

    return [layout: layout, naming: naming, reference: reference, runtime: runtime]
}

def buildSampleOutputs(sampleId, contract) {
    def tokens = [
        sample : sampleId,
        genome : contract.runtime.genome,
        aligner: contract.runtime.aligner,
        mapq    : contract.runtime.min_mapq.toString()
    ]

    def alignmentStem = renderTemplate(
        contract.naming.alignment_stem,
        tokens,
        'output_naming.alignment_stem',
        false
    )
    tokens.alignment_stem = alignmentStem

    def rootDir = renderTemplate(
        contract.layout.sample_dir,
        tokens,
        'output_layout.sample_dir',
        true
    )

    def names = [:]
    contract.naming.each { key, template ->
        if (!(key in ['alignment_stem', 'pooled_peak', 'pooled_summary', 'idr_peak', 'idr_summary',
                      'final_qc_summary', 'final_frip_summary', 'run_summary'])) {
            names[key] = renderTemplate(template, tokens, "output_naming.${key}", false)
        }
    }

    def files = [
        contract              : names.contract,
        trimmed_r1_paired     : joinRelativePath(contract.layout.trimmed, names.trimmed_r1_paired),
        trimmed_r1_unpaired   : joinRelativePath(contract.layout.trimmed, names.trimmed_r1_unpaired),
        trimmed_r2_paired     : joinRelativePath(contract.layout.trimmed, names.trimmed_r2_paired),
        trimmed_r2_unpaired   : joinRelativePath(contract.layout.trimmed, names.trimmed_r2_unpaired),
        raw_bam               : joinRelativePath(contract.layout.bam, names.raw_bam),
        sequence_depth        : joinRelativePath(contract.layout.bam, names.sequence_depth),
        sorted_bam            : joinRelativePath(contract.layout.bam, names.sorted_bam),
        rmdup_bam             : joinRelativePath(contract.layout.bam, names.rmdup_bam),
        filtered_bam          : joinRelativePath(contract.layout.bam, names.filtered_bam),
        filtered_bai          : joinRelativePath(contract.layout.bam, names.filtered_bai),
        name_fixed_bam        : joinRelativePath(contract.layout.bam, names.name_fixed_bam),
        cpm_bigwig            : joinRelativePath(contract.layout.bam, names.cpm_bigwig),
        scale_factor          : joinRelativePath(contract.layout.bam, names.scale_factor),
        fragment_length       : joinRelativePath(contract.layout.bam, names.fragment_length),
        aligner_log           : joinRelativePath(contract.layout.aligner_summary, names.aligner_log),
        duplicate_metrics     : joinRelativePath(contract.layout.duplicate_summary, names.duplicate_metrics),
        bedgraph              : joinRelativePath(contract.layout.bedgraph, names.bedgraph),
        fastqc_r1             : joinRelativePath(contract.layout.fastqc, names.fastqc_r1),
        fastqc_r2             : joinRelativePath(contract.layout.fastqc, names.fastqc_r2),
        qc_summary            : joinRelativePath(contract.layout.qc_summary, names.qc_summary),
        no_peak_frip          : joinRelativePath(contract.layout.qc_summary, names.no_peak_frip),
        macs2_peak            : joinRelativePath(contract.layout.macs2, names.macs2_peak),
        macs2_sorted_peak     : joinRelativePath(contract.layout.macs2, names.macs2_sorted_peak),
        macs2_summary         : joinRelativePath(contract.layout.macs2, names.macs2_summary),
        seacr_control_peak    : joinRelativePath(contract.layout.seacr, names.seacr_control_peak),
        seacr_no_control_peak : joinRelativePath(contract.layout.seacr, names.seacr_no_control_peak),
        spike_bam             : joinRelativePath(contract.layout.bam, names.spike_bam),
        spike_sequence_depth  : joinRelativePath(contract.layout.bam, names.spike_sequence_depth),
        spike_aligner_log     : joinRelativePath(contract.layout.aligner_summary, names.spike_aligner_log)
    ]

    def collisions = files.groupBy { key, value -> value }.findAll { path, entries -> entries.size() > 1 }
    if (collisions) {
        throw new IllegalArgumentException(
            "Sample '${sampleId}' output templates render to duplicate paths: ${collisions.keySet().sort()}"
        )
    }

    return [
        root_dir : rootDir,
        dirs     : [
            fastqc          : contract.layout.fastqc,
            trimmed         : contract.layout.trimmed,
            bam             : contract.layout.bam,
            bedgraph        : contract.layout.bedgraph,
            aligner_summary : contract.layout.aligner_summary,
            duplicate_summary: contract.layout.duplicate_summary,
            macs2           : contract.layout.macs2,
            seacr           : contract.layout.seacr,
            rose2           : contract.layout.rose2,
            qc_summary      : contract.layout.qc_summary
        ],
        files    : files
    ]
}


def buildGroupOutputs(groupId, contract) {
    def tokens = [group: groupId]
    def rootDir = renderTemplate(
        contract.layout.group_dir,
        tokens,
        'output_layout.group_dir',
        true
    )
    def files = [
        pooled_peak   : renderTemplate(contract.naming.pooled_peak, tokens, 'output_naming.pooled_peak', false),
        pooled_summary: renderTemplate(contract.naming.pooled_summary, tokens, 'output_naming.pooled_summary', false),
        idr_peak      : renderTemplate(contract.naming.idr_peak, tokens, 'output_naming.idr_peak', false),
        idr_summary   : renderTemplate(contract.naming.idr_summary, tokens, 'output_naming.idr_summary', false)
    ]
    def collisions = files.groupBy { key, value -> value }.findAll { path, entries -> entries.size() > 1 }
    if (collisions) {
        throw new IllegalArgumentException(
            "Group '${groupId}' output templates render to duplicate paths: ${collisions.keySet().sort()}"
        )
    }

    return [
        root_dir: rootDir,
        files   : files
    ]
}


def buildRunOutputs(contract) {
    def postRoot = contract.layout.postprocess_root
    def sampleResults = joinRelativePath(postRoot, contract.layout.postprocess_samples)
    def finalResults = joinRelativePath(postRoot, contract.layout.final_results)
    return [
        postprocess_root       : postRoot,
        sample_results         : sampleResults,
        final_results          : finalResults,
        final_bam              : joinRelativePath(finalResults, contract.layout.final_bam),
        final_cpm              : joinRelativePath(finalResults, contract.layout.final_cpm),
        final_peak             : joinRelativePath(finalResults, contract.layout.final_peak),
        final_macs2_peak       : joinRelativePath(finalResults, contract.layout.final_macs2_peak),
        final_seacr_peak       : joinRelativePath(finalResults, contract.layout.final_seacr_peak),
        final_aligner_qc       : joinRelativePath(finalResults, contract.layout.final_aligner_qc),
        final_duplicate_qc     : joinRelativePath(finalResults, contract.layout.final_duplicate_qc),
        final_fastqc           : joinRelativePath(finalResults, contract.layout.final_fastqc),
        final_fragment_length  : joinRelativePath(finalResults, contract.layout.final_fragment_length),
        final_qc_summary       : joinRelativePath(finalResults, contract.naming.final_qc_summary),
        final_frip_summary     : joinRelativePath(finalResults, contract.naming.final_frip_summary),
        run_summary            : joinRelativePath(postRoot, contract.naming.run_summary),
        contract_name          : contract.naming.contract
    ]
}


def normaliseSamples(rawSamples, defaults) {
    if (!(rawSamples instanceof List) || rawSamples.isEmpty()) {
        throw new IllegalArgumentException(
            'No sample records were supplied by the YAML samples list or CSV samplesheet.'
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
        def replicate = parseInteger(replicateValue, 1, "samples[${index}].replicate", 1)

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
            pool_replicates : parseBoolean(
                raw.pool_replicates,
                defaults.pool_replicates,
                "samples[${index}].pool_replicates"
            )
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


def sampleContractText(meta, referenceDir, threads) {
    def entries = new java.util.LinkedHashMap()
    entries['contract.schema'] = '1'
    entries['sample.id'] = meta.id
    entries['sample.role'] = meta.role
    entries['sample.group'] = meta.group
    entries['sample.replicate'] = meta.replicate.toString()
    entries['sample.peak_caller'] = meta.peak_caller
    entries['runtime.genome'] = meta.runtime.genome
    entries['runtime.aligner'] = meta.runtime.aligner
    entries['runtime.min_mapq'] = meta.runtime.min_mapq.toString()
    entries['runtime.threads'] = threads.toString()
    entries['runtime.effective_genome_size'] = meta.runtime.effective_genome_size.toString()
    entries['runtime.macs2_genome_size'] = meta.runtime.macs2_genome_size
    entries['runtime.rose2_genome'] = meta.runtime.rose2_genome

    meta.reference.each { key, relativePath ->
        entries["reference.${key}"] = referenceDir.resolve(relativePath).toString()
    }
    meta.output.dirs.each { key, relativePath ->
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
    if (!meta.skip_trimmed) {
        files.addAll([
            meta.output.files.trimmed_r1_paired,
            meta.output.files.trimmed_r1_unpaired,
            meta.output.files.trimmed_r2_paired,
            meta.output.files.trimmed_r2_unpaired
        ])
    }
    if (meta.spikein) {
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

    publishDir "${params.outdir}/${samples_publish_dir}", mode: params.publish_dir_mode, overwrite: true,
        saveAs: { ignored -> meta.output.root_dir }

    input:
    tuple val(meta), path(reads)
    path main_scripts
    path common_scripts
    path reference_dir
    val samples_publish_dir

    output:
    tuple val(meta), path("${meta.output.root_dir}"), emit: sample_dir

    script:
    def contractText = sampleContractText(meta, reference_dir, task.cpus)
    def contractPath = "${meta.output.root_dir}/${meta.output.files.contract}"
    """
    mkdir -p "$(dirname "${contractPath}")"
    cat > "${contractPath}" <<'CONTRACT_EOF'
    ${contractText}
    CONTRACT_EOF

    bash "${main_scripts}/run_cut_tag.sh" \
        --fastq1 "${reads[0]}" \
        --fastq2 "${reads[1]}" \
        --output-root "${meta.output.root_dir}" \
        --sample "${meta.id}" \
        --script-dir "${main_scripts}" \
        --common-dir "${common_scripts}" \
        --contract "${contractPath}" \
        --skip-trimmed "${meta.skip_trimmed}" \
        --run-rose2 "${meta.run_rose2}" \
        --spikein "${meta.spikein}" \
        --peak-caller "${meta.peak_caller}" \
        --control-bedgraph '' \
        --control-bam '' \
        --is-tf "${meta.is_tf}"
    """

    stub:
    def contractText = sampleContractText(meta, reference_dir, task.cpus)
    def contractPath = "${meta.output.root_dir}/${meta.output.files.contract}"
    def outputFiles = sampleProcessFiles(meta)
    def mkdirCommands = parentDirectories(outputFiles)
        .collect { path -> "mkdir -p \"${meta.output.root_dir}/${path}\"" }
        .join('\n')
    def touchCommands = outputFiles
        .collect { path -> "touch \"${meta.output.root_dir}/${path}\"" }
        .join('\n')
    """
    mkdir -p "${meta.output.root_dir}"
    ${mkdirCommands}
    cat > "${contractPath}" <<'CONTRACT_EOF'
    ${contractText}
    CONTRACT_EOF
    ${touchCommands}
    """
}


process RUN_SAMPLE_WITH_CONTROL {
    tag "${meta.id}"
    label 'process_high'

    publishDir "${params.outdir}/${samples_publish_dir}", mode: params.publish_dir_mode, overwrite: true,
        saveAs: { ignored -> meta.output.root_dir }

    input:
    tuple val(meta), path(reads), val(control_meta), path(control_bam), path(control_bedgraph)
    path main_scripts
    path common_scripts
    path reference_dir
    val samples_publish_dir

    output:
    tuple val(meta), path("${meta.output.root_dir}"), emit: sample_dir

    script:
    def contractText = sampleContractText(meta, reference_dir, task.cpus)
    def contractPath = "${meta.output.root_dir}/${meta.output.files.contract}"
    """
    mkdir -p "$(dirname "${contractPath}")"
    cat > "${contractPath}" <<'CONTRACT_EOF'
    ${contractText}
    CONTRACT_EOF

    bash "${main_scripts}/run_cut_tag.sh" \
        --fastq1 "${reads[0]}" \
        --fastq2 "${reads[1]}" \
        --output-root "${meta.output.root_dir}" \
        --sample "${meta.id}" \
        --script-dir "${main_scripts}" \
        --common-dir "${common_scripts}" \
        --contract "${contractPath}" \
        --skip-trimmed "${meta.skip_trimmed}" \
        --run-rose2 "${meta.run_rose2}" \
        --spikein "${meta.spikein}" \
        --peak-caller "${meta.peak_caller}" \
        --control-bedgraph "${control_bedgraph}" \
        --control-bam "${control_bam}" \
        --is-tf "${meta.is_tf}"
    """

    stub:
    def contractText = sampleContractText(meta, reference_dir, task.cpus)
    def contractPath = "${meta.output.root_dir}/${meta.output.files.contract}"
    def outputFiles = sampleProcessFiles(meta)
    def mkdirCommands = parentDirectories(outputFiles)
        .collect { path -> "mkdir -p \"${meta.output.root_dir}/${path}\"" }
        .join('\n')
    def touchCommands = outputFiles
        .collect { path -> "touch \"${meta.output.root_dir}/${path}\"" }
        .join('\n')
    """
    mkdir -p "${meta.output.root_dir}"
    ${mkdirCommands}
    cat > "${contractPath}" <<'CONTRACT_EOF'
    ${contractText}
    CONTRACT_EOF
    ${touchCommands}
    """
}


process RUN_POOLED_MACS2 {
    tag "${meta.id}"
    label 'process_high'

    publishDir "${params.outdir}/${pooled_publish_dir}", mode: params.publish_dir_mode, overwrite: true,
        saveAs: { filename ->
            def basename = java.nio.file.Paths.get(filename.toString()).getFileName().toString()
            "${meta.output.root_dir}/${basename}"
        }

    input:
    tuple val(meta), val(replicate_meta), path(replicate_bams), path(control_bam)
    path pooled_scripts
    val pooled_publish_dir

    output:
    tuple val(meta), path("${meta.output.root_dir}/${meta.output.files.pooled_peak}"), emit: peak
    tuple val(meta), path("${meta.output.root_dir}/${meta.output.files.pooled_summary}"), emit: summary

    script:
    def bamArgs = replicate_bams.collect { bam -> "--replicate-bam \"${bam}\"" }.join(' ')
    """
    mkdir -p "${meta.output.root_dir}"
    bash "${pooled_scripts}/pooled_run_macs2.sh" \
        --output-peak "${meta.output.root_dir}/${meta.output.files.pooled_peak}" \
        --output-summary "${meta.output.root_dir}/${meta.output.files.pooled_summary}" \
        --control-bam "${control_bam}" \
        --genome-size "${meta.runtime.macs2_genome_size}" \
        ${bamArgs}
    """

    stub:
    """
    mkdir -p "${meta.output.root_dir}"
    touch "${meta.output.root_dir}/${meta.output.files.pooled_peak}"
    touch "${meta.output.root_dir}/${meta.output.files.pooled_summary}"
    """
}


process RUN_IDR {
    tag "${meta.id}"
    label 'process_medium'

    publishDir "${params.outdir}/${idr_publish_dir}", mode: params.publish_dir_mode, overwrite: true,
        saveAs: { filename ->
            def basename = java.nio.file.Paths.get(filename.toString()).getFileName().toString()
            "${meta.output.root_dir}/${basename}"
        }

    input:
    tuple val(meta), path(replicate_peaks), path(pooled_peak)
    path pooled_scripts
    val idr_publish_dir

    output:
    tuple val(meta), path("${meta.output.root_dir}/${meta.output.files.idr_peak}"), emit: peak
    tuple val(meta), path("${meta.output.root_dir}/${meta.output.files.idr_summary}"), emit: summary

    script:
    """
    mkdir -p "${meta.output.root_dir}"
    bash "${pooled_scripts}/run_idr.sh" \
        --replicate-peak "${replicate_peaks[0]}" \
        --replicate-peak "${replicate_peaks[1]}" \
        --pooled-peak "${pooled_peak}" \
        --output-peak "${meta.output.root_dir}/${meta.output.files.idr_peak}" \
        --output-summary "${meta.output.root_dir}/${meta.output.files.idr_summary}" \
        --threshold "${meta.runtime.idr_threshold}"
    """

    stub:
    """
    mkdir -p "${meta.output.root_dir}"
    touch "${meta.output.root_dir}/${meta.output.files.idr_peak}"
    touch "${meta.output.root_dir}/${meta.output.files.idr_summary}"
    """
}


process RUN_POST_PROCESSING {
    tag 'all_samples'
    label 'process_medium'

    publishDir "${params.outdir}", mode: params.publish_dir_mode, overwrite: true,
        saveAs: { ignored -> run_output.postprocess_root }

    input:
    tuple val(sample_meta), path(sample_dirs)
    path post_scripts
    path common_scripts
    path qc_scripts
    val run_output

    output:
    path "${run_output.postprocess_root}", emit: results

    script:
    def sampleDirArgs = sample_dirs.collect { sampleDir -> "\"${sampleDir}\"" }.join(' ')
    """
    mkdir -p "${run_output.sample_results}"

    for source_dir in ${sampleDirArgs}; do
        sample_name=\$(basename "\${source_dir}")
        destination="${run_output.sample_results}/\${sample_name}"

        if ! cp -aL --link "\${source_dir}" "\${destination}" 2>/dev/null; then
            rm -rf "\${destination}"
            cp -aL "\${source_dir}" "\${destination}"
        fi
    done

    bash "${post_scripts}/run_QC.sh" \
        --qc-script-dir "${qc_scripts}" \
        --common-dir "${common_scripts}" \
        --root-result-dir "${run_output.sample_results}" \
        --contract-name "${run_output.contract_name}"

    bash "${post_scripts}/symlink_final_result.sh" \
        --common-dir "${common_scripts}" \
        --root-result-dir "\$PWD/${run_output.sample_results}" \
        --final-result-dir "\$PWD/${run_output.final_results}" \
        --contract-name "${run_output.contract_name}" \
        --bam-dir "\$PWD/${run_output.final_bam}" \
        --cpm-dir "\$PWD/${run_output.final_cpm}" \
        --macs2-peak-dir "\$PWD/${run_output.final_macs2_peak}" \
        --seacr-peak-dir "\$PWD/${run_output.final_seacr_peak}" \
        --aligner-qc-dir "\$PWD/${run_output.final_aligner_qc}" \
        --duplicate-qc-dir "\$PWD/${run_output.final_duplicate_qc}" \
        --fastqc-dir "\$PWD/${run_output.final_fastqc}" \
        --fragment-length-dir "\$PWD/${run_output.final_fragment_length}" \
        --qc-summary "\$PWD/${run_output.final_qc_summary}" \
        --frip-summary "\$PWD/${run_output.final_frip_summary}"

    source "${common_scripts}/output_contract.sh"
    printf 'sample\trole\tgroup\treplicate\n' > "${run_output.run_summary}"
    for sample_dir in "${run_output.sample_results}"/*; do
        [[ -d "\${sample_dir}" ]] || continue
        sample_contract="\${sample_dir}/${run_output.contract_name}"
        printf '%s\t%s\t%s\t%s\n' \
            "\$(contract_require "\${sample_contract}" sample.id)" \
            "\$(contract_require "\${sample_contract}" sample.role)" \
            "\$(contract_require "\${sample_contract}" sample.group)" \
            "\$(contract_require "\${sample_contract}" sample.replicate)" \
            >> "${run_output.run_summary}"
    done
    """

    stub:
    def finalFiles = sample_meta.collectMany { meta ->
        def peakSource = primaryPeakPath(meta)
        def peakType = meta.peak_caller
        return [
            joinRelativePath(run_output.final_bam, java.nio.file.Paths.get(meta.output.files.filtered_bam).getFileName().toString()),
            joinRelativePath(run_output.final_bam, java.nio.file.Paths.get(meta.output.files.filtered_bai).getFileName().toString()),
            joinRelativePath(run_output.final_cpm, java.nio.file.Paths.get(meta.output.files.cpm_bigwig).getFileName().toString()),
            joinRelativePath(run_output.final_fragment_length, java.nio.file.Paths.get(meta.output.files.fragment_length).getFileName().toString()),
            joinRelativePath(run_output.final_fastqc, java.nio.file.Paths.get(meta.output.files.fastqc_r1).getFileName().toString()),
            joinRelativePath(run_output.final_fastqc, java.nio.file.Paths.get(meta.output.files.fastqc_r2).getFileName().toString()),
            joinRelativePath(run_output.final_aligner_qc, java.nio.file.Paths.get(meta.output.files.aligner_log).getFileName().toString()),
            joinRelativePath(run_output.final_duplicate_qc, java.nio.file.Paths.get(meta.output.files.duplicate_metrics).getFileName().toString()),
            joinRelativePath(
                meta.peak_caller == 'macs2' ? run_output.final_macs2_peak : run_output.final_seacr_peak,
                java.nio.file.Paths.get(peakSource).getFileName().toString()
            )
        ]
    }.unique()
    finalFiles.addAll([
        run_output.final_qc_summary,
        run_output.final_frip_summary,
        run_output.run_summary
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
        peak_caller     : params.peak_caller ?: 'macs2',
        is_tf           : parseBoolean(params.is_tf, false, 'is_tf'),
        skip_trimmed    : parseBoolean(params.skip_trimmed, false, 'skip_trimmed'),
        run_rose2       : parseBoolean(params.run_rose2, false, 'run_rose2'),
        spikein         : parseBoolean(params.spikein, false, 'spikein'),
        pool_replicates : parseBoolean(params.pool_replicates, true, 'pool_replicates')
    ]

    def outputContract = normaliseOutputContract(
        params.output_layout_defaults,
        params.output_naming_defaults,
        params.reference_defaults,
        params.runtime_defaults,
        params.output_layout,
        params.output_naming,
        params.reference,
        params.runtime
    )
    def runOutput = buildRunOutputs(outputContract)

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

    ch_main_scripts       = channel.value(file(params.main_script_dir, checkIfExists: true))
    ch_common_scripts     = channel.value(file(params.common_script_dir, checkIfExists: true))
    ch_pooled_scripts     = channel.value(file(params.pooled_script_dir, checkIfExists: true))
    ch_post_scripts       = channel.value(file(params.postprocess_script_dir, checkIfExists: true))
    ch_qc_scripts         = channel.value(file(params.qc_script_dir, checkIfExists: true))
    ch_reference_dir      = channel.value(file(params.ref_dir, checkIfExists: true))
    ch_samples_publish    = channel.value(outputContract.layout.samples_publish)
    ch_pooled_publish     = channel.value(outputContract.layout.pooled_publish)
    ch_idr_publish        = channel.value(outputContract.layout.idr_publish)
    ch_run_output         = channel.value(runOutput)

    ch_samples = ch_records.map { record ->
        def meta = record.meta + [
            output   : buildSampleOutputs(record.meta.id, outputContract),
            runtime  : outputContract.runtime,
            reference: outputContract.reference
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
        ch_samples_publish
    )

    ch_control_files = RUN_CONTROL.out.sample_dir.map { meta, sample_dir ->
        def bam = sample_dir.resolve(meta.output.files.filtered_bam)
        def bedgraph = sample_dir.resolve(meta.output.files.bedgraph)
        tuple(meta.id, meta, bam, bedgraph)
    }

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
        ch_common_scripts,
        ch_reference_dir,
        ch_samples_publish
    )

    ch_grouped_replicates = RUN_SAMPLE_WITH_CONTROL.out.sample_dir
        .filter { meta, sample_dir ->
            meta.pool_replicates && meta.peak_caller == 'macs2'
        }
        .map { meta, sample_dir ->
            def group_meta = [
                id          : meta.group,
                single_end  : false,
                control_id  : meta.control_id,
                peak_caller : meta.peak_caller,
                runtime     : meta.runtime,
                output      : buildGroupOutputs(meta.group, outputContract)
            ]
            def bam = sample_dir.resolve(meta.output.files.filtered_bam)
            def peak = sample_dir.resolve(meta.output.files.macs2_peak)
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
        ch_pooled_keyed = ch_grouped_replicates.map {
            group_meta, replicate_meta, replicate_bams, replicate_peaks ->
            tuple(group_meta.control_id, group_meta, replicate_meta, replicate_bams)
        }

        ch_pooled_inputs = ch_pooled_keyed
            .combine(ch_control_files, by: 0)
            .map {
                control_id, group_meta, replicate_meta, replicate_bams,
                control_meta, control_bam, control_bedgraph ->
                tuple(group_meta, replicate_meta, replicate_bams, control_bam)
            }

        RUN_POOLED_MACS2(ch_pooled_inputs, ch_pooled_scripts, ch_pooled_publish)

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

            RUN_IDR(ch_idr_inputs, ch_pooled_scripts, ch_idr_publish)
        }
    }

    if (parseBoolean(params.run_postprocessing, true, 'run_postprocessing')) {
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
            ch_run_output
        )
    }
}
