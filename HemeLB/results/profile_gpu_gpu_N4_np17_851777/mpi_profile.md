### Profil MPI profile_gpu_gpu_N4_np17_851777
17 rangs MPI sur 4 noeud(s) -- outil : libmpiprof (PMPI)

**Top 3 -- tous les rangs**

| # | par nombre d'appels | appels | par temps | temps cumule (s) |
|---|---|---|---|---|
| 1 | MPI_Isend | 3,500,031 | MPI_Waitall | 734.825 |
| 2 | MPI_Irecv | 3,500,031 | MPI_Gather | 13.910 |
| 3 | MPI_Waitall | 1,700,068 | MPI_Alltoall | 8.701 |

**Top 3 -- rangs 1..N-1 (sans le rang 0 coordinateur)**

| # | par nombre d'appels | appels | par temps | temps cumule (s) |
|---|---|---|---|---|
| 1 | MPI_Isend | 3,375,031 | MPI_Waitall | 675.894 |
| 2 | MPI_Irecv | 3,375,031 | MPI_File_read_at | 7.260 |
| 3 | MPI_Waitall | 1,600,064 | MPI_Alltoall | 7.226 |

Part du temps dans MPI : min 24.9 %  /  moyenne 62.0 %  /  max 94.0 %  (rang 0 : 94.0 %)

