#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>

int main()
{
    const std::vector<int> values{2, 3, 5};
    try {
        (void)values.at(values.size());
    } catch (const std::out_of_range& error) {
        if (std::string(error.what()).empty())
            return 1;
        std::cout << "Vinix C++ exception handling passed\n";
        return 0;
    }
    return 1;
}
