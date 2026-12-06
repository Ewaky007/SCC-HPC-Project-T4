#!/bin/bash
# =====================================================================
# OpenMX/build/build_openmx.sh  --  compilation reproductible d'OpenMX 3.962 sur Grace
# =====================================================================
# Usage (sur un noeud ARM, via build.slurm) :
#     bash OpenMX/build/build_openmx.sh [O3|O2]      (defaut O3)
#
# Organisation imposee par la page officielle :
#     $SRC/openmx3.9/DFT_DATA19    <- base de pseudo-potentiels du paquet 3.9
#     $SRC/openmx3.9/source3.962   <- sources 3.962 (PAS 3.9.9)
#     $SRC/openmx3.9/work          <- l'executable openmx est installe ici
#
# Adaptation x86/Intel -> ARM/GNU (c'est une partie de l'epreuve) :
#     icc/ifort + -march=core-avx2 -ip -qopenmp   ->  mpicc/mpif90 (GCC) + -mcpu=neoverse-v* -fopenmp
#     MKL (BLAS/LAPACK/ScaLAPACK/BLACS/FFTW)      ->  OpenBLAS + ScaLAPACK + FFTW3 compiles dans $WORK/deps
#     edition de liens "ifort -nofor-main"         ->  mpif90 (gfortran n'impose pas son main)
#     -fcommon            : GCC >= 10 refuse les variables globales definies plusieurs fois (style C ancien d'OpenMX)
#     -fallow-argument-mismatch : gfortran >= 10 refuse les appels MPI "non types" d'ELPA (Fortran)
#     intrinseques SSE (Krylov.c) : <emmintrin.h> n'existe pas sur ARM ; OpenMX fournit
#        mimic_sse.h, active par une macro que l'on detecte automatiquement ci-dessous.
# =====================================================================
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/common/env_romeo.sh"
load_stack gnu
OPT=${1:-O3}
OMX=$SRC/openmx3.9
S=${OMX_SRC:-$OMX/source3.962}   # OMX_SRC=... pour compiler un autre dossier (test avec la 3.9 publique)
[ -d "$S" ] || { echo "Sources absentes : $S (voir common/fetch_sources.sh openmx)"; exit 1; }

# --- bibliotheques numeriques compilees par common/build_deps.slurm
[ -f "$DEPS/lib/libopenblas.a" ] || { echo "Lancer d'abord : sbatch -A $ACCOUNT common/build_deps.slurm"; exit 1; }
OPENBLAS=$DEPS; SCALAPACK=$DEPS; FFTW=$DEPS

# --- -mcpu accepte par ce GCC
MCPU=""
for c in neoverse-v2 neoverse-v1; do
    echo 'int main(){return 0;}' | gcc -mcpu=$c -x c - -o /dev/null 2>/dev/null && { MCPU="-mcpu=$c"; break; }
done
case $OPT in O3) OFLAGS="-O3 $MCPU" ;; O2) OFLAGS="-O2" ;; *) OFLAGS="$OPT" ;; esac

# --- macro qui active mimic_sse.h a la place de <emmintrin.h>
SSEDEF=""
guard=$(grep -B3 "#include <emmintrin.h>" "$S/Krylov.c" | grep -oE "#if(n)?def +[A-Za-z_0-9]+" | head -1 || true)
case "$guard" in
  "#ifdef "*)  SSEDEF="-D${guard#\#ifdef }" ;;   # ex. #ifdef nosse -> on definit nosse
  *) SSEDEF="" ;;                                # #ifndef __x86_64__ : rien a faire sur ARM
esac
echo "[openmx] garde SSE trouvee : '${guard:-aucune}' -> $SSEDEF ; flags : $OFLAGS"

INC="-I$FFTW/include -I$OPENBLAS/include"
LIBS="-L$SCALAPACK/lib -L$SCALAPACK/lib64 -lscalapack -L$OPENBLAS/lib -L$OPENBLAS/lib64 -lopenblas \
-L$FFTW/lib -L$FFTW/lib64 -lfftw3 -lgfortran -lmpi_mpifh -lm"

# --- makefile : on part toujours de l'original (makefile.orig) -> build reproductible
cd "$S"
[ -f makefile.orig ] || cp makefile makefile.orig
cp makefile.orig makefile
# remplace les lignes CC=, FC=, LIB= non commentees ; et l'edition de liens par $(FC)
sed -i -E "s|^CC *=.*|CC = mpicc $OFLAGS -fopenmp -fcommon $SSEDEF $INC|" makefile
sed -i -E "s|^FC *=.*|FC = mpif90 $OFLAGS -fopenmp -fallow-argument-mismatch|" makefile
sed -i -E "s|^LIB *=.*|LIB = $LIBS|" makefile
sed -i -E 's|\$\(CC\) +\$\(OBJS\) +\$\(LIB\) +-lm +-o +openmx|$(FC) $(OBJS) $(LIB) -lm -o openmx|' makefile
diff makefile.orig makefile > "$ROOT/OpenMX/build/makefile.diff" || true
echo "[openmx] differences avec l'original -> OpenMX/build/makefile.diff"

make clean >/dev/null 2>&1 || true
# Le makefile d'OpenMX n'est pas fait pour la compilation parallele : les modules Fortran d'ELPA
# (elpa2_compute_real.mod...) doivent etre compiles dans l'ordre. On compile d'abord en parallele
# (rapide, fait l'essentiel du C), puis on termine en serie, ce qui respecte l'ordre des modules.
# On ne compile que la cible "openmx" (le programme de calcul). "make all" construit aussi une
# vingtaine d'outils annexes (gcube2oned...) dont certains ne lient pas avec GCC recent
# ("DSO missing from command line" : -lm oublie) et qui ne servent pas a l'epreuve.
make -j "${NJOBS:-16}" openmx > make_parallel.log 2>&1 || echo "[openmx] passe parallele incomplete (normal), on termine en serie"
make openmx 2>&1 | tail -30
[ -x openmx ] || { echo "[openmx] ECHEC : pas d'executable openmx"; exit 1; }
mkdir -p ../work && cp openmx ../work/openmx
mkdir -p "$WORK/bin"
cp "$OMX/work/openmx" "$WORK/bin/openmx_$OPT"
{ echo "flags=$OFLAGS $SSEDEF"; echo "date=$(date -Is)"; gcc --version | head -1; mpicc --showme 2>/dev/null | head -1; } \
   > "$WORK/bin/openmx_$OPT.txt"
echo "[openmx] OK -> $WORK/bin/openmx_$OPT"
