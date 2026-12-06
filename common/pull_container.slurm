#!/bin/bash -l
#SBATCH --job-name=pull_container
#SBATCH --constraint=armgpu
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=1
#SBATCH --cpus-per-task=16
#SBATCH --gpus-per-node=1
#SBATCH --mem=64G
#SBATCH --time=00:45:00
#SBATCH --output=pull_container_%j.out
# ---------------------------------------------------------------------
# Telecharge l'image NVIDIA HPC-Benchmarks (HPL + HPCG optimises GPU) et la convertit
# en fichier .sif. Fait sur un noeud ARM pour obtenir directement la version aarch64.
# ROMEO fournit SingularityPRO 4.1 (memes commandes qu'apptainer).
#   sbatch -A r260084 common/pull_container.slurm      (depuis la racine du depot)
# ---------------------------------------------------------------------
cd "$SLURM_SUBMIT_DIR"
source common/env_romeo.sh
export SINGULARITY_TMPDIR=${SINGULARITY_TMPDIR:-$WORK/tmp}; mkdir -p "$SINGULARITY_TMPDIR"
export SINGULARITY_CACHEDIR=${SINGULARITY_CACHEDIR:-$WORK/singularity_cache}
singularity pull "$SIF/hpc-benchmarks_25.04.sif" docker://nvcr.io/nvidia/hpc-benchmarks:25.04
ls -lh "$SIF"
singularity exec "$SIF/hpc-benchmarks_25.04.sif" ls /workspace
