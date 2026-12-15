#!/usr/bin/env bash
# Run the agent skills shipped in inst/skills in a clean public container.
#
# The container is the Bioconductor devel image from Docker Hub. Packages come from Bioconductor
# devel and CRAN, except that GDR_CLEAN_SOURCE=github-main takes gDRutils, gDRimport, gDRcore and
# gDRplots from the main branches of github.com/gdrplatform; data from gDRimport, gDRtestData and
# gDRworkshops. Nothing else is configured.
#
# Usage: .github/clean_env/run_clean_env.sh [output_dir] [skills_dir]
#   output_dir  default /tmp/gdr-skills-clean-env
#   skills_dir  default <repo>/inst/skills
# Re-running reuses the installed libraries in output_dir/lib; delete it for a fresh install. Use a
# separate output_dir for each source.
# The run takes a long time: it installs the whole gDR stack and renders the reports.
# Result: output_dir/summary.md, one log per step; exit status 0 only if every step passed.
# Environment: GDR_CLEAN_IMAGE (image), GDR_CONTAINER_ENGINE (podman or docker),
#   GDR_CLEAN_SOURCE (bioconductor, the default, or github-main; see clean_env_check.R).

set -eo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
here="$repo/.github/clean_env"
out=${1:-/tmp/gdr-skills-clean-env}
skills=$(cd "${2:-$repo/inst/skills}" && pwd)
image=${GDR_CLEAN_IMAGE:-docker.io/bioconductor/bioconductor_docker:devel}
engine=${GDR_CONTAINER_ENGINE:-$(command -v podman || command -v docker)} || { echo "need podman or docker" >&2; exit 1; }

mkdir -p "$out"
echo "Image : $image"
echo "Source: ${GDR_CLEAN_SOURCE:-bioconductor}"
echo "Skills: $skills (read-only)"
echo "Output: $out"

"$engine" pull -q "$image" >/dev/null
digest=$("$engine" image inspect --format '{{index .RepoDigests 0}}' "$image" 2>/dev/null || echo "digest not available")
echo "Digest: $digest"

"$engine" run --rm \
  -e "GDR_CLEAN_IMAGE_DIGEST=$digest" \
  -e "GDR_CLEAN_SOURCE=${GDR_CLEAN_SOURCE:-bioconductor}" \
  -v "$here:/harness:ro,Z" \
  -v "$skills:/skills:ro,Z" \
  -v "$out:/out:Z" \
  "$image" \
  Rscript /harness/clean_env_check.R /skills /out
