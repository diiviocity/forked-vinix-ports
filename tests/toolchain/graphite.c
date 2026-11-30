void fill_rows(int grid[32][32], int step)
{
    for (int row = 0; row < 32; ++row)
        for (int col = 1; col < 32; ++col)
            grid[row][col] = grid[row][col - 1] + step;
}
