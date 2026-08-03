# Debug and test assets

The supported Stage 3 debug paths are the workflow profiles declared in
`nextflow.config`; there is no separate debug workflow.

Run the lightweight stub graph with:

```bash
NXF_SYNTAX_PARSER=v2 nextflow run run.nf \
  -profile test_stub -stub-run --outdir test_stub_results
```

Run the fixture-backed orchestration path with:

```bash
NXF_SYNTAX_PARSER=v2 nextflow run run.nf \
  -profile test_actual --outdir test_actual_results
```

`debug/stub/` contains deliberately tiny FASTQ placeholders and a placeholder
reference directory used by those profiles. They are test inputs, not
biological data or a complete reference bundle.

Legacy files that implemented a second, incomplete workflow and a positional
test wrapper were removed. Keeping one workflow entry point prevents debug
behavior from drifting away from `run.nf`.
