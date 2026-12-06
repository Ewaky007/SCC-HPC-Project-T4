### Profil MPI profile_gpu_gpu_N2_np9_851779
9 rangs MPI sur 2 noeud(s) -- outil : libmpiprof (PMPI)

**Top 3 -- tous les rangs**

| # | par nombre d'appels | appels | par temps | temps cumule (s) |
|---|---|---|---|---|
| 1 | MPI_Isend | 1,400,010 | MPI_Waitall | 657.847 |
| 2 | MPI_Irecv | 1,400,010 | MPI_Gather | 13.469 |
| 3 | MPI_Waitall | 900,036 | MPI_Alltoall | 9.252 |

**Top 3 -- rangs 1..N-1 (sans le rang 0 coordinateur)**

| # | par nombre d'appels | appels | par temps | temps cumule (s) |
|---|---|---|---|---|
| 1 | MPI_Isend | 1,200,010 | MPI_Waitall | 555.505 |
| 2 | MPI_Irecv | 1,200,010 | MPI_File_read_at | 7.369 |
| 3 | MPI_Waitall | 800,032 | MPI_Alltoall | 6.315 |

Part du temps dans MPI : min 15.9 %  /  moyenne 62.5 %  /  max 96.4 %  (rang 0 : 96.4 %)

