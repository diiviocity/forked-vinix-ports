#include <omp.h>
#include <stdio.h>

int main(void)
{
    unsigned __int128 total = 0;
    int threads = 0;
    #pragma omp parallel num_threads(2) reduction(+:threads)
    {
        ++threads;
        __atomic_fetch_add(&total, 1, __ATOMIC_SEQ_CST);
    }
    if (threads != 2 || __atomic_load_n(&total, __ATOMIC_SEQ_CST) != 2)
        return 1;
    puts("Vinix OpenMP and 128-bit atomics passed");
    return 0;
}
