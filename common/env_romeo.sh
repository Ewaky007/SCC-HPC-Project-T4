# common/env_romeo.sh -- environnement commun a tous les scripts T4 (source depuis la racine du depot)
# Login ROMEO = x86_64, noeuds GH200 = aarch64 : compiler/executer TOUJOURS via sbatch.
export ACCOUNT=${ACCOUNT:-r260084}
export T4_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export WORK=${WORK:-$HOME/scc_t4}
export SRC=$WORK/src INPUTS=$WORK/inputs RUNS=$WORK/runs SIF=$WORK/containers
mkdir -p "$SRC" "$INPUTS" "$RUNS" "$SIF" 2>/dev/null
if [ -d "$HOME/tools/cmake-3.28.3-linux-aarch64/bin" ] && [ "$(uname -m)" = "aarch64" ]; then
    export PATH=$HOME/tools/cmake-3.28.3-linux-aarch64/bin:$PATH
fi
# Piles : nvhpc -> HemeLB (HPC-X CUDA-aware, GCC derriere mpicc)
#         gnu   -> OpenMX, HPL, HPCG ref (GCC 11.5 + module openmpi/gnu/4.1.7 + $WORK/deps)
load_stack() {
    local stack=${1:-nvhpc}
    if [ "$(uname -m)" != "aarch64" ]; then
        echo "[env] ATTENTION : $(hostname) est $(uname -m), pas un noeud GH200 (passer par sbatch)."; return 1
    fi
    module purge 2>/dev/null
    case $stack in
      nvhpc)  module load openmpi/aarch64/4.1.7-cuda cuda/12.6
              export OMPI_CC=${OMPI_CC:-gcc} OMPI_CXX=${OMPI_CXX:-g++} OMPI_FC=${OMPI_FC:-gfortran} ;;
      nvhpc-native) module load nvhpc/nvhpc-hpcx-cuda12/24.11; unset OMPI_CC OMPI_CXX OMPI_FC ;;
      gnu)    module load openmpi/aarch64/4.1.7
              export DEPS=$WORK/deps
              export LD_LIBRARY_PATH=$DEPS/lib:$DEPS/lib64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH} ;;
    esac
    echo "[env] pile=$stack  mpicc=$(command -v mpicc)  host=$(hostname)"
}
log_env() {
    echo "===== ENV $(date -Is) ====="
    echo "host=$(hostname) arch=$(uname -m) job=${SLURM_JOB_ID:-none} nodes=${SLURM_JOB_NODELIST:-none}"
    module list 2>&1
    command -v mpicc && mpicc --version 2>&1 | head -1
    command -v mpirun && mpirun --version 2>&1 | head -1
    command -v nvidia-smi >/dev/null && nvidia-smi --query-gpu=name,driver_version,power.limit --format=csv,noheader
    echo "=========================="
}
