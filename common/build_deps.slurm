#!/bin/bash -l
#SBATCH --job-name=deps_build
#SBATCH --constraint=armgpu
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=1
#SBATCH --cpus-per-task=32
#SBATCH --gpus-per-node=1
#SBATCH --mem=64G
#SBATCH --time=00:59:00
#SBATCH --output=deps_build_%j.out
# OpenBLAS + ScaLAPACK + FFTW pour OpenMX et HPL (une seule fois).
#   sbatch -A r260084 common/build_deps.slurm      (depuis la racine du depot)
cd "$SLURM_SUBMIT_DIR"
export NJOBS=$SLURM_CPUS_PER_TASK
bash common/build_deps_gnu.sh
