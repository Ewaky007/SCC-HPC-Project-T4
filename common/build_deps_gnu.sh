#!/bin/bash
# =====================================================================
# common/build_deps_gnu.sh  --  bibliotheques numeriques compilees par nous (sans spack, sans root)
# =====================================================================
# Pourquoi ?  On ne peut pas compter sur spack/modules pour ScaLAPACK, FFTW, OpenBLAS sur
# ROMEO ARM. On les compile une fois pour toutes dans $WORK/deps, avec le MEME MPI
# (module openmpi/gnu/4.1.7) que OpenMX et HPL -> aucun melange de versions MPI.
#
#   OpenBLAS 0.3.28  : BLAS + LAPACK optimises (cible NEOVERSEV2), version sequentielle
#   ScaLAPACK 2.2.2  : algebre lineaire distribuee (MPI) pour OpenMX
#   FFTW 3.3.10      : FFT pour OpenMX
#
# Usage :  sbatch -A r260084 common/build_deps.slurm     (~15-20 min, une seule fois)
# =====================================================================
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/common/env_romeo.sh"
load_stack gnu
D=$WORK/deps; B=$WORK/build/deps; mkdir -p "$D" "$B"; cd "$B"
J=${NJOBS:-32}

# --- OpenBLAS (pas de MPI) ------------------------------------------------------
if [ ! -f "$D/lib/libopenblas.a" ]; then
    [ -d OpenBLAS-0.3.28 ] || { wget -q https://github.com/OpenMathLib/OpenBLAS/releases/download/v0.3.28/OpenBLAS-0.3.28.tar.gz && tar xf OpenBLAS-0.3.28.tar.gz; }
    cd OpenBLAS-0.3.28
    # USE_OPENMP=0 USE_THREAD=0 : 1 rang MPI = 1 coeur ; NEOVERSEV2 = noyaux optimises Grace
    # (si cette cible n'est pas reconnue, OpenBLAS retombe sur ARMV8 : plus lent mais correct)
    make -j $J TARGET=NEOVERSEV2 USE_OPENMP=0 USE_THREAD=0 NUM_THREADS=1 CC=gcc FC=gfortran \
         > ../openblas_build.log 2>&1 || make -j $J TARGET=ARMV8 USE_OPENMP=0 USE_THREAD=0 CC=gcc FC=gfortran
    make PREFIX="$D" install > /dev/null
    cd "$B"
    echo "[deps] OpenBLAS OK"
fi

# --- ScaLAPACK (MPI : compile avec mpicc/mpif90 de openmpi/gnu/4.1.7) -------------
if [ ! -f "$D/lib/libscalapack.a" ] && [ ! -f "$D/lib64/libscalapack.a" ]; then
    [ -d scalapack-2.2.2 ] || { wget -q https://github.com/Reference-ScaLAPACK/scalapack/archive/refs/tags/v2.2.2.tar.gz -O scalapack-2.2.2.tar.gz && tar xf scalapack-2.2.2.tar.gz; }
    rm -rf scalapack-build && mkdir scalapack-build && cd scalapack-build
    cmake ../scalapack-2.2.2 -DCMAKE_INSTALL_PREFIX="$D" -DCMAKE_BUILD_TYPE=Release \
          -DCMAKE_C_COMPILER=mpicc -DCMAKE_Fortran_COMPILER=mpif90 \
          -DCMAKE_Fortran_FLAGS="-O2 -fallow-argument-mismatch" -DCMAKE_C_FLAGS="-O2 -Wno-implicit-function-declaration" \
          -DBLAS_LIBRARIES="$D/lib/libopenblas.a" -DLAPACK_LIBRARIES="$D/lib/libopenblas.a" \
          -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF -DCMAKE_POLICY_VERSION_MINIMUM=3.5 > ../scalapack_cfg.log
    make -j $J > ../scalapack_build.log 2>&1 && make install > /dev/null
    cd "$B"
    echo "[deps] ScaLAPACK OK"
fi

# --- FFTW 3 (double precision, serie + OpenMP) --------------------------------------
if [ ! -f "$D/lib/libfftw3.a" ]; then
    [ -d fftw-3.3.10 ] || { wget -q https://www.fftw.org/fftw-3.3.10.tar.gz && tar xf fftw-3.3.10.tar.gz; }
    cd fftw-3.3.10
    ./configure --prefix="$D" --enable-openmp --enable-neon CC=gcc CFLAGS="-O3" > ../fftw_cfg.log 2>&1 \
      || ./configure --prefix="$D" --enable-openmp CC=gcc CFLAGS="-O3" > ../fftw_cfg.log 2>&1
    make -j $J > ../fftw_build.log 2>&1 && make install > /dev/null
    cd "$B"
    echo "[deps] FFTW OK"
fi

ls "$D/lib" "$D/lib64" 2>/dev/null | grep -E "openblas|scalapack|fftw3" | sort -u
echo "[deps] tout est dans $D"
