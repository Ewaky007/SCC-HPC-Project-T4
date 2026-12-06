#!/bin/bash -l
#SBATCH --job-name=test_mpi
#SBATCH --constraint=armgpu
#SBATCH --nodes=2
#SBATCH --ntasks-per-node=72
#SBATCH --gpus-per-node=1
#SBATCH --mem=32G
#SBATCH --time=00:15:00
#SBATCH --output=test_mpi_%j.out
# Teste chaque MPI disponible avec un petit programme : 72 rangs sur 1 noeud, puis 8 rangs sur 2 noeuds.
cd "$SLURM_SUBMIT_DIR"
mkdir -p $HOME/scc_t4/tmp && cd $HOME/scc_t4/tmp
cat > hello_mpi.c <<'CEOF'
#include <mpi.h>
#include <stdio.h>
int main(int argc, char **argv) {
    int rank, size; double x = 1.0, sum = 0.0;
    MPI_Init(&argc, &argv);
    MPI_Comm_rank(MPI_COMM_WORLD, &rank);
    MPI_Comm_size(MPI_COMM_WORLD, &size);
    MPI_Allreduce(&x, &sum, 1, MPI_DOUBLE, MPI_SUM, MPI_COMM_WORLD);
    if (rank == 0) printf("   -> OK : %d rangs, somme = %.0f\n", size, sum);
    MPI_Finalize();
    return 0;
}
CEOF
essai() {   # $1 = nom, $2 = module(s), $3 = options mpirun en plus
    echo "========== $1 =========="
    module purge; module load $2 2>/dev/null
    export OMPI_CC=gcc
    mpicc hello_mpi.c -o hello_$$ || { echo "   compilation impossible"; return; }
    echo " 1 noeud, 72 rangs :"
    timeout 60 mpirun -np 72 --map-by ppr:72:node $3 ./hello_$$ 2>&1 | grep -E "OK|rror" | sort | uniq -c | head -3
    echo " 2 noeuds, 8 rangs :"
    timeout 60 mpirun -np 8 --map-by ppr:4:node $3 ./hello_$$ 2>&1 | grep -E "OK|rror" | sort | uniq -c | head -3
    rm -f hello_$$
}
essai "A: HPC-X (NVHPC) tel quel"          "nvhpc/nvhpc-hpcx-cuda12/24.11"  ""
essai "B: HPC-X sans hcoll"                "nvhpc/nvhpc-hpcx-cuda12/24.11"  "--mca coll_hcoll_enable 0"
essai "C: openmpi/aarch64/4.1.7-cuda"      "openmpi/aarch64/4.1.7-cuda"     ""
essai "D: openmpi/aarch64/4.1.7"           "openmpi/aarch64/4.1.7"          ""
echo FIN
