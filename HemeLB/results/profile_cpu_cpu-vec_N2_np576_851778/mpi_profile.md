### Profil MPI profile_cpu_cpu-vec_N2_np576_851778
576 rangs MPI sur 2 noeud(s) -- outil : libmpiprof (PMPI)

**Top 3 -- tous les rangs**

| # | par nombre d'appels | appels | par temps | temps cumule (s) |
|---|---|---|---|---|
| 1 | MPI_Isend | 33,115,326 | MPI_File_open | 30398.723 |
| 2 | MPI_Irecv | 33,115,326 | MPI_Waitall | 20227.953 |
| 3 | MPI_Waitall | 6,169,875 | MPI_Gatherv | 370.296 |

**Top 3 -- rangs 1..N-1 (sans le rang 0 coordinateur)**

| # | par nombre d'appels | appels | par temps | temps cumule (s) |
|---|---|---|---|---|
| 1 | MPI_Irecv | 33,106,996 | MPI_File_open | 30346.163 |
| 2 | MPI_Isend | 33,106,986 | MPI_Waitall | 20134.740 |
| 3 | MPI_Waitall | 6,159,871 | MPI_Gatherv | 370.296 |

Part du temps dans MPI : min 41.2 %  /  moyenne 56.6 %  /  max 99.6 %  (rang 0 : 99.6 %)

