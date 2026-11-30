#include <stdio.h>

void fill_rows(int grid[32][32], int step);

int main(int argc, char **argv)
{
    int grid[32][32];
    int step = argc + 2;
    (void)argv;
    for (int row = 0; row < 32; ++row)
        grid[row][0] = row;
    fill_rows(grid, step);
    for (int row = 0; row < 32; ++row)
        for (int col = 0; col < 32; ++col)
            if (grid[row][col] != row + col * step)
                return 1;
    puts("Vinix optimized loop passed");
    return 0;
}
