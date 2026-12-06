# HemeLB (HemePure) — trinôme T4

- **Responsable :** Kévin William — **Contributeurs :** François Fabre, Mathéo Brugnon
- **Épreuve :** HemeLB ISC26 (application GPU), cas officiel **Aneurysm-VIRTUAL** (49 484 674 sites fluides, 50 000 pas), entraînement sur **Bifurcation-TINY**
- **Machine :** ROMEO, nœuds GH200 (`--constraint=armgpu`) : 4 × (Grace 72 cœurs Neoverse-V2 + H100 96 Go) par nœud, 4 × 200 Gb/s InfiniBand
- **Métrique :** MLUPS (millions de mises à jour de sites fluides par seconde), au total et par cœur / par GPU

## 1. Ce que fait le code

HemeLB simule l'écoulement sanguin dans une géométrie vasculaire 3D avec la méthode de Boltzmann sur réseau (LBM, réseau D3Q19). Chaque pas de temps met à jour tous les sites fluides (collision + propagation vers les 18 voisins), puis échange les sites de bord avec les rangs voisins (MPI point à point). L'épreuve impose la variante **HemePure** :

| Version | Dépôt | Exécutable |
|---|---|---|
| CPU | `UCL-CCS/HemePure` | `hemepure` |
| GPU (CUDA) | `UCL-CCS/HemePure-GPU`, branche `HIP-CUDA-ROCM_SL` | `hemepure_gpu` |

Les commits exacts utilisés sont notés automatiquement dans `$WORK/bin/hemepure_<variante>.txt` au moment du build.

## 2. Compilation reproductible

```bash
bash common/fetch_sources.sh hemelb                      # login : sources + boost 1.83
sbatch -A r260084 HemeLB/build/build.slurm cpu-vec       # nœud ARM
sbatch -A r260084 HemeLB/build/build.slurm cpu-novec
sbatch -A r260084 HemeLB/build/build.slurm gpu
```

`HemeLB/build/build_hemepure.sh` reconstruit tout à partir de zéro (dossier de build effacé à chaque fois). Les choix et leurs raisons :

| Option | Valeur | Pourquoi |
|---|---|---|
| `HEMELB_INLET_BOUNDARY` / `OUTLET` | `NASHZEROTHORDERPRESSUREIOLET` | imposé : pression en entrée **et** en sortie |
| `HEMELB_WALL_INLET/OUTLET_BOUNDARY` (GPU) | `NASHZEROTHORDERPRESSURESBB` | la version GPU ne gère que le bounce-back simple |
| `HEMELB_USE_VELOCITY_WEIGHTS_FILE` | `OFF` | activé par défaut dans la version GPU ; inutile en pression/pression |
| `HEMELB_USE_SSE3`, `HEMELB_USE_AVX2` | `OFF` | intrinsèques x86 : `-msse3` fait échouer GCC aarch64 |
| Optimisation CPU | `-O3 -mcpu=neoverse-v2` | GCC 11.5 de ROMEO reconnaît bien Neoverse-V2 (testé par le script) |
| Variante « sans vectorisation » | `-O3 -mcpu=neoverse-v2 -fno-tree-vectorize` | remplace la comparaison SSE3/AVX2 de la consigne Iris |
| GPU | `HEMELB_GPU_BACKEND=CUDA`, `CMAKE_CUDA_ARCHITECTURES=90` (nvcc CUDA 12.6) | Hopper = sm_90 |
| MPI CUDA-aware | `HEMELB_CUDA_AWARE_MPI=OFF` | l'UCX du système ne reconnaît pas la mémoire GPU (voir §3) |
| MPI | module `openmpi/aarch64/4.1.7-cuda` + `cuda/12.6`, GCC derrière `mpicc`/`mpicxx` | le HPC-X fourni avec NVHPC ne fonctionne pas sur ROMEO (voir §3) |
| `mpi.h` pour nvcc | `-DCMAKE_CUDA_FLAGS="-I$(mpicc --showme:incdirs)"` | `nvcc` ne connaît pas le chemin de MPI, seul `mpicc` le connaît |

## 3. Adaptations à ROMEO (problèmes rencontrés et solutions)

C'est la partie qui a demandé le plus de travail. Chaque problème a été diagnostiqué à partir des logs, puis contourné dans les scripts :

| # | Symptôme | Cause | Solution |
|---|---|---|---|
| 1 | `Could NOT find TinyXML` | mauvais dépôt (`hemelb-emulator/hemelb`) | HemePure, qui embarque ses dépendances dans `dep/` |
| 2 | MPI bloqué au démarrage, `mlx5dv_create_cq failed`, `Hcol library init failed` | l'UCX/HCOLL embarqué dans HPC-X (NVHPC 24.11) est incompatible avec le pilote réseau de ROMEO | `common/test_mpi.slurm` compare 4 MPI ; on retient `openmpi/aarch64/4.1.7-cuda` (seul MPI CUDA OK sur 1 et 2 nœuds) |
| 3 | GPU : `fatal error: mpi.h: No such file` | `nvcc` compile les `.cu` sans les chemins de MPI | chemins passés via `mpicc --showme:incdirs` |
| 4 | GPU : segmentation fault dans `InitialiseNeighbourLookup` | OpenMP dans cette fonction (version GPU seulement) avec 72 threads par rang | `OMP_NUM_THREADS=1` (OpenMP ne sert qu'à l'initialisation) |
| 5 | GPU : `process_vm_readv ... Bad address` au premier échange | MPI CUDA-aware : l'UCX système traite les pointeurs GPU comme de la mémoire CPU | `HEMELB_CUDA_AWARE_MPI=OFF` (copie GPU→CPU par HemeLB avant l'envoi) |
| 6 | CPU 288 rangs/nœud : `mlx5dv_create_qp failed: Cannot allocate memory` (transports `dc` puis `ud`) | la carte IB n'accepte pas 288 processus qui l'ouvrent chacun | transport interne d'Open MPI : `--mca pml ob1 --mca btl self,vader,tcp` |
| 7 | CPU multi-nœuds 6× plus lent sur 4 nœuds qu'1 nœud | `tcp` utilise aussi l'Ethernet d'administration | `--mca btl_tcp_if_include ibp3s0` (IP sur InfiniBand) |
| 8 | GPU 4 nœuds : blocage net après le pas 10 200 | **bug HemePure-GPU** : `net/PhasedBroadcastRegular.h` ne traite les messages du vérificateur d'incompressibilité qu'au pas `% 10000 == 0`. Avec plus de ~11 rangs, l'arbre de réduction (10 enfants par nœud) a deux niveaux, l'échange s'étale sur plusieurs pas et reste bloqué | runs GPU **sans `<monitoring>`** (`GPU_MONITORING=0` par défaut dans le script) |
| 9 | GPU 4 nœuds : avertissement `mlx5_2, mlx5_3 not available` sur certains nœuds | nœuds dont 2 ports IB sur 4 sont inactifs | `UCX_NET_DEVICES=mlx5_0:1` |

## 4. Exécution

Un seul script Slurm sert à tous les runs, `HemeLB/jobs/run_hemelb.slurm`, piloté par des variables (`MODE`, `BUILD`, `RPN`, `EXTRA`, `XMLOPTS`, `STEPS`, `PROFILE`, `TAG`). Les expériences sont soumises par phase :

```bash
bash HemeLB/jobs/campaign.sh test                    # Bifurcation CPU + GPU (vérifier la chaîne)
bash HemeLB/jobs/campaign.sh gpu                     # 16 jobs : scalabilité, fréquence d'écriture, placement, 1-2 GPU
STUDY_STEPS=5000 bash HemeLB/jobs/campaign.sh cpu    # 12 jobs : scalabilité, rangs MPI, monitoring, vectorisation
bash HemeLB/jobs/campaign.sh profile                 # profils MPI 4 et 2 nœuds, CPU et GPU
```

- **CPU :** 1 rang MPI par cœur, répartis également sur les 4 Grace (`--map-by ppr:72:socket --bind-to core`). Études CPU sur **5 000 pas** (un run à 36 rangs sur 50 000 pas prendrait plus de 2 h) ; les MLUPS restent comparables car tous les runs CPU ont le même nombre de pas.
- **GPU :** 1 rang par GPU, **50 000 pas** (cas officiel complet). Dans HemePure-GPU, **le rang 0 ne calcule pas** (il coordonne) et le rang *r* prend le GPU `(r-1) % 4` (`SimulationMaster.cu`). On lance donc **4N+1 rangs** (le 1er nœud reçoit 5 rangs) pour que les 4N GPU calculent, et `gpu_bind.sh` épingle chaque rang sur les 72 cœurs du Grace collé à son GPU.
- HemePure refuse de démarrer si `results/` existe : chaque run a son propre dossier `$RUNS/hemelb/<tag>_<mode>_<build>_N<n>_np<np>_<jobid>/`.
- **Validité** (écrite dans `status.txt`) : `report.txt` existe, « Ran for X steps of an intended X », aucune ligne `unstable` / `violated`.

## 5. Mesure de la performance

`HemeLB/tools/parse_hemelb.py` lit `results/report.txt` :

MLUPS = Σ(sites fluides des rangs) × pas / temps du timer **« Simulation total »** (colonne MAX) / 10⁶

Ce timer exclut la lecture de la géométrie (163 Mo), la décomposition et les écritures finales : pré- et post-traitement sont exclus comme demandé. « Par cœur / par GPU » = divisé par le nombre de rangs qui ont des sites fluides (le rang 0 n'en a pas).

```bash
python3 HemeLB/tools/parse_hemelb.py --scan $HOME/scc_t4/runs/hemelb --csv HemeLB/results/hemelb_runs.csv
python3 HemeLB/tools/make_figures.py HemeLB/results/hemelb_runs.csv HemeLB/results/
```

## 6. Résultats (Aneurysm-VIRTUAL)

### 6.1 Scalabilité GPU (50 000 pas, sans monitoring)

| Nœuds | GPU | MLUPS total | MLUPS / GPU | Accélération | Efficacité | Temps de simulation |
|---|---|---|---|---|---|---|
| 1 | 4 | 12 496 | 3 124 | 1,00 | 100 % | 198 s |
| 2 | 8 | 24 257 | 3 032 | 1,94 | 97 % | 102 s |
| 4 | 16 | **43 947** | 2 747 | 3,52 | 88 % | 56 s |

Intra-nœud : 2 GPU → 6 360 MLUPS (3 180 / GPU), 4 GPU → 12 496 MLUPS, soit ×1,96. Le run à 1 GPU échoue (segmentation fault) : HemePure-GPU ne semble pas gérer un seul rang de calcul.

L'efficacité baisse à 4 nœuds : chaque GPU n'a plus que ~3 M de sites, le calcul d'un pas devient assez court pour que les échanges de halo (passés par le CPU, MPI non CUDA-aware) ne soient plus masqués.

### 6.2 Scalabilité CPU (5 000 pas)

| Nœuds | Cœurs | MLUPS total | MLUPS / cœur |
|---|---|---|---|
| 1 | 288 | 1 359 | 4,74 |
| 2 | 576 | _à remplir (relance avec `ibp3s0`)_ | |
| 4 | 1 152 | _à remplir (relance avec `ibp3s0`)_ | |

Sur 1 nœud, **le GPU est 9,2 × plus rapide que le CPU** (12 496 contre 1 359 MLUPS).

### 6.3 Leviers d'optimisation (consigne commune n°3)

| Levier | Expérience (`TAG`) | Résultat |
|---|---|---|
| Placement MPI/GPU | `extra0` : 4N rangs (un GPU inactif) vs 4N+1 | 4N+1 : **+26 %** sur 1 nœud (12 496 vs 9 897), +7 % sur 4 nœuds (43 947 vs 41 237) |
| Répartition MPI (CPU, 1 nœud) | `ranks` : 36 / 72 / 144 / 288 rangs | MLUPS/cœur : 8,9 / **10,4** / 8,4 / 4,7 — total : 312 / 741 / 1 201 / 1 359 |
| Paramètre : fréquence d'écriture (GPU) | `outfreq_*` : `period` × 0,1 / × 10 / aucune | voir 6.4 : écrire 10× plus souvent coûte −33 à −38 % |
| Paramètre : monitoring | `monitoring` (CPU), runs avec/sans (GPU) | GPU : −2,5 % avec monitoring (1 nœud : 12 188 vs 12 496). CPU : _à confirmer après relance_ |
| Compilateur : vectorisation | `vec` : `-O3` vs `-fno-tree-vectorize` | aucune différence mesurable sur 1 nœud (1 359 vs 1 398, dans le bruit de ±5 %) |

### 6.4 Effet de la fréquence d'écriture (GPU, MLUPS)

| Écriture | 1 nœud | 2 nœuds | 4 nœuds |
|---|---|---|---|
| 10× plus souvent | 7 805 (−38 %) | 15 860 (−35 %) | 29 632 (−33 %) |
| référence (fichier officiel) | 12 496 | 24 257 | 43 947 |
| 10× moins souvent | 13 231 (+6 %) | 25 587 (+5 %) | 48 514 (+10 %) |
| aucune | 13 595 (+9 %) | 26 017 (+7 %) | 45 068 (+3 %) |

### 6.5 Analyse

- **Écritures :** sur GPU, un pas de temps prend ~4 ms (1 nœud). Chaque écriture rapatrie les données du GPU vers le CPU puis les écrit en MPI-IO : avec des coupes tous les 500 pas au lieu de 5 000, l'I/O devient une part importante du temps total. Le cas officiel écrit déjà peu (coupes tous les 5 000 pas) : le gain en supprimant les sorties reste faible (+3 à +9 %).
- **Rangs MPI (CPU) :** au-delà de 72 rangs par nœud, chaque cœur va moins vite. Le code LBM fait peu de calcul par octet lu : à 288 rangs, la bande passante mémoire des Grace est saturée. Le meilleur total reste à 288 rangs, mais l'efficacité par cœur est 2× meilleure à 72.
- **Vectorisation :** même raison, le code est limité par la mémoire et non par le calcul ; vectoriser ne change presque rien.
- **Placement GPU :** laisser le rang 0 (coordinateur, sans calcul) sur un GPU revient à perdre 1 GPU sur 4 du premier nœud, d'où les +26 % sur 1 nœud et un effet dilué à 4 nœuds.

Figures : `results/scaling_cpu_gpu.png`, `results/effects.png` ; chiffres : `results/hemelb_runs.csv`, `results/tables.md`.

## 7. Profil MPI (4 puis 2 nœuds, CPU et GPU)

Outil : `common/mpiprof` (bibliothèque PMPI maison, préchargée avec `LD_PRELOAD`, aucune recompilation). Elle compte les appels et mesure le temps de chaque fonction MPI, rang par rang. `mpiprof_report.py` sort le top 3 **avec et sans le rang 0**.

| Configuration | Top 3 en nombre d'appels | Top 3 en temps | % du temps dans MPI |
|---|---|---|---|
| CPU 4 nœuds | _à remplir_ | _à remplir_ | _à remplir_ |
| CPU 2 nœuds | _à remplir_ | _à remplir_ | _à remplir_ |
| GPU 4 nœuds | _à remplir_ | _à remplir_ | _à remplir_ |
| GPU 2 nœuds | _à remplir_ | _à remplir_ | _à remplir_ |

## 8. Visualisation

Le cas officiel écrit 5 coupes de l'anévrisme (`ANUplane1..5.dat`) tous les 5 000 pas.

```bash
$HOME/scc_t4/bin/hemeXtract -X results/Extracted/ANUplane1.dat > plane1.txt       # binaire -> texte
python3 HemeLB/visu/plot_hemextract.py plane1.txt --out HemeLB/results/visu --plane xz   # PNG + GIF
```

`plot_hemextract.py` affiche |v| pour chaque pas écrit et assemble un GIF animé (pas de ffmpeg sur ROMEO).

## 9. Fichiers rendus (meilleur run uniquement)

`results/best/` : `input.xml`, `run.log` (sortie standard), `report.txt`, `meta.txt` ; `results/` : CSV, tableaux et figures ; `results/profile_*` : synthèses MPI. Pas de binaires ni de fichiers `.dat` volumineux.

## 10. Difficulté principale

Faire tourner sur les GH200 de ROMEO un code pensé pour x86 et pour des nœuds à 1 GPU : changer de pile MPI (HPC-X inutilisable), renoncer au MPI CUDA-aware, contourner les limites de l'UCX à 288 rangs par nœud, et identifier dans le code source de HemePure-GPU un bug qui bloque la simulation au-delà de 11 rangs quand le monitoring est actif.
