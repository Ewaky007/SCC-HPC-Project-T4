#!/bin/bash
# OpenBLAS 0.3.28 (cible NEOVERSEV2, sequentiel), ScaLAPACK 2.2.2 (MPI), FFTW 3.3.10
# compiles une fois dans $WORK/deps avec le meme MPI (openmpi/gnu/4.1.7) qu'OpenMX et HPL.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/common/env_romeo.sh"
load_stack gnu
D=$WORK/deps; B=$WORK/build/deps; mkdir -p "$D" "$B"; cd "$B"
J=${NJOBS:-32}
if [ ! -f "$D/lib/libopenblas.a" ]; then
    [ -d OpenBLAS-0.3.28 ] || { curl -sSLO https://github.com/OpenMathLib/OpenBLAS/releases/download/v0.3.28/OpenBLAS-0.3.28.tar.gz && tar xf OpenBLAS-0.3.28.tar.gz; }
    cd OpenBLAS-0.3.28
    make -j $J TARGET=NEOVERSEV2 USE_OPENMP=0 USE_THREAD=0 NUM_THREADS=1 CC=gcc FC=gfortran \
         > ../openblas_build.log 2>&1 || make -j $J TARGET=ARMV8 USE_OPENMP=0 USE_THREAD=0 CC=gcc FC=gfortran
    make PREFIX="$D" install > /dev/null
    cd "$B"; echo "[deps] OpenBLAS OK"
fi
if [ ! -f "$D/lib/libscalapack.a" ] && [ ! -f "$D/lib64/libscalapack.a" ]; then
    [ -d scalapack-2.2.2 ] || { curl -sSL -o scalapack-2.2.2.tar.gz https://github.com/Reference-ScaLAPACK/scalapack/archive/refs/tags/v2.2.2.tar.gz && tar xf scalapack-2.2.2.tar.gz; }
    rm -rf scalapack-build && mkdir scalapack-build && cd scalapack-build
    cmake ../scalapack-2.2.2 -DCMAKE_INSTALL_PREFIX="$D" -DCMAKE_BUILD_TYPE=Release \
          -DCMAKE_C_COMPILER=mpicc -DCMAKE_Fortran_COMPILER=mpif90 \
          -DCMAKE_Fortran_FLAGS="-O2 -fallow-argument-mismatch" -DCMAKE_C_FLAGS="-O2 -Wno-implicit-function-declaration" \
          -DBLAS_LIBRARIES="$D/lib/libopenblas.a" -DLAPACK_LIBRARIES="$D/lib/libopenblas.a" \
          -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF -DCMAKE_POLICY_VERSION_MINIMUM=3.5 > ../scalapack_cfg.log
    make -j $J > ../scalapack_build.log 2>&1 && make install > /dev/null
    cd "$B"; echo "[deps] ScaLAPACK OK"
fi
if [ ! -f "$D/lib/libfftw3.a" ]; then
    [ -d fftw-3.3.10 ] || { curl -sSLO https://www.fftw.org/fftw-3.3.10.tar.gz && tar xf fftw-3.3.10.tar.gz; }
    cd fftw-3.3.10
    ./configure --prefix="$D" --enable-openmp --enable-neon CC=gcc CFLAGS="-O3" > ../fftw_cfg.log 2>&1 \
      || ./configure --prefix="$D" --enable-openmp CC=gcc CFLAGS="-O3" > ../fftw_cfg.log 2>&1
    make -j $J > ../fftw_build.log 2>&1 && make install > /dev/null
    cd "$B"; echo "[deps] FFTW OK"
fi
ls "$D/lib" "$D/lib64" 2>/dev/null | grep -E "openblas|scalapack|fftw3" | sort -u
echo "[deps] tout est dans $D"
