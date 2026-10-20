#include <iostream>
#include <vector>

template <typename T>
T sum(const std::vector<T>& values) {
    T total{};
    for (const auto& value : values) total += value;
    return total;
}

int main() {
    std::cout << sum(std::vector<int>{1, 2, 3}) << std::endl;
}
