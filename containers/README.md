# Singularity and Apptainer runtime

`cut_tag_pipeline.def` is one definition file accepted by both SingularityCE
and Apptainer. It builds the shared runtime currently assigned to all five
Stage 3 processes. This is deliberate: the retained process wrappers invoke
several tools per process, so assigning one image per individual tool would not
match the current execution boundary.

## Pinned inputs

- base image: `mambaorg/micromamba:1.5.8-jammy` at OCI digest
  `sha256:0d2870c1159dfb0c285e1c942c68385cd1110255cc9551838a29e48793e21af1`;
- direct Conda packages: exact versions in `environment.yml`; and
- output image name: `containers/images/cut-tag-pipeline-0.3.1dev.sif`.

The direct software versions are pinned, but transitive dependency resolution
still occurs during the image build. A successful build should therefore be
archived with its resulting SIF checksum before production use.

## Build

Run either command from the repository root so the `%files` source
`containers/environment.yml` resolves correctly:

```bash
mkdir -p containers/images
apptainer build containers/images/cut-tag-pipeline-0.3.1dev.sif containers/cut_tag_pipeline.def
```

or:

```bash
mkdir -p containers/images
singularity build containers/images/cut-tag-pipeline-0.3.1dev.sif containers/cut_tag_pipeline.def
```

The `%test` section checks that the command-line tools exist and that the four
R packages report their pinned versions. A definition-file review is not a
substitute for a successful build.

## Nextflow profiles

From the repository root:

```bash
nextflow run run.nf -profile singularity \
  --input config/run.example.csv \
  --ref_dir /absolute/path/to/reference_bundle \
  --outdir results
```

```bash
nextflow run run.nf -profile apptainer \
  --input config/run.example.csv \
  --ref_dir /absolute/path/to/reference_bundle \
  --outdir results
```

The configured SIF path is absolute because it is derived from `projectDir`.
Override it with an already built image when needed:

```bash
nextflow run run.nf -profile apptainer \
  --container_image /absolute/path/to/cut-tag-pipeline-0.3.1dev.sif \
  --input config/run.example.csv
```

When combining profiles, list the execution fixture first and the container
profile last, for example `-profile test_actual,apptainer`. The `standard`,
`test_stub`, and `test_actual` profiles explicitly disable container engines to
preserve their prior host-based behavior when used alone.

## Scope and unverified checks

The supplied image definition covers the tools invoked by the five active
Stage 3 Nextflow processes. The optional `run_rose2=true` branch is not bundled
because the repository does not specify an accepted, version-pinned ROSE2
source compatible with this runtime. Use a custom image through
`--container_image` for ROSE2 until that dependency is selected and validated.

At the time this file was added, SingularityCE, Apptainer, Docker, Nextflow,
and nf-test were unavailable in the implementation environment. Image builds,
container `%test`, Nextflow container execution, and biological execution are
therefore **unverified**, not passed.
