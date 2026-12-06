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

**Meilleur run (cas officiel complet, 4 nœuds, 16 GPU) : 42 586 MLUPS** (job 851774, 58,1 s de simulation, valide) ; un second run identique donne 41 936 MLUPS (−1,5 %). Les 43 947 MLUPS du tableau viennent de la campagne de scalabilité ; l'écart reste dans la variabilité des échanges à 4 nœuds.

Intra-nœud : 2 GPU → 6 360 MLUPS (3 180 / GPU), 4 GPU → 12 496 MLUPS, soit ×1,96. Le run à 1 GPU échoue (segmentation fault) : HemePure-GPU ne semble pas gérer un seul rang de calcul.

L'efficacité baisse à 4 nœuds : chaque GPU n'a plus que ~3 M de sites, le calcul d'un pas devient assez court pour que les échanges de halo (passés par le CPU, MPI non CUDA-aware) ne soient plus masqués.

### 6.2 Scalabilité CPU (5 000 pas)

| Nœuds | Cœurs | MLUPS total | MLUPS / cœur | Accélération | Efficacité |
|---|---|---|---|---|---|
| 1 | 288 | 1 352 | 4,71 | 1,00 | 100 % |
| 2 | 576 | 2 561 | 4,45 | 1,89 | 95 % |
| 4 | 1 152 | **4 804** | 4,17 | 3,55 | 89 % |

Sur 1 nœud, **le GPU est 9,2 × plus rapide que le CPU** (12 496 contre 1 352 MLUPS) ; 4 nœuds CPU (1 152 cœurs) font 2,6 × moins qu'un seul nœud GPU.

**Méthode de mesure (variabilité des nœuds).** Les nœuds GH200 de ROMEO n'ont pas tous eu les mêmes performances pendant nos mesures : sur `romeo-a048`, `a051`, `a052` et `a058`, un même run CPU était 2 à 5 × plus lent (par exemple 291 au lieu de 1 352 MLUPS sur 1 nœud). Les runs de comparaison ont donc été refaits **sur des nœuds imposés** (`-w romeo-a057` pour 1 nœud, `-w romeo-a[049-050,053,057]` pour 4 nœuds), les trois variantes d'une même comparaison tournant sur exactement les mêmes nœuds. Sur 1 nœud la mesure est reproductible à ±1 % (1 352 et 1 367 MLUPS sur deux runs identiques) ; sur 4 nœuds, les échanges passent par TCP sur le réseau InfiniBand partagé avec les autres utilisateurs et varient davantage (±15 % environ).

### 6.3 Leviers d'optimisation (consigne commune n°3)

| Levier | Expérience (`TAG`) | Résultat |
|---|---|---|
| Placement MPI/GPU | `extra0` : 4N rangs (un GPU inactif) vs 4N+1 | 4N+1 : **+26 %** sur 1 nœud (12 496 vs 9 897), +7 % sur 4 nœuds (43 947 vs 41 237) |
| Répartition MPI (CPU, 1 nœud) | `ranks` : 36 / 72 / 144 / 288 rangs | MLUPS/cœur : 8,9 / **10,4** / 8,4 / 4,7 — total : 312 / 741 / 1 201 / 1 359 |
| Paramètre : fréquence d'écriture (GPU) | `outfreq_*` : `period` × 0,1 / × 10 / aucune | voir 6.4 : écrire 10× plus souvent coûte −33 à −38 % |
| Paramètre : monitoring | `monitoring` (CPU), runs avec/sans (GPU) | CPU 1 nœud : **+14 % sans monitoring** (1 537 vs 1 352, mêmes nœuds) ; 4 nœuds : non concluant (4 010 vs 4 804, dans la variabilité réseau). GPU : −2,5 % avec monitoring |
| Compilateur : vectorisation | `vec` : `-O3` vs `-fno-tree-vectorize` | 1 nœud : **aucune différence** (1 352 vs 1 352 MLUPS, mêmes nœuds) ; 4 nœuds : 3 525 vs 4 804, dans la variabilité réseau |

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
- **Vectorisation :** même raison, le code est limité par la mémoire et non par le calcul : sur 1 nœud, les versions avec et sans vectorisation donnent exactement le même débit.
- **Monitoring :** le vérificateur d'incompressibilité ajoute des réductions globales régulières ; sur 1 nœud CPU il coûte 14 %. Sur GPU (−2,5 %), il est presque gratuit, probablement parce que, dans HemePure-GPU, ses résultats ne sont traités qu'aux pas multiples de 10 000 (voir le bug du §3).
- **Scalabilité CPU :** 89 % d'efficacité sur 4 nœuds malgré le transport TCP (UCX refusant 288 rangs par nœud) : avec ~43 000 sites par cœur, le calcul reste largement dominant devant les échanges de halo.
- **Placement GPU :** laisser le rang 0 (coordinateur, sans calcul) sur un GPU revient à perdre 1 GPU sur 4 du premier nœud, d'où les +26 % sur 1 nœud et un effet dilué à 4 nœuds.

![Scalabilité CPU et GPU](results/scaling_cpu_gpu.png)

![Leviers d'optimisation](results/effects.png)

Chiffres : `results/hemelb_runs.csv` (tous les runs, produit sur ROMEO par `tools/parse_hemelb.py --scan`) et `results/tables.md` (produit avec les figures par `tools/make_figures.py`). Pour les comparaisons CPU, `make_figures.py` ne garde que les runs sur nœuds imposés (liste `CPU_RETENUS` en tête du script, voir 6.2). Les figures ont été générées hors de ROMEO, faute de `matplotlib` sur le nœud de connexion.

## 7. Profil MPI (4 puis 2 nœuds, CPU et GPU)

Outil : `common/mpiprof` (bibliothèque PMPI maison, préchargée avec `LD_PRELOAD`, aucune recompilation). Elle compte les appels et mesure le temps de chaque fonction MPI, rang par rang. `mpiprof_report.py` sort le top 3 **avec et sans le rang 0** (le rang 0 coordonne et ne calcule pas : il passe 94 à 99,6 % de son temps à attendre dans MPI, ce qui fausserait les moyennes). Jobs : 851776/851778 (CPU, 5 000 pas), 851777/851779 (GPU, 50 000 pas) ; rapports complets dans `results/profile_*/`.

**Coût du profilage :** 0 à 5 % (GPU 4 nœuds : 40 561 MLUPS profilé contre 41 936 et 42 586 sans ; CPU 2 nœuds : 2 575 contre 2 561). Les profils reflètent donc bien le comportement réel.

Top 3 sur les rangs de calcul (rangs 1..N-1) :

| Configuration | Rangs | Top 3 en nombre d'appels | Top 3 en temps cumulé | Temps dans MPI (min / moy. / max) |
|---|---|---|---|---|
| CPU 4 nœuds | 1 152 | Isend (72,4 M), Irecv (72,4 M), Waitall (12,0 M) | File_open (76 121 s), Waitall (24 594 s), File_write_at (1 800 s) | 55,6 / 67,0 / 99,5 % |
| CPU 2 nœuds | 576 | Irecv (33,1 M), Isend (33,1 M), Waitall (6,2 M) | File_open (30 346 s), Waitall (20 135 s), Gatherv (370 s) | 41,2 / 56,6 / 99,6 % |
| GPU 4 nœuds | 17 | Isend (3,38 M), Irecv (3,38 M), Waitall (1,60 M) | Waitall (676 s), File_read_at (7,3 s), Alltoall (7,2 s) | 24,9 / 62,0 / 94,0 % |
| GPU 2 nœuds | 9 | Isend (1,20 M), Irecv (1,20 M), Waitall (0,80 M) | Waitall (556 s), File_read_at (7,4 s), Alltoall (6,3 s) | 15,9 / 62,5 / 96,4 % |

Ramené à un rang (temps cumulé ÷ nombre de rangs) :

| Configuration | `MPI_File_open` / rang | `MPI_Waitall` / rang | Simulation (timer HemeLB) | Temps total |
|---|---|---|---|---|
| CPU 2 nœuds | 52,8 s | 35,1 s (37 % de la simulation) | 96,1 s | 159,0 s |
| CPU 4 nœuds | 66,1 s | 21,4 s (33 % de la simulation) | 65,0 s | 140,0 s |
| GPU 2 nœuds | — | 69,4 s (67 % de la simulation) | 104,0 s | 124,0 s |
| GPU 4 nœuds | — | 42,2 s (69 % de la simulation) | 61,0 s | 73,9 s |

**Lecture :**

- **Le motif de communication est le même partout** : à chaque pas, chaque rang poste des `MPI_Isend`/`MPI_Irecv` vers ses voisins (échange de halo de la méthode de Boltzmann sur réseau), puis attend la fin des échanges dans `MPI_Waitall`. Sur CPU, cela fait ~11 messages par rang et par pas ; sur GPU ~3, car chaque sous-domaine est beaucoup plus gros et a moins de voisins.
- **CPU : l'initialisation pèse autant que le calcul.** `MPI_File_open` est le premier poste en temps : 53 à 66 s par rang, soit presque tout l'écart entre le temps total et le temps de simulation (63 s à 2 nœuds, 75 s à 4 nœuds). C'est une opération **collective** : tous les rangs doivent l'atteindre avant de continuer, donc ce temps contient à la fois l'ouverture des fichiers par 576 ou 1 152 rangs et l'attente des rangs encore occupés à lire et découper la géométrie. Ce coût est hors de la mesure MLUPS (qui ne compte que la boucle de simulation), mais il **augmente avec le nombre de rangs** : c'est ce qui limiterait le CPU sur un cas plus court. Sur GPU (9 ou 17 rangs), il n'apparaît pas dans le top 3.
- **CPU : les échanges coûtent environ un tiers de la simulation**, et cette part baisse légèrement de 2 à 4 nœuds (37 → 33 %). Chaque rang a moins de sites à calculer, mais aussi des frontières plus petites. C'est cohérent avec l'efficacité de 89 % à 4 nœuds (§6.2).
- **GPU : `MPI_Waitall` n'est pas du temps perdu.** Les noyaux CUDA sont lancés de façon asynchrone : pendant que le GPU calcule, le processus CPU attend dans `MPI_Waitall`. Ces 67 à 69 % mesurent donc surtout le temps où le CPU attend le GPU, et pas un coût réseau. La preuve : avec la même part de temps MPI, l'efficacité reste à 97 % à 2 nœuds. La baisse à 88 % à 4 nœuds vient de ce qu'avec ~3 M de sites par GPU, le calcul devient trop court pour masquer les copies GPU→CPU et l'envoi des halos (MPI non CUDA-aware, voir §3).
- **Écritures :** `MPI_File_write_at` (1,6 s par rang à 4 nœuds CPU) et `MPI_File_read_at` (lecture de la géométrie, ~0,5 s par rang GPU) restent faibles avec la fréquence d'écriture officielle, ce qui confirme le §6.4.

## 8. Visualisation

Le cas officiel simule **un cycle cardiaque complet** : 50 000 pas de 16 µs = 0,8 s, soit la période de la pression en cosinus imposée aux entrées et sorties (75 battements/min). Le meilleur run (851774) écrit 5 coupes de l'anévrisme (`ANUplane1..5.dat`) tous les 5 000 pas, soit 10 instants par coupe.

![Coupes au pas 40 000](results/visu/planes_step40000.png)

![Cycle cardiaque](results/visu/cycle.png)

Animation de la coupe 4 sur le cycle : `results/visu/ANUplane4.gif`.

**Lecture :**
- La pression (à droite) suit le cosinus imposé, entre −0,2 et +0,2 mmHg.
- La vitesse (à gauche) passe par **deux maximums par cycle** (pas 15 000 et 40 000). Entrée et sorties sont décalées de 0,05 rad : le débit suit la différence de pression entre les deux, donc le sang avance puis recule, et la vitesse est faible quand ce sens s'inverse (pas 25 000 et 50 000).
- Le flux est rapide dans l'artère (coupe 5, jusqu'à 1,7 cm/s) et **presque immobile dans le dôme de l'anévrisme** (coupes 2 et 3, vitesse moyenne 5 à 10 fois plus faible). Ce sang qui stagne, avec peu de contrainte sur la paroi, est justement ce qu'on étudie dans les simulations d'anévrismes.

**Chaîne de traitement :**

```bash
hemeXtract -X <run>/results/Extracted/ANUplane1.dat > ANUplane1.txt    # binaire HemeLB -> texte
python3 HemeLB/visu/summary_figure.py ANUplane{1,2,3,4,5}.txt --step 40000 --out HemeLB/results/visu
python3 HemeLB/visu/plot_hemextract.py ANUplane4.txt --out frames       # une image par pas + GIF/MP4
```

`hemeXtract` a besoin de l'en-tête `rpc/xdr.h`, que le nœud de connexion de ROMEO n'a pas (paquet `libtirpc-devel` absent, et pas de `pip` pour installer `numpy`). Ce post-traitement léger a donc été fait sur une machine de travail : les coupes ont été rapatriées (`tar` + `scp`, 94 Mo), puis `hemeXtract` a été compilé avec `g++ -O3 -I/usr/include/tirpc hemeXtract.cc -o hemeXtract -ltirpc`.

## 9. Fichiers rendus (meilleur run uniquement)

- `results/best/` : `input.xml`, `run.log` (sortie standard), `report.txt` (timers HemeLB), `meta.txt` — job 851774, GPU, 4 nœuds, 42 586 MLUPS.
- `results/profile_*/` : `mpi_profile.md` (top 3 MPI) et `meta.txt` pour CPU/GPU sur 2 et 4 nœuds.
- `results/visu/` : coupes, courbes du cycle, GIF.
- Pas de binaires ni de fichiers `.dat` volumineux (ils restent dans `~/scc_t4/runs/` sur ROMEO).

## 10. Difficulté principale

Faire tourner sur les GH200 de ROMEO un code pensé pour x86 et pour des nœuds à 1 GPU : changer de pile MPI (HPC-X inutilisable), renoncer au MPI CUDA-aware, contourner les limites de l'UCX à 288 rangs par nœud, et identifier dans le code source de HemePure-GPU un bug qui bloque la simulation au-delà de 11 rangs quand le monitoring est actif.
