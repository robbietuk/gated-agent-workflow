// Fails with the flags in warnings.cmake: g++ -std=c++17 -Wall -Wextra -Wpedantic -Wconversion
// -Wsign-conversion -Wshadow -Werror -c bad.cpp
#include <cstdint>
#include <vector>

class PressureLimit {
public:
    explicit PressureLimit(int limit) : limit_(limit) {}
    std::uint8_t stored() const { return limit_; }   // -Wconversion: 300 mmHg becomes 44
    bool exceeds(int reading) const {
        int limit_ = 0;                              // -Wshadow: hides the member; easy to compare the wrong one
        (void)limit_;
        return reading > this->limit_;
    }

private:
    int limit_;
};

int count_over(const std::vector<int>& readings, int limit) {
    int count = 0;
    for (int i = 0; i < readings.size(); ++i) {     // -Wsign-compare
        if (readings[i] > limit) ++count;
    }
    return count;
}
