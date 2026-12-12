// The fixed code: clean under ASan/UBSan.
#include <cassert>
#include <climits>
#include <cstdint>
#include <vector>

int average_of_last(const std::vector<int>& readings, std::size_t window) {
    assert(window > 0 && window <= readings.size());
    long long sum = 0;
    for (std::size_t i = readings.size() - window; i < readings.size(); ++i) {
        sum += readings[i];
    }
    return static_cast<int>(sum / static_cast<long long>(window));
}

std::int64_t scale(int value) { return static_cast<std::int64_t>(value) * 1000; }

int main() {
    const std::vector<int> readings{97, 98, 96, 99};
    assert(average_of_last(readings, 2) == 97);
    volatile int big = INT_MAX / 10;
    assert(scale(big) > 0);
    return 0;
}
