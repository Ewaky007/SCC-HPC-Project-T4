# Journal de bord — HemeLB / HemePure

## Informations générales

- Projet : SCC — Application HemeLB (Simulation LBM Écoulement Sanguin)
- Machine : ROMEO
- Architecture : NVIDIA Grace Hopper GH200 (ARM Neoverse-V2 + GPU Hopper)
- Application : HemeLB / HemePure
- Responsable : Kévin William
- Contributors : Mathéo Brugnon & François Fabre
- Dépôt : SCC-HPC-Project-T4

---

# Phase 0 — Prise en main & Environnement sur ROMEO

## Objectif

Configurer l'environnement de calcul sur le supercalculateur ROMEO et résoudre les problèmes d'accès et d'outils de compilation pour puces ARM Grace.

## Récupération du code source

Commande :
```bash
git clone https://github.com/hemelb-emulator/hemelb.git
```

Résultat :
```text
Valide
```

## Résolution des accès Slurm & Allocation mémoire

### Problème rencontré : compte et mémoire non spécifiés
Lors de la tentative d'allocation interactive initiale :
```bash
salloc --constraint=armgpu --nodes=1 --ntasks-per-node=1 --time=01:00:00
```

Résultat :
```text
salloc: error: Account is missing: use option --account=<your_account>
salloc: error: Job submit/allocate failed: Invalid account or account/partition combination specified
```

### Vérification du compte actif
Commande :
```bash
sacctmgr show user kevwill format=User,DefaultAccount,Account
```

Résultat :
```text
      User    Def Acct     Account
---------- ---------- ----------
   kevwill    default
```

### Ajustement du salloc avec compte et mémoire
Commande :
```bash
salloc -A default --constraint=armgpu --mem=32G --nodes=1 --ntasks-per-node=1 --time=01:00:00
```

Résultat :
```bash
salloc: Granted job allocation 741015
salloc: Waiting for resource configuration
salloc: Nodes romeo-a052 are ready for job
```

Vérification sur le nœud d'exécution :
```bash
hostname
uname -m
```

Résultat :
```text
hostname : romeo-a052
uname -m : aarch64
```

---

# Phase 1 — Configuration des Outils et Compilateurs

## Vérification et installation des dépendances

### Recherche des modules CMake et NVHPC
Commande :
```bash
module avail cmake
module avail nvhpc
```

Résultat :
```text
------------------------ /opt/softwares/modulefiles ------------------------
nvhpc/nvhpc-byo-compiler/24.11   nvhpc/nvhpc-hpcx/24.11   nvhpc/nvhpc/24.11
nvhpc/nvhpc-hpcx-cuda12/24.11    nvhpc/nvhpc-nompi/24.11
```

Aucun module `cmake` natif disponible dans l'environnement standard.

### Installation locale de CMake (3.28.3 aarch64)
Commande :
```bash
mkdir -p $HOME/tools && cd $HOME/tools
wget https://github.com/Kitware/CMake/releases/download/v3.28.3/cmake-3.28.3-linux-aarch64.tar.gz
tar -zxvf cmake-3.28.3-linux-aarch64.tar.gz
export PATH=$HOME/tools/cmake-3.28.3-linux-aarch64/bin:$PATH
cmake --version
```

Résultat :
```text
cmake version 3.28.3
CMake suite maintained and supported by Kitware (kitware.com/cmake).
```

---

# Phase 2 — Compilation CPU (Baseline ARM Grace)

## Configuration du script Slurm de compilation (`compile_hemelb.sh`)

Commande :
```bash
cat << 'EOF' > compile_hemelb.sh
#!/bin/bash
#SBATCH --job-name=compile_hemelb
#SBATCH --account=default
#SBATCH --constraint=armgpu
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=1
#SBATCH --cpus-per-task=16
#SBATCH --mem=32G
#SBATCH --time=00:30:00
#SBATCH --output=compile_%j.log

set -e

module purge
module load nvhpc/nvhpc-hpcx-cuda12/24.11

export PATH=$HOME/tools/cmake-3.28.3-linux-aarch64/bin:$PATH

BUILD_DIR="build_cpu"
INSTALL_DIR="$(pwd)/install_cpu"

rm -rf $BUILD_DIR
mkdir -p $BUILD_DIR

cd $BUILD_DIR

cmake ../hemelb \
    -DCMAKE_C_COMPILER=mpicc \
    -DCMAKE_CXX_COMPILER=mpicxx \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_CXX_FLAGS="-mcpu=neoverse-v2 -O3" \
    -DHEMELB_USE_GPU=OFF \
    -DCMAKE_INSTALL_PREFIX="$INSTALL_DIR"

make -j 16
make install
EOF
```

## Soumission et Analyse des Logs

Commande :
```bash
sbatch compile_hemelb.sh
tail -f compile_741028.log
```

Résultat :
```text
-- Detecting CXX compile features - done
-- Found Git: /usr/bin/git (found version "2.47.3")
-- Found MPI_C: /gpfs/app/2025/manual_install/nvhpc/24.11/Linux_aarch64/24.11/comm_libs/12.6/hpcx/hpcx-2.20/ompi/bin/mpicc (found version "3.1")
-- Found MPI_CXX: /gpfs/app/2025/manual_install/nvhpc/24.11/Linux_aarch64/24.11/comm_libs/12.6/hpcx/hpcx-2.20/ompi/bin/mpicxx (found version "3.1")
-- Found MPI: TRUE (found version "3.1")
CMake Error at /usr/share/cmake/Modules/FindPackageHandleStandardArgs.cmake:230 (message):
  Could NOT find TinyXML (missing: TINYXML_INCLUDE_DIR TINYXML_LIBRARIES)
```

## Résolution des Dépendances (TinyXML)

Installation de TinyXML dans le répertoire `$HOME/tools` :
```bash
cd $HOME/tools
git clone https://github.com/cjh/tinyxml.git
cd tinyxml
make
```

Intégration du chemin TinyXML dans `compile_hemelb.sh` via `-DCMAKE_PREFIX_PATH` puis nouvelle compilation.
---

# Phase 3 — Correction : mauvais dépôt (09/11/2026)

## Diagnostic

L'erreur `Could NOT find TinyXML` venait du dépôt cloné : `hemelb-emulator/hemelb` est le HemeLB « complet », qui attend ses dépendances installées sur le système. L'épreuve impose la variante **HemePure** :

- CPU : `https://github.com/UCL-CCS/HemePure`
- GPU : `https://github.com/UCL-CCS/HemePure-GPU` (branche `HIP-CUDA-ROCM_SL`)

HemePure embarque TinyXML, ParMETIS, ctemplate et les en-têtes Boost dans `dep/` : on compile d'abord `dep/` (une fois), puis `src/`.

## Points relevés dans le code avant de compiler

| Constat | Fichier | Conséquence sur ROMEO |
|---|---|---|
| `HEMELB_USE_SSE3=ON` par défaut, ajoute `-msse3` | `HemePure/src/CMakeLists.txt` | GCC aarch64 refuse `-msse3` → `-DHEMELB_USE_SSE3=OFF -DHEMELB_USE_AVX2=OFF` |
| `HEMELB_USE_VELOCITY_WEIGHTS_FILE=ON` par défaut (GPU) | `HemePure-GPU/src/CMakeLists.txt` | `OFF` : conditions en pression, pas de fichier de vitesses |
| Entrée/sortie par défaut `NASHZEROTHORDERPRESSUREIOLET` | les deux | conforme à la consigne (pression/pression), forcé explicitement |
| Le rang 0 ne calcule pas ; rang *r* → GPU `(r-1) % nGPU` | `HemePure-GPU/src/SimulationMaster.cu` | lancer 4N+1 rangs pour utiliser les 4N GPU |
| Boost 1.83 téléchargé depuis internet par `dep/CMakeLists.txt` | les deux | pré-téléchargé sur le login dans `dep/src/` |
| Timer « Simulation total » dans `report.txt` | `reporting/Timers.h` | base du calcul des MLUPS hors pré/post-traitement |

## Scripts mis en place

- `HemeLB/build/build_hemepure.sh` + `build.slurm` : variantes `cpu-vec` (-O3), `cpu-novec` (-O3 -fno-tree-vectorize), `gpu` (CUDA sm_90), `hemextract`.
- `HemeLB/jobs/run_hemelb.slurm` : un run (CPU ou GPU), dossier unique par run, vérification de validité.
- `HemeLB/jobs/campaign.sh` : phases `test`, `probe`, `cpu`, `gpu`, `profile`, `best`.
- `HemeLB/tools/parse_hemelb.py`, `make_figures.py`, `HemeLB/visu/plot_hemextract.py`.

## Prochaines étapes

1. `sbatch HemeLB/build/build.slurm` → vérifier les 4 exécutables dans `~/scc_t4/bin/`.
2. `campaign.sh test` (Bifurcation) → `status.txt` = VALID en CPU et GPU.
3. `campaign.sh probe` → temps par pas, choix de `STUDY_STEPS`.
4. Phases `cpu`, `gpu`, `profile`, `best`, puis figures et README.

---

# Phase 4 — Compilation et premiers runs sur ROMEO (9-10/11/2026)

## Compilation

- `cpu-vec`, `cpu-novec` et `gpu` compilés sur nœud GH200 ; GCC 11.5 accepte `-mcpu=neoverse-v2`.
- **MPI :** le HPC-X de NVHPC 24.11 bloque au démarrage (`mlx5dv_create_cq failed`, `Hcol library init failed`). `common/test_mpi.slurm` (programme MPI minimal, 72 rangs sur 1 nœud puis 8 rangs sur 2 nœuds) compare 4 piles : HPC-X tel quel ❌, HPC-X sans hcoll ❌, `openmpi/aarch64/4.1.7-cuda` ✅, `openmpi/aarch64/4.1.7` ✅. HemeLB passe sur `openmpi/aarch64/4.1.7-cuda` + `cuda/12.6`, recompilé avec ses dépendances.
- **GPU, compilation :** `fatal error: mpi.h` dans les `.cu` → chemins MPI donnés à nvcc (`mpicc --showme:incdirs`, `CPATH` + `CMAKE_CUDA_FLAGS`).

## Validation

| Cas | Mode | Résultat |
|---|---|---|
| Bifurcation (HemePure CPU, 197 431 sites, 4 500 pas) | CPU 72 rangs | VALID, 370 MLUPS |
| Bifurcation hires (HemePure-GPU, 2 010 048 sites, 1 000 pas) | GPU 4 | VALID, 5 128 MLUPS |
| Aneurysm-VIRTUAL (49 484 674 sites, 1 000 pas) | GPU 4 | VALID, 12 920 MLUPS |
| Aneurysm-VIRTUAL (1 000 pas) | CPU 288 rangs | VALID, 1 375 MLUPS |

Entrées officielles trouvées dans `/gpfs/projet/r260084/HemeLB/` (`input_PP.xml` copié en `input.xml`). Le cas a 50 000 pas, le `<monitoring>` actif, des coupes `ANUplane1..5` tous les 5 000 pas.

## Problèmes résolus pendant les runs

1. **GPU, segmentation fault dans `InitialiseNeighbourLookup`** : cette fonction est parallélisée en OpenMP dans la seule version GPU ; avec 72 threads par rang elle plante → `OMP_NUM_THREADS=1`.
2. **GPU, `process_vm_readv ... Bad address`** au premier échange : MPI CUDA-aware non supporté par l'UCX du système → recompilation avec `HEMELB_CUDA_AWARE_MPI=OFF`.
3. **CPU 288 rangs/nœud** : UCX n'arrive pas à ouvrir la carte IB pour 288 processus (`dc` puis `ud` : `Cannot allocate memory`) → `--mca pml ob1 --mca btl self,vader,tcp`.
4. **GPU 4 nœuds, blocage après le pas 10 200** (même sans aucune sortie, sur des nœuds différents) : lecture de `net/PhasedBroadcastRegular.h`, ligne 120 : `if(this->mSimState->GetTimeStep() % 10000 == 0)`. Le vérificateur d'incompressibilité fait circuler ses messages dans un arbre (10 enfants par nœud) ; au-delà de ~11 rangs l'arbre a 2 niveaux, l'échange s'étale sur plusieurs pas mais n'est traité qu'au pas 10 000 → blocage. Test sans `<monitoring>` sur 4 nœuds : VALID en 70 s. → runs GPU sans monitoring par défaut.
5. Avertissement UCX sur certains nœuds (2 ports IB sur 4 inactifs) → `UCX_NET_DEVICES=mlx5_0:1` pour les runs GPU.
6. `sbatch --export` n'accepte pas d'espace dans une valeur (`--output-factor 0.1`) → `--output-factor=0.1`.

## Campagnes (lancées le 10/11, analysées le 06/12)

- GPU (50 000 pas) : 15 runs valides sur 16. Scalabilité 12 496 / 24 257 / 43 947 MLUPS sur 1 / 2 / 4 nœuds (efficacité 97 % et 88 %). Le run à 1 seul GPU échoue (rc=139).
- CPU (5 000 pas) : tous valides, mais 2 nœuds n'apportent rien (1 398 MLUPS) et 4 nœuds sont 6× plus lents (238 MLUPS).

---

# Phase 5 — Correction du CPU multi-nœuds (06/12/2026)

- Cause : avec `btl tcp`, Open MPI utilise toutes les interfaces, y compris l'Ethernet d'administration (`enP23s23`) → `--mca btl_tcp_if_include ibp3s0` (IP sur InfiniBand).
- Anciens runs CPU déplacés dans `runs/hemelb_old_tcp/` (gardés comme preuve du problème) ; scalabilité, monitoring et vectorisation relancés sur 1, 2 et 4 nœuds.

## Prochaines étapes

1. Résultats CPU relancés → README §6.2 et §6.3.
2. Profils MPI (`campaign.sh profile`) : 4 puis 2 nœuds, CPU et GPU.
3. Meilleur run (GPU 4 nœuds, 50 000 pas) dans `results/best/` + visualisation des coupes `ANUplane`.

---

# Phase 6 — Résultats finaux, profils et visualisation (06/12/2026)

- CPU sur nœuds imposés (a057 ; a[049-050,053,057]) : 1 352 / 2 561 / 4 804 MLUPS sur 1 / 2 / 4 nœuds (efficacité 95 % et 89 %). Vectorisation sans effet (code limité par la mémoire), monitoring −14 % sur 1 nœud.
- Meilleur run : GPU 4 nœuds, cas officiel complet, **42 586 MLUPS** (job 851774 ; 41 936 sur un second run identique).
- Profils MPI (libmpiprof) CPU et GPU sur 2 et 4 nœuds : échanges de halo `Isend/Irecv/Waitall` partout ; sur CPU, `MPI_File_open` (initialisation collective) coûte 53 à 66 s par rang ; sur GPU, le temps dans `MPI_Waitall` est surtout le CPU qui attend le GPU. Surcoût du profilage : 0 à 5 %.
- Soumission avec `--wrap` refusée sans `--mem` → ajouté `--mem=16G`.
- Visualisation : `hemeXtract` ne compile pas sur ROMEO (`rpc/xdr.h` absent, pas de `pip` pour numpy) → coupes rapatriées et traitées hors de ROMEO. `plot_hemextract.py` corrigé (positions en mètres → mailles, choix automatique du plan) ; nouveau `summary_figure.py`. Le cas couvre un cycle cardiaque (0,8 s) ; le sang stagne dans le dôme de l'anévrisme.
- Figures de performance et `tables.md` générées ; README sections 6 à 9 complétées. **HemeLB terminé.**
